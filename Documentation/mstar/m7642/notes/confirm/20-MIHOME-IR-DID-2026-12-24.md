# 20 · 2026-12-24 米家红外遥控“用一次就失效”的根因与修复

> 状态：**已定位并修复主机侧调用链。** 电视实体遥控器可正常开关，TV 待机接收/PM51 正常；
> 问题在米家云端虚拟遥控 DID 失效 + `mihome-ctl` 长期使用旧缓存。
> 当前电视已通过新鲜 DID 的 IR POWER 开机，stock Android `sys.boot_completed=1`，约 82 W。

## 1. 现象

- 米家 App 里手动按电视遥控经常无效；重新生成遥控后能工作一两次，或几分钟后又失效。
- 主机侧 `mihome-ctl ir-send --remote 电视 --key POWER` 先后出现：
  - `{'code': -6, 'message': 'no permit', 'result': None}`；
  - `{'code': 0, 'message': 'ok', 'result': None}` 但电视完全不动（0 W）。
- 电视待机时插头 0 W、ping/ADB 不通；实体遥控器能正常开机。

## 2. 根因

1. **虚拟遥控 DID 是会变的**。电视遥控挂在客厅 `xiaomi.wifispeaker.oh2p`
   （did `866227196`）下，云端通过 `/v2/irdevice/controllers?parent_id=866227196`
   返回当前遥控及其 DID。实测 DID 依次为：
   - `ir.2128524502237200384`（旧缓存，12-19）
   - `ir.2135866112221536257`
   - `ir.2135875398196682752`（重启小爱音箱后）
   - `ir.2135876081897852929`（再次重建/重启后；07:22 起工作）
   重建遥控或重启父音箱后，旧 DID 被退役。旧 DID 的 click 会得到 `-6 no permit`，
   或云端接受 `code 0` 但不会真正发码。
2. **`mihome-ctl ir-send` 只读缓存** `~/.local/state/mihome-ctl/mi-ir.json`，不会在发送前
   刷新 controllers。缓存一过期就一直发旧 DID，所以表现为“重建时好一两次，随后永久失效”。
3. **缓存写在只读根文件系统上**：当前 `/` 为 `ro`（`/home/emfox/coding` 才是独立 rw 分区），
   `mihome-ctl ir` 刷新时 `OSError: [Errno 30] Read-only file system`，导致默认状态目录里的
   `mi-ir.json` 停在 12-19 的旧 DID 无法更新。用可写目录（如
   `MIHOME_CTL_HOME=~/coding/m7642-build/tmp/mihome-state-r7`）才可刷新。
4. 不是电视侧问题：实体遥控能开机；新鲜 DID 的 IR POWER 能点亮电视。

## 3. 动态验证（2026-12-24）

- 07:17 用 `/v2/irdevice/controllers` 现取 DID 后立即 click POWER，插头从 0 W 变 59 W。
- 07:22 再次现取 DID（`ir.2135876081897852929`）立即 click POWER，电视 82 W、ping 通、
  ADB `sys.boot_completed=1`。
- 07:27 用 helper 发 MUTE，ADB `dumpsys audio`：`STREAM_MUSIC Muted: false → true`，
  证明不是只有云端返回 code 0，硬件确实收到。
- 重启小爱音箱后 DID 改变，但“刷新 controllers → 立即 click”仍一次成功。

## 4. 修复

新增 `tools/host/mi-ir-send.py`：

- 每次发送前重新调用 `/v2/irdevice/controllers` 找到当前同名遥控的 DID；
- 再查 `/v2/irdevice/controller/info`（controller_id）与 `/controller/keys`（key_id）；
- 用当前 DID/controller_id/key_id 调 `/controller/key/click`；
- 云端拒绝时重新刷新 controllers 并重试一次（处理查询与点击之间 DID 旋转）；
- 不读取、不依赖 `mi-ir.json` 缓存，也不写只读的默认状态目录。

已把以下主机入口改走该 helper：

- `tools/host/_mihome.sh` 的 `ir_power()`（`powercycle`、`poweroff`、`poweron` 等均使用）；
- `tools/host/tvpower.sh`；
- `tools/host/runfast.sh` / `runfast2.sh` / `runfast3.sh` / `runone.sh` /
  `run-image.sh` / `run-bcb.sh` 中的 IR POWER。

## 5. 米家 App 手动按的注意事项

Mi Home App 的遥控页面同样会缓存当前虚拟遥控 DID。**重建遥控或重启小爱音箱之后，
退出遥控页/设备页再进入（或刷新设备列表）**，让 App 重新取 controllers；不要继续按旧页面。
主机上的自动化不需要 App 页面，直接用上面的 helper 每次现取 DID。

若 App 在刷新后仍失败，下一步可在 App 外直接读取 `/v2/irdevice/controllers` 的当前 DID
并在 1 分钟内发键验证：能通则继续说明是 App 页面缓存，仍不能则再查音箱 IR 发射。
