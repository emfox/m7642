#!/bin/bash
# Cross-build libnl + wpa_supplicant (static) for the m7642 initramfs.
# Everything lives under ~/coding/m7642-build/wifi-tools because /tmp is wiped
# between commands on this host.
set -euo pipefail
W=$HOME/coding/m7642-build/wifi-tools
export PATH=$HOME/coding/m7642-build/toolchain/gcc13/bin:$PATH
CC=aarch64-buildroot-linux-gnu-gcc
mkdir -p "$W/src"
cd "$W/src"

[ -f libnl-3.9.0.tar.gz ] || curl -sSL -O https://github.com/thom311/libnl/releases/download/libnl3_9_0/libnl-3.9.0.tar.gz
[ -f wpa_supplicant-2.11.tar.gz ] || curl -sSL -O https://w1.fi/releases/wpa_supplicant-2.11.tar.gz

rm -rf libnl-3.9.0
tar xf libnl-3.9.0.tar.gz
cd libnl-3.9.0
./configure --host=aarch64-buildroot-linux-gnu --prefix="$W/nl" \
	--enable-static --disable-shared --disable-cli --disable-python \
	> "$W/libnl-configure.log" 2>&1
make -j"$(nproc)" > "$W/libnl-make.log" 2>&1
make install > /dev/null 2>&1
echo "libnl: $(ls "$W/nl/lib"/*.a | tr '\n' ' ')"

cd "$W/src"
rm -rf wpa_supplicant-2.11
tar xf wpa_supplicant-2.11.tar.gz
cd wpa_supplicant-2.11/wpa_supplicant
cp defconfig .config
sed -i 's|^#CONFIG_TLS=openssl|CONFIG_TLS=internal|' .config
grep -q '^CONFIG_TLS=' .config || echo 'CONFIG_TLS=internal' >> .config
cat >> .config <<'CFG'
CONFIG_INTERNAL_LIBTOMMATH=y
CONFIG_LIBNL32=y
CONFIG_DRIVER_NL80211=y
CONFIG_CTRL_IFACE=y
CFG
# No D-Bus and no readline in an initramfs: drop those options entirely
# (defconfig enables the new D-Bus interface, and dbus headers do not exist in
# this toolchain).
sed -i '/CONFIG_.*DBUS/d;/CONFIG_READLINE/d;/CONFIG_MACSEC/d' .config
# WPA3/SAE/OWE/DPP need bignum (src/tls/bignum.c is not linked in this
# configuration); we only need WPA2-PSK.
sed -i '/CONFIG_SAE/d;/CONFIG_OWE/d;/CONFIG_DPP/d;/CONFIG_FILS/d;/CONFIG_PASN/d;/CONFIG_SUITEB/d' .config
# No EAP methods either: WPA2-PSK needs none of them, and several pull in
# bignum code that this configuration does not link.
sed -i '/CONFIG_EAP_/d' .config
# hostap 2.11 compiles the MACsec driver unconditionally, and it needs kernel
# headers newer than this toolchain ships (struct macsec_context).  We do not
# need MACsec at all -- drop the object.
# ... and it is pulled in by a wildcard/include rather than an OBJS entry, so
# neutralise the file itself (we do not want MACsec in this build).
{ echo '#if 0'; cat ../src/drivers/driver_macsec_linux.c; echo '#endif'; } > ../src/drivers/driver_macsec_linux.c.new
mv ../src/drivers/driver_macsec_linux.c.new ../src/drivers/driver_macsec_linux.c
# drivers.c still lists the ops, so take the entry out of the table as well.
sed -i '/wpa_driver_macsec_linux_ops,/d' ../src/drivers/drivers.c
# Add to the Makefile's own CFLAGS/LDFLAGS instead of overriding them: passing
# CFLAGS= on the command line throws away the -I/../src search paths.
sed -i "s|^CFLAGS += |CFLAGS += -I$W/nl/include/libnl3 -I$W/nl/include |" Makefile
sed -i "s|^LDFLAGS += |LDFLAGS += -static -L$W/nl/lib |" Makefile
make -j"$(nproc)" CC="$CC" > "$W/wpa-make.log" 2>&1
echo "built: $(ls -la wpa_supplicant wpa_cli 2>/dev/null | awk '{print $9, $5}')"
cp wpa_supplicant wpa_cli "$HOME/coding/m7642-build/initramfs-mt76/" 2>/dev/null || true
echo DONE
