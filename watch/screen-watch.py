#!/opt/kvmd/venv/bin/python3
"""Watch the KVM target for crashes and alert through ntfy.

Two sources:
  * screen: every INTERVAL s, if the HDMI bridge has a signal, take a kvmd snapshot with
    OCR and look for panic text ("Kernel panic", "Call Trace", ...). A crash unblanks the
    Linux console, so a blanked idle screen (no signal) is simply skipped.
  * network logs: a UDP listener for netconsole (NETCONSOLE_PORT) and optionally plain
    syslog (SYSLOG_PORT). Every line goes to the journal; panic lines raise an alert.

Config: /etc/solsticekvm/solsticekvm.conf (see install/solsticekvm.conf.example):
TARGET_NAME, NTFY_URL, NTFY_TOKEN, WATCH_INTERVAL, NETCONSOLE_PORT, SYSLOG_PORT,
ALERT_COOLDOWN, DASHCAM_INTERVAL (0 = no dashcam), DASHCAM_FRAMES. An older /etc/solsticekvm/watch.conf, if present, is read after it.
Run with --once to do one screen check and print the OCR text (no alert),
or --test to send a test notification.
"""
import asyncio
import contextlib
import os
import re
import shutil
import subprocess
import sys
import time

import aiohttp

CONFS = ("/etc/solsticekvm/solsticekvm.conf", "/etc/solsticekvm/watch.conf")
KVMD_SOCK = "/run/kvmd/kvmd.sock"
DASHCAM_DIR = "/run/solsticekvm/dashcam"          # RAM ring of recent frames
INCIDENT_DIR = "/var/lib/solsticekvm/incidents"   # kept copies, last 3
L = "/usr/local/lib/solsticekvm"
PANIC = re.compile(
    r"kernel panic|not syncing|call trace|general protection fault|\bbug: |\boops\b|"
    r"unable to handle (kernel )?(null pointer|paging)|watchdog: bug|rcu.*(stall|self-detected)|"
    r"machine check|segfault at .* in kernel",
    re.IGNORECASE,
)


def log(msg: str) -> None:
    print(msg, flush=True)


def load_conf() -> dict:
    conf = {"NTFY_URL": "", "NTFY_TOKEN": "", "TARGET_NAME": "server", "WATCH_INTERVAL": "60",
            "NETCONSOLE_PORT": "6666", "SYSLOG_PORT": "0", "ALERT_COOLDOWN": "1800",
            "DASHCAM_INTERVAL": "5", "DASHCAM_FRAMES": "60"}
    aliases = {"INTERVAL": "WATCH_INTERVAL", "COOLDOWN": "ALERT_COOLDOWN"}
    for path in CONFS:
        try:
            with open(path) as f:
                for line in f:
                    line = line.strip()  # inline comments need a space before the #
                    if line and not line.startswith("#") and "=" in line:
                        k, v = line.split("=", 1)
                        k = aliases.get(k.strip(), k.strip())
                        conf[k] = v.split(" #", 1)[0].strip().strip('"')
        except FileNotFoundError:
            pass
    return conf


def bridge_has_signal() -> bool:
    env = dict(os.environ, LD_LIBRARY_PATH=f"{L}/lib")
    for n in sorted(os.listdir("/sys/class/video4linux")):
        if not n.startswith("v4l-subdev"):
            continue
        try:
            with open(f"/sys/class/video4linux/{n}/name") as f:
                if not f.read().startswith("tc358840"):
                    continue
        except OSError:
            continue
        # The query can fail for a moment while the streamer (re)opens the capture: retry.
        for attempt in range(3):
            r = subprocess.run([f"{L}/v4l2-ctl", "-d", f"/dev/{n}", "--query-dv-timings"],
                               capture_output=True, text=True, env=env)
            if r.returncode == 0 and "Active width: 1920" in r.stdout:
                return True
            if attempt < 2:
                time.sleep(1)
        return False
    return False


@contextlib.asynccontextmanager
async def stream_viewer(session):
    """Be a kvmd video client, so kvmd keeps the streamer running.

    kvmd pings its websocket clients; the messages must be read for aiohttp to answer the
    pings, or kvmd drops the client and stops the streamer 10 s later.
    """
    async with session.ws_connect("http://localhost/ws?stream=1", heartbeat=15) as ws:
        async def drain():
            async for _ in ws:
                pass
        task = asyncio.ensure_future(drain())
        try:
            yield ws
        finally:
            task.cancel()


class Alerter:
    def __init__(self, conf: dict) -> None:
        self.url = conf["NTFY_URL"]
        self.token = conf["NTFY_TOKEN"]
        self.name = conf["TARGET_NAME"]
        self.cooldown = int(conf["ALERT_COOLDOWN"])
        self.last: dict = {}

    async def send(self, source: str, text: str, jpeg: bytes | None = None) -> None:
        now = time.monotonic()
        if now - self.last.get(source, -1e9) < self.cooldown:
            log(f"alert ({source}) suppressed by cooldown")
            return
        self.last[source] = now
        if source != "test":
            saved = save_incident()
            if saved:
                text += f"\n(screen history saved on the pod: {saved})"
                log(f"alert ({source}): dashcam frames saved to {saved}")
        if not self.url:
            log(f"alert ({source}) but NTFY_URL is not set: {text[:200]}")
            return
        headers = {"Title": f"{self.name}: crash detected ({source})", "Priority": "urgent", "Tags": "rotating_light"}
        if self.token:
            headers["Authorization"] = f"Bearer {self.token}"
        try:
            async with aiohttp.ClientSession(timeout=aiohttp.ClientTimeout(total=20)) as s:
                if jpeg:
                    # The text goes in the Message header (ASCII only, kept short); the screenshot is the body.
                    msg = re.sub(r"[^\x20-\x7e]", " ", " | ".join(text.splitlines()))[:400]
                    h = dict(headers, Message=msg, Filename=f"{self.name}-screen.jpg")
                    async with s.put(self.url, data=jpeg, headers=h) as r:
                        log(f"alert ({source}) sent with screenshot: HTTP {r.status}")
                else:
                    async with s.post(self.url, data=text[:3500].encode(), headers=headers) as r:
                        log(f"alert ({source}) sent: HTTP {r.status}")
        except Exception as ex:  # keep watching even if ntfy is unreachable
            log(f"alert ({source}) failed: {ex!r}")


async def kvmd_snapshot(ocr: bool) -> bytes | None:
    # No password: kvmd lets root in over its UNIX socket (auth.usc.kvmd_users), which
    # keeps working with two-factor login turned on.
    conn = aiohttp.UnixConnector(path=KVMD_SOCK)
    async with aiohttp.ClientSession(connector=conn,
                                     timeout=aiohttp.ClientTimeout(total=60)) as s:
        # kvmd only runs the streamer while a websocket client wants video: be one, briefly.
        async with stream_viewer(s):
            for _ in range(10):
                await asyncio.sleep(1)
                q = "ocr=1&ocr_langs=eng" if ocr else "allow_offline=0"
                async with s.get(f"http://localhost/streamer/snapshot?{q}") as r:
                    if r.status == 200:
                        return await r.read()
    return None


async def check_screen(alerter: Alerter | None) -> str:
    if not bridge_has_signal():
        return "no signal"
    raw = await kvmd_snapshot(ocr=True)
    if raw is None:
        return "no snapshot"
    text = raw.decode(errors="replace")
    hits = [line.strip() for line in text.splitlines() if PANIC.search(line)]
    if alerter is None:
        return text
    if hits:
        log("screen: panic text: " + " | ".join(hits[:5]))
        jpeg = await kvmd_snapshot(ocr=False)
        await alerter.send("screen", "\n".join(hits[:10]), jpeg)
    return f"signal, {len(text)} chars, {len(hits)} panic lines"


async def screen_loop(conf: dict, alerter: Alerter) -> None:
    interval = int(conf["WATCH_INTERVAL"])
    last = ""
    while True:
        try:
            state = await check_screen(alerter)
        except Exception as ex:
            state = f"check failed: {ex!r}"
        if state != last:  # log changes only, not every minute
            log(f"screen: {state}")
            last = state
        await asyncio.sleep(interval)


async def dashcam_loop(conf: dict) -> None:
    """While the target shows a picture, keep a frame every DASHCAM_INTERVAL s in a RAM ring.

    The streamer has to run for this, so it costs CPU while there is a signal (with the
    skip-unchanged patch, about a third of a core on a static screen). No signal, no cost.
    """
    interval = int(conf["DASHCAM_INTERVAL"])
    keep = int(conf["DASHCAM_FRAMES"])
    if interval <= 0:
        return
    os.makedirs(DASHCAM_DIR, exist_ok=True)
    while True:
        if not bridge_has_signal():
            await asyncio.sleep(interval)
            continue
        try:
            conn = aiohttp.UnixConnector(path=KVMD_SOCK)
            async with aiohttp.ClientSession(connector=conn, timeout=aiohttp.ClientTimeout(total=30)) as s:
                async with stream_viewer(s):
                    log("dashcam: recording")
                    misses = 0
                    while misses < 3:
                        await asyncio.sleep(interval)
                        async with s.get("http://localhost/streamer/snapshot") as r:
                            if r.status != 200:
                                misses += 1
                                continue
                            data = await r.read()
                        misses = 0
                        name = os.path.join(DASHCAM_DIR, time.strftime("%Y%m%d-%H%M%S") + ".jpg")
                        with open(name + ".tmp", "wb") as f:
                            f.write(data)
                        os.replace(name + ".tmp", name)
                        frames = sorted(f for f in os.listdir(DASHCAM_DIR) if f.endswith(".jpg"))
                        for old in frames[:-keep]:
                            os.unlink(os.path.join(DASHCAM_DIR, old))
                    log("dashcam: paused (no signal)")
        except Exception as ex:
            log(f"dashcam: error {ex!r}")
            await asyncio.sleep(interval)


def save_incident() -> str:
    """Copy the dashcam ring to disk for an alert; keep the last 3 incidents."""
    try:
        frames = sorted(f for f in os.listdir(DASHCAM_DIR) if f.endswith(".jpg"))
    except FileNotFoundError:
        return ""
    if not frames:
        return ""
    dst = os.path.join(INCIDENT_DIR, time.strftime("%Y%m%d-%H%M%S"))
    os.makedirs(dst, exist_ok=True)
    for f in frames:
        with open(os.path.join(DASHCAM_DIR, f), "rb") as a, open(os.path.join(dst, f), "wb") as b:
            b.write(a.read())
    for old in sorted(os.listdir(INCIDENT_DIR))[:-3]:
        shutil.rmtree(os.path.join(INCIDENT_DIR, old), ignore_errors=True)
    return dst


class LogReceiver(asyncio.DatagramProtocol):
    def __init__(self, kind: str, alerter: Alerter) -> None:
        self.kind = kind
        self.alerter = alerter
        self.buf: list = []
        self.flush_at: float | None = None

    def datagram_received(self, data: bytes, addr) -> None:
        for line in data.decode(errors="replace").splitlines():
            line = line.rstrip()
            if not line:
                continue
            log(f"{self.kind} {addr[0]}: {line}")
            if self.flush_at is not None:
                self.buf.append(line)
            elif PANIC.search(line):
                # Collect the next few seconds of lines so the alert carries the trace.
                self.buf = [line]
                self.flush_at = time.monotonic() + 5
                asyncio.get_running_loop().call_later(5, self.flush)

    def flush(self) -> None:
        text, self.buf, self.flush_at = "\n".join(self.buf[:60]), [], None
        asyncio.ensure_future(self.alerter.send(self.kind, text))


async def main() -> None:
    conf = load_conf()
    if "--once" in sys.argv:
        print(await check_screen(None))
        return
    alerter = Alerter(conf)
    if "--test" in sys.argv:
        await alerter.send("test", "Test alert from the KVM screen watcher.")
        return
    loop = asyncio.get_running_loop()
    for kind, key in (("netconsole", "NETCONSOLE_PORT"), ("syslog", "SYSLOG_PORT")):
        port = int(conf[key])
        if port:
            await loop.create_datagram_endpoint(lambda k=kind: LogReceiver(k, alerter), local_addr=("0.0.0.0", port))
            log(f"listening for {kind} on UDP {port}")
    if not conf["NTFY_URL"]:
        log(f"NTFY_URL not set in {CONFS[0]}: alerts are only logged")
    asyncio.ensure_future(dashcam_loop(conf))
    await screen_loop(conf, alerter)


if __name__ == "__main__":
    asyncio.run(main())
