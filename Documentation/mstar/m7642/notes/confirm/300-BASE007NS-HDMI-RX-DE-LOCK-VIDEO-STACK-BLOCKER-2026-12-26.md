# 300 · HDMI RX 全功能剩余阻塞：闭源 VSS/MI_CAP 视频捕获栈

## 1. 已完成（可复现）

- `mstar_hdmi_rx` 树内驱动（`drivers/misc`）；
- 自动 `Hal_HDMI_init` 1122 项 + PM 24 项 + PHY 179 项；
- 自动加载 TV vendor 1080p EDID（md5 `f489189...`）；
- HPD low/high 边沿与 HPD enable/mode（0x800f/0x7000）；
- 真实 HDMI3 电视盒子下 **port0 DE-stable 自动成立**：
  `de0=0x1f2e20c0=0x24` bit5=1，de_stable=1；
- 内核提交 `c8440ac12d36`，镜像 `59834ea5...`，#290；
- TV 仍 alive，盒子保持连接。

## 2. 未完成且阻塞的剩余部分

**HDMI RX 视频输入捕获通路**：

- Android 运行态 kallsyms/模块确认视频捕获由闭源
  `dtv_driver` 的 `MTGVSS_*`/`MTGVDECEX_HDMI_*` 实现；
- `dtv_driver` 依赖 4.9 的 `mik` 提供的 `MI_CAP_*` 与
  `MI_DISP_*`/MI/UTOPIA 栈；
- mainline 7.4 无 `MI_CAP`/`MI_DISP`/`MTGVSS` 实现或源码；
- `dtv_driver.ko`/`mik.ko`/`utpa2k.ko` 均为 4.9.118 ABI 闭源模块；
- Android probe 读 PHY/PM 会触发 Android 重启，无法继续可靠提取
  完整 PHY/PM 状态；`DIP OP_CAPTURE` 是 display-output capture，
  不是 HDMI RX 视频输入捕获；
- 没有 vendor 的 VSS/MI_CAP 源码或等价的 mainline 可实现接口。

当前可以把 HPD/EDID/PHY/PM/DE-lock 做成 mainline 功能，但无法在没有
VSS/MI_CAP 协议/源码/硬件文档的情况下实现“视频帧捕获”并实机验收。

## 3. 解除阻塞所需

任一项即可继续：

1. MStar vendor 的 `dtv_driver`/`mik`（或 `MTGVSS`/`MI_CAP`）源码；
2. MStar VSS/MI_CAP 的寄存器/接口文档或可参考实现；
3. 允许把 4.9 VSS/MI_CAP 栈移植到 mainline 的完整二进制/符号与运行环境；
4. 若目标接受只做 **HDMI RX 控制路径（HPD/EDID/PHY/DE）**，则可把该部分
   作为交付，视频捕获另行安排。

## 4. 当前状态

- TV mainline #290，`de_stable=1`，HDMI3 盒子连接；
- 内核提交：`ebba0dac6aef`（自动 init）、`c8440ac12d36`（默认 EDID/HPD）；
- 文档：notes 298/299；
- goal 为“全功能 HDMI RX”，因此在无 VSS/MI_CAP 的情况下不能标记完成。
