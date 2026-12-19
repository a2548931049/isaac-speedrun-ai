# 用原版引擎做加速训练

[独立 Isaac Training 0.1.1](../dist/IsaacTraining-0.1.1.zip) · [1.1.39 对照训练场](../dist/IsaacArena-0.1.4-AI-1.1.39.zip) · [1.1.45 候选训练场](../dist/IsaacArena-0.1.4-AI-1.1.45.zip) · [历史测速](training-011-results.json)

## 开发默认流程

**获准实机后，批量采集和版本筛选默认用 7 倍档。** 先用已有实录做离线对照。要验证某种攻击时直接指定敌人，减少等待随机遇敌的时间。候选在专项有收益后再看随机局。用户指定的速度、数量和停止条件优先，已完成的批次不续跑。

| 目的 | 启用的模组 | 如何操作与核对 |
|---|---|---|
| 复现前摇、围堵、指定房间 | 只启用与待测版本匹配的 Isaac Arena | 已内置 AI 和 Isaac Training。隔离新局中核对配置，F2 开始，F3 停止。看 `[Arena] begin` 的 `ai` 和 `speed`，按 `round` 的 `frames` 与 `ms` 核对实速 |
| 随机新局初筛，观察前三层 | 待测 AI 和独立 Isaac Training，停用 Arena | 专用副本用下面的 `--rates 7`。手动操作普通包时 F7 开 AI，F10 预选 7 倍，F9 开加速。独立包默认关闭，初始档为 2 倍 |
| 复核碰撞边界、出手时机、异常退步 | 原场景 1 倍复测 | 训练场可设置 1 倍复查同一布置，仍按训练场记录 |
| 正式验收无伤进入第四层 | 只启用待测 AI，停用 Arena 和独立时钟 | 采用未参与调参的随机新局，按[阶段口径](../PROGRESS.md)单独汇报 |

### 在项目根目录准备副本

下列命令只写入新的本机测试目录，不安装模组、不启动游戏。自然局和训练场是两套互斥的配置。不要把整个批次目录一起装入游戏。实机用隔离新局，先做好[存档保护](../README.md#存档保护)，每次退出后恢复并核对原文件。

```powershell
$python = '.\.offline\venv\Scripts\python.exe'
$batch = Join-Path '.offline' ('training-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
& $python -B tools/training.py stage run (Join-Path $batch 'natural-7x') --rates 7
& $python -B tools/arena.py build --ai dist/IsaacSpeedrunAI-1.1.45.zip --stage 1 --room start --enemy 260.0.0x1 --rounds 10 --speed 7 --timeout 60 --track-npcs --zip (Join-Path $batch 'haunt-7x.zip')
```

- **随机局**用 `natural-7x` 下的两个模组。该命令复制当前工作区 AI，在副本中开启自动接管、决策日志和新局自动加速。`stage run` 省略 `--rates` 默认 1 倍。它不接受 `--ai`，做版本对照时要从各自已核对的源码快照准备，记录版本和指纹，避免两组都用了当前代码。
- **定点训练**的示例在第一层起始房单独生成 260.0。10 场是配置示例，按本轮授权调整。它用于提高遇敌频次，无法还原原局房型和装备。改用 261.0、267.0、68.0 或 `18.0x4` 时同步更换输出名。对照版只换 `--ai` 和输出名，保持其他条件相同。记录实际生成的敌人和被拒绝的场次。需要逐帧运动数据时才开 `--track-npcs`，该选项本身不提供完整攻击动画和预警触发记录。
- **后台批测**用专用测试副本从开局开启时钟。上轮 `.offline/four132` 的原速脚本会把 `[Training]` 当成错误，且提供的局数已经用完。加速批次使用新的目录和独立监控，保留原速脚本的隔离、退出和恢复检查。准备副本不会自动在首伤或第四层停止，需由当次监控执行已约定的停止条件。不得通过删除时钟日志让加速样本通过原速审计。

### 确认加速真的节约时间

1. 独立时钟自动启动后查 `[Training] begin speed=7 continued=false` 和 `[Training] rate=7 tick=0`。看 `stats` 及退出时的 `total`，检查 `extra` 是否有追加帧、有无 `[Training] error`。没有追加帧时先排查加载和配置。训练场使用自己的 `[Arena]` 日志。
2. 报告**目标档位、实测倍率、有效样本数、整批实际耗时**和首伤结果。实测倍率为 `1000 × frames / (30 × ms)`。另看每分钟有效样本数，包含重开、装载和布置的时间。旧版 [Z4Z8 ZMPP](no-hit/z4z8zmpp.json) 设为 7 倍，实测约 2.65 倍。地形、过场和日志开销会影响速度。若实测不稳或吞吐下降，两版同降到 6 倍比较，保留保护逻辑。
3. 每局或每批结束立即另存原始 `log.txt`，再开始下一次。按训练场、加速随机局和原速验收分表。首伤或进入第四层即停的记录归入阶段筛选，可用 [clean_four](../tools/baseline.py) 检查到层前伤害，另核对开局、接管连续性、生命支付和时钟。完整结局审计不接受普通提前中止的样本。完整加速自然局才用下方 `run_audit.py --training` 命令。

## 时钟状态

0.1.1 在每次追加更新前根据运动方向检查碰撞。墙边停下、沿墙移动和离开障碍时，如果整个移动范围可通行，就能继续加速。接近障碍、过场或举起道具时仍可能变慢。只要左下角还是 `Train ON` 就会自动重试，无需反复按 F9。

| 独立时钟提示 | 训练场提示 | 本批提前结束的原因 |
| --- | --- | --- |
| `grid` | 地形 | 预测范围碰到墙、障碍或房间边界 |
| `fast` | 移速 | 当前速度向量长度超过 18 |
| `hold` | 动作 | 举物、无法操作、玩家暂时不可用或死亡 |
| `budget` | 耗时 | 这一批更新已经达到时间预算 |

若 `Train OFF` 同时出现在游戏错误后，请先检查 `log.txt` 的 `[Training] error`。切档、暂停或开局时 `real ...` 表示实测窗口还没满。实测值是最近约两秒的平均，提示是最近一批更新的结果，两者时间范围不同。

## 比较自然局通关率与耗时

实战对照使用普通以撒、随机新局、相同加速设置、从第一层开始的自动接管和决策日志。使用下方的 `run` 副本，逐局保存原始游戏日志。只计自然生成的房间和敌人，训练场成绩另列。

```powershell
$games = (Get-ChildItem -LiteralPath .offline/natural -Filter '*.log' -File).FullName
python -B tools/run_audit.py --training $games --csv .offline/natural.csv --html .offline/natural.html
python -B tools/run_audit.py --training $games --json
```

命令逐局核对开局、AI 版本、种子、倍速、时钟汇总和结局。请将每次启动的原始日志单独保存。重复版本与种子、混用档位、续关、手动停用、记录错误和缺少结局都会报错。能由完整轨迹确认的卡局按超时计入失败。原有战斗、卡门判断之外，还会检查连续 180 游戏秒在未清空房间中无目标、无敌人、无输入且位置不变的等待。普通短暂停顿或缺帧不满足条件。

通关率的分母为通关、阵亡和确认超时的尝试总数。成功局时间只取通关记录。CSV 的 `seconds` 使用游戏结局计时器除以 30，超时留空。`wall_seconds` 使用训练时钟实测毫秒数除以 1,000，不含 Steam 启动时间。`actual` 是逻辑帧数与实耗的比值换算成的实际倍速。`leech_visits` 只计 55.2 出现在选中目标或最近危险的进房段。它可能漏掉未被采样的敌人。`leech_hits` 和 `orbit_hits` 分别按掉血时的 55.2 和 96.0 伤害来源统计。

要指定房间和敌人、逐场自动重置，请用[独立循环训练场](arena.md)。它已内置这里的时钟。下文适用于普通整局加速和时序校验。

[旧版 0.1.0](../dist/IsaacTraining-0.1.0.zip) · [源码](../IsaacTraining/main.lua) · [实机验证](../TEST_REPORT.md) · [初版逐档数据](training-results.json)

这是一份单独安装的 PC《忏悔》单人 Lua 模组。它只负责推进游戏和计时。怪物、弹体、碰撞、拾取和伤害交给游戏处理。AI 仍在每次可控制的 `MC_POST_UPDATE` 中调用 `Pilot:tick`。加速模组可以独立运行，不会开启 AI、替你重开、更新参数或训练模型。

**本机历史测速中，两个场景都通过的最高档为 7 倍，单测三怪追击最高通过 10 倍档。** 开启 AI 和详细日志后，7 倍档的 18 个弹幕窗口实测 6.545–6.938 倍。8 倍档有 4 个弹幕窗口低于目标九成。自然局 `LEVL WCKJ` 以 7 倍档独立通关第十层，游戏内 11 分 32 秒，实际约 4 分 36 秒。场景越常触发原速保护，整局速度越低。

固定按键下，1、3、7、8 倍的 150 帧角色位置、速度、射击时机、生命、无敌和金币一致。泪弹随机起点、弹高和自主战斗轨迹存在差异，两次原速重跑也有差异。加速适合采集与筛查，机制结论仅覆盖已比对字段和场景。

## 先跑一局

1. 退出游戏，按[存档保护](../README.md#存档保护)备份所有槽位、续关、选项和模组数据。测试用独立存档环境。普通启动时此模组不会隔离存档，局内消耗和进度仍由游戏正常处理。
2. 将 ZIP 解压到 `mods`。确认目录为 `mods/IsaacTraining/main.lua`，并列保留 `mods/isaac_speedrun_ai/main.lua`。在模组菜单单独启用两者。无需 REPENTOGON、调试控制台或外部加速软件。
3. 新开普通单人以撒局。先按 **F7** 确认左上角 `AI: ON`，再按 **F9**。首次从 2 倍开始。按 **F10** 循环选择档位，关闭时也可以预选。按 **F9** 恢复原速后再关闭 AI。两个开关互相独立。
4. 左下角 `Train ON` 后的数字为设置值，`real` 为最近一个约两秒窗口内实际收到的逻辑更新数除以实际秒数和 30。刚开始、暂停、切档后等待一个完整窗口。过门、靠墙或不可操作时可能明显低于设置值。
5. 正式成绩用原速、未调参种子验收。正常游玩可以只保留 AI。不要把加速测试成绩和自然原速局合并。

[配置](../IsaacTraining/training_config.lua)只在加载时读取。`startEnabled` 默认关闭，改成 `true` 仅在新局自动启用。续关保持原速，档位不会跨局保存。`speed` 为 1–60 的整数，1 表示原速。`steps` 设定快捷键档位，应按升序填写。`batchMs` 默认为 50 毫秒，一批更新超过这个时间就不再追加下一步。单次游戏更新仍可能更久。`logStats` 和 `showHud` 分别控制日志与显示。

## 训练与回归的分工

1. 用加速实机发现掉血、卡住和长时间无输出的房间，保留版本、起始条件、局种、房型、接管帧和实际耗时。需要详细事件时才开 [IsaacProbe](probe-workflow.md)，重新测量带探针的吞吐量。
2. 用[攻击实验室](attack-lab.md)回归有充分证据重建的短段，用[道具实验室](item-lab.md)验证估值。怪物会响应走位、随机道具联动或需要真实伤害结算时，回到实机测试。
3. 拟合仍用独立训练日志，按原始种子分组留出验证局。同一批窗口只衡量运行速度，不增加独立训练种子数。暂时保留六组瞄准系数。后续优先补真实威胁的多实体轨迹、可重复房间和失败片段的自动重置。

## 加速时保持什么

[回调文档](https://wofsauge.github.io/IsaacDocs/rep/enums/ModCallbacks.html#mc_post_update)给出的逻辑频率为每秒 30 次，玩家更新频率为每秒 60 次。训练模组在 AI 的普通更新回调之后追加步骤。每步先临时使用 [FLAG_INTERPOLATION_UPDATE](https://wofsauge.github.io/IsaacDocs/rep/enums/EntityFlag.html) 做一次玩家半帧，再清除标记并调用 [Game:Update()](https://wofsauge.github.io/IsaacDocs/rep/Game.html#update)。只有加速调度器防止自身递归，其他模组仍能收到嵌套回调。没有修改角色属性、伤害、射速、坐标或游戏计时。

- 普通玩家更新会重复结算射击。半帧修正通过射击时序和效果回调计数检查。手动更新仍可能与原版的完整一次更新不同，特别是依赖渲染或真实时间的逻辑。参见 [Entity:Update() 注意事项](https://wofsauge.github.io/IsaacDocs/rep/Entity.html#update)。
- 从当前位置到预测的下一半帧位置，按玩家半径检查扫过的矩形。每个轴只在前进一侧加余量，上限 2 个单位。宽度超过一个网格时补查中间格。只有已飞行且碰撞类别为仅碰墙的玩家能在坑和普通岩石上继续加速。其他障碍、速度长度大于 18、玩家死亡、举物、暂停、不可控或多人时保留原版处理。换房、换层、退出和切档会中止当前批次。Lua 步进报错会回到原速并写入 `[Training] error`。
- 测量使用 [Isaac.GetTime()](https://wofsauge.github.io/IsaacDocs/rep/Isaac.html#gettime) 的真实毫秒差。窗口日志 `[Training] stats` 给出档位、逻辑帧、耗时、实测倍速和外层批次数。窗口内的 `grid`、`fast`、`hold`、`cuts` 分别统计地形、速度、动作和时间预算导致的提前停止。结局或退出时 `[Training] total` 汇总从开局回调开始的实际耗时，包括中间停顿、原速区间和换房。为兼容旧记录，汇总中的 `grid` 仍合并地形和速度两类。`extra` 是嵌套更新数。游戏内耗时另看 AI 的 `Win` 或 `Game over` 记录。
- 实测只涵盖原版单人普通以撒。多角色、联机、改写更新或输入的其他模组、复杂蓄力和所有道具组合均未验证。接近墙角、道具交互和随机分支的失败片段应优先在 1 倍复核。

## 复现实机实验

在项目根目录运行以下命令。工具只在指定的新文件夹生成测试副本，已有目录会拒绝覆盖。不会启动 Steam、写入游戏安装或读写存档。每次只把一组副本装入隔离测试环境。不要把下列带实验脚本的副本用于日常游戏。

```powershell
python tools/package.py --training
python tools/training.py stage keys .offline/k1 --rates 1
python tools/training.py stage keys .offline/k7 --rates 7
python tools/training.py stage edges .offline/edges1 --rates 1
python tools/training.py stage edges .offline/edges7 --rates 7
python tools/training.py stage ai .offline/a1 --rates 1
python tools/training.py stage dodge .offline/d7 --rates 7
python tools/training.py stage chase .offline/speed-light --rates 1 8 14 15 16 17 18 20 24 30 40 50 60
python tools/training.py stage barrage .offline/speed-heavy --rates 1 6 7 8 9 10 8 7 6 6 7 8
python tools/training.py stage run .offline/run7 --rates 7
```

| 测试 | 输入与观察 |
| --- | --- |
| `edges` | 只启用训练副本。自动前往第四层 1.19，清除敌人和随机掉落，依次测试停墙、沿墙、岩石、贴岩滑行、坑边、斜切、转向、滑离、超高速和飞行。每段 48 帧，测试脚本会重设角色位置、速度并在最后一段授予飞行。对照位置、速度、冷却、生命和更新计数。脚本只用于隔离环境，不含在 ZIP 中 |
| `keys` | 只启用训练副本，关闭 AI 和其他输入模组。150 帧固定按键，向右走、停步、向左走并射击。起始房放入一枚金币和一只固定射手，第 30、48、99 帧在角色附近放入敌弹。逐帧记录生命、无敌、射击、位置、速度与实体 |
| `ai` | 开启 AI，三只固定初始位置和生成种子的敌人，观察 150 帧自主追击和射击 |
| `dodge` | 开启 AI，在缩壳怪附近每 28 帧加入 5 枚横穿弹，观察 150 帧动作和受击 |
| `chase`、`barrage` | 开启 AI 与决策日志。每 60 帧清理实验对象并摆回起点，加入两只追击怪和一只固定射手。弹幕组每 20 帧额外生成 8 枚横穿弹。玩家生命、AI 记忆和射击冷却不重置。房间为首层起始房，非自然遇敌分布 |
| `run` | 开启 AI、决策日志和指定档位，不加入布置房间的脚本。检查真实过门、拾取、换层和结局 |

测试副本按新局自动启动。先禁用无关模组，确保没有同名副本。使用隔离的本地空存档，Steam 启动选项 `--set-stage=1` 进入第一层，核实日志中本地存档模式和 `Setting PersistentGameData ReadOnly to True`。实机布置脚本仅适合这个起始环境。看到 `[ITEST] done complete` 时实测结束，**立即退出该局**。实验结束后加速回到 1 倍，AI 开关仍独立。自然局等待结局或手动停止。下次启动会覆盖 `log.txt`，先另存每份日志，再移除测试副本、恢复原设置和启动选项。

```powershell
python tools/training.py report .offline/k1.log .offline/k7.log
python tools/training.py report .offline/speed-light.log .offline/speed-heavy.log
python tools/training.py report .offline/run7.log
.\Run-OfflineTests.cmd all
```

每个逐帧场景至少提供一份同模式 1 倍日志。报告逐字段列出差异帧数和首个差异帧，位置及速度保留四位小数。实体列表按内容排序，不按内存指针比较。`projectile_xy` 排除敌弹高度，完整差异见 `projectile` 和 `all_entities`。只对照记录到的字段，不能证明隐藏状态或所有随机结果一致。

使用原始 `log.txt` 的本地副本。普通 `capture_run.py` 只保存 AI 和探针相关行，不包含训练计时器或场景记录。整局模式要求从第一帧接管、未续关、只设一次档位并有终局及总计记录。`game_timer` 是游戏的结局计数，`frames` 是收到的世界更新次数，`actual` 使用后者和真实耗时计算。普通中断、途中切档和未完成的实验请另行复盘。

扫档先预热 60 帧。每档每个窗口跑 `60 × 档位` 个逻辑帧，达标时约两秒。独立计时，不剔除慢帧和保护回退。每档至少三个窗口且每个窗口都在目标的 90%–110% 内才标为稳定。数量不够的档位也标为 `false`。工具还会检查 AI 连续接管、玩家更新为世界帧数的两倍、半帧与效果各一次、无缺帧、完成标记和重复日志。每轮只比较相同版本、日志选项及场景。自然整局用 `[Training] total` 和[整局审计](../tools/run_audit.py)另列。
