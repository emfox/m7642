# 284 · 空 TILER job 不可作为路径判据；#268 重启后 null 仍正常

## 本轮附加测试

用带 `job_type` 参数的 Panfrost 客户端尝试空负载：

```text
JOB_TYPE_NULL=1, JOB_TYPE_TILER=7, JOB_TYPE_FRAGMENT=9
```

结果：

- 对 JS1 提交空 TILER(7) job 后：
  ```text
  job timeout: exception_status=66136 first_incomplete=0 fault=0x2000000
  ```
- 之后同一 GPU 上的空 FRAGMENT(9) 和 NULL(1) 也失败；
- `/sys/bus/platform/devices/1f340000.gpu` 仍在线，但 GPU 已在异常状态；
- `reboot` 主线后，正常 `panfrost_null_job` 恢复：
  ```text
  job complete after 10 ms exception_status=1 fault=0x0
  ```

因此空 TILER payload 会产生硬件异常，不能用来判断 JS0/JS1 是否正常，也不能把
其失败直接当成真实 GL tiler 的根因。

## 当前状态

- TV 当前 mainline #268，SSH 可用；
- 4 级页表修复保留；
- 正常 null job 10ms 完成；
- 真实 Weston GL 仍在 JS1 tiler/vertex job 超时，JS0 fragment 无 timeout；
- 下一步仍需从真实 Mesa tiler job 或 vendor Android 活跃 tiler 状态入手；
- 不再用空 TILER job 或全局 PTE quirk 判断根因。
