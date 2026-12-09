#!/bin/sh
# If clients associate and the AP sends no handshake frames, the wl tx
# queue is stuck (beacons still move). Drain it with the radios down.
# Board-specific reference. Use the existing regulatory configuration
# and SSIDs from locally generated hostapd files.
LOG=/overlay/wr6500-wifiheal.log
STATE=/tmp/wr6500-wifiheal.state
OFF=/tmp/wr6500-wifiheal.off
CHUNK=/tmp/wr6500-wifiheal.chunk
HLOG=/var/run/wr6500-hostapd.log
WL=/mnt/stock/usr/sbin/wl
export LD_LIBRARY_PATH=/mnt/stock/lib

logline() {
	echo "$(date '+%Y-%m-%d %H:%M:%S') $1" >> "$LOG"
	logger -t wr6500-wifiheal "$1" 2>/dev/null
}

trim_log() {
	[ -f "$LOG" ] || return 0
	sz=$(wc -c < "$LOG" | tr -d ' ')
	if [ "$sz" -gt 65536 ]; then
		tail -n 200 "$LOG" > "$LOG.trim"
		mv "$LOG.trim" "$LOG"
	fi
}

clean() {
	echo "$1" | tr -cd '0-9'
}

num() {
	case $1 in
		''|*[!0-9]*) return 1 ;;
	esac
	return 0
}

getv() {
	grep "^$1=" "$STATE" 2>/dev/null | tail -n 1 | cut -d= -f2-
}

put_state() {
	{
		echo "ack0=$1"
		echo "ack1=$2"
		echo "bcn0=$3"
		echo "bcn1=$4"
		echo "streak=$5"
		echo "heals=$6"
		echo "last=$7"
	} > "$STATE"
}

radio_line() {
	$WL -i "$1" counters 2>/dev/null | grep txbcnfrm | head -n 1
}

field_of() {
	echo "$1" | awk -v k="$2" '{ for (i = 1; i <= NF; i++) if ($i == k) { print $(i + 1); exit } }'
}

delta_of() {
	prev=$(clean "$1")
	now=$(clean "$2")
	if ! num "$prev" || ! num "$now"; then
		echo
		return
	fi
	if [ "$now" -lt "$prev" ]; then
		echo reset
		return
	fi
	echo $((now - prev))
}

take_chunk() {
	: > "$CHUNK"
	if [ ! -f "$HLOG" ]; then
		echo 0 > "$OFF"
		return
	fi
	size=$(clean "$(wc -c < "$HLOG")")
	old=$(clean "$(cat "$OFF" 2>/dev/null)")
	num "$old" || old=0
	num "$size" || size=0
	if [ "$size" -lt "$old" ]; then
		old=0
	fi
	start=$((old + 1))
	tail -c +"$start" "$HLOG" > "$CHUNK" 2>/dev/null
	echo "$size" > "$OFF"
}

count_pat() {
	awk -v p="$1" 'BEGIN { c = 0 } $0 ~ p { c++ } END { print c }' "$CHUNK"
}

hostapd_alive() {
	[ -f /var/run/wr6500-hostapd.pid ] || return 1
	pid=$(cat /var/run/wr6500-hostapd.pid 2>/dev/null)
	num "$pid" || return 1
	kill -0 "$pid" 2>/dev/null
}

start_hostapd() {
	[ -s /var/run/wr6500-wl0.conf ] || return 1
	[ -s /var/run/wr6500-wl1.conf ] || return 1
	export LD_LIBRARY_PATH=/mnt/stock/lib:/mnt/stock/usr/lib
	export PATH=/mnt/stock/bin:/mnt/stock/usr/sbin:$PATH
	: > /var/run/wr6500-hostapd.log
	chmod 600 /var/run/wr6500-hostapd.log
	/mnt/stock/usr/sbin/hostapd -B \
		-P /var/run/wr6500-hostapd.pid \
		-f /var/run/wr6500-hostapd.log \
		/var/run/wr6500-wl0.conf /var/run/wr6500-wl1.conf
}

heal_now() {
	local ssid0 ssid1
	ssid0=$(sed -n 's/^ssid=//p' /var/run/wr6500-wl0.conf | head -n 1)
	ssid1=$(sed -n 's/^ssid=//p' /var/run/wr6500-wl1.conf | head -n 1)
	if [ -z "$ssid0" ] || [ -z "$ssid1" ]; then
		logline "missing local hostapd SSID configuration"
		return 1
	fi
	text=$(cat /sys/module/wl/sections/.text 2>/dev/null) || return 1
	if [ -f /var/run/wr6500-hostapd.pid ]; then
		kill "$(cat /var/run/wr6500-hostapd.pid)" 2>/dev/null
		sleep 1
	fi
	$WL -i wl0 down
	$WL -i wl1 down
	$WL -i wl0 nmode 1
	$WL -i wl0 vhtmode 0
	$WL -i wl0 he 0
	$WL -i wl0 eht 0
	$WL -i wl0 txbf 0
	$WL -i wl0 rateset default
	$WL -i wl0 bw_cap 5g 0x1
	$WL -i wl0 wsec 4
	$WL -i wl0 wpa_auth 128
	$WL -i wl0 chanspec 36
	$WL -i wl1 nmode 1
	$WL -i wl1 bw_cap 2g 0x3
	$WL -i wl1 wsec 4
	$WL -i wl1 wpa_auth 128
	$WL -i wl1 chanspec 6l
	n=0
	armed=0
	while [ "$n" -lt 12 ]; do
		rmmod txfix 2>/dev/null
		insmod /etc/wr6500/wifi/txfix.ko textbase="$text" || break
		ok=$(dmesg | grep 'txfix: wl. armed' | tail -n 2 | grep -c 'qcnt 0')
		if [ "$ok" -eq 2 ]; then
			armed=1
			break
		fi
		n=$((n + 1))
	done
	$WL -i wl0 up
	$WL -i wl0 ap 1 >/dev/null 2>&1
	$WL -i wl0 ssid "$ssid0"
	ip link set wl0 up
	ip link set wl0 master br-lan 2>/dev/null
	$WL -i wl1 up
	$WL -i wl1 ap 1 >/dev/null 2>&1
	$WL -i wl1 ssid "$ssid1"
	ip link set wl1 up
	ip link set wl1 master br-lan 2>/dev/null
	start_hostapd
	if [ "$armed" -ne 1 ]; then
		logline "queue still not empty after drain"
		return 1
	fi
	return 0
}

allow_heal() {
	heals=$1
	last=$2
	now=$3
	num "$heals" || heals=0
	num "$last" || last=0
	if [ "$last" -ne 0 ]; then
		age=$((now - last))
		if [ "$age" -lt 600 ]; then
			echo cooldown
			return
		fi
		if [ "$heals" -ge 4 ] && [ "$age" -lt 21600 ]; then
			echo hold
			return
		fi
	fi
	if [ "$heals" -ge 4 ] && [ "$last" -eq 0 ]; then
		echo hold
		return
	fi
	echo yes
}

check_once() {
	trim_log
	take_chunk
	l0=$(radio_line wl0)
	l1=$(radio_line wl1)
	ack0=$(clean "$(field_of "$l0" txackfrm)")
	ack1=$(clean "$(field_of "$l1" txackfrm)")
	bcn0=$(clean "$(field_of "$l0" txbcnfrm)")
	bcn1=$(clean "$(field_of "$l1" txbcnfrm)")
	a0=$(clean "$(count_pat "^wl0: STA .* IEEE 802.11: associated$")")
	a1=$(clean "$(count_pat "^wl1: STA .* IEEE 802.11: associated$")")
	e0=$(clean "$(count_pat "^wl0: EAPOL-4WAY-HS-COMPLETED")")
	e1=$(clean "$(count_pat "^wl1: EAPOL-4WAY-HS-COMPLETED")")
	num "$a0" || a0=0
	num "$a1" || a1=0
	num "$e0" || e0=0
	num "$e1" || e1=0

	prev_ack0=$(getv ack0)
	prev_ack1=$(getv ack1)
	prev_bcn0=$(getv bcn0)
	prev_bcn1=$(getv bcn1)
	streak=$(clean "$(getv streak)")
	heals=$(clean "$(getv heals)")
	last=$(clean "$(getv last)")
	num "$streak" || streak=0
	num "$heals" || heals=0
	num "$last" || last=0
	now=$(clean "$(date +%s)")
	num "$now" || now=0
	if [ "$last" -ne 0 ] && [ "$now" -gt "$last" ] && [ "$heals" -ge 4 ]; then
		age=$((now - last))
		if [ "$age" -ge 21600 ]; then
			heals=0
		fi
	fi

	da0=$(delta_of "$prev_ack0" "$ack0")
	da1=$(delta_of "$prev_ack1" "$ack1")
	db0=$(delta_of "$prev_bcn0" "$bcn0")
	db1=$(delta_of "$prev_bcn1" "$bcn1")

	action=ok
	if [ -z "$(clean "$prev_ack0")" ]; then
		action=baseline
		streak=0
	fi

	stuck=0
	note=""
	if [ "$action" != baseline ]; then
		if [ "$da0" != reset ] && num "$da0" && num "$db0" && [ "$db0" -gt 0 ] && [ "$da0" -eq 0 ] && [ "$a0" -ge 2 ] && [ "$e0" -eq 0 ]; then
			stuck=1
			note="$note wl0 assoc=$a0"
		fi
		if [ "$da1" != reset ] && num "$da1" && num "$db1" && [ "$db1" -gt 0 ] && [ "$da1" -eq 0 ] && [ "$a1" -ge 2 ] && [ "$e1" -eq 0 ]; then
			stuck=1
			note="$note wl1 assoc=$a1"
		fi
		if [ "$stuck" -eq 1 ]; then
			streak=$((streak + 1))
		else
			streak=0
		fi
		if [ "$streak" -ge 2 ]; then
			gate=$(allow_heal "$heals" "$last" "$now")
			if [ "$gate" = yes ]; then
				action=heal
				logline "heal$note streak=$streak"
				heal_now
				rc=$?
				logline "heal rc=$rc"
				dmesg | grep 'txfix: wl. armed' | tail -n 2 >> "$LOG"
				heals=$((heals + 1))
				last=$now
				streak=0
				echo 0 > "$OFF"
			else
				action=$gate
				logline "stuck $gate$note heals=$heals"
			fi
		elif ! hostapd_alive && num "$db0" && [ "$db0" -gt 0 ]; then
			gate=$(allow_heal "$heals" "$last" "$now")
			if [ "$gate" = yes ]; then
				action=hostapd
				logline "hostapd down, starting"
				start_hostapd
				logline "hostapd rc=$?"
				heals=$((heals + 1))
				last=$now
				echo 0 > "$OFF"
			fi
		fi
	else
		logline "baseline bcn0=$bcn0 ack0=$ack0 bcn1=$bcn1 ack1=$ack1"
	fi

	put_state "$ack0" "$ack1" "$bcn0" "$bcn1" "$streak" "$heals" "$last"
	if [ "$1" = once ]; then
		echo "$action wl0 ack+$da0 bcn+$db0 assoc=$a0 eapol=$e0; wl1 ack+$da1 bcn+$db1 assoc=$a1 eapol=$e1 streak=$streak heals=$heals"
	fi
}

if [ "$1" = once ]; then
	check_once once
	exit 0
fi

while true; do
	check_once
	sleep 60
done
