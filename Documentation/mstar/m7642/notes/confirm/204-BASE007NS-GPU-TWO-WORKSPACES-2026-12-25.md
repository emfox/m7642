# 204 · 分成两个 workspace，保留两个镜像

按用户要求，不再反复改同一个 workspace：

```text
base007ns          base=base007-ns  CONFIG_DRM_PANFROST=y
base007ns-kbase    base=base007-ns  CONFIG_DRM_PANFROST=n + PM_DEVFREQ=y
```

生成的独立镜像：

```text
out/m7642-base007ns.img        (32M, Panfrost 正常镜像)
out/m7642-base007ns-kbase.img  (32M, kbase 专用测试镜像)
```

以后：

- 正常 GPU/Panfrost 调试用 `base007ns`；
- kbase 专用调试用 `base007ns-kbase`，不用再 unbind Panfrost；
- 不再来回修改同一个 workspace 重建。

在干净的 `base007ns-kbase` 镜像上，用 vendor 原生的 level-trigger IRQ flags
和 vendor 原生 reset mask 测试 kbase，reset IRQ 仍失败：

```text
Reset interrupt didn't reach CPU
Late backend initialization failed
probe failed with error -22
```

因此不是 Panfrost 占用或 GIC 遗留状态导致，确认是 MStar GPU IRQ route/使能问题。

TV 已刷回正常 `base007ns` 镜像，Panfrost/DRM 已恢复。
