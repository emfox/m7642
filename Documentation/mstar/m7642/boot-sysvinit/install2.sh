#!/system/bin/sh
R=/data/local/root
set -e
cp /data/local/tmp/m7642-net $R/etc/init.d/m7642-net
chmod 755 $R/etc/init.d/m7642-net
# inittab: back to the standard two lines, drop the stopgap scripts
grep -v "m7642/sysinit.sh\|m7642/runlevel2.sh" $R/etc/inittab > $R/etc/inittab.new
grep -q "si::sysinit:/etc/init.d/rcS" $R/etc/inittab.new || printf 'si::sysinit:/etc/init.d/rcS\nl2:2:wait:/etc/init.d/rc 2\n' >> $R/etc/inittab.new
mv $R/etc/inittab.new $R/etc/inittab
# S05m7642-net sorts before S05ssh ("m" < "s")
ln -sf ../init.d/m7642-net $R/etc/rc2.d/S05m7642-net
# bring-up experiments must not run on a normal boot
mkdir -p $R/etc/m7642/disabled
for s in S99macb-handover S99wifi-24g; do
	[ -e $R/etc/rc2.d/$s ] && mv $R/etc/rc2.d/$s $R/etc/m7642/disabled/ || true
done
echo INSTALL2-OK
