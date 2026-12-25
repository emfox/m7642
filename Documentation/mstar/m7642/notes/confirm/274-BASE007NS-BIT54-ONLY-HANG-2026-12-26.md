# 274 · bit54-only 导致 TV 启动失败；隔离出 bit54 本身

## 本轮结果

TV 手动恢复后，clean 基线（#234）验证成功：

```text
verify_rc=0
SSH_UP
bo handle=1 offset=0x2000000
SUBMIT ret=0
job timeout: exception_status=0 fault=0x0
dmesg: JS0 status=0x8 ACTIVE, head=0x2000000, job_raw=0
```

然后构建 bit54-only 变体：

- 保留 no IOMMU_CACHE；
- `io_pgtable` 允许 `IO_PGTABLE_QUIRK_MSTAR_PTE`；
- PTE **只置 bit54**，不清 SH/nG。

结果：

```text
verify_rc=124
SSH: No route to host
```

TV 再次不可达。说明之前组合 quirk 的 TV 启动失败不是清 SH/nG 单独导致，
**bit54 本身（或对所有 PTE 无条件置 bit54）就会导致启动路径失败**。

## 回退与下一步

- bit54-only quirk/允许掩码已撤销；
- clean no-cache 镜像已重新 build/image；
- 下一步应测试：
  1. 只清 nG、不置 bit54；
  2. 只清 SH、不置 bit54；
  3. 若 bit54 必要，再限制为仅 `IOMMU_NOEXEC`/数据映射，不能对所有 PTE 无条件设置；
- TV 当前不可达，需手动恢复后继续。
