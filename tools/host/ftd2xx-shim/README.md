# ftd2xx.dll 代理 —— 让 ISP_Tool 走 HDMI 的 DDC，而不走 FTDI 板

> 目标：`ISP_Tool.exe` 以为自己在跟康佳那块"支持 I²C 的串口板"（FTDI FT2232）说话，
> 实际上把 MPSSE 位操作翻译成真实的 I²C 事务，打到 **HDMI 的 DDC 总线**（或任意 `i2c-dev`）。

## 一、为什么这条路可行（有据可查）

解析 `ISP_Tool.exe`（32 位 PE）得到：

1. **它的导入表里没有 `ftd2xx.dll`** —— 依赖只有 CFGMGR32/SETUPAPI/ADVAPI32/KERNEL32/
   VERSION/COMCTL32/COMDLG32/GDI32/SHELL32/USER32/OLE32/OLEAUT32；
2. 但二进制里存在 `.\ftd2xx.dll`、`FTD2XX.DLL` 字符串 ⟹ 它是 **`LoadLibrary` + `GetProcAddress` 动态加载**；
3. 它查找的函数名一共 **13 个**（从二进制里提取）：

```
FT_Close  FT_EE_Program  FT_EE_Read  FT_EE_UARead  FT_EE_UASize  FT_EE_UAWrite
FT_GetStatus  FT_ListDevices  FT_OpenEx  FT_Read  FT_SetBitMode
FT_SetLatencyTimer  FT_Write
```

⟹ 我们只要提供一个导出这 13 个名字的 DLL，就能顶替那块板子。

## 二、本目录的内容

| 文件 | 说明 |
|---|---|
| `ftd2xx.c` | 代理源码（13 个导出 + MPSSE 解码 + i2c-dev 后端 + EEPROM 模拟）|
| `build.sh` | `i686-w64-mingw32-gcc` 交叉编译 32 位 DLL（ISP_Tool 是 32 位）|
| `ftd2xx.dll` | 产物（228,667 字节，13 个导出已核对）|
| `run-isp-tool.sh` | 把 DLL 放到 ISP_Tool 旁边并按模式运行（log / i2c）|

## 三、两种模式

| 模式 | 用途 |
|---|---|
| `--log`（默认） | **只解码并记录** ISP_Tool 发的 MPSSE 流，不碰总线。先看清它的 I²C 时序 |
| `--i2c /dev/i2c-18` | 在上面基础上真的把识别出的字节写到 DDC 总线（地址 `0x49`）|

环境变量：`MSTAR_SHIM_MODE`、`MSTAR_SHIM_BUS`、`MSTAR_SHIM_LOG`。

日志会记录：`FT_ListDevices/OpenEx/SetBitMode/Write/Read`、每个 `0x80/0x82` 引脚设置、
每次 clock-bytes-out 的原始字节、`FT_EE_Read` 返回的 EEPROM 内容。

## 四、怎么试

```bash
# 1) 编译（已编译好，改代码后再跑）
./build.sh

# 2) 只记录（不需要电视，先看 ISP_Tool 到底怎么说话）
./run-isp-tool.sh --log

# 3) 真跑 DDC（先把电视接在主机 HDMI 上）
./run-isp-tool.sh --i2c /dev/i2c-18
```

跑完把 `~/coding/m7642-build/isp-tool-run/ftd2xx-shim.log` 发我。

## 五、已知的未知（诚实说明）

| 项 | 状态 |
|---|---|
| 调用约定 | D2XX 是 cdecl，我们按 cdecl 导出；若 Delphi 侧声明为 stdcall 会崩，届时加 `--add-stdcall-alias` 重编 |
| EEPROM 判定 | 工具读 EEPROM 判断"是否支持 I²C"。我们先给一份 FT2232 + `MStar ISP I2C` 描述；真实期望值要看日志里它打印的 `[ReadEEPROM] EEPROM data:` |
| MPSSE 语义 | 当前版本**忠实解码+记录**，i2c 后端只做了最基础的一次性写入；完整还原（start/stop/ACK/读回）要看日志后再精修 |
| 关键前提 | 电视那侧 ISP 端口必须真的在 DDC 上应答（见 `DDC-ISP-PROBE.md`）。若探不到，这个代理再完美也没用 |

## 六、实机测试记录（2026-12-11，Wine + xvfb）

| 观察 | 结论 |
|---|---|
| `--cdecl` | `FT_ListDevices` 一返回就 `EAccessViolation` ⟹ ISP_Tool 按 **stdcall** 调用 D2XX |
| `--stdcall` | 枚举正常，但仍弹 "Can't find debug board" → 退 LPT → `out` 指令崩溃 |
| 崩溃点 | `0x4A5B16: out %al,(%dx)`（并口 0x378 写）⟹ 不是 D2XX 的问题 |
| `WINEDEBUG=+setupapi` | 工具**自己用 SetupAPI 枚举 `ROOT` 设备并读 `DeviceDesc`(属性 4)**，只看到 WINEBTH/WINEBUS/WINEUSB |
| 注入假 ROOT 设备后 | 枚举里出现 `ROOT\MSTARDB\{FT,MSTAR,MStarU}`，但**仍不调用 `FT_OpenEx`**；只看到 `FT_Write(85 86 0a 00)`（MPSSE 初始化） |

**结论**：设备识别是**两层**——D2XX 枚举 + SetupAPI 的 `DeviceDesc` 匹配；第二层的匹配规则还没逆出来。
即使两层都打通，后面还有「MPSSE→I²C 翻译」和「电视 ISP 端口是否在 DDC 上应答」两道未知。

假设备注入命令（可复用）：

```bash
for name in "MStar USB Debug Tool A" "MSTAR" "FT2232"; do
  k=$(echo "$name" | tr -cd 'A-Za-z' | cut -c1-6)
  wine reg add "HKLM\\System\\CurrentControlSet\\Enum\\ROOT\\MSTARDB\\$k" /v DeviceDesc /t REG_SZ /d "$name" /f
  wine reg add "HKLM\\System\\CurrentControlSet\\Enum\\ROOT\\MSTARDB\\$k" /v ClassGUID /t REG_SZ /d "{4d36e97d-e325-11ce-bfc1-08002be10318}" /f
  wine reg add "HKLM\\System\\CurrentControlSet\\Enum\\ROOT\\MSTARDB\\$k" /v Class /t REG_SZ /d "System" /f
  wine reg add "HKLM\\System\\CurrentControlSet\\Enum\\ROOT\\MSTARDB\\$k" /v HardwareID /t REG_MULTI_SZ /d "MSTARDB" /f
done
```

## 七、突破：它其实是**并口/串口位操作**，不是 USB

工具退出时会在目录里写 `isp_tool.json`（**这是它自己生成的配置**，已存一份在
`isp_tool.json`）。内容揭示了通信方式：

```json
"SpiProgram": {
  "Port Index(0-1:LPT, 2-9:COM)": 0,     ← 0/1 = LPT，2..9 = COM
  "Port Base Address": 888,               ← 0x378 = LPT1
  "SDA_IN": 10, "SDA_OUT": 8,             ← 并口**引脚号**
  "SCL_IN": 14, "SCL_OUT": 16,
  ...
},
"ISPTool": {
  "ISPSlaveAddr": 146,                    ← 0x92 = 7 位 0x49（ISP）
  "SDSlaveAddr": 178,                     ← 0xB2 = 7 位 0x59（Serial Debug）
  "SpiFlashType": "SPI"
}
```

⟹ 默认配置下它**直接在 LPT 端口寄存器上 bit-bang I²C**（`out %al,(%dx)` 就是写 0x378），
Wine 里用户态 `out` 必然触发 privileged instruction。这也解释了为什么 D2XX 怎么改都没用它：
**它压根没打算用 USB 板**，除非你在界面里把调试板切成 FT2232。

### 因此下一条可行路线（比假 USB 便宜得多）

`Port Index` 支持 **2..9 = COM**。COM 口在 Wine 里是普通文件（`~/.wine/dosdevices/com1` → 可指向
任意 tty/pty），所以可以：

1. `isp_tool.json` 里把 `Port Index` 设为 2（COM1）；
2. 用 `socat` 建一对 PTY，把 `com1` 指到其中一端；
3. 写一个小守护进程读另一端，把字节里变化的 SDA/SCL 位还原成 I²C 事务，
   转发到真正的 `/dev/i2c-18`（HDMI DDC）。

这样不需要伪造 USB 设备、不需要骗过 SetupAPI，也不需要内核改动。

## 八、结论（2026-12-11 12:4x）：这条路到极限了

继续尝试的三种伪造都**没有**让工具进入 `FT_OpenEx`：

| 尝试 | 结果 |
|---|---|
| 假 `ftd2xx.dll`（29 导出、正确回填 `FT_LIST_ALL` 的调用方缓冲、EEPROM 164 字节）| 枚举成功，但只有一次 `FT_Write(85 86 0a 00)`，从未 Open |
| Wine 注册表注入 `Enum\ROOT\MSTARDB\*`（DeviceDesc=MSTAR 等）| 能被 SetupAPI 枚举到，仍不 Open |
| 注入 **Ports 类**假串口（FriendlyName=`Mstar USB Debug Tool A`）| 仍不 Open，pty 一个字节都没有 |
| `Port Index=2`（COM1）+ pty 桥接 | 工具不进 COM 路径，循环"ListDevices→FT_Close(0)"后以空指针崩溃 |

⟹ 这个版本的 `ISP_Tool` 对**真实 FTDI 硬件**的校验比我们能伪造的更深（它连 D2XX 都不走到 Open），
**Linux 侧模拟路线到此为止**。

### 剩下三条现实路线

1. **买那块 FTDI 串口板**（"支持 I²C 的 MTK/康佳串口板"，¥30–80，通常带 `Usb_tool_*.ept`）——
   工具、loader（`9652_EISP_boot/mboot.bin`）、我们的 mboot 数据、官方文档都已齐全；
2. **维修店 RT809H** 写两段（¥100–200，我们出文件与偏移）；
3. **换板** `30800-000810`（¥415）。

无论走哪条，**前置问题仍是**：电视的 ISP 端口是否在 HDMI/DDC 上应答（`DDC-ISP-PROBE.md`，15 分钟，不拆机）。

## 九、2026-12-11 12:5x：**通了，而且抓到了完整流量**

两个启动弹窗都解决了（`SpiFlashType=eMMC` + `Port Type=USB` + 描述对齐
`Mstar USB Debug Tool A`），工具现在真的把我们的假 DLL 当设备用：

```
FT_OpenEx(Mstar USB Debug Tool A, flags=0x2)
FT_SetLatencyTimer(16)
FT_SetBitMode(0) / (0x2)          ← 进 MPSSE
FT_Write (81): 80 ff fb 80 ff fb 80 fd fb 80 fc fb 11 00 00 92 13 00 ff ...
```

`ftd2xx-shim.log` 累计 **43,647 行**，即完整的 I²C 位操作流：
`80 val dir` 设置引脚、`0x1x` 移出字节、`0x2x` 移入字节，
其中可见 **START/STOP**（`80 fd fb` = SDA 拉低、`80 ff fb` = 释放）。
`decode-mpsse.py` 是把它还原成可读操作的解析器（当前对 `0x1x/0x2x` 的长度语义还有偏差，
需要按真实字节边界再校准一次）。

### 还差最后一段

在 shim 里实现**位级 I²C 状态机**：
1. 跟踪 ADBUS0(SCL)/ADBUS1(SDA) 的每次变化；
2. 在 SCL 上升沿采样数据位 → 组装地址/数据字节 → 转发到 `/dev/i2c-18`；
3. 对 `0x2x`（移入）命令，把真实总线读到的位按 MPSSE 格式回填给 `FT_Read`。

这一段是纯实现工作（约 300–500 行 + 调试），做完后 `Run` 写 loader 就会真的打到电视的 ISP 端口。

## 十、`0x1x` 长度语义与 AN108 不符（2026-12-11 13:0x，待解）

拿一条真实的 41 字节写入严格按 FTDI AN108 解析：

```
80 ff fb  80 ff fb  80 fd fb  80 fc fb  11 00 00 b2  13 00 ff  80 fe fb  11 00 00 35  13 00 ff  80 fe fb
```

按 AN108：`0x11` = 时钟移出字节（+ve, MSB），长度字节 `0x00` → **1 字节**，数据 `0x00`；
紧接着的 `0xb2` 就不是合法命令了。**严格解析只走到 32 字节就卡住，而实际写入是 41 字节**，
差 9 字节 ⟹ 说明这个工具用的**不是标准 AN108 的 `0x1x` 编码**（很可能是它自己压缩过的位操作序列，
或者 `FT_Write` 的边界里混入了它自己的协议头）。

**下一步**（实现 I²C 桥前必须先解决）：

1. 反汇编 `ISP_Tool.exe` 里**构造这些缓冲区的函数**（可从字符串 `I2C Pin Definition` /
   `SDM_I2CUseBus` 附近交叉引用入手），拿到真实的命令编码；
2. 或者改用"**位级直读**"策略绕开编码问题：不解析命令，只跟踪 **ADBUS0/ADBUS1 的值变化**——
   `0x80 val dir` 直接给出引脚电平，`0x1x/0x2x` 的载荷字节也按位解释为 SDA 的串行位。
   这样就不需要精确的命令边界，只要**顺序扫描**并维护引脚状态即可。

方案 2 更稳，建议优先：桥接器只需知道"哪一位时间内 SCL 从低变高、此时 SDA 是什么"，
这与命令编码无关，而 `0x1x` 载荷里的每个字节就是 8 个 SDA 位（配合 SCL 的时钟命令）。

## 十一、安全红线（实现 I²C 桥时必须遵守）

背景：这块板的 **sboot（`rom_emmc_boot`，eMMC boot 分区 1）现在是完好的**，
之前的事故已经把 user 区 0..8191 写坏过一次，**绝不能再碰任何还有效的区域**。

实现规则（逐条落进代码，不是口头约定）：

| # | 规则 | 具体做法 |
|---|---|---|
| 1 | **默认只读** | 桥接器启动时 `WRITE_ALLOWED=0`；任何要写到总线的操作被记录并**丢弃**，除非显式 `MSTAR_SHIM_WRITE=1` |
| 2 | **地址白名单** | 只允许 `0x49`（ISP）。`0x59`（Serial Debug）、`0x50`（EDID）一律拒绝 |
| 3 | **先模拟再真实** | 所有联调先用 `MSTAR_SHIM_BUS=sim`；`sim` 完全不碰硬件 |
| 4 | **写前 dry-run** | `MSTAR_SHIM_DRY=1`（默认）时只打印将要发出的 I²C 事务，不发出去 |
| 5 | **boot 区保护** | 桥接器检测到"写 boot 区"形状的事务（工具里对应 `Boot File`）时直接拒绝；工具侧 `Boot File` 始终留空、`Erase Before Program` 不勾 |
| 6 | **写入范围** | 只允许工具配置里的 `Start Block Address = 0x1000`（= 字节 `0x200000` = MBOOT 分区）。其它起始地址拒绝 |
| 7 | **不碰 boot0/boot1** | 桥接器只走 DDC/I²C，不接触 eMMC boot 分区；sboot 不会被这条路径改到 |
| 8 | **全程留痕** | 每个事务（地址、方向、数据、是否放行）写进日志，事后可逐条复核 |

关键认识：**真正写 eMMC 的是电视里的 loader**，我们这条链路的可写范围完全由
"工具的 Start Block Address + 填了哪些文件"决定。所以红线里第 5、6 条是**最后也是最重要的闸门**：
`Boot File` 留空 + `Start Block Address=0x1000` ⟹ 只会动 MBOOT 分区，不会碰 sboot。

## 十二、位级直读也走不通（2026-12-11 13:1x）

`decode-bits.py`（不解析命令、只跟踪两根线）在真实抓包上跑出来是垃圾：

```
  c0 fe
  11 00 02 90 30 1f c4 80 00 6e 4c 07     ← 明显不是 I²C 事务
```

原因：非 `0x80` 的字节里既有**命令头/长度**（不是线活动），也有**真正的串行数据**，
在不知道分帧的情况下无法区分。两种启发式（严格 AN108、纯位级）都失败。

⟹ **必须先拿到真实的命令编码**，办法只有两个：

1. **反汇编** `ISP_Tool.exe` 里构造这些 MPSSE 缓冲区的函数（从 `SDM_I2CUseBus` /
   `I2C Pin Definition` 交叉引用入手），把编码规则读出来；
2. 或者**用一块真 FTDI 板 + 逻辑分析仪/USB 抓包**，看硬件层真实发出的字节边界。

在这之前，`sim` 模拟设备也无从写起（模拟器必须按正确的事务边界应答）。

### 结论（本轮）

- 驱动侧（假 DLL、设备识别、MPSSE 进入、流量抓取）**已完成并验证**；
- I²C 语义层卡在"**工具的命令编码未公开**"；
- 继续投入需要反汇编工作，属于数小时级的逆向，且**最终仍取决于电视 DDC 是否应答**（未测）。

现实建议不变：**FTDI 串口板（¥30–80）** 或 **维修店 RTK/RT809H（¥100–200）** 或 **换板（¥415）**。

## 十三、免费路线：先黑盒差分，再定点反汇编（2026-12-11 13:2x）

不再假设需要买硬件；全部在电脑上推进。

### 步骤 1：黑盒差分（最先做）
在 shim 里给每次 `FT_Write` 打**上下文标签**（`Connect` / `Probe` / `LoaderUpload` /
`DataWrite` / `Verify`），然后：
- 同一操作跑两遍 ⟹ 找出**固定前缀**（MPSSE 命令头）与**可变段**（数据）；
- 用不同大小的输入文件跑 ⟹ **长度字段位置与编码**立刻现形；
- 目的：从外部行为反推 `0x11/0x13/0x1x` 的真实语义，无需读 Delphi 反汇编。

### 步骤 2：定点反汇编（并行）
已知路标：
- `0x41ea26: andb $0xfb, -0x1f1(%ebp)` —— `0xfb` 是方向字节，附近应是缓冲区构造；
- 再搜 `movb $0x80, (%reg)`（往缓冲区写命令字节）收窄；
- 交叉引用 `I2C Pin Definition` / SDA_OUT=8 / SCL_OUT=16 的读取处。

### 步骤 3：实现与验证（有分帧之后）
1. `sim` 后端：模拟 MStar ISP 设备（ACK + 合理 ID + 回读回放）→ 目标是工具跑到 **Pass**；
2. 安全闸门（见第十一节）全程生效；
3. 最后才切 `MSTAR_SHIM_BUS=/dev/i2c-18`（需回家确认 `0x49` 应答）。
