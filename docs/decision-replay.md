# 原速记录与逐帧决策复查

这套工具用于判断 AI 在相同观测下做出的决定是否一致，以及改动能否改善受伤前的短段。一次实机尝试保留一个原始日志。与[原速整局基准](normal-127/README.md)、[攻击实验室](attack-lab.md)配合使用。

## 记录什么

原有 `BeforeLoss` 包含最近实体、选中的目标和操作。某些实战中的关键实体从来没有成为最近目标。有的片段开始时，AI 已经绕行很久，重新建立空白控制器会让第一帧选择不同方向。

可选的 [IR2 观察器](../tools/replay_capture.lua) 在进入 `Motion.combat`、`Motion.follow` 或 `Motion.hold` 前复制本帧感知、玩家速度与射击冷却、配装、地形和通行代价、目标、威胁及房间记忆。相同对象被多个列表使用时保留关联。另存当前可观测实体的位置、碰撞、父实体和 NPC 动作帧。感知只用于本次观测，不会替换控制器的实际输入。原决策函数只运行一次，返回后再记下用于验证的指令。

每次伤害请求写出当前房间内至多 60 个连续决策。每次换房、跳过决策帧、重新接管都会开始新窗口。没有可用输入时保留空记录。这里的事件还包括可能被护盾抵消的请求，掉血要看 `Health`。没有新的请求时不写大段记录。记录会增加计算和磁盘开销，日常模组包不含此观察器。

改进后的观察器另有 `IR2S` 停滞诊断。连续受阻达到 90 帧或战斗中未观察到进展达到 450 帧时，每次进房最多额外保存一个窗口。用 `verify --stalls` 和 `compare --stalls` 单独检查。这些提示不会触发退出、操纵角色或计入受击数。原速基线使用的早期观察器只采集伤害请求，不能事后补录停滞。

### 制作隔离副本

在项目根目录用本地 Python 执行。以下命令只生成测试目录，不会启动游戏或修改安装。指定新的空路径，切勿直接覆盖个人模组。实机实验先备份存档，在独立的本地只读新局中仅启用该副本，不加载训练时钟。实验前后核对备份，重开前保存上一份日志。

```powershell
$python = '.\.offline\venv\Scripts\python.exe'
& $python -B tools/combat_replay.py stage .offline/sample/IsaacNaturalTest --ai dist/IsaacSpeedrunAI-1.1.27.zip
```

测试副本仅修改模组目录名、自动接管和日志开关，加入观察器和两个记录入口。原始 ZIP 保持原样。指纹是原包中全部 Lua 文件的路径与内容摘要，沿用[基准工具](../tests/benchmark.py)的算法。保存原始日志时请使用 UTF-8，可以压缩为 `.log.gz`。只提取 `[Speedrun AI]` 行的旧采集脚本会遗漏 `[IR2]` 记录。

## 怎样看结果

### 先区分指令和位置

`verify` 检查能否重算控制器当时的指令。即使每帧指令完全相同，模拟器也可能在转向、贴墙或受外力时逐步偏离实机轨迹。以下命令使用已有 IR2 输入，不启动游戏。

```powershell
$python = '.\.offline\venv\Scripts\python.exe'
$log = '.offline/eval159/runs/r58_03/game.log.gz'
& $python -B tests/replay/motion_error.py $log
& $python -B tools/replay_eval.py $log --base dist/IsaacSpeedrunAI-1.1.58.zip --candidate dist/IsaacSpeedrunAI-1.1.59.zip --horizon 24 --measured-motion --out .offline/results/motion-check
```

- [位置校验](../tests/replay/motion_error.py)从每个可用起点读取玩家位置、速度和已记录的移动输入，用同一串输入分别推进 1、6、12、24 帧。只比较仍有实录位置的终点，不使用受伤回调推断玩家位置。输出默认模型和校准模型的中位数、90 分位数、误差超过 10 单位的窗口数。有任一输入帧的身体边缘离房间外接矩形内壁不超过 10 单位，窗口就归到 `edge`。相邻窗口复用观察，不能叠加成独立局数。
- `--measured-motion` 只改变离线重算的运动模型，两个控制器使用相同模型。它校准移速 0.8–1.3 的起步和反向刹车，并允许贴近外墙时保留平行方向的运动。未建模所有碰撞挤压或特殊道具。`rollout.json` 的 `measured_motion` 标明使用了哪个模型。普通回放和已有模拟基准默认仍按原模型计算。
- 新记录包含 NPC 的 `HasMortalDamage`。对于还活着但即将死亡的敌人，回放和实机都不再补算新前摇。旧记录没有这个字段时，环绕飞蝇已不可攻击且没有圆心的帧保留原观测。

### 核对原包与候选

```powershell
$log = '.offline/sample/game.log.gz'
& $python -B tools/combat_replay.py verify $log --json .offline/sample/verify.json
& $python -B tools/combat_replay.py verify $log --carry --json .offline/sample/carry.json
& $python -B tools/combat_replay.py compare $log --carry --ai isaac_speedrun_ai --json .offline/sample/changes.json
& $python -B tools/combat_replay.py extract $log .offline/sample/first.ir2.gz --events 1 --tail 24
& $python -B tools/replay_eval.py $log --candidate isaac_speedrun_ai --horizon 24 --out .offline/sample/rollout --view
```

1. **逐帧核对。** `verify` 对照原包，逐帧恢复实机的本帧输入和决策前记忆。比较移动、射击、动作、跟随与瞄准对象。导航和停留只比较对应函数输出的移动向量。误差容限为 0.000001。严格核对遇到分歧、空窗口、指纹不一致或缺块会返回非零。
2. **连续核对。** `--carry` 只在首帧恢复完整记忆，后续沿用控制器更新的追踪、瞄准和未命中状态。玩家位置、外部导航条件、实机环境仍逐帧提供。可发现只靠重置内部状态会掩盖的差异。
3. **候选差异。** `compare` 可以使用新策略，按首个分歧帧查看改动。重算阶段不提供实际受伤时刻和预期命令。遇到新的宿主视线查询，缺少真实返回值就停止该次核对。
4. **短段走位。** [replay_eval.py](../tools/replay_eval.py) 从给定起点开始让旧版和候选各自发出指令，用同一个[移动模拟](../tests/bench/movement.lua)推进玩家位置。记录后的敌人、攻击、部分感知和房间状态沿用原时间线。计分考虑已记录的敌人身体、弹体、地面残留，以及受击当帧能匹配的真实光束。没有明确几何形状、非战斗、无敌、过场或丢帧的事件单独标明。只有旧版重现了原来源的接触，且候选连其他已计入的危险也没接触，才标为消除。计分不能证明真实游戏中的伤害必然被避免。
5. **保存最小用例。** `extract` 以事件序号选片段，删除指针标记和其他日志内容，保留原事件号与本帧数据，输出单独的 `.ir2.gz`。片段没有完整开局、逐房及结局记录，不能混入整局统计。

双击 [Run-ReplayLab.cmd](../Run-ReplayLab.cmd) 可以直接核对自带的 [7 段实机记录](../tests/fixtures/decisions-mkyn.ir2.gz)，然后打开对照图。实体移动、攻击阶段和危险半径来自采集，射击机会按当前冷却与非零指令统计。模拟新位置不会反过来改变已记录的敌人路线、击退、受击冷却或掉落。对照过程中不重跑地图探索、购物和整局配装。单段结果应结合不同切入时刻和真实引擎测试判断。

## 整局和拟合

```powershell
$logs = @(Get-ChildItem -LiteralPath .offline/games -File -Filter '*.log.gz' | Sort-Object Name)
& $python -B tools/baseline.py $logs.FullName --development 20 --out .offline/report
& $python -B tools/train_chase.py --train $logs[0..14].FullName --validate $logs[15..19].FullName --out .offline/fit
```

按实际开局顺序传入同一版本的原速日志。整局报告输出 CSV、JSON 和可按结局筛选的 HTML。拟合示例需要至少 20 局。前 15 局拟合、接下来的 5 局筛选模型，另留 10 局做最后检查。拟合器按敌人的类型和变体，使用当前速度与指向玩家的单位向量预测 2、4、6、8、11、14、21 帧后的位移。每个种子的总权重相同，重叠窗口按实体、时刻和时距去重，缺帧、换实体和突跳会断开轨迹。

每个时距的训练至少覆盖 3 个种子和 80 对观测，筛选至少 2 个种子和 40 对观测。逐种子等权的位移均方根误差需降低至少 5%，且改善覆盖超过半数筛选种子。只有所有时距都满足条件时才导出实验参数。位移误差改善还需要用走位与清房对照检查。所有拟合在本地离线完成，不会自动更改游戏中的策略。
