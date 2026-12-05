#!/system/bin/sh
R=/data/local/root
set -e
cd $R/etc/init.d
[ -f .depend.start.orig ] || cp .depend.start .depend.start.orig
cat > .depend.start <<'X'
TARGETS = bootlogs killprocs m7642-net rmnologin ssh rc.local single
INTERACTIVE =
m7642-net:
ssh: m7642-net
rc.local: bootlogs rmnologin ssh
single: killprocs
X
cat .depend.start
echo FIXDEPEND-OK
