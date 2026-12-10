# Galaxy S9 (BCM4361) internal Wi-Fi monitor mode

Passive 802.11 monitor mode with radiotap headers on the **internal** Broadcom BCM4361
Wi-Fi of the Samsung Galaxy S9 (SM-G960F / starlte). No external adapter, and no
firmware patching.

[Türkçe README](README.tr.md)

The phone's vendor partition already ships Broadcom's monitor firmware
(`bcmdhd_mon.bin`, "13.50.3 B2 Monitor"), but the stock bcmdhd driver cannot use it.
This project patches the driver and builds it as a loadable module (`dhdmon.ko`) that
runs that firmware and exposes a normal `mon0` monitor interface.

| Feature | Status |
|---|---|
| Monitor mode with radiotap (`tcpdump`, Wireshark pcap) | ✅ |
| 2.4 GHz, 5 GHz, DFS channels | ✅ (verified 1, 6, 11, 36, 52, 100, 149) |
| `iw dev mon0 set channel N`, channel hopping (Kismet, airodump-ng) | ✅ |
| Back to normal Wi-Fi without rebooting | ✅ |
| Stable under load | ✅ (10 min on ch 6 and ch 36, up to ~1700 frames/s) |
| Frame injection | ❌ not supported, out of scope |

## Requirements

- Galaxy S9 **SM-G960F (Exynos)** running **official LineageOS 20** with its stock kernel
  **`4.9.118-g6a9461f9460c`**. Check with `adb shell uname -r`.
  - The prebuilt module only loads on exactly this kernel build. For anything else,
    build it yourself (see below) against your kernel's source and commit.
- Root (Magisk). Tested with SELinux permissive.
- `iw` and `tcpdump` on the Android side. A Kali NetHunter (app + chroot) install provides them;
  no NetHunter kernel is needed.
- `/vendor/firmware/bcmdhd_mon.bin_b2` present on the phone.

## Quick start

Download `dhdmon.ko` from the [Releases](../../releases) page, then from a computer:

```sh
adb push dhdmon.ko /data/local/tmp/dhdmon.ko
adb push scripts/monmode.sh /sdcard/monmode.sh
adb shell "su -c 'sh /sdcard/monmode.sh 6'"
```

Then, in a root shell on the phone (`adb shell` + `su`, Termux + `su`, or NetHunter's
*AndroidSu* terminal):

```sh
sh /sdcard/monmode.sh 6        # start monitor mode on channel 6 (or 36, 149, ...)
sh /sdcard/monmode.sh listen   # list nearby networks, Ctrl+C to stop
sh /sdcard/monmode.sh all      # print every frame
sh /sdcard/monmode.sh status   # firmware / interface / channel
sh /sdcard/monmode.sh off      # remove mon0
sh /sdcard/monmode.sh stock    # unload the module, back to normal Wi-Fi
```

Save a capture for Wireshark:

```sh
tcpdump -Z root -i mon0 -w /sdcard/capture.pcap     # Ctrl+C, then: adb pull /sdcard/capture.pcap
```

Normal Wi-Fi is off while monitor mode runs (use mobile data). `stock` brings it back.

### Kismet

Start monitor mode in an Android root shell, then in the NetHunter Kali terminal:

```sh
kismet -c mon0
```

Open `http://localhost:2501` in the phone's browser. Kismet hops channels by itself.

### Stability test

```sh
sh /sdcard/montest.sh 10 6 36    # 10 minutes each on channels 6 and 36
```

## Building from source

On Linux (tested on Ubuntu 24.04, GCC 13.3):

```sh
sudo apt install git make gcc bc bison flex libssl-dev gcc-aarch64-linux-gnu
./build.sh            # clones the kernel, checks out 6a9461f9460c, applies the patch, builds
```

`build.sh` does:

1. Clone [LineageOS/android_kernel_samsung_exynos9810](https://github.com/LineageOS/android_kernel_samsung_exynos9810) and check out
   `6a9461f9460c` (the tip of `lineage-20`).
2. Apply `patches/bcmdhd-monitor-mode.patch` (touches only `drivers/net/wireless/bcmdhd_101_16`).
3. Write `.scmversion` so that the release string matches the phone (no `-dirty`).
4. Configure with `exynos9810-starlte_defconfig` + `CONFIG_BCM4361=m`, then run
   `make modules_prepare` and `make M=drivers/net/wireless/bcmdhd_101_16 modules`.

The resulting `vermagic` must equal the phone's `uname -r`. To port to another kernel,
change `KERNEL_REPO` / `KERNEL_COMMIT` / `DEFCONFIG` in `build.sh`. The patch may need
small adjustments.

## How it works

The module replaces the built-in driver at runtime. `monmode.sh` disables Android Wi-Fi,
unbinds the built-in `pcieh` driver from the PCIe card, and loads `dhdmon.ko` with
`firmware_path=bcmdhd_mon.bin`. It then creates `mon0` through cfg80211. On `stock`,
the module is unloaded with the card left powered, and the built-in driver is re-bound.

The root causes fixed along the way (an oops from a late-attached wdev, firmware traps
from 2048-byte RX buffers, band switching that needs DOWN/UP, a missing wiphy parent
device that broke Kismet, an `rmmod` panic) are documented in
[docs/TECHNICAL_NOTES.md](docs/TECHNICAL_NOTES.md).

## Responsible use

This is a passive receiver. Monitor only networks you own or are authorised to test.
Capturing other people's traffic may be illegal where you live.

## Credits and license

- Kernel source: [LineageOS/android_kernel_samsung_exynos9810](https://github.com/LineageOS/android_kernel_samsung_exynos9810) (`lineage-20`).
- bcmdhd driver: Broadcom, distributed with the Linux kernel under GPL-2.0.
- [nexmon](https://github.com/seemoo-lab/nexmon) for the background on Broadcom monitor mode.
  This project takes a different route (driver only, stock monitor firmware).

The patch and scripts are licensed under **GPL-2.0** (see [LICENSE](LICENSE)), the same
license as the driver they modify. Firmware is **not** included. It is Broadcom/Samsung
property and is already on the device.
