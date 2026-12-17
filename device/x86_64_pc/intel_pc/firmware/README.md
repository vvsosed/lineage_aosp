# Firmware for Intel PCs (Intel NUCs)

Files that `external/linux-firmware` of the source tree lacks. `scripts/notebook-firmware.sh` copies the files named in `Android.bp` from the build PC's `/usr/lib/firmware` (package `linux-firmware-intel`, here version 20261019); they are in git, because another PC's package may have other versions, and the drivers ask for exact ones. They are installed to `/vendor/firmware`.

| Chip | Wi-Fi file | Bluetooth file (`intel/`) |
|---|---|---|
| 7265, 3165 | `iwlwifi-7265-17`, `iwlwifi-7265D-29` | `ibt-hw-37.8*` |
| 3168 | `iwlwifi-3168-29` | `ibt-hw-37.8*` |
| 8260 | `iwlwifi-8000C-36` | `ibt-11-5` |
| 8265 | `iwlwifi-8265-36` | `ibt-12-16` |
| 9260 | `iwlwifi-9260-th-b0-jf-b0-46` | `ibt-18-16-1` |
| 9462, 9560 | `iwlwifi-9000-pu-b0-jf-b0-46`, `iwlwifi-Qu-*-jf-b0-77`, `iwlwifi-QuZ-a0-jf-b0-77`, `iwlwifi-so-a0-jf-b0-77` | up to the 9th generation `ibt-17-16-1`, 10th and 11th tree: `ibt-19-*`, from the 12th on as below |
| AX200 | `iwlwifi-cc-a0-77` | `ibt-20-*` |
| AX201, AX101 | `iwlwifi-Qu-*-hr-b0-77`, `iwlwifi-so-a0-hr-b0-89`, `iwlwifi-ma-b0-hr-b0-89`, tree: `iwlwifi-QuZ-a0-hr-b0-77` | 10th and 11th generation tree: `ibt-19-*`; `ibt-19-0-3`; from the 12th on as below |
| AX210 | `iwlwifi-ty-a0-gf-a0-89` and its `.pnvm` | `ibt-0041-0041` |
| AX211 | `iwlwifi-ma-b0-gf-a0-89` and its `.pnvm`, tree: `iwlwifi-so-a0-gf-a0-89` | `ibt-1040-0041`, `ibt-0180-0041`, tree: `ibt-0040-0041` |
| BE200 | tree: `iwlwifi-gl-c0-fm-c0-101` | tree: `ibt-0291-0291` |

From the 12th processor generation on, Bluetooth's file is named after both halves, `ibt-CONTROLLER-RADIO` (`btintel_get_fw_name_tlv` in `drivers/bluetooth/btintel.c`): the controller is in the processor's chipset (`0040`, `1040`; `0180` in the Core Ultra), the radio on the card (`0041` is the AX211; `1020`, `1050`, `2120`, `4150` are the smaller ones: AX101, AX201, AX203, 9462, 9560). A machine can have any pair, so all of them are here. (Until the review of 2026-12-17 only the AX211's were: the smaller ones would have had Wi-Fi and no Bluetooth.)

Graphics (`i915/`): `skl`, `bxt`, `glk`, `icl`, `rkl` "dmc" files for the 6th to 11th generation and the Celerons and Pentiums of those years. They only let the display part save power. The tree has the files of the 11th generation and later, the ones that the 12th and later need to draw (`adlp_guc_70.bin`, `mtl_guc_70.bin`) among them.

The number at the end of a Wi-Fi file is the interface version that the kernel's driver accepts (`drivers/net/wireless/intel/iwlwifi/cfg/`): after a change of the kernel version look there, and run `tests/image/test-intel-pc-image.py` after the build.

All files are redistributable under the licences beside them: `LICENCE.iwlwifi_firmware`, `LICENCE.ibt_firmware`, `LICENSE.i915`.
