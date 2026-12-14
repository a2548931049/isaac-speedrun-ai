# IsaacProbe 与速通 AI 的结合方案

2026-12-14 · [主项目](../README.md) · [观察工具](../IsaacProbe/README.md) · [验证记录](../TEST_REPORT.md)

## 判断一次改动值不值得保留

主目标沿用普通以撒、普通单人主线、`route="fast"`，从开局接管到当前存档可达结局。先看自动通关、实际掉血、无伤通关和人工接管，再比较成功局用时、清房时间、过门折返及道具绕路。主动支付与敌人造成的伤害分开复查。测试房、同源续关和自然开局分表，整局比较另外保留未参与调试的开局种子。

1. **先定位。** 从首伤、重复掉血、卡住和长期未观察到敌人血量下降的房间挑案例。保留种子、版本、楼层、地图格、布局、接管段和逻辑帧。
2. **再量时机。** 用探针核对动画起点、方向锁定、生成、碰撞恢复以及实际掉血的先后。必要时用 [anm2_index.py](../IsaacProbe/tools/anm2_index.py) 查本机已解包资源，作为候选线索。音效事件和动画帧号不能直接代替危险生效时间。
3. **改小范围规则。** 复用现有实体遍历、危险判定、选敌、走位和资源预算。按动作与变体限定适用范围，缺字段时沿用已有策略。每次用同输入对照两版，核对安全性和有效输出。
4. **用整局决定是否推广。** 先比较相同种子，再看独立种子。记录新增受伤、超时和慢场。已部署的六组提前量系数保持不变。仅当规则反复失败且能记录到稳定的提前信号，才考虑用小模型解决该项预测，并和现行控制器比较实际收益。

## 本轮落地

| 组件 | 分工 |
| --- | --- |
| [IsaacProbe](../IsaacProbe/ip_probe.lua) | 只读观察。按实体记录动画/碰撞切换、生成位置与来源、激光或投射物首次出现、泪弹发射和观察到的敌人血量下降。开发时单独启用一次 |
| [Sense](../isaac_speedrun_ai/speedrun_ai/sense.lua)、[Aim](../isaac_speedrun_ai/speedrun_ai/aim.lua) | 运行中直接使用游戏提供的信号。眼球预警复用现有光束扫掠判定。加速落地预测仅影响提前出手。AI 运行不依赖探针、控制台或 Python |
| [Recorder](../isaac_speedrun_ai/speedrun_ai/recorder.lua) | 记录移动目标、瞄准目标、冷却和底座决策。首次观察到伤害请求后两帧内红心加魂心总量或骨心下降时，导出同一接管段最近至多 60 次决策。换房或关闭接管会清空缓存 |
| [采集](../tools/capture_run.py)与[复盘](../tools/run_summary.py) | 使用原有接管日志，附加允许的 IP1 记录。按每局的接管段、帧号和实体键关联。无法匹配接管段的事件单列。保留旧日志兼容性 |

### 两项战斗策略

- **眼球怪 `60.0.0`。** 在本机 1.7.9b 的 `Shoot` 动画第 1–11 帧读取 `V1.X` 的角度。沿锁定方向从距中心 15 单位处建立临时射线，按第 12 帧起效预留两次更新的误差。第 12 帧起沿用实际光束。零度也是合法方向。镜像、双眼和不同初始惯性的合成场景用于检查退步。墙体截断、特殊动画和其他变体仍需单测。
- **加速跳跃 `43.0.1`。** 观察到 `JumpDown` 第 34 帧恢复碰撞。仅在同一目标、连续观测、落点稳定、连续四个以上更新的动画速率在 1.3–1.7 之间且有机会抵达标记时校正剩余时间。已有普通泪弹条件、冷却、射程、射线和漂移检查继续生效。临近落地时按飞行时间决定何时预射。实际接触速度和原有召唤留距逻辑不变。

### 开发时复测一间房

1. 退出游戏后，按[存档保护](../README.md#存档保护)指定 `-GameDir`，备份选项、各槽位进度与续关、游戏 `data/` 中的模组槽位文件。另存当前日志和已安装的 AI 配置。测试局用独立空槽，禁用无关模组。只改 `SteamCloud` 不能隔离第三方模组的本地数据。参考[游戏目录与存档说明](https://wofsauge.github.io/IsaacDocs/rep/tutorials/directories-and-save-files.html)。
2. 测试时将 [AI 1.1.4](../dist/IsaacSpeedrunAI-1.1.4.zip) 和 [IsaacProbe 1.1.0](../dist/IsaacProbe-1.1.0.zip) 分别解压到 `mods`，启用两者。只在本次调试配置中设置 `logDecisions=true`。在游戏关闭时将 `options.ini` 的 `EnableDebugConsole` 设为 `1`。[控制台文档](https://wofsauge.github.io/IsaacDocs/rep/tutorials/DebugConsole.html)
3. 开局进入空房后按键盘左上角的波浪号键打开控制台。每次仅测试一个命令，`spawn 60.0.0` 或 `spawn 43.0.1`。退出控制台后按 F7。不要在个人续关里造怪。对照时保持人物、起点、装备、探针开关和操作条件一致，单独记录生成位置与变体。分别使用 `attackWindows=true` 和 `false`。一次控制台生成不能替代完整房间验证。
4. 退出后保留日志，检查是否有 Lua 错误。恢复原来的选项、模组状态并核对存档。个人数据、原始日志和游戏资源留在版本库以外。

在仓库根目录，启动游戏前可执行第一组命令。启动后在另一个终端运行其余命令也可以。未提前采集时可在下一次启动游戏前用 `$log` 代替 `$run.FullName`。

```powershell
$log = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'My Games\Binding of Isaac Repentance\log.txt'
python tools/capture_run.py "$log"

$run = Get-ChildItem -Path .offline/runs -Filter '*.log' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
.\Run-OfflineTests.cmd report $run.FullName
.\Run-OfflineTests.cmd report $run.FullName --at 125
python IsaacProbe/tools/summarize.py $run.FullName -o .offline/probe-attacks.csv
```

将 125 换成本次日志的帧号。`report --json` 保留关联事件和 `segments[].landings`，其中 `tear_before` 是落地前最近一次观测到的玩家出弹距落地的更新数，`hp_after` 是 36 次更新内该首领首次观察到的血量下降间隔，`adds` 只纳入落地后 0–3 帧内生成且直接来源匹配的 `61.0.0`。未观察到的时间为 `null`。两条相邻事件不能证明某一发必然命中。

### 如何读一次道具选择

按同一接管段内的 `指针哈希/InitSeed` 连接 `ITEM` 与 `DECISION`，结合道具编号识别底座换物。追踪从首次看见、等待结束、评估、目标选择到实际入包的过程。普通日志中的 `eligible` 只表示初步符合条件。

| 记录 | 判断 |
| --- | --- |
| `REJECT`、`WAIT`、`BLOCKED`、`DISTANCE`、`COOLDOWN`、`BUDGET` | 分别核对评分与支付、等待倒计时、路径、距离、临时放弃期限和购物预算 |
| `CANDIDATE`、`SELECT` | 比较评分、当前优先级、实际目标键、价格和互斥组。初始估价与最终选定分开 |
| `COMBAT`、`REPLAN` | 战斗或重算后是否再次选中。离房前检查目标是否变成门或出口 |
| `gone`、`Acquired` | 消失可能由互斥、重置或拾取导致。实际取得要结合入包记录、主动栏和交易结果 |

## 回归与后续

```powershell
.\Run-OfflineTests.cmd all
.\Run-OfflineTests.cmd audit dist/IsaacSpeedrunAI-1.1.3.zip dist/IsaacSpeedrunAI-1.1.4.zip --suite windows --gate strict
.\Run-OfflineTests.cmd audit dist/IsaacSpeedrunAI-1.1.3.zip dist/IsaacSpeedrunAI-1.1.4.zip --suite full --gate performance
python tools/package.py --probe
```

- `eye` 检查八个方向、三档移速、三种初始横向速度、单束与双束。保持射手存活，固定 21 次更新。只比较受击和发射机会。
- `reinforcements` 延续 34 帧接触检查。`recovery` 另模拟到落地后 36 帧。计时从落地帧作为第 1 帧开始，截止首次模拟命中任意可受伤敌人。超时记 37，提前命中仍检查完剩余时间的安全性。轨迹、静止小怪、齐射中心线和墙体均为近似，不能据此计算完整清房速度。
- **1.1.5–1.1.8 跟进。** `RKQ2 KXE8` 大爆眼的六次伤害、`CGWC 868X` 的 `1.68` 跟随与瞄准、508 和 644 号底座、`ZMHF V1LT` 的 262 号漏拿，以及 `T9AJ FS0A` 的 565 号后续代价已整理在[机制复盘](mechanics-115.md)。当前离线组为 `mechanics`，整局统计用 [run_audit.py](../tools/run_audit.py)。
