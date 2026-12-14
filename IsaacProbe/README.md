# Isaac Probe · 以撒自动走位诊断

在这个仓库中可直接使用[与速通 AI 联调的步骤](../docs/probe-workflow.md)。1.1.0 的 `timeline=true` 会增加 `SPAWN`（初始化时的位置、速度与直接来源）、`NPC`（动画、状态、碰撞或跳跃目标切换）、`TEAR`（出弹）与 `HP`（连续观测到的 NPC 血量下降）。`DAMAGE_REQUEST` 的末尾追加来源实体键，无法关联时为 `-`。仅做攻击统计可关闭 `timeline`。首次更新的部分字段可能还未就绪。[回调说明](https://wofsauge.github.io/IsaacDocs/rep/enums/ModCallbacks.html#mc_post_npc_init)

先把 `CODEX.md` 交给维护模组的 Codex。这个小模组用 Repentance / Repentance+ 常见 Lua 接口观察底座和攻击，适合在测试局与现有自动化模组一起运行。它没有接管键盘、改变伤害、替你拿道具或修改任何游戏资源。汇总在游戏外运行，不需要显卡或第三方 Python 包。

## 先跑一间测试房

1. 解压后，将整个 `IsaacProbe` 文件夹放进游戏安装目录的 `mods`。确认只有一层 `mods/IsaacProbe/main.lua`。启动游戏，在 Mods 中启用 Isaac Probe。要停用就从同一菜单关闭。
2. 先找一个经常出问题的怪。已启用调试控制台时，可在单独的测试局空房里执行 `spawn 39.0` 生成普通 Vis，分别从同排、同列和斜方向接近，尽量让它多次出招。无需等一整局遇到它。若只想记录这一类怪，在 `main.lua` 中把 `onlyType = nil` 改成 `onlyType = 39`，重启游戏。默认观察所有 NPC。
3. 切换房间或正常退出这一局，先把这次的 `log.txt` 复制到工作目录，避免下次启动后丢失。Windows 通常在“文档”下的 `My Games/Binding of Isaac Repentance+` 或 `My Games/Binding of Isaac Repentance`。以实际版本和修改时间为准。
4. 在含有 `tools` 的目录下打开 PowerShell。以下命令假设已复制的日志叫 `run1.txt`。Python 需 3.9 或更新版本，装有 Python 启动器的 Windows 上也可以把 `python` 换成 `py -3`。

```powershell
python tools/summarize.py run1.txt -o summary.csv
Select-String -Path run1.txt -SimpleMatch -Pattern 'IP1|ITEM|','IP1|DECISION|','IP1|DAMAGE_REQUEST|','IP1|SHOT|'
```

第一条命令专门汇总攻击。第二条列出道具、决策、伤害请求及首次发射的时间线。只有底座而没有 NPC 时，第一条可能提示没有 EP 记录，仍然可执行第二条。可在 `-o` 前列出多个不同日志。加入 `--all` 能保留没记录到发射的组。输出路径如有同名 CSV 会被覆盖。

## 怎么读结果

| 信息 | 含义 | 推荐检查 |
|---|---|---|
| `entity`、`sprite_filename`、`animation`、`start_state` | 实体类型、变体、子类以及本段起始动画信息 | 相同怪物可能有不同攻击，也可能共用一段动画 |
| `complete`、`laser_count`、`projectile_count` | 两端都观测到切换或回绕的片段数，其中见到激光或子弹的片段数 | 同段齐射只记该类型第一次，子弹与激光分别计数 |
| `*_min_tick`、`*_median_tick`、`*_max_tick` | 从本段首次观测到首次见到对应实体，相隔几次更新，起点记 0 | 看最早出现时间和离散程度，再核实是否足够移出攻击带 |
| `truncated*` | 首次见到时已在播，或实体丢失、换房、退出导致观察中断 | 只统计数量，时刻不混入完整片段 |
| 控制台的 `Unlinked` | 未能关联到某只 NPC 的新实体数 | 很多时先核对来源。无主激光也可能来自玩家 |
| `ITEM` | 事件、逻辑帧、底座键、道具 ID、Wait、互斥组、价格 | `seen` 初见，`wait_over` 解除等待，`changed` 换物，`gone` 消失，`room` 最后一次在房内看见 |
| `DAMAGE_REQUEST` | 伤害请求帧、玩家键、数值、标志、来源、扩展来源 | 伤害仍可能被取消。统计首伤时按项目规则另行确认 |
| `SHOT` | 逻辑帧、怪物三元组、动画、动画帧、发射类型、相对更新数、来源键 | 用于对齐时间线，同一段里每种发射只记第一次 |

例如，若合成数据中有 10 段完整动画，9 段出现激光，最早在第 6 次更新，最晚在第 8 次更新，可以先检查这个动画能否预测激光。若横移出危险带还需 8 次更新，等到动画首次出现才动就可能来不及。此时优先调整进入同一条直线之前的位置。这里的数字只演示读表。

### 让自己的机器人解释跳过原因

独立模式看不到另一个模组的评分变量。要记录决策，可以复制 `ip_probe.lua` 到现有模组的 `main.lua` 同级，加载一次。若独立探针已启用，只调用 `decision`，避免重复注册。若不使用独立探针，则在自己的模组调用一次 `probe.attach(mod)`，其中 `mod` 是现有的 RegisterMod 返回值。

```lua
local probe = include("ip_probe")
-- probe.attach(mod)  -- 只在没有独立探针时启用
-- 以下示意放在实际分支，pickup 必须仍是有效 EntityPickup
-- probe.decision(pickup, "DEFER", "wait=" .. pickup.Wait)
-- probe.decision(pickup, "SELECT", "save_s=5 cost_s=2")
-- probe.decision(pickup, "INTERRUPT", "dodge")
-- probe.decision(pickup, "REJECT", "need_last_key")
```

只在状态切换时调用，分数用实际变量。先查同一个底座键是否出现 `DEFER → wait_over → SELECT`。键是实体指针哈希和生成种子的组合，限当前局当前房间关联。底座消失可能是互斥选项被拿、重置或换房，应从角色持有物、主动槽和交易结果核实成功。互斥组只在非零且相同的情况下合并。不要把所有负价格当作免费。

### 可选的动画事件表

已有本机解包资源时才需要这一步。把下方目录替换为真实路径。没有资源时跳过即可，普通观察模式不需要解包。

```powershell
python tools/anm2_index.py "D:\Games\Isaac\resources-dlc3" --fallback "D:\Games\Isaac\resources" -o events.csv
```

按参数次序读取第一份顶层 `entities2.xml`，以其 `anm2root` 和实体的 `anm2path` 查找动画。单个动画文件找不到时再尝试后续目录，可重复指定 `--fallback`。不合并清单，未填写的变体和子类保持空白。用动画路径、名称和实体信息与摘要交叉核对。`status=ok` 只说明事件名和帧号可读。音效也有事件，有的攻击没有事件，有的动画会被别的模组替换。动画帧、逻辑更新、攻击产生、开始伤害是四件事。

## 观察范围和误差

- 每次 `MC_POST_UPDATE` 读取一份房间快照。以主动画名、文件或实体三元组改变、帧号回绕划分片段。动画被打断、倒放和跳帧可能影响边界。叠加动画、跨动画延迟发射、一个更新内出现又消失的攻击可能漏记。
- 对第一次见到的激光或投射物，只尝试关联直接的 `SpawnerEntity`，无有效生成者时看 `Parent`。没有根据最近的怪物猜来源。友方 NPC、无主攻击、分裂弹、伤害生效延迟需单独复核。出现时刻只是一条线索。脚本不会预测冲刺、落地、地火等所有招式。
- `probe.laserDist2(laser, position)` 提供当前开放折线到点的最小距离平方。样本不足和环形激光返回 `nil`，应保留原策略。需在激光数据就绪后调用。宽度、阵营、扫动、作用时间和玩家半径仍要由调用方处理。
- 日志有开销，调试结束后停用。测速时让对照组和新版本使用相同条件，正式计时可以把探针关掉。项目没有附带游戏文件，也不需要联网。以下测试都用模拟数据，仍需在自己的游戏版本上试运行。

## 本地验证

```powershell
python -m unittest discover -s tests -v
lua tests/smoke.lua
```

第二条仅供装有 Lua 5.3 或 5.4 解释器的开发者使用。游戏运行时无需另装 Lua。模拟检查包括重复出现的同一激光只计一次、动画回绕、两端截断、等待解除、消失、未归因计数、伤害回调不返回值和激光几何。

## 接口参考

[EntityPickup](https://wofsauge.github.io/IsaacDocs/rep/EntityPickup.html) · [EntityLaser](https://wofsauge.github.io/IsaacDocs/rep/EntityLaser.html) · [Sprite](https://wofsauge.github.io/IsaacDocs/rep/Sprite.html) · [回调](https://wofsauge.github.io/IsaacDocs/rep/enums/ModCallbacks.html) · [控制台](https://wofsauge.github.io/IsaacDocs/rep/tutorials/DebugConsole.html) · [实体清单](https://wofsauge.github.io/IsaacDocs/rep/xml/entities2.html) · [动画结构](https://wofsauge.github.io/IsaacDocs/rep/xml/Anm2_files.html)
