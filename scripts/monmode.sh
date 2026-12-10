#!/system/bin/sh
# Monitor mode on the Galaxy S9 internal BCM4361 Wi-Fi (dhdmon module).
# Run as root in an Android shell (adb shell + su, Termux + su, NetHunter "AndroidSu").
#
#   sh monmode.sh <channel>   start monitor mode / change channel (default 6)
#   sh monmode.sh listen      list nearby networks (beacon SSIDs), Ctrl+C to stop
#   sh monmode.sh all         print every captured frame, Ctrl+C to stop
#   sh monmode.sh status      firmware / interface / channel status
#   sh monmode.sh off         remove the monitor interface (module stays loaded)
#   sh monmode.sh stock       unload the module and give the card back to the
#                             built-in driver: normal Wi-Fi, no reboot needed
#
# Environment overrides:
#   DHDMON_KO   path to dhdmon.ko   (default /data/local/tmp/dhdmon.ko, then /sdcard/dhdmon.ko)
#   PCI_DEV     PCI address of the Wi-Fi card (default: auto-detected Broadcom device)

IF=mon0

if [ "$(id -u)" != "0" ]; then
	echo "not root: run it as  su -c \"sh $0 $*\""
	exit 1
fi

if [ -z "$PCI_DEV" ]; then
	for d in /sys/bus/pci/devices/*; do
		[ "$(cat "$d/vendor" 2>/dev/null)" = "0x14e4" ] && PCI_DEV=$(basename "$d") && break
	done
fi
[ -n "$PCI_DEV" ] || { echo "Broadcom PCI device not found"; exit 1; }

chan() { cat /sys/module/dhdmon/parameters/mon_chan; }

# firmware traps since the last module load ("dhdmon: rxbufpost_sz" marks a load)
last_trap() {
	dmesg | awk '/dhdmon: rxbufpost_sz/{t=""} /FW trap has happened/{if(t=="")t=$0} END{print t}'
}
fw_ok() {
	T=$(last_trap)
	if [ -n "$T" ]; then
		echo "FIRMWARE CRASHED (uptime $(echo "$T" | cut -d] -f1 | tr -d '[ ') s). Recover with: sh $0 stock"
		return 1
	fi
	return 0
}
need_if() {
	[ -d /sys/class/net/$IF ] || { echo "monitor is not running, start it first: sh $0 6"; exit 1; }
}

case "$1" in
status)
	if [ -d /sys/module/dhdmon ]; then
		# the dmesg check misses old traps once the kernel log has wrapped,
		# so also ask the firmware directly (re-applies the current channel)
		if fw_ok; then
			if [ -d /sys/class/net/$IF ] && ! timeout 15 iw dev $IF set channel "$(chan)" 2>/dev/null; then
				echo "firmware: NOT RESPONDING. Recover with: sh $0 stock (or reboot)"
			else
				echo "firmware: running"
			fi
		fi
	else
		echo "module: not loaded"
	fi
	[ -d /sys/class/net/$IF ] && echo "$IF: up" || echo "$IF: absent"
	[ -d /sys/module/dhdmon ] && echo "channel: $(chan)"
	echo "uptime: $(cut -d. -f1 /proc/uptime) s"
	exit 0
	;;
stock)
	[ -d /sys/class/net/$IF ] && iw dev $IF del
	if [ -d /sys/module/dhdmon ]; then
		rmmod dhdmon || { echo "rmmod failed"; exit 1; }
		sleep 2
	fi
	[ -e /sys/bus/pci/devices/$PCI_DEV/driver ] || echo "$PCI_DEV" > /sys/bus/pci/drivers/pcieh/bind
	sleep 3
	if [ -e /sys/bus/pci/devices/$PCI_DEV/driver ]; then
		/system/bin/svc wifi enable
		echo "back to normal Wi-Fi (connects in a few seconds)"
		exit 0
	fi
	echo "the built-in driver could not take the card back, please reboot"
	exit 1
	;;
esac

[ -d /sys/module/dhdmon ] && { fw_ok || exit 1; }

case "$1" in
listen)
	need_if
	echo "listening on channel $(chan), Ctrl+C to stop (each network is shown once)"
	# awk + fflush: Android's grep buffers its output, so lines showed up in bursts
	tcpdump -Z root -l -i $IF -e 2>/dev/null | awk '
		/ Beacon \(/ {
			ssid = $0; sub(/.* Beacon \(/, "", ssid); sub(/\).*/, "", ssid)
			if (ssid == "") ssid = "<hidden>"
			ch = ""; if (match($0, /CH: [0-9]+/)) ch = substr($0, RSTART + 4, RLENGTH - 4)
			sig = ""; if (match($0, /-[0-9]+dBm signal/)) sig = substr($0, RSTART, RLENGTH - 7)
			key = ssid "|" ch
			if (!(key in seen)) { seen[key] = 1; printf "%-32s ch %-4s %s\n", ssid, ch, sig; fflush() }
		}'
	exit 0
	;;
all)
	need_if
	exec tcpdump -Z root -l -i $IF -e
	;;
off)
	iw dev $IF del && echo "removed: $IF" || echo "could not remove: $IF"
	exit 0
	;;
esac

CH=${1:-6}
case "$CH" in
	''|*[!0-9]*) echo "unknown command: $1"; exit 1 ;;
esac

if [ ! -d /sys/module/dhdmon ]; then
	MOD=${DHDMON_KO:-/data/local/tmp/dhdmon.ko}
	[ -f "$MOD" ] || MOD=/sdcard/dhdmon.ko
	[ -f "$MOD" ] || { echo "dhdmon.ko not found (set DHDMON_KO or copy it to /data/local/tmp)"; exit 1; }
	/system/bin/svc wifi disable
	sleep 3
	echo "$PCI_DEV" > /sys/bus/pci/drivers/pcieh/unbind 2>/dev/null
	sleep 2
	insmod "$MOD" firmware_path=bcmdhd_mon.bin nvram_path=nvram.txt mon_chan=$CH || { echo "insmod failed"; exit 1; }
	sleep 8
else
	echo $CH > /sys/module/dhdmon/parameters/mon_chan
fi

if [ ! -d /sys/class/net/$IF ]; then
	ip link set wlan0 up
	iw dev wlan0 interface add $IF type monitor || { echo "could not create $IF"; exit 1; }
fi
ip link set $IF up
# cfg80211 accepts channel changes (iw set channel, kismet, airodump-ng) only when
# monitor interfaces are the only ones running: take wlan0 down (the card stays powered)
ip link set wlan0 down
echo "ready: $IF, channel $(chan)"
echo "listen: sh $0 listen    change channel: sh $0 36  or  iw dev $IF set channel 36"
