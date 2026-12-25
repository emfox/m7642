# 277 · nG-only 可启动但 job timeout；SH-only 与 bit54-only 都挂 TV

TV 在 Round 33 初始恢复 Android，之后完成单 bit 对照。

## nG-only 结果

镜像（md5 841c72db...）verify 成功：

```text
verify_rc=0
SSH_UP
Linux 7.4.0+ #240
```

运行 Panfrost null job：

```text
job timeout: exception_status=0 fault=0x0
dmesg: job map va=0x2000000 pa=0x215f7000 tt=0x215f6000
JS start status=0x8 ACTIVE head=0x2000000
gpu sched timeout
```

结论：只清 nG（不置 bit54、不清 SH、保留 no-cache）安全可启动，但**不能修复
normal MMU job timeout**。

## SH-only 结果

随后改为只清 SH（保留 nG=1、不置 bit54、保留 no-cache），build/image 成功，
但：

```text
verify_rc=124
SSH: No route to host
ping: 100% loss
ADB: No route to host
```

TV 再次不可达。因此：清 SH 单独就会导致启动失败。

## 当前结论

| 变体 | TV 启动 | job |
|---|---|---|
| clean no-cache | 正常 | timeout |
| nG-only | 正常 | timeout |
| SH-only | 失败 | - |
| bit54-only | 失败 | - |

所以 vendor leaf PTE 的 SH=0/bit54=1 不能通过全局 quirk 直接套到所有 PTE；
nG=0 单独也无效。之前组合 quirk 的失败不能简单归因于 bit62 或某一个属性。
必须重新审视 PTE 应用范围（可能只应作用于特定数据页/noexec）或 MMU 其它状态。

## 回退

SH-only quirk 与允许掩码已撤销，clean no-cache 镜像已重新 build/image。
TV 当前不可达，需手动恢复；恢复后不要立即再次全局改 SH/bit54，应先用
串口捕获确定启动失败点并限制变更范围。
