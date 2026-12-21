# Isaac Arena 循环训练场

[1.1.59 配套训练场](../dist/IsaacArena-0.1.4-AI-1.1.59.zip) · [八房实测](four-159/arena.md) · [1.1.58 对照训练场](../dist/IsaacArena-0.1.4-AI-1.1.58.zip) · [1.1.52 实机对照训练场](../dist/IsaacArena-0.1.4-AI-1.1.52.zip) · [五个首领房的逐场结果](four-153/live.md) · [最新离线复核](four-155/README.md)

**[指定敌人的批量测试默认用 7 倍档](training.md#开发默认流程)。** 上面三份 0.1.4 一体包都内置 Isaac Training 0.1.1，AI 版本见文件名。战斗开始半秒后，左下角显示本场到当前帧的平均实测倍率，不含重开和布置。出现“地形”“移速”“动作”或“耗时”表示最近一批更新提前停止，下一帧会自动重试。战斗结束或重置时恢复原速。只启用一份训练场，关闭独立 AI 和独立时钟。

[QXSL 墙角验证](four-140/README.md)的定点副本只指定 79.2。原局的 79.12 是子体，须核对是否自然生成。构建命令和文件校验不会验证实机生成、房间内的实际落点或掉血。

### 历史对照包

[1.1.45 训练场](../dist/IsaacArena-0.1.4-AI-1.1.45.zip) · [1.1.39 对照训练场](../dist/IsaacArena-0.1.4-AI-1.1.39.zip)

[原始 0.1.4 一体包](../dist/IsaacArena-0.1.4.zip) 内置 AI 1.1.18 和 Isaac Training 0.1.1。另见[时钟加速对照](training-011-results.json)。复测新版本时先核对包名及 `[Arena] begin` 的 `ai` 字段。

[0.1.2 搭配 AI 1.1.17](../dist/IsaacArena-0.1.2.zip) · [48 场冲刺实测](rush-results/index.html) · [掉血明细](rush-results/report.json)

0.1.2 在确认掉血时附带最近回调的伤害标记。开启 `trackNpcs` 时追加玩家速度 `vx,vy`、射击冷却 `delay`、剩余半心 `hp`、与 `data` 同序的 NPC 血量列表 `health`。原来的轨迹字段和拟合命令仍然可用。下方保留 0.1.1 对照包。

[0.1.1 搭配实战建议版 AI 1.1.15](../dist/IsaacArena-0.1.1-AI-1.1.15.zip) · [0.1.1 搭配候选 AI 1.1.16](../dist/IsaacArena-0.1.1.zip) · [三版实机对照](arena-comparison/index.html) · [逐场 CSV](arena-comparison/rounds.csv) · [初版 31 场战报](arena-results/index.html)

在游戏里选择一组敌人和布局，让 AI 连续打多场。清房、死亡和超时都会自动重开。训练场用于采集样本、定位受伤和比较策略。可在游戏外[拟合绕行蝇模型](#采集和训练绕行蝇模型)。打完不会自动修改 AI 权重。

## 开始第一批

**F2 会重新开局，当前单局与续关可能被覆盖。** 先退出游戏，按[存档保护说明](../README.md#存档保护)备份，使用独立测试环境。模组本身不会关闭 Steam 云同步或隔离存档。请勿在个人续关、日常游戏、挑战、联机或多人局里训练。

1. 解压 ZIP 到游戏的 `mods` 目录，确认有 `mods/IsaacArena/main.lua` 和 `mods/IsaacArena/speedrun_ai/pilot.lua`。仓库同名源码目录没有内置依赖，使用打好的 ZIP。
2. 只启用 **Isaac Arena**，停用单独的 Speedrun AI、Isaac Training、IsaacProbe 和其他会改输入或房间的模组。选择普通以撒，开一局新的单人普通主线。停在第一层起始房，左下角应显示“训练场 待机”。
3. 按 **F2**。默认进入第二层 `2a` 的普通房 `1.121`，每场 3 只 `10.0.0`，跑 10 场，设置 7 倍，单场最多 60 游戏秒。AI 和加速会自动开启，无需 F7、F9 或调试控制台。
4. 战斗时看左下角场次、本场受伤和计时。第三行显示累计清房、受伤、无伤率和平均清房时间。按 **F3** 立即停止，恢复原速并交还输入。停止后仍在当前房间，可能继续受伤。暂停时请先返回游戏。不要用独立加速模组的切档键干预训练。
5. 正常完成会重新回到干净的起始房，停止 AI 与加速，保留汇总。可再次按 F2。**下次启动游戏前**，双击 [Run-ArenaReport.cmd](../Run-ArenaReport.cmd) 导出战报，或另存游戏的原始 `log.txt`。训练后退出游戏，停用训练场并恢复个人配置。

## 改房间、怪物与数量

### 在游戏内改

若已启用游戏调试控制台，在待机或完成状态输入一行。关掉控制台，核对左下角设置，再按 F2。也可输入 `arena start` 开始，`arena stop` 中止。

```text
arena 2a 1.121 85x2,12x1 3 7 40
```

| 从左到右 | 示例 | 含义 |
| --- | --- | --- |
| 楼层 | `2a` | 使用游戏 `stage` 的楼层编号和版本后缀。1–6 可带 a/b/c/d，7–8 可带 a/b，9–12 可带 a。实际可用布局由本机游戏决定 |
| 房间 | `1.121` | 类型和布局编号。普通房用 `1.ID`，首领房用 `5.ID`，迷你首领房用 `6.ID`。用 `start` 选择该层起始房。布局编号不同于地图格编号 |
| 怪物 | `85x2,12x1` | 两只蜘蛛和一只固定射手。完整形式为 `Type.Variant.SubTypex数量`，省略的变体和子型均为 0。多种敌人用英文逗号连接，中间不加空格 |
| 场数 | `3` | 每批 1–10,000 场 |
| 倍速 | `7` | 1 为原速，最高设置 60。建议日常测试用 6–7 倍。靠墙、障碍和过场会降低实际速度 |
| 超时 | `40` | 每场最多 40 游戏秒，允许 1–1,800 秒。超时单列 |

以下三条分别用于原速复查、首领测试和多种怪物混战。每次选择其中一条。

```text
arena 2a 1.121 10x3 3 1 60
arena 1 5.4014 20.0.0x1 3 6 60
arena 1 start 96x4,10x2 3 7 23
```

### 使用配置文件

退出游戏，编辑安装目录的 [arena_settings.lua](../IsaacArena/arena_settings.lua)。`enemies` 里每行四个整数分别为类型、变体、子型和数量。

```lua
enemies = {
    {85, 0, 0, 2},
    {12, 0, 0, 1},
},
```

默认在靠近中心的可用格子放置玩家。用 `player = {80,280}` 指定绝对坐标。玩家和敌人必须位于可用地面。场中初始敌人合计最多 64 只，实际可放数量由空间决定。算法优先分散摆放，敌人中心与玩家起点至少相隔 100 个坐标单位，敌人中心之间至少 48。大型首领可能需要更多空间。只能使用本机能独立生成的敌人。依赖父体或特殊剧情的实体不适合作为独立起始敌人。

`seed` 是敌人生成种子基值。默认第 i 场第 j 只敌人使用 `seed + (i - 1) × 4099 + j - 1`。设置 `fixed = true` 后每场重复第一组生成种子。游戏仍会重新选择开局种子，泪弹散布、首领变体和怪物行为仍可能变化。控制台设置沿用配置里的种子策略，玩家位置恢复为自动选择。自动启动只用于隔离的新局测试副本。

### 精确复测卡局

`spawns` 默认是 `nil`。要复测某个走位，把每只敌人的起点按阵容顺序逐一写入。例如第四层 1.19 缩壳怪的设置如下。保留原有的其他字段。

```lua
stage = "4",
room = "1.19",
player = {238,266},
enemies = {{27,0,0,1}},
spawns = {{358,262}},
rounds = 3,
speed = 1,
timeout = 16,
seed = 210054,
```

重新用控制台指定阵容时，玩家和敌人都恢复自动选位。自定义坐标沿用空地和间距检查。游戏仍会在出现、碰撞或击退时调整实体位置。报告会显示实际部署坐标和构建时的 AI 版本。用 `--ai` 可以选择本机可信的 AI 发行 ZIP 做对照。每次自定义构建请用新的输出路径。

## 采集和训练绕行蝇模型

在隔离副本里开启 `trackNpcs = true` 或构建时加 `--track-npcs`。默认关闭，批量训练会产生较大的日志。下面两条构建命令固定 AI 和布局，用不同的生成种子和倍速分别采集训练集与验证集。

```powershell
$scene = '--stage 10a --room 1.437 --player 80,280 --enemy 55.2x3 --spawn 160,360 --spawn 360,200 --spawn 480,360 --timeout 40 --track-npcs --ai dist/IsaacSpeedrunAI-1.1.14.zip'.Split(' ')
python -B tools/arena.py build @scene --rounds 5 --speed 7 --seed 813411 --zip .offline/train.zip
python -B tools/arena.py build @scene --rounds 3 --speed 1 --seed 955013 --zip .offline/valid.zip
```

一次只安装一个训练场副本。每批按 F2 开始，整批结束后保存原始 `log.txt`，分别命名为 `.offline/train.log` 和 `.offline/valid.log`。仅有战报或 CSV 无法拟合。下一步运行以下命令。

```powershell
python -B tools/train_orbit.py .offline/train.log --validate .offline/valid.log --output .offline/orbit.lua
```

- `[Arena] track` 中 `i` 为本批场次，`t` 从部署帧 0 开始，`px,py` 为玩家坐标。`data` 中每只存活 NPC 占一组，用竖线分隔。各组依次记录类型与变体、生成编号、位置 X/Y、速度 X/Y、大小、关联编号、关系和碰撞类。`p` 表示父实体，`s` 表示生成者或无关联。不同帧之间按场次和实体编号关联。
- [训练脚本](../tools/train_orbit.py)只取 96.0 明确跟随 55.2 的连续记录。按两个方向合并拟合本体速度和相对位移对未来位置的贡献。遇到缺帧、跳变、换父体或编号歧义会切断这段历史。相同开局种子不能跨场重复计入。
- 七个预测时距都要在验证集上优于两个基准才会导出。基准分别使用绕行蝇和本体的报告速度作匀速预测。导出文件只写到指定路径。替换测试源码的 [orbit.lua](../isaac_speedrun_ai/speedrun_ai/orbit.lua) 后重建，先看固定短段和独立原速实机对照。该模型只参与避碰，普通泪弹六组瞄准参数保持原样。

## 统计与重置

- 每次用 `restart 0` 开新局，核对角色、楼层和房间布局，检查初始 6 个半心和无敌计数。清掉原房间 NPC、弹体、炸弹、激光和拾取物，保留网格、障碍与机关。按 [Game:Spawn](https://wofsauge.github.io/IsaacDocs/rep/Game.html#spawn) 布置指定阵容，再创建新的 `Pilot` 并开始测量。战斗中产生的召唤物和分裂体也要处理。
- 游戏可能在生成时替换首领子型。若实际类型、变体或子型与请求不符，整间房作废，按原场次重开。连续 10 次被替换会报错停止。房号不符、没有可用位置、非敌对对象、AI 或时钟异常也会停止。未开战的尝试不计入分母。具体原因见日志中的 `[Arena] reject` 或 `[Arena] error`。
- **受伤次数**按实际红心与魂心合计下降的逻辑帧计数。同帧掉两个半心计一次受伤，另记损失两个半心。原始伤害回调数为 `requests`。只触发回调而生命没下降不计伤。伤害来源取最近两帧内的回调，可能无法归因。同帧受伤并回复可能抵消，特殊角色与多生命机制未覆盖。
- **无伤率**为无伤清房场数除以全部结束场数。死亡或超时都进分母，即使超时前没有掉血。手动停止、布置失败以及缺少结束记录的批次不作为完整战报。
- **清房时间**从部署完成到游戏清场且没有存活敌方 NPC 的第一帧。再观察三帧，若敌人重新出现则继续计时。确认期间掉血仍计入本场。以每秒 30 个逻辑帧换算。死亡和超时记录各自用时，均值、中位数与第 95 百分位仅统计清房成功场次。没有清房时显示横线。
- **真实耗时**分成单场战斗和整批两种。整批包含重开、加载、布置重试和清场确认。报告不把设置倍速当作实际吞吐量。实战判定沿用原引擎，关键结论仍要用 1 倍和独立种子复核。见[已验证范围](training.md)。

## 保存和复盘

游戏 HUD 不依赖 Python。导出报告需要 Python 3.9 或更高版本。双击 [Run-ArenaReport.cmd](../Run-ArenaReport.cmd) 会读取本机文档目录下的 `My Games/Binding of Isaac Repentance/log.txt`，保存在 `.offline/results/arena-时间戳/` 并打开网页。也可将已经保存的日志拖到该脚本上。使用原始游戏日志，普通 `capture_run.py` 不收集训练场记录。

网页点击批次查看场次，可按掉血、无伤、死亡或超时筛选。`rounds.csv` 一场一行，`report.json` 含每次掉血的逻辑帧、损失和来源。导出时会核对实际阵容、场次顺序、掉血记录和最终统计。重复导入相同批次会报错。不同场景不能合并估算自然局胜率。

## 构建与批处理

[构建工具](../tools/arena.py)只在指定位置生成文件，不启动游戏，不修改活动安装或存档。做版本对照时用 `--ai` 指定冻结包，用 `--zip` 或 `--folder` 指定未占用的输出位置。省略 AI 参数会读取工作区。不要用不带参数的构建命令覆盖旧版对照包。

```powershell
python -B tools/arena.py build --ai dist/IsaacSpeedrunAI-1.1.45.zip --speed 7 --zip .offline/arena-145-7x.zip
python -B tools/arena.py build --ai dist/IsaacSpeedrunAI-1.1.45.zip --zip .offline/qxsl-145.zip --stage 2a --room 5.3321 --player 530,400 --enemy 79.2 --spawn 410,400 --rounds 1 --speed 7 --track-npcs
python -B tools/arena.py build --zip .offline/spiders.zip --stage 2a --room 1.121 --enemy 85x2 --enemy 12x1 --rounds 20 --speed 7 --timeout 40
python -B tools/arena.py build --folder .offline/repeat --stage 1 --room start --enemy 20x1 --fixed --seed 314159 --speed 1 --rounds 3 --auto-start
python -B tools/arena.py report .offline/one.log .offline/two.log --out .offline/results/arena-pair
.\Run-OfflineTests.cmd all
```

生成的文件夹中 `IsaacArena` 是可以安装的完整模组目录。`--auto-start` 只允许用于专门的文件夹副本。实测使用 Steam 启动参数 `--set-stage=1`、隔离的本地存档和持久数据只读模式。操作前后都检查了原文件。调试结束移除测试参数和自动启动副本。
