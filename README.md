# Isaac Speedrun AI 1.1

面向 PC 版《以撒的结合：忏悔》的单人 Lua Mod。进入一局后按 **F7**，AI 会从当前房间开始接手整局。默认追求尽快达成可用结局。它不需要另开程序、联网、调试控制台或 REPENTOGON。实机和离线验证的范围见[验证记录](TEST_REPORT.md)。

继续开发请先读 [算法交接](HANDOFF.md)。双击 [快速版本对照](Run-OfflineAudit.cmd)，用 17 个重点场景比较 1.1.0 和当前源码，报告在 `.offline/results/smoke/index.html`。双击 [全量离线回归](Run-OfflineTests.cmd) 检查 Lua 和工具本身。完整场景、逐帧轨迹、失败重跑和退出码见 [离线工具说明](tests/OFFLINE.md)。

**工作区源码为 1.1.1 候选版，发行包仍为 1.1.0。** 候选版在直线地刺整周期内没有安全窗口时会尝试另一条通道，在最短路线需要更多钥匙或炸弹时会寻找付得起的替代路线。战斗中会区分同向和多向弹幕，提前给转向留空间。普通单发泪弹会按起射速度估计横向偏移，必要时短暂等候。候选改动只完成了离线测试，仍有部分场景受击增加，详见 [逐场对照记录](TEST_REPORT.md)。

## 这一版的变化

- **瞄准和追怪**。根据连续几帧的移动、下次出手时机和实测的走射偏移计算拦截点。贴墙时改用小幅移动走出拐角。怪物缩壳且隔着石头时，先绕到能互相看见的位置。
- **找路和脱困**。以剩余路程判断有没有前进。换房后会记住已探明的断路、暂时打不开的门和下层入口。遇到几道连续障碍，先检查资源能否打通整条路线。清房后的移动刺块仍会参与寻路，狭窄处优先考虑与刺块同向通行。
- **道具和资源**。商店会比较同一笔钱能买到的不同组合，并排除互斥选项。靠近底座时考虑角色惯性。自伤、移速上限、钥匙短缺和所在楼层都会影响道具选择。

## 使用

1. 退出游戏，把 [1.1.0 发行包](dist/IsaacSpeedrunAI-1.1.0.zip) 解压到游戏的 `mods` 目录。也可以直接复制整个 `isaac_speedrun_ai` 目录。正确层级是 `mods/isaac_speedrun_ai/main.lua`。升级时先保留自行修改过的配置，再覆盖同名目录。需要回退时可用 [1.0.0 原包](dist/IsaacSpeedrunAI-1.0.0.zip) 替换该目录。
2. 重启游戏，在“模组”菜单中启用 **Isaac Speedrun AI**。选择存档和角色，新开一局或继续游戏。
3. 角色可操作后按 **F7**，确认左上角显示 `AI: ON`。再按一次变为 `AI: OFF`。可以中途接手处理任何特殊情况，再按键继续自动游玩。

| 操作 | 效果 |
| --- | --- |
| F7 | 开启或关闭整局接管 |
| F8 | 备用开关。如果被系统或其他工具占用，请用 F7 |
| F6 | 开关中文战术栏，显示当前目标、攻击方式、特性和蓄力进度 |
| Esc | 保留游戏暂停和菜单操作 |

每局默认关闭。开启后会跨房间、楼层继续运行，退出本局或新开一局时回到默认状态。AI 会实际消耗钥匙、炸弹、钱、卡牌、确定效果的药丸和主动道具充能，也可能进行恶魔交易。想自己选道具时请提前关闭接管。

### 存档保护

建议在测试新 Mod 前备份全部存档槽，尤其是未打完的续关。即使只进空白槽，游戏也会在选档界面读取其他槽。长期进度文件和单局续关文件分别保存，只有前者的备份不能恢复后一局。[存档目录与文件说明](https://wofsauge.github.io/IsaacDocs/rep/tutorials/directories-and-save-files.html)

项目里的可选脚本会复制本机现有的《忏悔》长期存档、续关和重跑文件，逐一校验 SHA-256。它只创建新的备份目录，不覆盖活动存档。退出游戏并等待 Steam 同步完毕后，可在项目目录运行以下命令。将路径换成含 `userdata` 的 Steam 安装目录。

```powershell
& .\tools\Backup-IsaacSaves.ps1 -SteamDir 'F:\steam'
```

默认保存在“文档”中的 `Isaac-Backups` 下。备份只能保留执行时仍存在的文件。无需为了使用 Mod 开启调试控制台。

## AI 如何做决定

| 场景 | 采用的判断 |
| --- | --- |
| 探路 | 读取本层房间信息，把大房间和 L 形房间合并。用实际门、钥匙、已访问路线和支路折返代价决定下一步。会使用 Lua API 能读取的地图信息，包括尚未进入的房间类型。 |
| 清房 | 根据命中机会、威胁、剩余血量和穿透收益选敌。移动目标与射击目标可以不同。暂时无敌的敌人仍可能构成碰撞威胁。 |
| 躲避 | 比较直行、刹车和先走后转的路线，按连续观测估算弧线弹转速。对光束和环形激光检查两次采样之间的穿越。每帧用真实位置重新计算。 |
| 地形 | 飞行、幽灵弹和穿透分别影响可走路线、射线与对群收益。会找射击位置、踩机关、等定时地刺收起，评估用倒吊人过坑、开锁块或炸开岩石。靠近移动刺块时，预测未来 32 帧的拐角和通行空隙。 |
| 连锁爆炸 | 估算相邻 TNT 和爆炸岩石的影响范围，尝试从远处引爆。没有合适的静止射击点时，会考虑利用泪弹飞行时间撤到另一处。 |
| 补给 | 优先考虑濒危时的免费回复和店内可捡的钱。金币商品按整组预算规划，每次消费后重新计算。商店中不会把同组选项同时计入收益。商店以外的血量交易会检查剩余容器与魂心。 |
| 道具 | 结合品质、当前属性、同类效果、道具组合、自伤风险和主动栏机会成本评分。多选一时尽量绕开其他底座。用白名单管理主动道具、卡牌和符文。 |
| 首领 | 根据落点躲避跳跃和踩踏，在妈妈战中远离门口并在有退路时利用炸弹。识别能用圣经直接解决的目标。 |
| 换层 | 先处理能拿到的奖励和可选交易，再走地板入口或光柱。离开恶魔房或天使房时，如果出生点紧贴地板入口，先移开再重踩。优先使用能完成本局的结局宝箱。 |

道具上方的 **0–100** 分是当前组合的相对估值，`>` 表示打算拿取。追踪可以提高多发的预计命中，牵引光束会改变多发弹道的取舍，爆炸免疫可以解除自伤距离限制。低品质的补给也可能在资源短缺时值得拿。遇到盲目诅咒会跳过未知底座。这些规则和权重可以直接修改。

## 调整偏好

编辑游戏内的 `mods/isaac_speedrun_ai/speedrun_ai/config.lua`，保存后重启。使用源代码开发时，编辑项目内同名文件并重新安装。安装脚本会覆盖同名文件，包括配置。

| 参数 | 默认值 | 说明 |
| --- | --- | --- |
| `toggleKey`、`alternateKey`、`detailKey` | F7、F8、F6 | 可以使用 `Keyboard.KEY_K`。备用键设成 `false` 可停用 |
| `startEnabled` | `false` | 设成 `true` 会在新局或读入续关时自动接管 |
| `route` | `"fast"` | 以最短结局为目标。可选 `"light"` 偏好全家福和光柱，`"dark"` 偏好负片和地板入口。实际选择受解锁和可用出口限制 |
| `caution` | `1.0` | 风险缓冲系数，建议在 0.8–1.4 内调整 |
| `autoActive`、`autoPocket`、`autoBomb` | `true` | 分别控制是否允许 AI 使用主动、口袋资源、炸弹。关闭后 AI 不会替你按相应按键。关闭自动放炸弹仍允许射击房间内的炸药桶 |
| `allowDevilDeals` | `true` | 允许按剩余血量评估恶魔交易 |
| `showDetails`、`showRatings` | `false`、`true` | 默认战术详情和道具分数显示 |
| `hudX`、`hudY` | `6`、`2` | 左上角状态文字位置 |
| `logDecisions` | `false` | 开启后在游戏 `log.txt` 中记录种子、目标、受击来源和位置。搜索 `[Speedrun AI]`，其中 `stuck` 为近期移动受阻计数，`dry` 为战斗中连续未观察到敌人掉血的帧数 |

## 本地复盘

遇到卡房或不理解的道具选择时，可在开局前把 `logDecisions` 设为 `true`。日志中的 `Item` 行会标明编号、价格、评分和原因。`blocked` 表示暂时走不到，`eligible` 表示符合拿取条件，`skip` 表示不打算拿。实际获得的道具请看游戏的 `Adding collectible` 记录。

游戏重新启动可能覆盖 `log.txt`。要比较不同局，可以在关掉游戏后先保存日志副本。运行下面的本地工具只需要 Python 3.9 或更高版本，不需要安装 Lua 依赖。

```powershell
$log = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'My Games\Binding of Isaac Repentance\log.txt'
python tools/run_summary.py "$log"
```

工具按每 90 帧一次的采样列出战斗时间较长的房间和受阻计数。房间序号来自本层列表，重复进入会合并统计战斗采样。操作次数是请求按键的次数，实际消耗由游戏决定。追加 `--json` 可以查看路线、受击时间和道具评估记录。

## 边界和排查

优先适配普通单人主线和以撒。自动操作从角色可控时开始，不会替你操作主菜单、选择存档、删除续关、重开失败局或跳过片尾。多角色协同、特殊挑战、贪婪模式完整流程、镜世界和矿车等支线机关没有完整覆盖。模组道具、复杂弹幕、特殊蓄力组合与未知房型都可能让判断失误。不能保证无伤、每局通关或达到特定时间。

关闭时输入回调返回 `nil`。启用时只覆盖一号角色的移动、射击和局内资源操作。发行代码不传送玩家、不设置胜负、不生成道具、不直接改属性或伤害，也不调用控制台。判断出现 Lua 错误时自动释放控制并在游戏日志中写入错误。如果左上角没有状态，先检查目录层级、模组启用状态和 `Documents/My Games/Binding of Isaac Repentance/log.txt`。其他接管输入的 Mod 可能与本 Mod 冲突。

## 开发与验证

仓库内的 `isaac_speedrun_ai/` 是完整发行目录。其余目录用于安装、测试和记录。仅离线测试需要 Python 与带 Lua 5.3 模块的 `lupa`。在项目根目录执行以下 PowerShell 命令，路径按实际位置调整。

```powershell
$game = 'E:\SteamLibrary\steamapps\common\The Binding of Isaac Rebirth'
python -m pip install lupa
python tests/check.py "$game"
python tests/compare.py "$game" --start 1001 --count 96
python tests/compare.py "$game" --scenes patrol --start 1 --count 64
python tools/package.py
& .\tools\install.ps1 -GameDir $game
```

离线测试直接加载本机 `resources/scripts/enums.lua`。`tests/compare.py` 默认对比保留的 1.0 发行包和当前源码。可追加 `--csv 目录名` 保存逐场数据，或追加 `--scenes cover --start 64 --count 1 --trace` 查看单场轨迹。测试不启动游戏，也不读写存档。

输入转发依照 [MC_INPUT_ACTION 的参数和返回值](https://wofsauge.github.io/IsaacDocs/rep/enums/ModCallbacks.html#mc_input_action) 实现。地图合并使用 [RoomDescriptor.ListIndex](https://wofsauge.github.io/IsaacDocs/rep/RoomDescriptor.html) 和 [Level.GetRoomByIdx](https://wofsauge.github.io/IsaacDocs/rep/Level.html)，选项互斥判断使用 [EntityPickup.OptionsPickupIndex](https://wofsauge.github.io/IsaacDocs/rep/EntityPickup.html)。射击冷却、变速弹和激光旋转分别参考 [EntityPlayer](https://wofsauge.github.io/IsaacDocs/rep/EntityPlayer.html)、[EntityProjectile](https://wofsauge.github.io/IsaacDocs/rep/EntityProjectile.html) 和 [EntityLaser](https://wofsauge.github.io/IsaacDocs/rep/EntityLaser.html)。引擎接口以本机 1.7.9b 为准。
