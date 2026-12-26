# Motorola Edge 30 Fusion (`tundra`) — LineageOS 24.0 Kernel (`bakasu-nh-v3`)

Custom NetHunter + BakaSU + SUSFS + USB Webcam kernel for Motorola `tundra` (SM7325) on LineageOS 24.0.

## Device / Base

| Field | Value |
| :--- | :--- |
| **Device** | Motorola Edge 30 Fusion (`tundra`, SM7325 / `lahaina`) |
| **ROM** | LineageOS 24.0 |
| **Kernel** | `5.4.302-moto-halfclub58-gb86c31ae7af7` |
| **Compiler** | AOSP `clang-r596125` (`clang 22.0.2`, `LLD 22.0.2`, strict `CONFIG_CFI_CLANG=y`, ThinLTO) |
| **Root / Stealth** | BakaSU `v1.0.0` (`4ccbfff`) + SUSFS `v2.4.0` |
| **Module ABI** | `0 / 1,938` vendor-imported `Module.symvers` CRC mismatches vs `nh-v2` / `nh-v3` |

## What Is Working & Tested on `v3`

- **Wi-Fi & NetHunter:**
  - Internal `wlan0` (`CONFIG_QCA_CLD_WLAN=y`) and external USB adapters (e.g. `wlan1` / AR9271 `ath9k_htc`, RT5572 `rt2800usb`) with monitor mode and packet injection.
  - Strict Clang CFI preserved (`# CONFIG_CFI_PERMISSIVE is not set`) with `CONFIG_CFG80211_WEXT=y` and exact `iw_handler` wrappers (`iwconfig`, `airmon-ng`, `airodump-ng`, `aireplay-ng`).
  - `CONFIG_PSTORE_RAM=y`, `CONFIG_NLMON=y`, `CONFIG_USB_MON=y`, USB-Serial/Ethernet/HID/Mass Storage built in.
- **Native Android USB Webcam (`DeviceAsWebcam`):**
  - `uvc-new` (`android16-6.12`) with `vdev_released` / `open_count` / delayed `free_work` lifetime & rebind race fix and defensive `vdev`/`fops` NULL guards in `drivers/media/v4l2-core/v4l2-dev.c`.
  - Color accuracy fix via optional `webcam-module.zip` (dynamically swaps the 2 `Cb`/`Cr` register bytes `0xa94bae8d` → `0xa94bb68b` in `android::webcam::Encoder::i420ToJpeg` inside `/system/lib64/libjni_deviceAsWebcam.so`), verified at `1280x720` and `1920x1080`.
  - Zoom (`1.0` / `2.0`) and rotation support (`SCREEN_ORIENTATION_USER`, follows Auto-rotate).

## Known Limitations

- **Multi-camera lens switching** (ultrawide/macro) requires an RRO overriding `DeviceAsWebcam`'s empty `physical_camera_mapping.json`.
- **Flash / torch toggle** is not implemented in AOSP `DeviceAsWebcam`.
- **Toggling out of UVC mode** can strip `uvc.0` descriptors (`errno:2`), requiring a reboot before starting the next UVC session.

## Clean-Flash Installation Order

1. Flash **LineageOS 24.0** for `tundra`.
2. Flash **`tundra-los24-bakasu-nh-v3-*.zip`** (from the [`v3` release](https://github.com/halfclub58/android_kernel_motorola_sm7325/releases/tag/v3)).
3. *(Optional)* Flash **`webcam-module.zip`** in BakaSU / KernelSU to enable native USB Webcam + the `libjni_deviceAsWebcam.so` color fix. Disabling or removing the module and rebooting reverts all changes (`vendor.mot.camera.desktop-hal-2-0` and stock `libjni_deviceAsWebcam.so`).
4. *(Optional)* Run **`nh-fix.sh`** once directly on-device inside the NetHunter terminal or an Android root shell (`su -c 'sh /path/to/nh-fix.sh'`) for NetHunter userspace fixes (`libusb` `--disable-udev` auto-restore for plain `lsusb`, `binderfs --make-rprivate` guard, and `mkusbmon` helper).

## Companion Assets (`v3` Release)

- `tundra-los24-bakasu-nh-v3-20261226-2038-b86c31ae.zip` — Flashable AnyKernel3 kernel zip (`do.modules=0`, preserves stock `dtb` and `modules.blocklist`).
- `webcam-module.zip` — Standalone reversible BakaSU/KernelSU module (`id=webcam_module`). Contains **no** NetHunter files and writes nothing outside `/data/adb/modules/webcam_module/`.
- `nh-fix.sh` — Standalone idempotent NetHunter userspace fix script (replaces `apply-nh-fixes.sh` + `run.bat`; runs on-device, no PC needed).
