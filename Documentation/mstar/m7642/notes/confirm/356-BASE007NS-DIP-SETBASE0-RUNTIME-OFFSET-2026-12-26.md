# 356 · DIP SetBase0 窗口依赖运行时 _XC_Device_Offset（BSS，不可直接读）

## 1. Android 运行时信息

```text
/proc/sys/kernel/kptr_restrict = 2
echo 0 > kptr_restrict 失败，仍为 2
/proc/kcore 不存在
/sys/module/utpa2k/sections/.bss = 0xffffff80022dc000
kallsyms 可见:
  HAL_XC_DIP_SetBase0 = 0xffffff8001334ff8 [utpa2k]
```

`/sys/module/utpa2k/sections/.bss` 给出了 BSS VA，但不能直接读取内核
虚拟内存；`/proc/kcore` 不存在，`/dev/mem` 也无法读虚拟机地址。

## 2. _XC_Device_Offset

模块符号：

```text
0x423be8  B  _XC_Device_Offset   (8 bytes)
0x424ee0  B  _XC_RIU_BASE
```

两者都在 `.bss`，运行时由初始化代码填值，模块文件里没有可读初始值。

`HAL_XC_DIP_SetBase0` 使用：

```text
w0 = _XC_Device_Offset 值（或相关字段）
地址 = _XC_RIU_BASE + 2 * ((w0 << 8) + 0x133620)
```

因此 `0x133xxx` 的最终 RIU 地址取决于运行时 `_XC_Device_Offset`，不能
简单等同于 `0x1f133000`。

## 3. 可测试候选

如果 `_XC_Device_Offset` 相关字段为 0，则：

```text
0x133620 * 2 = 0x266c40  -> 0x1f266c40 / 0x1f266c44
```

Android DIP active 中 `0x1f266c40=0`，目前没有直接看到 CMA 帧地址。
下轮可尝试把 CMA PA/0x20 写入 `0x1f266c40/44`（以及邻近候选），再
执行 DIP window/buffer 触发；但这只是候选，必须注意可能写错窗口。

## 4. 当前状态

- TV mainline #290，`de=1`；
- `cma_probe.ko` 已重新加载，CMA PA `0x9c100000`，`nz32=0`；
- 仍需确定 DIP 捕获目标寄存器和 `_XC_Device_Offset`，或通过 Android
  的 `SetDIPRProperty`/MPool 路径找到真正 buffer 地址；
- 无 DIP 帧。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
