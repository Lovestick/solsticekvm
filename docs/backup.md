# Fastboot access and factory backup

## Getting into fastboot

1. Unplug power. Check the base label reads **SP8096**.
2. Peel the 4 rubber feet, remove the 4 screws, lift the bottom cover. If needed remove the 6 board screws;
   the heatsink is only held by thermal paste.
3. USB-C **data** cable from the pod's **front USB-C** port to the host (a port directly on the host).
4. Hold **S3 (VOL-)** — the middle of the three white buttons (S5 VOL+, S3 VOL-, S4 PWR) — then apply
   PoE or 12 V, hold 5 s, release. Reseat the heatsink.
5. `fastboot devices` should list it. Reported: product `QC_REFERENCE_PHONE`, `secure: no`,
   max-download-size `0x20000000`.

## Backup

RAM-boot (never flash) erikb-lab's signed TWRP
(`recovery/twrp-solstice-gen3-signed.img`, sha256 `814cbcc514d97a106429f15dad138227231ba448bf8a28bdd7852ad1c715da9f`).
On the TWRP screen choose **Keep Read Only**; never swipe to allow modifications.

Copy each partition from `/dev/block/bootdevice/by-name/` with `adb exec-out dd ...` and compare checksums on both sides:
`boot`, `recovery`, `persist`, `modem`, `bluetooth`, `modemst1`, `modemst2`, `fsg`, `system`, `aboot`, `devinfo`.
Watch `/sys/class/thermal/thermal_zone*/temp` and stop above 75 °C.

Keep the images and checksums in two places. Never commit them here.
