#!/usr/bin/env python3
"""Write a minimal 128-byte DVI EDID that offers one mode, to make the source switch.

    make-edid.py 720p OUT.bin      1280x720@60 only
    make-edid.py 1024x768 OUT.bin  1024x768@60 only (VESA DMT)

Used to test that capture follows a resolution change (pod-mode-watch.sh). Load it
with `v4l2-ctl -d <tc358840 subdev> --set-edid=file=OUT.bin,format=raw`; put the
normal EDID back the same way (or with capture/hdmi-setup.sh).
"""
import sys

# pixel clock kHz, h active, h blank, h sync offset, h sync width, v active, v blank, v offset, v width, flags
MODES = {
    "720p": (74250, 1280, 370, 110, 40, 720, 30, 5, 5, 0x1E),       # CEA-861 VIC 4, +h +v
    "1024x768": (65000, 1024, 320, 24, 136, 768, 38, 3, 6, 0x18),   # DMT, -h -v
}


def dtd(pclk, ha, hb, hso, hsw, va, vb, vso, vsw, flags):
    p = pclk // 10
    return bytes([
        p & 0xFF, p >> 8, ha & 0xFF, hb & 0xFF, (ha >> 8) << 4 | hb >> 8,
        va & 0xFF, vb & 0xFF, (va >> 8) << 4 | vb >> 8,
        hso & 0xFF, hsw & 0xFF, (vso & 0xF) << 4 | (vsw & 0xF),
        (hso >> 8) << 6 | (hsw >> 8) << 4 | (vso >> 4) << 2 | vsw >> 4,
        0, 0, 0, 0, 0, flags])


def text(tag, s):
    return bytes([0, 0, 0, tag, 0]) + (s.encode()[:13] + b"\n").ljust(13, b" ")[:13]


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in MODES:
        sys.exit(__doc__)
    m = MODES[sys.argv[1]]
    vfreq = round(m[0] * 1000 / ((m[1] + m[2]) * (m[5] + m[6])))
    hk = m[0] // (m[1] + m[2])
    e = bytearray(b"\x00\xff\xff\xff\xff\xff\xff\x00")
    e += bytes([0x4D, 0x76, 0x01, 0x00, 1, 0, 0, 0, 1, 36])   # "SKV", product 1, week 1, 2026
    e += bytes([1, 4, 0x80, 0, 0, 0x78, 0x02])                # EDID 1.4, digital, no size, gamma 2.2
    e += bytes(10)                                            # chromaticity (unused here)
    e += bytes([0, 0, 0])                                     # no established timings
    e += b"\x01\x01" * 8                                      # no standard timings
    e += dtd(*m)
    e += text(0xFC, "SolsticeKVM")
    e += bytes([0, 0, 0, 0xFD, 0, vfreq - 1, vfreq + 1, hk - 1, hk + 1, m[0] // 10000 + 1, 0x01, 0x0A]) + b" " * 6
    e += text(0x10, "")[:5] + bytes(13)
    e += bytes([0])
    e.append((-sum(e)) & 0xFF)
    assert len(e) == 128
    open(sys.argv[2], "wb").write(e)


if __name__ == "__main__":
    main()
