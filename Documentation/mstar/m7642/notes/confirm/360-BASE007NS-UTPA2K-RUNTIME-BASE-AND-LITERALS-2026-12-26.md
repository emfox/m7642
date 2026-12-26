# 360 · 解析 utpa2k 运行时基址与 _XC_Device_Offset/_XC_RIU_BASE 地址

## 1. kptr_restrict=0 后的模块信息

Android 上用脚本写：

```text
echo 0 > /proc/sys/kernel/kptr_restrict
```

成功，`kptr_restrict=0`。当前 boot：

```text
utpa2k 24829952 ... Live 0xffffff800112e000
kdrv_xc ... Live 0xffffff8000cce000
/sys/module/utpa2k/sections/.text = 0xffffff800112e000
/sys/module/utpa2k/sections/.bss  = 0xffffff80022de000
```

说明模块加载基址随启动变化；此前把基址硬编码为
`0xffffff8000000000` 导致读取到 0。

## 2. 通过模块 literal 重定位读地址

`xc_read` 用 base 参数读取模块内已重定位 literal：

```text
base = 0xffffff800112e000
g_text0 (base[0])       = 0x910003fda9ba7bfd
g_lit738 (base+0x209738)= 0xffffff8002701348  (g_bSWDSGenScenario)
g_lit740 (base+0x209740)= 0xffffff8002701be8  (_XC_Device_Offset)
g_lit748 (base+0x209748)= 0xffffff8002702ee0  (_XC_RIU_BASE)
```

`g_text0` 是合法 ARM64 指令字，证明 base 正确、literal 重定位可读。

## 3. 尚未读到全局变量值

尝试用 `xc_read3` 在 trigger 回调中解引用：

```text
g_devoff = *(u64 *)g_lit740
g_riubase = *(u64 *)g_lit748
g_bsw = *(u64 *)g_lit738
```

但该模块的 sysfs 参数文件（g_devoff/g_riubase/g_lit740/g_lit748）未出现，
没有拿到实际值；需要修正模块参数暴露方式（例如单个 `/proc` 输出，
或只保留必要参数）后再读。

## 4. 当前状态

- TV 已恢复 mainline #290，`de=1`；
- 重启后 cma_probe 未加载；
- 已确定 Android MI_CAP 用 `utpa2k` 模块基址当前变体，以及
  `_XC_Device_Offset` / `_XC_RIU_BASE` 的运行地址：
  `0xffffff8002701be8` / `0xffffff8002702ee0`；
- 尚无 DIP 帧。

## 5. 下一步

1. 构建最小模块，在 trigger 回调中读取 `*(u64 *)0xffffff8002701be8` 与
   `*(u64 *)0xffffff8002702ee0`，通过模块参数或 `/proc` 输出；
2. 解析 `_XC_Device_Offset` 后计算 `HAL_XC_DIP_SetBase0` 的真实 0x133xxx
   窗口，确认 DIP 窗口基址；
3. 再回到 mainline 正确写 DIP 基址/路由并触发捕获。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
