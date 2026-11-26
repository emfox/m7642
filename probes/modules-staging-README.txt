模块化 WiFi 实验用的 .ko（不放进 initramfs，避免污染 up7 基线）。

重建与使用：
  KB=~/coding/m7642-build
  cp probes/configs/m7642-735-wifi-mod.config $KB/kernel/linux-735-base/.config
  make -C $KB/kernel/linux-git O=$KB/kernel/linux-735-base ARCH=arm64 \
       CROSS_COMPILE=aarch64-buildroot-linux-gnu- olddefconfig modules
  # 把 9 个 .ko 放回 initramfs/lib/modules/（init.c 按固定顺序 init_module）
  #   顺序：libarc4 cfg80211 mac80211 mt76 mt76-usb mt76-connac-lib
  #         mt7615-common mt7663-usb-sdio-common mt7663u
命令行开关：m7642_load_mods m7642_mods=9 m7642_fork_last [m7642_mod_args=...]
详见 Documentation/mstar/m7642/USB-WIFI-HANDOFF.md 第八节。
