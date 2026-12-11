# DDC-ISP-PROBE.md —— 在 HDMI/VGA 的 DDC 上找 MStar ISP 端口（不拆机）

> 目的：在**不开壳**的前提下，判断这台电视 SoC 的 ISP 端口（7 位地址 `0x49`）
> 是否挂在 HDMI 的 DDC 线上。只有它应答且对 ISP 命令返回有意义的数据，
> "用 HDMI 免拆刷机"这条路才值得继续投入。

## 一、先看结论（知道能证明什么、不能证明什么）

我们在这台机器上用**一台普通显示器**做了**阴性对照**（eGPU 的 HDMI，`/dev/i2c-18`）：

```
0x50 responds, EDID header ok -> this is a DDC bus with a sink
0x49 (MStar ISP): ANSWERS
0x37 (DDC/CI)   : present
ISP query: {'read': 'ffffffffffffffff', 'end': 'ok'}
verdict: answers but returns all-0xFF: this is not a MStar ISP session
         (a plain monitor does exactly this)
```

⟹ **仅"0x49 应答"不足以证明是 MStar ISP**（显示器上也有芯片挂在 0x49）。
判别标准：

| 现象 | 含义 |
|---|---|
| **没有 0x49** | **确定**：ISP 端口不在这条总线上 → 免拆方案作废 |
| 有 0x49，ISP 命令返回全 `0xFF` | 不确定：可能不是 ISP，也可能是 ISP 但后面没挂 SPI flash（我们这台是 eMMC，很可能属于这种）|
| 有 0x49，ISP 命令返回**非 FF** 数据 | **强证据**：MStar ISP 会话建立，值得继续 |

## 二、对主机的硬要求

| 要求 | 说明 |
|---|---|
| Linux + `i2c-dev` | `sudo modprobe i2c-dev`，`/dev/i2c-*` 存在 |
| **一条真正能输出 HDMI 的通道** | GPU 的 HDMI DDC 会作为 i2c 适配器暴露出来（INTEL/NVIDIA/AMD 都行）|

**这台 Surface Pro 8 不行**，原因已查明并记录在
[NOTE-usbc-dp-alt-linux.md](NOTE-usbc-dp-alt-linux.md)：`/sys/class/typec` 为空，
USB-C 的 DP-alt 没协商，插 HDMI 转接卡不产生连接器；本内核也没有 `i2c-ch341`。

可用的主机选项：
1. 任意一台**带 HDMI 口的 Linux 机器**（笔记本/台式机/一台 Live USB 都行）；
2. 单位那台 **eGPU 所在主机**（已验证 `/dev/i2c-18` 能读 EDID）；
3. 换一台 Windows 机器则不行——没有 `i2c-dev` 这种通用 I²C 通道。

## 三、接线

```
电视 HDMI 输入  ←── HDMI 线 ──→  主机 HDMI 输出
```
- 中间**不要经过 hub/扩展坞**；
- 电视**通电**（黑屏卡死状态也可以，SoC 是上电的）；
- 主机侧不需要显示到电视（哪怕电视不出图，DDC 也可能通）。

## 四、命令

```bash
sudo modprobe i2c-dev
sudo ~/coding/m7642/tools/host/mstar-ddc-probe.py --list     # 看有哪些 i2c 适配器
sudo ~/coding/m7642/tools/host/mstar-ddc-probe.py            # 扫全部总线
# 或只扫某条：
sudo ~/coding/m7642/tools/host/mstar-ddc-probe.py --bus 18
```

### 上电时机：为什么要加 `--repeat`

按键时序是给 **mboot** 看的（软件层抢跑），我们这台 mboot 已损坏，按键/U 盘都没用。
DDC 是纯电气接口，但 **ISP 处理程序可能只在启动早期短暂监听**，所以推荐：

```bash
# 先断电，运行下面这条，然后立刻给电视上电：
sudo ./mstar-ddc-probe.py --repeat 60 --interval 0.5
```

每 0.5 秒扫一遍、共 30 秒，逐遍打印 `EDID / 0x49 / 判读`。
一旦某个 ISP 命令返回**非 0xFF** 数据，脚本会立刻停止并提示——那才是真正的命中。

脚本只做**读**与一次模式查询（`0x11` 读、`0x12` 结束、`0x24` 复位），不写 flash。

## 五、判读与下一步

| 输出 | 下一步 |
|---|---|
| 所有总线都没有 `0x50` | 电视的 DDC 没通（线/口/电视未上电）→ 换线换口再试一次 |
| 有 `0x50`（EDID 头 `00ffffffffffff00`），但**没有 `0x49`** | **结论：免拆的 DDC-ISP 方案对这台机器关闭**，回到"开壳/送修" |
| 有 `0x49` 且返回全 `0xFF` | 记录该总线号，把输出发我；可再尝试更长的读取/不同长度确认 |
| 有 `0x49` 且**返回非 FF** | 立刻告诉我，我开始准备"用 `ftd2xx` 代理 DLL 把 ISP_Tool 的命令转发到这条 DDC"的方案 |

## 六、把结果发我时需要什么

- 完整脚本输出（含 `--list` 那一屏）；
- 电视的型号与当时状态（黑屏卡死/待机/正常开机）；
- 用的是哪台主机、哪个 HDMI 口、有没有经转接。

## 七、附：真要做 SPI 读写时

Debian 的 `flashrom` 没编进 `mstarddc_spi`（`flashrom -p help` 无此项）。
需要时自行编译：
```
make CONFIG_MSTARDDC_SPI=yes        # 上游源码 programmers/mstarddc_spi.c
flashrom -p mstarddc_spi:dev=/dev/i2c-N:49
```
协议要点（源码里读出）：命令字 `0x10` 写、`0x11` 读、`0x12` 结束、`0x24` 复位；
地址 `0x49`（厂方工具里写成 8 位 `0x92`）。
