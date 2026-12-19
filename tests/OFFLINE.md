# 离线测试与逐场复盘

## 1.1.47 双首领与墙角脱身

[报告](../docs/four-146/README.md) · [交互对照](../docs/four-146/index.html)。先复现唯一新增接触。光束组包含 #1046 时预期回归门槛返回非零。

```powershell
$old = 'dist/IsaacSpeedrunAI-1.1.45.zip'
$new = 'dist/IsaacSpeedrunAI-1.1.47.zip'
.\Run-OfflineTests.cmd compare $old $new --scenes twins-pulse --start 1046 --count 1 --trace
.\Run-OfflineTests.cmd audit $old $new --scenes twins-60 --start 5881 --count 1024 --csv .offline/results/twins-147
.\Run-OfflineTests.cmd audit $old $new --scenes twins-entry twins-slide twins-pulse --start 685 --count 384 --csv .offline/results/pressure-147
.\.offline\venv\Scripts\python.exe -B tests/replay/escape.py .offline/results/escape-147
.\Run-OfflineTests.cmd all
```

三个压力变体分别将入场提前、反转贴墙顺序并改变惯性和残留时相、增加跟随子体的七帧模拟光束。四种场景均记录第 24、36、48 帧与第 60 帧累计结果，不能把不同帧长相加。contact 是首次接触帧，warningAt 是首次进入预警带，liveShots 包含首次接触当帧。

## 1.1.40–1.1.45 双首领、爆炸和侧移射击

[结果与反例](../docs/four-140/README.md) · [双首领模拟](bench/twins.lua) · [实录重算与交互图](replay/corner.py) · [追踪](bench/chain.lua) · [冲刺](bench/dash.lua)

```powershell
$old = 'dist/IsaacSpeedrunAI-1.1.39.zip'
$new = 'dist/IsaacSpeedrunAI-1.1.45.zip'
.\Run-OfflineTests.cmd all
.\.offline\venv\Scripts\python.exe -B tests/replay/corner.py .offline/results/corner-145
.\Run-OfflineTests.cmd audit $old $new --scenes twins twins-long --start 3833 --count 1024 --csv .offline/results/twins-145
.\Run-OfflineTests.cmd audit $old $new --scenes dash --start 4033 --count 1152 --csv .offline/results/dash-145
.\Run-OfflineTests.cmd audit $old $new --scenes chain push --start 8981 --count 1536 --csv .offline/results/mixed-145
.\Run-OfflineTests.cmd audit $old $new --suite lab --csv .offline/results/lab-145
```

- `twins` 是 24 帧的双首领夹击，`twins-long` 让相同起点继续跑到第 36 帧。前四例是 QXSL 同一近似起点的镜像。之后随机改变初速、追速、转向、残留间隔及预警带位置。body 和 trail 分别为身体、地面残留的最小间距减去双方半径。任一负值记一次接触。warning 为最靠近横向预警带时的同侧余量，单列，不推断光束已发射。两种时长不能合并为独立样本。第一个样本可用 `--start 1 --count 1 --trace` 检查。
- `chain` 保持原运动模型，新增 body 记录追踪炸弹与玩家的最小扫掠中心距，低于 26 视为重叠。first 和 second 是前两颗的爆炸余量。early 只对第二颗提前四帧测距，未让它提前消失。`push` 从一样的起点出发，重叠且正在接近时修正追踪炸弹的法向速度。两组都仍按三次预定爆炸最小中心距小于 90 计接触。实机推挤系数和爆炸半径未知。
- `dash` 另用与战斗套件相同的释放速度和侧移惯性估算泪弹交会，记录 hits。该统计不改变预设的敌人血量和轨迹，不判定击杀、击退、穿过火堆后的真实命中或爆炸伤害。finish 仍为终点中心距。三个专项的窗口长度和计分规则不同，均不纳入 4,006 对综合组。
- 双首领旧组按 #1–504、#505–1272、#1273–2040、#2041–2808、#2809–3832 分开。冲刺旧组按 #1–2880、#2881–4032 分开。追踪开发组为 #2305–8980。更改 `--start`、`--count` 和输出目录即可复算。中间版本的退步记录保留在报告内。

## 1.1.39 追踪炸弹与贴墙冲刺

[统计与限制](../docs/four-139/README.md) · [混合追踪](bench/chain.lua) · [冲刺](bench/dash.lua) · [实录与逐帧诊断](replay/yaen.py)

```powershell
$old = 'dist/IsaacSpeedrunAI-1.1.37.zip'
$new = 'dist/IsaacSpeedrunAI-1.1.39.zip'
.\Run-OfflineTests.cmd all
.\Run-OfflineTests.cmd audit $old $new --scenes chain --count 2304 --csv .offline/results/ctrl-chain-139
.\Run-OfflineTests.cmd audit $old $new --scenes chain --start 2305 --count 2580 --csv .offline/results/dev-chain-139
.\Run-OfflineTests.cmd audit $old $new --scenes chain --start 4885 --count 2048 --csv .offline/results/second-chain-139
.\Run-OfflineTests.cmd audit $old $new --scenes chain --start 6933 --count 2048 --csv .offline/results/fresh-chain-139
.\Run-OfflineTests.cmd audit $old $new --scenes dash --count 1728 --csv .offline/results/dev-dash-139
.\Run-OfflineTests.cmd audit $old $new --scenes dash --start 1729 --count 1152 --csv .offline/results/fresh-dash-139
.\Run-OfflineTests.cmd audit $old $new --scenes angel --count 192 --csv .offline/results/angel-139
.\Run-OfflineTests.cmd audit $old $new --scenes pincer --count 72 --csv .offline/results/pincer-139
.\Run-OfflineTests.cmd audit $old $new --scenes chest --count 768 --csv .offline/results/chest-139
.\Run-OfflineTests.cmd audit $old $new --suite lab --csv .offline/results/lab-139
.\.offline\venv\Scripts\python.exe -B tests/replay/yaen.py .offline/results/yaen-139
```

`chain` 的 gap 是三个预定爆炸时刻的最小中心距减去 90，负值才记接触，clear 要求拿到拾取物。换成 1.1.35 对照时用相同起点和新输出目录。复查 1.1.38 时保留 #5197 和 dash #732 的失败，比较旧组时不要误把这些编号当作未用起点。诊断脚本从四个固定包生成 cases.csv、3222.csv 和 distances.csv。轨迹记录每帧移动后的坐标和该帧输入。

`dash` 的 gap 是身体和火堆相对扫掠的最小余量。finish 仅为观察结束时与 55.1 的中心距，不按爆炸命中计分。clear 表示走完窗口，shots 只统计能出手的次数。#1–576 是第一轮开发，#577–1728 首次用于 1.1.38，#1729–2880 首次用于 1.1.39。两项专项都在综合组之外，综合组含单追踪 hunter 144 例。

## 1.1.37 天使房与连锁爆炸

[实录、边界和退步](../docs/four-137/README.md) · [天使房场景](bench/angel.lua) · [爆炸与惯性场景](bench/chain.lua)

```powershell
$old = 'dist/IsaacSpeedrunAI-1.1.35.zip'
$new = 'dist/IsaacSpeedrunAI-1.1.37.zip'
.\Run-OfflineTests.cmd all
.\Run-OfflineTests.cmd audit $old $new --scenes angel --count 192 --csv .offline/results/angel-137
.\Run-OfflineTests.cmd audit $old $new --scenes chain --count 2304 --csv .offline/results/chain-137
.\Run-OfflineTests.cmd audit $old $new --scenes chain --start 2305 --count 420 --csv .offline/results/kick-137
.\Run-OfflineTests.cmd audit $old $new --scenes chain --start 2725 --count 864 --csv .offline/results/hard-137
.\Run-OfflineTests.cmd audit $old $new --scenes pincer --count 72 --csv .offline/results/pincer-137
.\Run-OfflineTests.cmd audit $old $new --scenes chest --count 768 --csv .offline/results/chest-137
.\Run-OfflineTests.cmd audit $old $new --suite lab --jobs 6 --csv .offline/results/lab-137
```

两组迎面高速接近的 chain 命令会因新增接触返回非零，保留失败记录。#1–648 是定参组合，#649–2304 改变初始位置、移动速度、推力和时间，#2305 起为迎面接近混合追踪。场景按预定时间独立评分，90 是模拟距离。angel 在无钥匙时要求正常离开，有钥匙时要求只开一个锁并触碰道具。两组都不纳入 4,006 对综合分母。`all` 还核对 YAEN 的首伤与最后一次受伤片段。

## 1.1.35 的提前释放与墙角爆炸

[结果和退步](../docs/four-135/README.md)分开列出开发组和冻结后的新起点。以下命令只需要本地缓存和固定包。先跑 `all`，其中包含 7 个提前释放反例、#1256、延迟冲撞、移动爆炸源的启用条件以及 L197 的全程间距检查。

```powershell
$python = '.\.offline\venv\Scripts\python.exe'
$old = 'dist/IsaacSpeedrunAI-1.1.34.zip'
$new = 'dist/IsaacSpeedrunAI-1.1.35.zip'
.\Run-OfflineTests.cmd all
.\Run-OfflineTests.cmd audit $old $new --scenes windup --count 3456 --jobs 5 --gate regressions --csv .offline/results/windup-135
.\Run-OfflineTests.cmd audit $old $new --scenes windup --start 3457 --count 3456 --jobs 5 --gate regressions --csv .offline/results/extra-135
& $python -B tests/replay/early_compare.py .offline/results/early-135
& $python -B tests/replay/burst_compare.py $old $new --start 1 --count 300 --jobs 3 --out .offline/results/burst-dev-135
& $python -B tests/replay/burst_compare.py $old $new --start 301 --count 1200 --jobs 3 --out .offline/results/burst-check-135
.\Run-OfflineTests.cmd audit $old $new --scenes steering --count 576 --jobs 5 --gate regressions --csv .offline/results/steering-135
.\Run-OfflineTests.cmd audit $old $new --scenes crowd --count 504 --jobs 5 --gate regressions --csv .offline/results/crowd-135
.\Run-OfflineTests.cmd audit $old $new --suite lab --jobs 5 --gate regressions --csv .offline/results/lab-135
foreach ($file in Get-ChildItem tests/attacks/*.json) {
    .\Run-OfflineTests.cmd attacks $old $new --pack $file.FullName --jobs 6 --gate regressions --out ".offline/results/attack-135-$($file.BaseName)"
}
```

[提前释放压力测试](replay/early_compare.py)固定 432 个起点，分别提前 4、5、6、7 帧。只有场景知道实际释放时间。每组使用同样的起点，不能把四组当作独立样本相加。

[墙角对照](replay/burst_compare.py)输出旧实录 `l197.csv`、[追击模拟](bench/burst.lua)的 `burst.csv` 和分组统计 `summary.csv`。每段 36 帧，模式 0 限制每帧转角，模式 1 带惯性跟随，模式 2 直行受墙阻挡。检查任一时刻中心距低于 40、60、75、93 的窗口数，以及进入 93 内的帧数。未观测到实际爆炸半径，这些结果不进入伤害计数。两个诊断脚本只生成对照数据，需同时检查新增退步。

## 1.1.34 的延迟冲撞与墙角退路

[结果与评分边界](../docs/four-134/README.md)。以下命令在根目录运行，不启动游戏。最后一条重建 `windup.csv`、`timing.csv` 和 `exits.csv`，默认保存在 `.offline/results/windows-134/`。两段墙角实录按各自的原包复核，时机实验和改道实验用 1.1.34 固定包。改道时敌人仍沿原轨迹运动。

```powershell
$old = 'dist/IsaacSpeedrunAI-1.1.33.zip'
$new = 'dist/IsaacSpeedrunAI-1.1.34.zip'
.\Run-OfflineTests.cmd all
.\Run-OfflineTests.cmd audit $old $new --scenes windup --count 3456 --jobs 6 --gate regressions --csv .offline/results/windup-134
.\Run-OfflineTests.cmd audit $old $new --scenes steering --count 576 --jobs 6 --gate regressions --csv .offline/results/steering-134
.\Run-OfflineTests.cmd audit $old $new --scenes crowd --count 504 --jobs 6 --gate regressions --csv .offline/results/crowd-134
.\Run-OfflineTests.cmd audit $old $new --suite lab --jobs 6 --gate regressions --csv .offline/results/lab-134
.\.offline\venv\Scripts\python.exe -B tests/replay/windows.py
```

## 攻击前摇与多敌人围堵

1.1.32 增加了两组可单独运行的测试，保留原有综合组的编号和分母。下方所有命令只运行本机 Lua 和 Python。短段的 `clear` 表示走完观察窗口，主要看两版的 `damage`、`gap`、`contact` 和 `shots`。出手机会不等于造成伤害。

```powershell
$old = 'dist/IsaacSpeedrunAI-1.1.31.zip'
$new = 'dist/IsaacSpeedrunAI-1.1.32.zip'
.\Run-OfflineTests.cmd compare $old $new --scenes windup --count 432 --gate regressions --csv .offline/results/windup-132
.\Run-OfflineTests.cmd compare $old $new --scenes crowd --count 216 --gate regressions --csv .offline/results/crowd-132
.\Run-OfflineTests.cmd compare $old $new --scenes crowd --start 217 --count 288 --gate regressions --csv .offline/results/extra-132
.\Run-OfflineTests.cmd compare $old $new --scenes steering --count 576 --gate regressions --csv .offline/results/steering-132
$reserve = 'dist/IsaacSpeedrunAI-1.1.33.zip'
.\Run-OfflineTests.cmd compare $new $reserve --scenes windup --count 2160 --gate regressions --csv .offline/results/windup-133
```

- [windup](bench/windup.lua) 的 1–432 组合三种攻击、三档移速、四个方向、两种起始侧向速度、提前两帧至推迟两帧的三种释放时机，以及开局锁定或释放时重新瞄准。433 起另行生成起始位置、角度、速度、瞄准误差、释放时机和散布距离。模拟角色根据当帧动画行动。场景预设了冲撞和地面散布方式，只衡量简化条件下的反应，不能推断真实首领的每一轮攻击都符合模型。最后一条命令会因 #923 和 #1049 新增接触返回非零，保留这两项退步。要检查 1.1.33 定案后的 864 个额外起点，换成 `--start 1297 --count 864` 并指定单独的输出目录。
- [crowd](bench/steering.lua) 的 1–216 取自同一次实机围堵的三个位置，组合移速、镜像、追速和最大转角。217 起按固定编号生成另外的房内站位和追击参数。追兵每帧按当前玩家坐标调整方向。36 帧内不模拟击杀、推挤或反弹，实体接触用相对运动线段判定。两种场景均可加 `--start <编号> --count 1 --trace` 单例复查。
- [实录对照](../docs/four-132/replay/index.html)使用 36 帧窗口。[测试片段](fixtures)中的 PMM2、HDAA、2V36 只做开发回归。黄色地面效果 1000.24 仅在记录有明确坐标和半径且伤害标志为 16 时按现有地面效果规则计分。预警代价从不参与接触计分。
- [横向移动发射者](bench/column.lua)用两个方向、三档玩家移速、三档发射者移速、四个起始偏移、三个观察截止帧和两种起始惯性组成 432 个窗口。仅测最后一个可见发射位置与玩家更新后位置的横向间距，不假定射线半径或生效时间。镜像和独立的 1YKY 实录检查在 [test_recorded.py](replay/test_recorded.py) 中，`all` 会自动运行。结果见[间距对照](../docs/four-132/column.csv)。

## 进第四层前的走位

[首伤前 24 帧](../docs/four-130/first-hit/index.html)用 1.1.27 采集的状态分别运行 1.1.28 和 1.1.30。自带的 `decisions-kdd4.ir2.gz`、`decisions-bg11.ir2.gz` 和 `decisions-mkyn.ir2.gz` 都是开发片段。`all` 在 24 帧窗口检查三局首伤，在 36 帧窗口检查 KDD4 第 6 次受伤前的出口。只测局部走位，改动会影响敌人的实际路线。

[steering](bench/steering.lua) 每帧根据玩家当前位置更新追兵朝向，用相对运动线段检查身体接触。玩家速度 0.8、1.0、1.25，追兵速度 4、6、8，每帧最大转角 0.08 或 0.20 弧度，组合单双追兵、靠墙和开阔起点、两种初速度及四个接近角，共 576 个编号。检查 36 帧内有无接触，不模拟击退、击杀和单位间推挤。`clear` 只代表窗口走完，请看 `damage`、`gap`、`contact` 和逐例新增受伤。这个专项单独运行，既有 4,006 场综合回归的分母不变。

```powershell
$before = 'dist/IsaacSpeedrunAI-1.1.28.zip'
$after = 'dist/IsaacSpeedrunAI-1.1.30.zip'
.\Run-OfflineTests.cmd compare $before $after --scenes steering --count 576 --gate regressions --csv .offline/results/turns-130
.\Run-OfflineTests.cmd compare $before $after --scenes pursuit swarm --start 730001 --count 160 --gate regressions --csv .offline/results/chase-130
```

## 清房后绕地刺拾取

在 [detour](bench/escape.lua) 中，角色绕过地刺，同时避开最后一枚弹体去捡钥匙。取自 `09VY X9LC` 的四个实测起点分别组合两轴镜像、四种移速和三种弹体偏移，共 192 个窗口。只模拟这枚来弹和目标附近的地刺，路径与输入随位置重新计算。计分独立检查角色中心是否进入地刺格、与弹体的相对运动线段是否相交，以及能否在 90 帧内到达拾取物。多个变体共享原始遭遇，不能当作独立随机局。

```powershell
.\Run-OfflineTests.cmd compare dist/IsaacSpeedrunAI-1.1.30.zip dist/IsaacSpeedrunAI-1.1.31.zip --scenes detour --count 192 --gate regressions --csv .offline/results/detour-131
```

## 从原速实机片段复查控制器

`all` 会用当前源码构建临时训练场，在模拟的控制台和输入回调中检查 27.0、221.0 的闭壳行为。要比较 1.1.27 与 1.1.28 的固定包，运行 `.\.offline\venv\Scripts\python.exe -B tests/arena/check_shells.py`。加 `--kits .offline/new-room-kits` 会保留关闭自动启动的手动包及检查表，目录须为空。[房间、证据边界和实机验证顺序](../docs/normal-127/arena.md)。

双击 [Run-ReplayLab.cmd](../Run-ReplayLab.cmd) 可先核对 1.1.27 前一帧保留的内部状态，再查看同一起点下的两版走位。自带的 [MKYN S1SZ 测试片段](fixtures/decisions-mkyn.ir2.gz) 有 7 个不同的受伤事件，各保留最后 36 个连续决策，均来自同一个开发种子。运行时不启动游戏。传参时只写报告，不打开窗口。

```powershell
$python = '.\.offline\venv\Scripts\python.exe'
$sample = 'tests/fixtures/decisions-mkyn.ir2.gz'
& $python -B tools/combat_replay.py verify $sample
& $python -B tools/combat_replay.py verify $sample --carry
.\Run-ReplayLab.cmd $sample --horizon 24
```

前两条命令检查同版本移动、射击、动作和目标，最后一条模拟玩家按新指令移动，报告在 `.offline/results/replay/index.html`。另可用 `--horizon 12` 或 `--horizon 36` 看起点的影响。更换起点、镜像或复用同一日志不能增加独立局数。额外的记录方式、整局原速统计和移动模型拟合见[逐帧决策复查](../docs/decision-replay.md)。

在项目根目录使用 PowerShell。全程使用本机的 Python、Lua 5.3 和枚举缓存。工具不会启动游戏、操作存档或安装 Mod。换机时见 [缓存重建步骤](../HANDOFF.md#换电脑或重建缓存)。

`all` 包含 [Isaac Arena 测试](arena/test_arena.py)，覆盖 [Lua 循环状态](arena/smoke.lua)、F2 与 F3、阵容配置、受伤与超时、批次校验及报告导出。离线自测只使用模拟房间。实际选房和重开见[训练场说明](../docs/arena.md)。

`all` 也会运行 [Isaac Training 的 Lua 自测](training/smoke.lua)和[日志工具测试](training/test_report.py)，检查加速开关、半帧、回调重入、碰墙保护、异常恢复和计数校验。离线环境不测游戏倍速。实机对照和测试副本的生成方式见[加速训练说明](../docs/training.md)。

时钟回归还会检查贴墙平移、远离墙面、批次内转向、飞行判定、较大角色跨多格的检测和移速超限。实际运行 [edges](training/edges.lua) 需使用隔离的新局。用 `python -B tools/training.py report` 同时提供原速、旧时钟和新时钟的原始日志，检查每个 `differences`。缺帧、插值次数不对或测试中途举物会报错。

## 日常改动

### 原速局的两类停滞

```powershell
$old = 'dist/IsaacSpeedrunAI-1.1.27.zip'
.\Run-OfflineTests.cmd audit $old isaac_speedrun_ai --scenes gush --count 48 --gate strict --csv .offline/results/gush
.\Run-OfflineTests.cmd audit $old isaac_speedrun_ai --scenes worm --count 36 --gate strict --csv .offline/results/worm
```

[gush](bench/gush.lua) 从 `KDD4 X9EG` 第五层 1.1298 的贴墙位置起步，保留实测格子和两个静止目标，变换入口、移速和黑色黏液覆盖。局内只记录了最近的地面效果，模拟用固定位置和阻力近似其他区域。通过要求用泪弹实际清掉两个目标。Gush 的黑色黏液会减速，场上有 Tar Boy 时它还可以借黏液发起攻击。[机制说明](https://bindingofisaacrebirth.wiki.gg/wiki/Boil)

[worm](bench/worm.lua) 从 `MDCS 4Y7R` 第八层 1.187 的缩壳敌人附近起步，组合站位、移速和射击间隔。只有模拟命中闭合的壳后才开始 40 帧的可攻击期，第一发不计伤害。真实开壳持续时间和反击弹幕未建模。[Cod Worm 的触发条件](https://bindingofisaacrebirth.wiki.gg/wiki/Enemy)与普通 Host 不同。两组均为独立的清房测试，不加入原有的 4,006 个用例。

高速冲刺专项和地刺落脚点回归单列，保留原综合基准数量。地刺组以 `2BZB RRR9` 的 1.703 和实测 60 帧同步相位为基础，组合 4 个入口、4 档移速、12 个初始相位。清房要求两个踏板都触发。

```powershell
$old = 'dist/IsaacSpeedrunAI-1.1.15.zip'
.\Run-OfflineTests.cmd attacks $old isaac_speedrun_ai --pack tests/attacks/rush.json --out .offline/results/rush
.\Run-OfflineTests.cmd audit $old isaac_speedrun_ai --scenes islands --count 192 --gate strict
```

缩壳怪的墙角视线用 `.\Run-OfflineTests.cmd audit dist/IsaacSpeedrunAI-1.1.14.zip isaac_speedrun_ai --scenes host-edge --count 32 --gate strict`。按两轴镜像、四档移速和两个起点检验诱敌与实际命中。这里把实测通道的可见边界作为场景条件，开壳时长和击中判定采用简化模拟。旧 `shell` 仍在原组。绕行蝇的 144 对短段另用 `.\Run-OfflineTests.cmd attacks --pack tests/attacks/orbit.json --out .offline/results/orbit`。

特异攻击优先用[攻击实验室](../docs/attack-lab.md)。`.\Run-OfflineTests.cmd attacks --quick` 只跑 14 个原起点，去掉 `--quick` 扫描 342 对。它的整批报告自带轨迹、首触和改向复查。上述用例独立于 `audit --suite lab`，只评估短段接触风险。

1. 双击 [Run-OfflineAudit.cmd](../Run-OfflineAudit.cmd)，或运行 `.\Run-OfflineTests.cmd audit`。打开 `.offline/results/smoke/index.html`，按场景或移速看退步。两份代码的 Lua 指纹一致时，只能验证结果是否可重复。
2. 在报告的“逐场复现”里点“复制命令”，粘贴到项目 PowerShell。单场轨迹保存在 `.offline/results/trace/index.html`。拖动进度可看两版的位置、目标和首次分歧。数字是用例序号。
3. 修改后用 `--rerun` 快速重测上一批未通过、受击、回退或变慢达到门槛的用例。再跑原组，避免漏掉新退步。交付前跑 `all` 和 `audit --suite full`。改变地图规划时另跑 `routes`、`cycle` 和 `explore`。

```powershell
.\Run-OfflineTests.cmd quick
.\Run-OfflineTests.cmd audit
.\Run-OfflineTests.cmd audit --scenes spikes-back --start 13 --count 1 --trace
.\Run-OfflineTests.cmd audit --scenes budget --start 2 --count 1 --trace
.\Run-OfflineTests.cmd audit --rerun .offline/results/smoke/report.json
.\Run-OfflineTests.cmd audit --suite routes --gate strict
.\Run-OfflineTests.cmd audit --suite cycle --gate strict
.\Run-OfflineTests.cmd audit --suite explore --gate strict
.\Run-OfflineTests.cmd audit --suite full
.\Run-OfflineTests.cmd all
```

| 命令或 `audit --suite` 参数 | 覆盖范围 |
| --- | --- |
| `quick`、`all`、`tools` | 228 项快测、全量回归、只跑主项目工具自检。全量包含 AI 的 Lua 断言和 Python 检查、IsaacProbe 的脚本测试与 Lua 模拟 |
| `items` | 1.1.12 对工作区批量比较道具。加 `--logs .offline/runs/full` 导入历史属性和新版决策，`--item 397` 只看牵引光束。[输入、运行及报告](../docs/item-lab.md) |
| `audit --suite lab` | 默认比较 1.1.12 和工作区。4,006 场包含原有 3,550 场和新增的 456 段追踪、跳跃、撤离、清障和爆炸。用 `.\Run-ItemLab.cmd audit` 一次做估值和回归 |
| `audit --suite escape` | 按顺序测试 `cohort` 48、`evac` 96、`chase` 72、`blocked` 96、`arc` 96、`fuse` 48 段。单跑时显式传入两版路径，避免使用 1.1.0 默认基线。老的 `hunter` 144 段仍在 `full` 内 |
| `audit --suite loadouts` | 480 场。96 次选择、96 场配装战斗、64 次惯性拾取、144 次先购物再战斗、32 次结局宝箱、48 段金星魅惑 |
| `audit --scenes sky --count 48` | 光柱预警敏感性测试。命中帧由模拟器设定，重点看无伤和接触帧 |
| `transitions` | 100 项入口、地刺、持续弹幕和结局宝箱回归，含 16 项需要先打掉通道中间的大便再穿过两排定时刺的模拟 |
| `smoke` | 17 场重点用例，含低速追踪、多波弹幕 1002、追兵 1017 和两个寻路问题 |
| `routes` | 16 个入口、正反各 48 个错峰地刺、24 个资源绕路、64 个移动刺块 |
| `cycle` | 960 场，四档移速 × 120 个起步时刻 × 两个方向，适用于原样本周期 |
| `explore` | 472 场探索测试，独立于原来的综合组。包括 296 场地刺变体、56 组加钥匙对照、48 场三通道计时和 72 场配装对照 |
| `bosses` | 312 个短段。双子追击 132 场、二代肉山激光 48 场、跳跃落地 36 场，另有 `GZA0 BMWS` 的双子转向 96 场 |
| `windows` | 252 个攻击时机用例，含眼球激光 144 场、落地后恢复命中 72 场、长跳召唤接触 36 场。详见[结合方案](../docs/probe-workflow.md) |
| `mechanics` | 370 场。大爆眼 54 段、滚动怪 24 间、石块间固定射手 24 间、首领冲刺 36 段、持续弹幕出门 232 场。独立于 `full`，可用 `--scenes bloat`、`guts`、`alcove`、`charge` 或 `curtain` 分别复测 |
| `--scenes reinforcements --count 36` | 1.1.3 新增的长跳召唤接触测试。需单独运行，未并入 `bosses` 和 `full` |
| `full` | 1,208 场，包含 routes、144 个追踪场景及 9 组战斗和残弹场景，各 96 场（1001–1096）。不含其余起步时刻 |
| `holdout` | 216 场预留验证，9 组各 24 场（2001–2024）。避免用这些序号反复调参 |

### 机制对照

```powershell
.\Run-OfflineTests.cmd audit dist/IsaacSpeedrunAI-1.1.4.zip dist/IsaacSpeedrunAI-1.1.8.zip --suite mechanics --gate strict
```

[模拟](bench/mechanics.lua)直接调用两版控制器。大爆眼每组三档移速、两侧起点和三档初始惯性。前两组各观察 27 帧，激光从第 11 帧起检查。跳落组观察 34 帧，第 29 帧检查接触，次帧检查扩大的水坑。每段最多计一次碰撞。首领始终存活，发射机会、首领击杀耗时和整局无伤率分开看。

滚动怪使用 `FSVV 37PN` 测试房记录的半圈坐标，另一半旋转 180 度，按四个敌人、两个入口、六种起始相位及两套伤害和射击间隔测试。控制器只接收当帧的 NPC 观测。模拟按普通单发泪弹、简化石头碰撞与固定巡回轨道判定，未还原道具组合或受击偏航。双方逐场 CSV 的 `peakDry` 为最长未命中帧数，超时上限 1,300 帧。

`alcove` 在 `1.347` 中间两只射手都存活的状态起步，改变朝向、位置、移速和出弹相位，570 帧超时。`charge` 将一次实测的向下冲刺绕房间中心旋转到四个方向，组合三档移速与三种横向惯性，16 帧内检查接触。被模拟的动作、控制台观测和自然局的差异见[机制复盘](../docs/mechanics-115.md)。

## 主动寻找反例

在项目根目录运行下列命令。每个编号固定一份输入，单独运行、并行或重跑都使用同一份变换。编号不对应游戏种子。

```powershell
.\Run-OfflineTests.cmd audit --suite explore --gate strict
.\Run-OfflineTests.cmd compare --scenes spike-lab --start 177 --count 1 --trace
.\Run-OfflineTests.cmd audit --scenes key-lab --start 1 --count 1 --trace
.\Run-OfflineTests.cmd audit --scenes lanes --count 48 --slow 1
.\Run-OfflineTests.cmd audit --scenes gear --count 72
```

| 场景与编号 | 输入与判据 |
| --- | --- |
| `spike-lab` 1–136 | 同一房间移速 0.65 至 2.00，步长 0.01 |
| 137–168 | 原图、水平、垂直和双轴翻转。地形、地刺相位与门位置一起变换，再分别交换起终点 |
| 169–232 | 用编号生成可复现的伪随机选择，每图只增减一块岩石。报告的 `mutation` 含原图格号 |
| 233–296 | 改动安全时长、抬起时长、起步相位和角色半径。接触距离随半径变化，计时参数只给模拟器 |
| `key-lab` 1–56 | 每个版本单独跑相同房间的 0→1 或 1→2 把钥匙。原本可过、加钥匙后失败记为 `keyViolation`。控制组结果见 `referenceClear`，轨迹只画加钥匙后的尝试 |
| `lanes` 1–48 | 三条平行通道错开 40 帧。记录通过位置 `lane`、等待帧 `wait`、通行总帧和首次碰刺 |
| `gear` 1–72 | 每三个编号在相同追兵或混战布置下依次使用基础属性、7 帧攻击间隔、7 点伤害。只模拟普通泪弹与属性差异 |

### 复查实机首领战

1.1.3 的长跳召唤用例取自提速首测的第 12023–12056 帧。接触点取死亡弹幕附近的估计位置。每场只测 34 帧，须另测随后是否能恢复输出。瞄准参数的本地复现流程见[怪物训练方案](../docs/monster-training.md)。

```powershell
.\Run-OfflineTests.cmd audit dist/IsaacSpeedrunAI-1.1.2.zip dist/IsaacSpeedrunAI-1.1.3.zip --scenes reinforcements --count 36 --gate strict
```

以下三组沿用 1.1.2 时的短段编号。

```powershell
.\Run-OfflineTests.cmd audit dist/IsaacSpeedrunAI-1.1.1.zip dist/IsaacSpeedrunAI-1.1.2.zip --suite bosses --gate strict
.\Run-OfflineTests.cmd compare dist/IsaacSpeedrunAI-1.1.1.zip isaac_speedrun_ai --scenes gemini --start 47 --count 1 --trace
.\Run-OfflineTests.cmd compare dist/IsaacSpeedrunAI-1.1.1.zip isaac_speedrun_ai --scenes monstro2 --start 21 --count 1 --trace
.\Run-OfflineTests.cmd compare dist/IsaacSpeedrunAI-1.1.1.zip isaac_speedrun_ai --scenes landing --start 17 --count 1 --trace
```

这三组只测短时间内有没有接触危险。运行到固定时限即通过，重点看无伤，严格门槛会拦截受击。发射数只记录模拟出手，不计算命中和击杀。原始局存档与完整日志均不需要。见 [短段模拟](bench/cgwc.lua)。

- `gemini` 从贴墙位置出发，使用样本位移计算每段速度，追击方向随模拟位置更新。改变镜像、冷却和敌人体积。
- `monstro2` 取两组起点，13 或 17 帧后出现持续 32 帧的横向光束，改变镜像和移速。按光束出现时角色已经占据的位置判断首次接触。
- `landing` 插值第一次复测的第 11766–11781 帧，改变起点、镜像和移速。只在落地时判定接触。

## 对照与门槛

除 `--suite lab` 使用 1.1.12 外，`audit` 默认比较 1.1.0 ZIP 和工作目录，每次重算待测版本。`compare` 也对 `lab` 使用 1.1.12，其他场景从 1.0.0 开始，默认不缓存、不阻断。两者都能在参数前传入两个本地 ZIP 或 Mod 目录，自定义场景默认从 1 开始、每组 24 场。测试会运行其中的 Lua，仅使用自己信任的文件。

```powershell
.\Run-OfflineTests.cmd compare dist/IsaacSpeedrunAI-1.0.0.zip dist/IsaacSpeedrunAI-1.1.0.zip --scenes waves pursuit --start 1001 --count 96 --csv .offline/results/history
.\Run-OfflineTests.cmd audit --scenes hunter --count 144 --slow 10 --gate performance
.\Run-OfflineTests.cmd audit --suite smoke --fresh --jobs 1
.\Run-OfflineTests.cmd audit --help
```

- `--gate regressions` 是 audit 默认值。任一配对出现新增失败、超时、更多受击、更多折返帧或新出现的加钥匙失效，命令返回 1。旧问题继续列出。
- `--gate strict` 还要求待测的每一场都通过且无伤。适合导航专项。防守场景存活到时限即可算通过，必须另看无伤。
- `--gate performance` 还拦截两版都通过且变慢至少 15 帧的场次，可用 `--slow N` 调整。慢场次按帧差排序。`--gate off` 只观察。参数错误或运行失败也会返回非零，需检查输出。
- P95 取排序后第 ⌈0.95 × 场数⌉ 项。均值、P95 均包含超时。ms/tick 包含框架开销，受并行负载影响，测耗时宜用 `--jobs 1 --fresh`。模拟帧无法换算成实机 FPS。

双版本 `compare` 默认写入 `.offline/results/compare/`。`audit` 的预设报告在 `.offline/results/<组名>/`，临时场景为 `custom`，重跑为 `rerun`，两种命令的逐帧输出均为 `trace`。同组输出会更新。用 `--csv 目录` 指定独立目录。包含两版逐场 CSV、差异 `diff.csv`、机器可读的 `report.json` 和无需联网的 `index.html`。逐帧模式还生成双方的输入 CSV，建议配合 `--count 1`。重跑仅读取报告中的场景和编号，默认用当前的 audit 版本组合。若之前传了其他版本、样本或 `--legacy`，重跑时也需传入。

控制台分列新增失败、新增受伤和耗时退步，每类最多展示 5 个例子。报告中的每一行都有复现命令。场景成绩可按移速、房型和装备分组。JSON 的 `groups` 保留场景及移速统计，`categories` 提供房型和装备统计，`totals` 统计全部配对。

- `newFailure` 表示通过转失败，`newDamage` 表示零受击转为受击。`lost` 还包括原先无伤通过、现在无伤超时的情况。受击从 1 次变成 2 次也触发退步门槛。
- 快、慢、平只统计双方均通过的场次。“所有变慢”按帧差降序排列，包含仅慢 1 帧的用例。`--slow` 只改变标记和性能门槛。

默认最多 4 个独立 Lua 运行时并发。轨迹始终串行。基线按 Lua 源码、枚举、模拟器、校准数据、运行环境、用例清单和模型选项的哈希缓存，保留最近 12 份。`--fresh` 强制重算。无需额外 Python 依赖。

## 单独评估战斗改动

在仓库根目录固定战斗优化前的本地提交。若基线已存在，可直接从 `combat` 开始。综合组、预留组和追加组有各自的报告。出现新增受击时命令会返回 1，报告仍会生成。已有的同组报告会更新。

```powershell
New-Item -ItemType Directory -Force -Path .offline/baselines
git archive --format=zip --output=.offline/baselines/b7cae4e.zip b7cae4e -- isaac_speedrun_ai
.\Run-OfflineTests.cmd combat
.\Run-OfflineTests.cmd audit .offline/baselines/b7cae4e.zip isaac_speedrun_ai --suite full --csv .offline/results/combat-full
.\Run-OfflineTests.cmd audit .offline/baselines/b7cae4e.zip isaac_speedrun_ai --suite holdout --csv .offline/results/combat-holdout
.\Run-OfflineTests.cmd audit .offline/baselines/b7cae4e.zip isaac_speedrun_ai --scenes cross waves curve after sidestep pursuit cover swarm shell --start 3001 --count 48 --csv .offline/results/combat-fresh
.\Run-OfflineTests.cmd audit .offline/baselines/b7cae4e.zip isaac_speedrun_ai --rerun .offline/results/combat-full/report.json
```

常规清房统计在 `sidestep`、`pursuit`、`cover`、`swarm` 四组内合并逐场用时，再计算均值和 P95。命中率用四组总命中除以总发射。防守组有固定时限，不参与计算。受击场景数按 `damage > 0` 统计，每场只计一次。

## 样本与模拟边界

```powershell
.\Run-OfflineTests.cmd samples
.\Run-OfflineTests.cmd samples --spikes-log tests/fixtures/60SN-M19Z-spikes.txt --exit-log tests/fixtures/60SN-M19Z-exit.txt
.\Run-OfflineTests.cmd report tests/fixtures/60SN-M19Z-exit.txt --json
.\Run-OfflineTests.cmd report
.\Run-OfflineTests.cmd report --at 1879
```

`samples` 校验两种受支持的片段。可以给 `audit` 或 `compare` 传相同的日志选项。报告只使用抽取的字段，复现命令会包含自定义输入的路径。分享前检查路径。普通运行日志仍用 `report`，默认关闭的日志开关及采样频率见 [README](../README.md#本地复盘)。

- 入口验证交易房返回、采样位置、入口格和 replan 事件。场景模拟 15×9 房间，离开 90 单位解除保护。实机已观察到一次近门返回成功，精确阈值仍未知。
- 地刺使用 1.953 房间的 12 个格子，按房间帧推断收起、升起各自时长及相位，再逐格验证全部观测。需要同次进房内间隔不超过 30 帧的两种状态切换。房间几何仍由测试定义，正反方向只交换出生门与目标门。前 48 个编号保留原来的十帧采样，49–480 补齐其余偏移。碰刺按首次接触记 1，折返数为选择返回动作的帧数。
- 资源绕路中，连续两把锁和单石头通道竞争。每组三例依次持有 0、1、2 把钥匙，均有一枚炸弹。四档速度、上下镜像各测一遍。只在角色实际到达范围时支付资源，简化了开锁与破障动画。
- 逐帧模式展示合成场景的闭环模拟。对照动作、目标及按键找出首次分歧，之后两版位置可不同。旧日志每 90 帧一次的采样不足以恢复实机逐帧输入，也不能凭游戏种子生成完整楼层。
