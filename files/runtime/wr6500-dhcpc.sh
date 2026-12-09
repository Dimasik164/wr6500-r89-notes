#!/bin/sh
if [ "$1" != bound ] && [ "$1" != renew ]; then
	exit 0
fi
bits=0
oldifs=$IFS
IFS=.
for o in $subnet; do
	case $o in
		255) bits=$((bits + 8));;
		254) bits=$((bits + 7));;
		252) bits=$((bits + 6));;
		248) bits=$((bits + 5));;
		240) bits=$((bits + 4));;
		224) bits=$((bits + 3));;
		192) bits=$((bits + 2));;
		128) bits=$((bits + 1));;
	esac
done
IFS=$oldifs
# Do not flush the device. flush deletes the connected route and the
# default route. A renew without a router option then leaves no gateway
# while udhcpc keeps running, and the WAN init will not start a new client.
if [ -n "$ip" ] && [ "$bits" -gt 0 ]; then
	want="$ip/$bits"
	cur=$(ip -4 -o addr show dev "$interface" | awk '{print $4; exit}')
	if [ "$cur" != "$want" ]; then
		ip addr add "$want" dev "$interface" 2>/dev/null
		if [ -n "$cur" ]; then
			ip addr del "$cur" dev "$interface" 2>/dev/null
		fi
	fi
fi
ip link set "$interface" up
if [ -n "$router" ]; then
	ip route replace default via "$router" dev "$interface" metric 20
fi
if [ -n "$dns" ]; then
	mkdir -p /tmp/resolv.conf.d
	: > /tmp/resolv.conf.d/resolv.conf.auto
	for s in $dns; do
		echo "nameserver $s" >> /tmp/resolv.conf.d/resolv.conf.auto
	done
	[ -x /etc/init.d/dnsmasq ] && /etc/init.d/dnsmasq reload
fi
