# 290 · HDMI RX：RIU 运行态基址、HPD 控制、EDID load/read 主线路由验证

## 1. 运行态 RIU 基址

Android 上通过临时 4.9 只读探针 `mstar_readva.ko`（`module_param_cb` 的
`.get` 回调在 sysfs 读时直接读 kernel VA）确认：

```text
utpa2k .text runtime = 0xffffff800112c000
utpa2k .data runtime = 0xffffff80019f7000
utpa2k .bss  runtime = 0xffffff80022dc000
```

按 `utpa2k.nm` 的 section-relative 符号偏移：

```text
_XC_RIU_BASE   0xffffff8002700ee0 = 0xffffff800a000000
_PM_RIU_BASE   0xffffff8002700ee8 = 0xffffff800a000000
_HDCP_RIU_BASE 0xffffff8002700f00 = 0xffffff800a000000
_DDC_RIU_BASE  0xffffff8002700f18 = 0xffffff800a000000
```

即四个全局均指向 `mstar_pm_base`，物理基址 `0x1f000000`。此前模拟器中使用
`0x1f000000` 作为 RIU 基址是正确的。

（探针最初 `init_module` 未观察到写值，后改为 `.get` 回调后读到
kernel text 验证值为 `0x910003fda9bd7bfd`，再读到上述地址；Android 测试后已
恢复 mainline。）

## 2. HPD 控制序列

在 `utpa2k` 反汇编中定位：

```text
Hal_HDMI_hpd_en            0x295e80
Hal_HDMI_pullhpd           0x293a20
MDrv_HDMI_EX_pullhpd       0x127950  (Utopia ioctl 封装)
```

模拟结果：

- `Hal_HDMI_hpd_en(1)`：对 `0x1f001c9c` 做 16-bit RMW，低字节写 `0x00`
  （arg=0 时写 `0xff`）；
- `Hal_HDMI_pullhpd(1, port, 0)`：
  - port 0x50 -> `0x1f020430` bit5；
  - port 0x51 -> `0x1f020630`；
  - port 0x53 -> `0x1f020a30`；
  - HPD 模式寄存器 `0x1f001cd8`：
    - arg0=1 时按 port 写入 `0x1000`（port 0x50）/`0x8000`（port 0x53）；
    - arg0=0 时清除；
  - arg2=1 时函数提前返回（参数疑似 invert/flag，需后续结合调用者确认）。

mainline #280 上执行最小 HPD 写测试：

```text
before: hpd_en=800f hpd_mode=0000 port50=0160
after:  hpd_en=8000 hpd_mode=1000 port50=0160
TV alive，SSH/mainline #280 保持
```

## 3. EDID/DDC RAM load/read

模拟 `HAL_HDMI_LoadEDIDNewMode`（0x2977a8）和 `HAL_HDMI_ReadEDIDNewMode`
（0x297948）：

Load 端口表值（port 1）为 `0x4`，寄存器握手：
- `0x1f0009d8` bit15；
- `0x1f0009d4` = `(old & 0xffe0) | ((4 + block) & 0x1f)`；
- `0x1f000884` 控制位（clear/set bit9/14/15）；
- `0x1f00088c` 高字节 = 字节索引；
- `0x1f000890` 低字节 = EDID 数据字节；
- Read 等待 `0x1f0008f4` bit12 清零，读 `0x1f00081c` bit[8:15] 得到数据。

在 mainline #280 上写 `hdmi_edid_test`：
- HPD enable/high；
- load 256 字节模式 (`port 1, mode 0x100`)；
- 使用 `ReadEDIDNewMode` 同等握手读回；
- 结果：

```text
load_rc=0
read_rc=0
edid_match=256/256 first=a5 a4 a7 a6 last=5a
```

这证明 **HDMI RX 的 HPD 控制与 EDID RAM 写入/读回路径在 mainline 上可用**；
测试期间 TV 未失联。

## 4. 当前边界

以下仍未实现/未验证：

- HPD 外部 5V/SCDC 检测与中断、HDCP/DDC 从机完整协议；
- HDMI RX PHY/MAC 完整状态机（signal lock、AVI/VS/HDR infoframe、
  SCDC、HDCP）；
- HDMI RX 音频回传/HDMI audio；
- 视频输入捕获、V4L2/DRM 输出通路；
- 之前 snapshot 恢复+snapshot 写序列导致 TV 失联的原因尚未隔离（当前
  不再全量恢复 snapshot，只做无 snapshot 的安全子集测试）。

## 5. 下一步

1. 把 HPD/EDID 路径整理为 mainline 内核驱动（平台资源/时钟/电源、
   misc/sysfs 或 V4L2 subdev 入口）；
2. 接入真实 HDMI source 验证 HPD/DDC/EDID 端到端（目前仅寄存器回环）；
3. 从 `utpa2k` 提取 HDMI RX 状态机与 packet/timing，逐步实现；
4. 最后处理视频捕获/HDCP 边界。
