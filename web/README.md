# KVM web page and keyboard/mouse server

- `kvm-hid.c`: a small libevent HTTP server. It serves this folder's page and writes keyboard and mouse
  reports from the browser to the USB HID gadget made by [`gadget/kvm-gadget.sh`](../gadget/kvm-gadget.sh)
  `kvm` (`/dev/hidg0` boot keyboard, `/dev/hidg1` absolute mouse). The pod has no Python, so it is C.
- `index.html`: the page. It shows the uStreamer MJPEG stream from port 8080 on the same host, sends key
  presses (by `KeyboardEvent.code`) and absolute mouse positions, and has Ctrl+Alt+Del and "Release all"
  buttons. Press Esc twice to release the keyboard.

```sh
kvm-hid -d /path/to/web -t /path/to/token   # listens on 127.0.0.1:8081 unless -H is given
ustreamer --device /dev/kvm-video --resolution 1920x1080 --format UYVY --workers 4 --desired-fps 30 \
  --host 127.0.0.1 --port 8080
```

Open `http://HOST:8081/#token=TOKEN`. With `-t`, every API call needs the `X-KVM-Token` header. The page
takes the token from the URL fragment, which the browser does not send to the server.

**Security:** neither the stream nor this server has TLS or user accounts. Keep both on loopback and reach
them through an SSH tunnel, or put an authenticating HTTPS proxy in front, before opening them to a network.

Build (cross, against the Debian 12 arm64 sysroot described in [`capture/STREAMING.md`](../capture/STREAMING.md)):

```sh
aarch64-linux-gnu-gcc -O2 -Wall -Wextra -Werror -std=gnu11 -I$SYSROOT/usr/include -o kvm-hid kvm-hid.c \
  -L$SYSROOT/usr/lib/aarch64-linux-gnu -levent
```

**Tested** (RAM boot, reports written to files instead of the gadget): page served; valid reports written
byte for byte; missing or wrong token 403; short or non-hex body 400; GET on the API 405; `..`, encoded
`..`, dot files and subdirectories 404. Not yet tested against a real host.
