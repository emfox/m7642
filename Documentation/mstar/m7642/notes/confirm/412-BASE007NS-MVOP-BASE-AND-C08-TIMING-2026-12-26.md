# 412 · MVOP 基址与 0x266c08 时序

## 1. MVOP 全局与基址

`HAL_MVOP_Enable` 使用：

```text
global = .bss + 0x51da58
base   = [global + 8]
```

`HAL_MVOP_RegSetBase` 只是把传入的基址写入 `[global+8]`：

```text
str x19, [x1, #8]
```

Android 读取：

```text
global       = 0xffffff80027f9a58
[global]     = 0xffffff800ae01000 (private)
[global + 8] = 0xffffff800a200000 (ioremap VOP base)
```

这是内核虚拟地址，物理基址由 board/初始化调用传入；mainline 没有
MVOP 驱动，也没有这个全局上下文。不能直接把该虚拟地址用于 mainline。

## 2. 0x266c08 的 0x400 时序

- Android idle `0x266c08 = 0x400`；
- active 捕获后 `0x266c08 = 0x400`；
- mainline 驱动 `Cpature2` 清 bits8-10 后读回 `0x90`；
- trace 中 `HAL_XC_DIP_EnableCaptureStream` 在 `CaptureOneFrame` 之后调用，
  它会重新设置相关位；
- vendor `Cpature2` 也清 `0x700`，因此 0x400 不是捕获前必须保留的
  单帧使能位；0x90 是单帧捕获阶段的预期状态。

## 3. 结论

- 需要完整的 VOP/MVOP 驱动上下文（物理 MMIO 基址/OSAL/board 初始化）；
- 当前 mainline 没有 VOP 驱动，DIP 仍无法由显示时序启动；
- TV mainline #304，`de=1`，无 DIP status/帧；goal active（revision 11）。
