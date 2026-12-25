# 183 · GPU power mask 诊断：PWRON mask 正确，shader 仍不 active

在 `panfrost_gpu_power_on()` 增加诊断打印后，serial 得到：

```text
mstar pm masks: core=0xffffffffffffffff shader=0x1 l2=0x1 tiler=0x1
```

因此：

- `core_mask` 不是 0；
- `shader_present` / `l2_present` / `tiler_present` 都是 1；
- Panfrost 的 `SHADER_PWRON_LO` 实际以 `1` 写入；
- `SHADER_PWRACTIVE=0` 不是 PWRON mask 为 0。

即使 mask 正确，job 仍 `status=0x8`、`sh=0/0`、`l2=1/0`。这排除了
PWRON mask/配置写入问题，后续只能继续对照 vendor 完整
`kbase_pm_update_state` 状态机/上电状态，而不是猜 mask 或再写单值。

候选：内核 `7023813f1383`，镜像 md5
`31dfa88347b1a0eb96989a8ecdb8c802`。
TV mainline，p8 stock；目标 active。
