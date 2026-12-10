#!/system/bin/sh
# Stability test: capture on each channel for N minutes, report every 30 s,
# stop at the first firmware crash.
# Usage (as root): sh montest.sh [minutes] [channel ...]   default: 10 minutes, channels 6 36
MIN=${1:-10}
[ $# -gt 0 ] && shift
CHANS=${*:-"6 36"}
IF=mon0
MONMODE="$(dirname "$0")/monmode.sh"

trapped() { dmesg | awk '/dhdmon: rxbufpost_sz/{t=0} /FW trap has happened/{t=1} END{exit !t}'; }
up() { cut -d. -f1 /proc/uptime; }

if trapped; then echo "firmware already crashed in this session, run: sh $MONMODE stock"; exit 1; fi

for CH in $CHANS; do
	sh "$MONMODE" $CH >/dev/null 2>&1
	[ -d /sys/class/net/$IF ] || { echo "ch=$CH: could not start $IF"; exit 1; }
	echo "=== channel $CH, $MIN min (uptime $(up) s)"
	START=$(up)
	i=1
	while [ $i -le $((MIN * 2)) ]; do
		K=$(timeout 30 tcpdump -Z root -i $IF -nn 2>/dev/null | wc -l)
		if trapped; then
			echo "ch=$CH t=$(( $(up) - START ))s frames=$K  >>> FIRMWARE CRASHED"
			dmesg | grep -E "TRAP type" | tail -2
			exit 2
		fi
		echo "ch=$CH t=$(( $(up) - START ))s frames=$K fw=ok"
		i=$((i + 1))
	done
done
echo "=== done: no crash on any channel"
