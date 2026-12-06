#!/bin/sh
# bit-search.sh -- toggle candidate enable bits one at a time and look for
# *periodic* frame-rate activity, the objective test for "the scan started".
#
# Three dumps are taken; only an address that differs in both consecutive pairs
# counts, which rules out the one-shot self-clearing status flags.
#
# usage: bit-search.sh <reg> [nbits]
REG=${1:-0x1F262004}
NB=${2:-16}
T=/root/tools
dump() { $T/mmio-dump 0x1f262000 0x1000 > "$1" 2>&1; $T/mmio-dump 0x1f265000 0x1000 >> "$1" 2>&1; }
i=0
while [ $i -lt "$NB" ]; do
	cur=$($T/riu16 $REG | awk '{print $NF}')
	v=$((cur)); new=$(( v ^ (1 << i) ))
	printf "bit %-2s 0x%04x->0x%04x : " "$i" "$v" "$new"
	$T/riu16 $REG $(printf "0x%04x" $new) >/dev/null
	sleep 0.3; dump /root/s1.txt
	sleep 0.3; dump /root/s2.txt
	sleep 0.3; dump /root/s3.txt
	# addresses that changed in BOTH pairs
	a=$(diff /root/s1.txt /root/s2.txt | grep '^<' | awk '{print $2}' | sort -u > /root/d1.txt; cat /root/d1.txt)
	b=$(diff /root/s2.txt /root/s3.txt | grep '^<' | awk '{print $2}' | sort -u > /root/d2.txt; cat /root/d2.txt)
	n=$(comm -12 /root/d1.txt /root/d2.txt | wc -l)
	echo "periodic=$n"
	$T/riu16 $REG $(printf "0x%04x" $v) >/dev/null
	i=$((i + 1))
done
