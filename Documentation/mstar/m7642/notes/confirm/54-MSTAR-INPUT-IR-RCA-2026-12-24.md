# 54 · 2026-12-24 MStar M7642 红外遥控输入第一批

> 状态：MStar M7642 IR 接收块已在 mainline 上跑起来。实际电视遥控使用
> **RCA** 协议（不是 NEC/RC5/RC6）；已实现输入驱动并在 mainline 上用
> Mi Home 虚拟遥控验证 HOME/MUTE/BACK/RIGHT/OK/MENU 按键事件。

## 1. 硬件与协议

- IR 接收块：`0x1f007b00`，raw software decode FIFO。
- 真实输入设备（stock Android）：
  `Tcl Smart TV IR Receiver`，Bus 0018，Vendor `0x3697`，Product `0x0001`。
- 协议：RCA；
  - 4 ms 前导脉冲、4 ms 前导空格；
  - 500 us bit 脉冲，1 ms/2 ms bit 空格；
  - 24 bit 帧，地址/命令及其反码。
- 实际抓到的 Mi Home 虚拟遥控命令：
  - HOME `0xf7`，MUTE `0xc0`，BACK `0xf9`；
  - MENU `0x62`，UP/DOWN `0xa6/0xa7`，LEFT/RIGHT `0xa9/0xa8`，
    OK `0x0b`，VOL+/VOL- `0xd0/0xd1`，CH+/CH- `0xd2/0xd3`。
- Android dmesg 可见 `[RCA] u8Addr = 0 u8AddrInv = f u8Cmd = f7 ...`，
  证明协议不是默认的 NEC full decode。

## 2. 实现

- 驱动：`patches/input-ir/0001-input-mstar-ir-rca-receiver.patch`
  - `drivers/input/misc/mstar-ir.c`
  - `CONFIG_INPUT_MSTAR_IR`
  - DTS 节点 `ir@1f007b00` / `mstar,m7642-ir`
  - FIQ expansion 中断控制器 `mst_intc_fiq` @ `0x1f203298`，range `<96 159>`
- 驱动将 IR 块配置为 raw SW decode，compatible 由输入系统注册
  `MStar M7642 IR Receiver`，通过 evdev 上报 Linux keycode。
- IRQ 路径：`mst-intc` child 2 → GIC SPI 98（硬件 IRQ 130）；不直接接 GIC。
  中断计数和 evdev 按键均已验证。
- FIFO 在 IRQ 中一次 drain 完，否则会丢位；按键释放用 200 ms timer。
- 关键技术点：不要配置 NEC full decode；必须走 raw FIFO + RCA 状态机。

## 3. 验证

主line 镜像上 `/proc/bus/input/devices` 出现：

```text
N: Name="MStar M7642 IR Receiver"
H: Handlers=kbd event0
```

用 Mi Home 虚拟遥控发送按键，读 `/dev/input/event0` 得到：

```text
type=1 code=102 value=1  # HOME
type=1 code=113 value=1  # MUTE
type=1 code=158 value=1  # BACK
type=1 code=106 value=1  # RIGHT
type=1 code=28  value=1  # OK
type=1 code=139 value=1  # MENU
```

并收到对应的 `value=0` 释放事件。

## 4. 边界

- 已改为硬件 IRQ：`mst_intc_fiq` child 2 → GIC 130；`/proc/interrupts` 行
  `mst-intc 2 Level mstar-ir`，实测 210 次中断。
- 还没有完整物理遥控全键盘映射；RC199 表作为兼容 fallback 保留。
- 蓝牙遥控、MTK keypad 等其它输入设备属于后续。
- 本批没有改变数学/显示基础镜像；输入驱动单独在 `patches/input-ir/`。

## 5. Wayland 集成

在 mainline input 镜像上把 Debian chroot 做成 Weston 14 + Flex Launcher：

- Weston 日志：
  ```text
  libinput: configuring device "MStar M7642 IR Receiver"
  associating input device event0 with output Unknown-1
  ```
- 发送 RCA RIGHT 后，Flex Launcher 的高亮从 Kodi 移到 Plex：
  - before：`logs/camera/wayland-input-before4-20261224-1458.jpg`
  - after：`logs/camera/wayland-input-after4-20261224-1458.jpg`
- 最小 chroot 的 systemd-udevd 没有正常启动，libinput 首轮看不到设备；
  在 `/run/udev/data/c13:64` 手动补 `ID_INPUT=1` / `ID_INPUT_KEY=1` /
  `ID_INPUT_KEYBOARD=1` / `ID_SEAT=seat0` 后 Weston 识别设备。真实 Debian
  的 udev 应自动完成这一步，这不是内核驱动限制。

至此输入线第一个可交付：MStar M7642 RCA IR → Linux input/evdev → Weston/
libinput → Flex Launcher 导航，已端到端打通。

## 6. IRQ 验证补充

- `/proc/interrupts`：`mst-intc 2 Level mstar-ir`，发送 RIGHT/OK 后计数增加
  （实测 210）。
- evdev：`RIGHT=106`、`OK=28` 的 down/up 事件正常。
- 输入镜像：`out/m7642-input-irq.img`，
  md5 `c48534a29272027567cd6ff134dd280b`。
