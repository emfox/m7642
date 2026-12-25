# 232 · Android full-cap su 完成并通过 probeRW 验证

目标：解决 `/factory/su` 只有 UID 0、CapEff=0/CapBnd=0xc0，不能加载模块。

## 改动（system/factory 分区，mainline FCIE 离线写入）

1. `/system/etc/prop.default`：
   - `ro.debuggable=1`
   - `ro.secure=0`
   - `ro.adb.secure=0`
2. `/system/build.prop`：
   - `ro.build.type=userdebug`
3. 新 `/system/bin/sud`（静态 ARM64 daemon）
   - 由 init 以 root/full caps 启动；
   - 监听 `/dev/socket/sud`；
   - 每个连接 fork 出 `/system/bin/sh -c <cmd>`。
4. `/system/bin/su` 替换为静态 client（连接 `/dev/socket/sud`）；
5. `/factory/su` 改为软链 `/system/bin/su`（factory 分区 900K，放不下 791K client）；
6. `/init.rc` 追加：
   ```text
   service sud /system/bin/sud
       class core
       user root
       group root
       seclabel u:r:su:s0

   on boot
       setenforce 0
   ```

## 实测

```text
/system/bin/su -p -c "id; grep Cap /proc/self/status"
uid=0(root) gid=0(root) groups=0(root) context=u:r:su:s0
CapEff: 0000003fffffffff
CapBnd: 0000003fffffffff

/dev/socket/sud  srw-rw-rw- root root
PID 3066 root sud
```

随后通过该 su 加载 probeRW：

```text
insmod /data/local/tmp/probeRW.ko addr=0x1f221000 len=0x200 op=r32 -> rc=0
/system/bin/rmmod probeRW -> rc=0
probeRW.out: 0x1f221000: 00000101 00004000 00000000 ...
```

## 备份

```text
logs/android-init.rc.orig
logs/android-factory-su.orig
logs/android-prop.default.orig
logs/android-build.prop.orig
```

TV 当前 Android，full-cap su 可用；GPU IRQ route 仍未解决。
