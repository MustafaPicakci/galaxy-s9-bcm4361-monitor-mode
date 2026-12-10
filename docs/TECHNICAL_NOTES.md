# Technical notes

How monitor mode was brought up on the Galaxy S9's internal Wi-Fi, the problems hit on
the way and their root causes. Useful if you port this to another kernel or device.

## Hardware and software

| | |
|---|---|
| Device | Samsung Galaxy S9 (SM-G960F, starlte, Exynos 9810) |
| Wi-Fi | Broadcom BCM4361 rev 5, PCIe (`0000:01:00.0`, `14e4:441f`) |
| ROM / kernel | official LineageOS 20 with its stock kernel, `4.9.118-g6a9461f9460c` (Kali NetHunter app + chroot on top) |
| Kernel source | [LineageOS/android_kernel_samsung_exynos9810](https://github.com/LineageOS/android_kernel_samsung_exynos9810) @ `6a9461f9460c` (tip of `lineage-20`) |
| Driver | bcmdhd 101.16.63 (`drivers/net/wireless/bcmdhd_101_16`), built in as `pcieh` |
| Firmware | `/vendor/firmware/bcmdhd_mon.bin_b2`: `13.50.3 (B2 Monitor)`, unmodified |

The firmware is **not patched**. The vendor partition already ships Broadcom's monitor
firmware next to the normal station firmware (`bcmdhd_sta.bin_b2`). All changes are in
the host driver.

## Building the driver as a module next to the built-in one

The phone's kernel has bcmdhd built in, so the patched driver is built as a separate
module (`dhdmon.ko`) and the built-in driver is unbound from the card before it loads.

- The module is named `dhdmon` and its PCI driver `pcieh_mon`, so they do not clash with
  the built-in `pcieh`.
- All `EXPORT_SYMBOL`s are disabled (`DHDMON_NOEXPORT`). Otherwise the module tries to
  re-export symbols the kernel already exports and `insmod` fails with "exports duplicate
  symbol".
- `raise_softirq` and `__irq_set_affinity` are not exported to modules by this kernel.
  The calls were removed or replaced with `irq_set_affinity_hint`.
- Netlink protocol 31 is already owned by the built-in driver. Failing to create that
  socket is made non-fatal.
- `module_init` is used when built as a module, instead of deferred initcalls.
- `nvram_path=nvram.txt` must be passed. With an empty path `dhd_update_fw_nv_path()`
  fails silently and the bus never starts.

## Monitor interface (cfg80211)

- The monitor iftype is advertised, and `NL80211_IFTYPE_MONITOR` is mapped to a driver
  role instead of returning `BCME_UNSUPPORTED`.
- `iw dev wlan0 interface add mon0 type monitor` creates **one** radiotap netdev that
  is owned by cfg80211 and is also `dhd->monitor_dev`, where the RX path delivers
  monitor frames.
- **Root cause of an early kernel oops:** the original code attached a `wireless_dev`
  to the netdev *after* `register_netdevice()`. cfg80211's `NETDEV_REGISTER` notifier
  therefore never initialised it, and `ip link set mon0 up` crashed on an
  uninitialised mutex and list. The wdev is now attached before registration.
- **Why `add_monitor_if` returning NULL looked like `-ENODEV`:** `wl_cfgvif.c` turns
  NULL into `ERR_PTR(-ENODEV)`, so cfg80211 never knew the interface.
- `iw dev mon0 del` works (`del_virtual_intf` → `dhd_monitor_detach`).
- `WLC_SET_MONITOR` must reach the firmware, and the host monitor state must be set
  too. Calling `dhd_wl_ioctl_cmd()` directly bypasses the intercept in `dhd_linux.c`
  that normally does the host side, so both are done explicitly.

## Channels

- Channels are set with the `chanspec` iovar (channel | 20 MHz | band). Writing raw 5 GHz
  channel numbers trapped the firmware.
- The firmware only re-tunes **across bands** while down. Changing band while up
  trapped it. Band switch sequence: `WLC_DOWN` → `WLC_SET_BAND(AUTO)` → `chanspec` →
  `WLC_UP` → `WLC_SET_MONITOR 1`.
- `mon_chan` is a writable module parameter
  (`echo 36 > /sys/module/dhdmon/parameters/mon_chan`).
- The standard path also works through cfg80211 `.set_monitor_channel`
  (`iw dev mon0 set channel 36`, Kismet, airodump-ng). cfg80211 only calls it when
  monitor interfaces are the *only* running interfaces, so `wlan0` is taken down after
  `mon0` is up. Taking `wlan0` down made the radio stop. The driver now re-issues
  `WLC_UP` + `WLC_SET_MONITOR` in `dhd_stop()` while a monitor is active, and sets
  `mpc 0` for the monitor's lifetime.
- Verified: 2.4 GHz (1, 6, 11), 5 GHz UNII-1/3 (36, 149) and DFS (52 → 5260 MHz,
  100 → 5500 MHz).

## Firmware crash under load (the main stability bug)

Symptom: `FW TRAP type 0x4 @ epc 0x1a0144`, sometimes after 6 s and sometimes after
minutes, on any band.

Root cause: the monitor firmware does not answer the `rxbufpost_sz` iovar, so the driver
falls back to 2048-byte RX buffers. At trap time `r7` was 2620 and 3010, frames larger
than the buffer. Fix: when the query fails, post 4096-byte buffers
(`mon_rxbuf_sz`, `dhd_msgbuf.c`). After the fix there were no crashes in 10 min on
channel 6 (~150 frames/s) and 10 min on channel 36 (~1000–1700 frames/s).

## Unloading and returning to normal Wi-Fi

- `rmmod` used to panic (the watchdog thread was still running module code). On
  unload `wl_cfg80211_detach()` unregistered the wiphy while `mon0` still held a wdev
  on it. `dhd_detach()` now removes the monitor netdev first.
- On unload the platform layer powered the card off, and the built-in driver's
  probe failed with `Refused to change power state, currently in D3`. Its probe does
  not power the card; at boot the platform loader does. The module now leaves the
  card powered with the PCIe link up (`mon_handoff=1`), so
  `echo 0000:01:00.0 > /sys/bus/pci/drivers/pcieh/bind` + `svc wifi enable` restores
  normal Wi-Fi. The full cycle (normal → monitor → normal → monitor → normal) was run
  twice in one boot.

## Kismet / sysfs

Kismet failed with "failed to find parent phy interface". The PCIe glue never set the
wiphy's parent device (`wl_cfg80211_set_parent_dev` was only called from the SDIO glue),
so `/sys/class/ieee80211/phyN/device` did not exist. The parent is now set to the PCI
device in `dhdpcie_pci_probe()`. `kismet -c mon0` then runs with 5 channels/s
hopping without errors.

## Known limitations

- **No frame injection.** This project is passive capture only.
- The prebuilt module only loads on kernel `4.9.118-g6a9461f9460c`. Any kernel update
  needs a rebuild (`build.sh`).
- Capture is 20 MHz wide. The width requested by `iw` or Kismet is ignored.
- One monitor interface at a time. Normal Wi-Fi is unavailable while monitoring.
- After returning to normal Wi-Fi without rebooting, the kernel registers a different
  MAC for `wlan0` until the next reboot. Android normally uses randomised MACs anyway.
- The first `insmod` attempt sometimes logs `PCIe Enumeration failed` and succeeds on the
  driver's internal retry.
- Tested with SELinux permissive and Magisk root, on one device.
