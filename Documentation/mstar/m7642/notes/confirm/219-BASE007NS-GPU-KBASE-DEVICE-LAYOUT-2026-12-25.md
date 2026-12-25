# 219 · 当前 kbase_device 布局：platform_context=7512，vendor=7192

用 -g 全量构建当前 kbase，并用 pahole 读取
`platform/mstar/mali_kbase_config_mstar.o`：

```text
void *platform_context; /* 7512 8 */
```

而 vendor 的 `mstar_platform_init` 把 `mstar_pm_base` 写到
`kbdev+7192`：

```text
str x1, [x21, #7192]
```

当前偏移比 vendor 大 320 字节。字段身份大概率仍是 `platform_context`
（vendor MStar platform 初始化就是保存 PM base 到 platform_context），
但当前 7.4 构建的 `struct kbase_device` 布局与 vendor 4.9 构建不一致。

结论：

- kbase 源码不是与在板二进制逐字段/逐偏移一致；
- 之前的 static_assert(offset==7192) 失败，不是因为字段找错，
  而是因为结构体布局/config 差异（320 字节）；
- 当前 `kbdev->platform_context` 按字段名写入是正确的语义，
  但不是 vendor 二进制里的同一偏移。

这仍是 7.4 适配/结构体布局差异，不是新的 MStar IRQ 寄存器问题。
TV 当前正常 mainline；目标 active。
