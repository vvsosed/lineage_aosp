# Firmware for the TM1709

The LineageOS tree (`external/linux-firmware-mainline`) already carries the Wi-Fi firmware (`rtw88/rtw8821c_fw.bin`), the Ethernet firmware (`rtl_nic/rtl8168*.fw`) and the wireless regulatory database. Three more files are needed and are kept here:

| File | Used by | Source package on the build PC |
|---|---|---|
| `rtl_bt/rtl8821c_fw.bin` | Bluetooth (btusb, RTL8821C) | `linux-firmware-realtek` |
| `rtl_bt/rtl8821c_config.bin` | Bluetooth (btusb, RTL8821C) | `linux-firmware-realtek` |
| `i915/kbl_dmc_ver1_04.bin` | Intel UHD 620 display power management | `linux-firmware-intel` |

(The image also serves other Intel PCs; their files are in `../../intel_pc/firmware`.) Copy them from the build PC's `/usr/lib/firmware` with:

```bash
scripts/notebook-firmware.sh
```

The files come from the upstream `linux-firmware` collection and are redistributable under the licences copied next to them (`LICENCE.rtlwifi_firmware.txt`, `LICENSE.i915`). They are installed to `/vendor/firmware` by the modules in `Android.bp`.
