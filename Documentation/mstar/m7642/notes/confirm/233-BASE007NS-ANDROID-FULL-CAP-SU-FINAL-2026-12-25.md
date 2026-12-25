# 233 · Android full-cap su 最终状态（重启持久）

最终方案：

- `/system/bin/sud`：init 启动的 root daemon，监听 `/dev/socket/sud`；
- `/system/bin/su`：static client，连接 sud；
- `/factory/su`：vendor 每次启动会恢复 toybox，因此在 `/init.rc` 加：
  ```text
  on property:sys.boot_completed=1
      rm /factory/su
      symlink /system/bin/su /factory/su
  ```
- `on boot` 仍保留 `setenforce 0`；
- `/system/etc/prop.default`：`ro.debuggable=1`、`ro.secure=0`、`ro.adb.secure=0`。
- `/system/build.prop`：`ro.build.type=userdebug`。

重启后实测：

```text
/factory/su -> /system/bin/su
uid=0(root) gid=0(root) context=u:r:su:s0
CapEff: 0000003fffffffff
CapBnd: 0000003fffffffff

/system/bin/su -p -c ... 同样 full-cap
```

`probeRW.ko` 已通过该 su 验证：

```text
insmod probeRW.ko addr=0x1f221000 len=0x200 op=r32 -> 0
/system/bin/rmmod probeRW -> 0
```

注：交互式无 `-c` 的 su 尚未做完整 PTY/stdin relay；`su -p -c` 完整可用。
TV 当前 Android，full-cap root 可用。
