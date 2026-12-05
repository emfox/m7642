#!/system/bin/sh
R=/data/local/root
set -e
mkdir -p $R/etc/m7642
cp /data/local/tmp/sysinit.sh    $R/etc/m7642/sysinit.sh
cp /data/local/tmp/runlevel2.sh  $R/etc/m7642/runlevel2.sh
chmod 755 $R/etc/m7642/sysinit.sh $R/etc/m7642/runlevel2.sh
[ -f $R/etc/inittab.orig-base002 ]      || cp $R/etc/inittab          $R/etc/inittab.orig-base002
[ -f $R/sbin/init.m7642.orig-base002 ]  || cp $R/sbin/init.m7642      $R/sbin/init.m7642.orig-base002
grep -q m7642/sysinit.sh $R/etc/inittab || printf 'si::sysinit:/etc/m7642/sysinit.sh\nl2:2:wait:/etc/m7642/runlevel2.sh\n' >> $R/etc/inittab
if [ -e $R/etc/rc2.d/S01ssh ] && [ ! -e $R/etc/rc2.d/S05ssh ]; then mv $R/etc/rc2.d/S01ssh $R/etc/rc2.d/S05ssh; fi
cp /data/local/tmp/init.m7642.new $R/sbin/init.m7642
chmod 755 $R/sbin/init.m7642
echo INSTALL-OK
