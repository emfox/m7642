# 437 · 所有可见在板二进制搜索 clock manager

## 1. 已覆盖

- `/vendor/lib/modules`：39 个 vendor `.ko` 全部拉取并搜索；
  `ODCLK/IDCLK/CKG/GOP0CLK/clk_odclk_p` 等只命中 `utpa2k.ko`
  （已知 GOP 函数名/source 分支，无频率表）；
- `/vendor/bin`：264 个文件、约 90 MB，全部拉取搜索，无 clock manager；
- `/vendor/lib64`：全部拉取搜索，无 clock manager；
- `/vendor/etc`/`/vendor/app`/`/vendor/tvos`/`/vendor/tvconfig` 文件名未见
  clock/ckg/clock manager；
- `vendor-boot.img` 提取的 vendor kernel：无 ODCLK/IDCLK 字符串；无
  `0x1f201600/700` 等绝对地址常量；
- `MBOOT`：ARM32；`0x1f201600` 引用在 0x2428e0 附近，是 PM/clock gate
  初始化；`0x1f201700` 引用在 eMMC/FCIE 代码；无 GOP parent/rate 表；
- 原厂 Android `/proc/kallsyms`：没有 `MDrv_CKG/CLKM` 中心 clock manager。

## 2. 结论

可见的 vendor 模块、vendor 用户态二进制、vendor kernel 和 MBOOT 中都没有
GOP source 的 ODCLK/IDCLK 父时钟/速率表；clock manager 频率表不在可见
在板二进制中。继续补充需要 vendor clock manager 源码/符号化镜像、bootloader
未裁减段或 datasheet。
