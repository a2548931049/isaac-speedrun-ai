# Isaac Speedrun AI 1.1.1 候选版算法交接

更新于 2026-12-13。目标是普通单人主线速通，从第一层接管到当前存档能到达的结局。用户最关心清房速度、卡墙折返和道具资源决策。

## 本地开发入口

Git 标签 `v1.1.0` 保存了原始发行基线。优先运行 `.\Run-OfflineTests.cmd audit`。该命令对比 1.1.0 ZIP 与当前源码，默认只拦截新增退步。用 `audit --suite routes --gate strict` 检查 200 个导航场景，用 `audit --suite full` 检查 1,208 个跨模块场景。可在 [离线工具说明](tests/OFFLINE.md) 查看采样校验、复现、缓存、门槛和报告位置。

1.1.1 候选版已修复两个离线反例。用 `audit --scenes spikes-back --start 13 --count 1 --trace` 对照基线第 209 帧碰刺和候选版第 111 帧抵达。用 `audit --scenes budget --start 2 --count 1 --trace` 对照一把钥匙时基线等待 600 帧和候选版第 91 帧抵达。两版在两例中都从第 4 帧开始分歧。入口近门仍待实机复测。

当前全量回归为 364 项 Lua 断言和 5 组 Python 工具检查。两组旧日志已经能自动抽取场景参数，完整实机逐帧状态采集与开环回放仍未实现。

### 战斗优化跟进

战斗改动前的基线是本地提交 `b7cae4e`。复现命令见 [离线工具说明](tests/OFFLINE.md#单独评估战斗改动)。1,208 场综合对照中受击场景从 111 减至 37，常规清房平均用时减少 10.6%。不过 `cross` 第 1024 例、`waves` 第 1088 例仍从无伤变为受击，均为 0.75 移速，逐场门槛未通过。本机可直接打开 `.offline/results/combat-full/index.html` 选“新增退步”，或使用 `audit --rerun .offline/results/combat-full/report.json` 加上原版本参数。另关注慢速追踪和单场耗时回退。预留组和追加组的结果独立记录在 [验证记录](TEST_REPORT.md)。

以下保留 1.1.0 原始交接记录。旧的 `compare` 仍默认以 1.0.0 为对照。

## 接手先做什么

1. 在项目目录双击 [Run-OfflineTests.cmd](Run-OfflineTests.cmd) 跑全量回归，或在 PowerShell 执行下方快测。两者都不启动 Steam 或游戏，不读写存档。
2. 先看用户指出的 [恶魔房返回事件](tests/fixtures/60SN-M19Z-exit.txt)，再用下面的第三条命令重现。测试序号 5 代表移速 1、恶魔房从上门返回。旧版停在入口后放弃，修订版先移开再重踩。
3. 要改某条策略，先在相同输入上保留原成绩。改完跑对应分组、完整回归，再跑相同的对照。当前 [1.1.0 发行包](dist/IsaacSpeedrunAI-1.1.0.zip) 可作为后续对照基线，别把同一文件同时当基线和待测版本。

```powershell
.\Run-OfflineTests.cmd quick
.\Run-OfflineTests.cmd transitions
.\Run-OfflineTests.cmd compare --scenes entrance --start 5 --count 1 --trace
.\Run-OfflineTests.cmd compare dist/IsaacSpeedrunAI-1.1.0.zip isaac_speedrun_ai --scenes spikes --count 48
.\Run-OfflineTests.cmd all
```

### 离线能验证什么

本机已准备好项目私有的 Python 环境及游戏枚举缓存。测试用 Lua 5.3 执行实际 Mod 模块，使用替身提供角色、房间、敌人和输入接口。可以重现“这一帧应该按什么”“走几步后有没有撞上”“会不会反复进出同一房间”“该买哪件”。菜单、真实动画、复杂道具组合、敌人 AI、游戏内置触发器和随机数流仍以实机为准。**只输入游戏种子无法离线生成完整楼层。** 当前每个房型都是单独构造的受控用例，`--start` 指测试序号。

| 入口 | 当前用途 |
| --- | --- |
| `quick`、`all` | 分别为 137 项快测、320 项全量检查。全量包含以下子集，各组有重叠 |
| `transitions` | 64 项，专测入口保护和错峰地刺 |
| `navigation`、`combat`、`resources` | 分别侧重路径和机关、战斗、道具预算和撤离 |
| `campaign` | 走公开按键回调的简化 9 层流程，检查接管、过门、消费、换层、结束后归还输入 |
| `compare` | 默认对比 1.0.0 ZIP 和当前源码，也接受两个 ZIP 或目录。加 `--csv .offline/results` 导出每场结果，针对失败序号加 `--count 1 --trace` |
| `report "路径\log.txt"` | 从本地运行日志提取房间采样、卡住计数和消耗请求。加 `--json` 导出结构化数据。需要在开局前打开 `logDecisions`，重启游戏前保留日志副本 |

`check.py` 的断言失败会返回非零退出码。`compare.py` 用于观察版本差异，成功运行不代表每场都通过。看 `passed`、`unhurt`、`damage`、`avg ticks` 和命中数。防守场景应看 `unhurt`。超时场次按时限计入均值。计时包含模拟器，不等于游戏帧率。

### 换电脑或重建缓存

项目的 `.offline/` 已被 Git 忽略，不在 Mod 包内。现在这台机器上可以断网直接跑，不依赖临时实验目录。迁移时准备 Python、带 Lua 5.3 的 Lupa 和本人安装的忏悔版 `enums.lua`。首次获得依赖可能需要联网，也可以从本机兼容的 wheel 安装。更新游戏后可单独重跑第三条刷新枚举。缓存保存在 `.offline/api/`，只复制枚举并校验 SHA-256。不要把游戏资源或存档提交进仓库。

```powershell
python -m venv .offline\venv
.\.offline\venv\Scripts\python.exe -m pip install lupa==2.8
.\Run-OfflineTests.cmd setup --game 'E:\SteamLibrary\steamapps\common\The Binding of Isaac Rebirth'
.\Run-OfflineTests.cmd all
```

## 优先跟进的实际问题

### P0　恶魔房或天使房返回后无法直接下楼

**用户原始观察**　从恶魔房出来直接踩下层入口会失败，游戏有防止刚出门就误踩的保护。

- 复现种子 `60SN M19Z`，地下室 II。上门回到首领房后，玩家在 `(320,160)`，地板入口为第 37 格 `(320,200)`。第 4410 帧还在门口，第 4500 帧已经站在入口中心却进入 `replan`，随后错误地退出到普通房 1.161，第 4590 帧又从侧门回首领房才成功下楼。[事件摘录](tests/fixtures/60SN-M19Z-exit.txt)
- 已做的修复见 [objectives.lua](isaac_speedrun_ai/speedrun_ai/objectives.lua) 的 `reenterExit`、[pilot.lua](isaac_speedrun_ai/speedrun_ai/pilot.lua) 的 `fromDeal`、[motion.lua](isaac_speedrun_ai/speedrun_ai/motion.lua) 的 `stepOff`。返回时离入口不足 88 单位，先选可达、无陷阱的侧方落脚点。离开至少 96 单位并保持 5 帧后再接近。即使 F7 开在入口上，停留 9 帧未触发也会退开，最多尝试 3 次。这些是控制器阈值，尚未测出引擎内部阈值。
- [离线用例](tests/bench/entrance.lua) 在 90 单位外解除模拟保护，覆盖近门、远门、天使房和中途接管。两个发行包结果为 4/16 与 16/16。实机已确认修订版远门返回能直接下楼，**近门情形尚未在修订后的实机局重测**。下次有实测条件时先核实此项。验收看 `stepOff → descend → 楼层改变`，中间不得退出到普通房，远门不能多绕行。

### P0　把本局的错峰地刺做成采样回放

- 同一种子深牢 I，1.953，地图索引 93。旧逻辑在 `(240,238)` 等待超过 1300 帧。12 格地刺分两排，每两格一组，组间相差 24 帧，一周期 120 帧，同时安全窗口只有约 12 帧。
- [计时样本](tests/fixtures/60SN-M19Z-spikes.txt) 的每格记作 `索引:State,Timeout`，其中状态 1 为收起。[场景](tests/bench/spikes.lua) 复现当前通行方向。[fitsWave](isaac_speedrun_ai/speedrun_ai/objectives.lua) 按身体进入和离开每格的预计时间判断。第 20616 帧出发时最后一组还在升起状态，20652 帧已到安全格。穿越前后均为 17 个半心。
- 离线 0/48 → 48/48。当前模型按实测假设 60 帧收起、60 帧升起。其他周期、弯道、角色变大、减速地面或反向穿行需要专门覆盖。下一步让测试自动读取样本校准周期，并加回程用例。不要通过把所有地刺设为可走来消除超时。

### P1　追踪炸弹与长时间未命中

- `60SN M19Z` 的 1.767 和 1.1079 分别在第 283、2275 帧被 `4.4` 击中。最早一次还触发机关超时，退回初始房后再次进入。修订后会暂缓机关计时、比较多枚追踪目标的接近方向、保留短时撤离路线。最近一次修改发生在本局第五层的续关前。**前两层尚未实机重跑**。用 `compare --scenes hunter --count 144` 做离线对照。低速组仍是弱项。
- 第四层 1.165 有三次攻击蝇接触伤害。火之意志的自伤约束可能抑制近距离出手。已收窄到只有该随机爆炸来源且无敌时间充足时才放宽限制。后续需验证伤害冷却将结束时不会误放危险攻击。
- 1.1073 的移动刺块曾导致 `Q4MA 88PZ` 在第三层失败。相同种子的重跑已从第一层通过此房并击败妈妈。基于轮廓的预测按已观察的转向实现，反向巡回和其他房型仍需扩样。定位 [patrol.lua](isaac_speedrun_ai/speedrun_ai/patrol.lua) 和 [独立模拟](tests/bench/patrol.lua)。

## 1.1.0 交接时的工具组建议

1. **先做日志转用例**。从已有两个 `60SN M19Z` 样本开始。采集开关默认关闭，保留事件前后几秒。记录游戏版本、种子、楼层、地图索引、房间序号、门位置与朝向、角色位置速度和输入、关键格状态与剩余时间、道具编号与价格、最近威胁、选中目标和失败原因。只存普通数值和字符串，过滤本机路径、账户信息与其他 Mod 日志。
2. **区分决策回放和闭环模拟**。前者逐帧喂给同一份 Lua 决策模块，比较新旧输入和选择的第一处分歧。后者允许新输入改变后续位置和碰撞，才适合判断实际能不能过门。现有 `logDecisions` 每 90 帧采样，足以查方向，无法精确重建每一帧。当前记录仍需人工转成场景。
3. **做失败列表和一键复现**。复用 `compare --csv`，列出未清房、受击、走回头路、超时和耗时回退的序号。每条生成可复制的 `--start N --count 1 --trace` 命令。先比较 1.1.0 ZIP 和工作目录，再做房间轨迹图。
4. **把回归门槛写进测试**。至少固定入口 16 例、错峰地刺 48 例、移动刺块 64 例以及两个资源边界。速度统计同时看平均、长尾和超时，不能用只统计成功场次来隐藏卡死。另留一批未参与调参的房间验证泛化。

## 模块与交付边界

| 任务 | 入口 |
| --- | --- |
| 按键、关闭时释放、跨房记忆 | [main.lua](isaac_speedrun_ai/main.lua)、[pilot.lua](isaac_speedrun_ai/speedrun_ai/pilot.lua) |
| 定位、射击、躲避 | [sense.lua](isaac_speedrun_ai/speedrun_ai/sense.lua)、[aim.lua](isaac_speedrun_ai/speedrun_ai/aim.lua)、[motion.lua](isaac_speedrun_ai/speedrun_ai/motion.lua)、[danger.lua](isaac_speedrun_ai/speedrun_ai/danger.lua) |
| 格子、选门、机关、爆炸 | [arena.lua](isaac_speedrun_ai/speedrun_ai/arena.lua)、[route.lua](isaac_speedrun_ai/speedrun_ai/route.lua)、[objectives.lua](isaac_speedrun_ai/speedrun_ai/objectives.lua)、[blast.lua](isaac_speedrun_ai/speedrun_ai/blast.lua) |
| 配装、道具估值和购买 | [build.lua](isaac_speedrun_ai/speedrun_ai/build.lua)、[items.lua](isaac_speedrun_ai/speedrun_ai/items.lua)、[resources.lua](isaac_speedrun_ai/speedrun_ai/resources.lua) |
| 跑测试、看对照、复盘 | [offline.py](tools/offline.py)、[check.py](tests/check.py)、[compare.py](tests/compare.py)、[run_summary.py](tools/run_summary.py) |

发行代码只通过游戏输入控制角色。测试用切换房间、改起点和补资源的代码均已移出游戏。安装与打包分别用 [install.ps1](tools/install.ps1) 和 [package.py](tools/package.py)，安装会覆盖同名配置。正式版本默认 F7 开关、F6 详情、每局初始关闭、决策日志关闭。

本轮用户要求打完当前局后交接，已停止实机测试。今后实测需注意，选档界面会读取其他槽位。本轮先备份了全部现有长期进度和续关，使用本地空白槽，结束后恢复选项并校验。个人存档与测试数据应分开保管。详见 [验证记录](TEST_REPORT.md) 和 [使用说明](README.md)。
