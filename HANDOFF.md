# Isaac Speedrun AI 1.1.14 候选版交接

基线是 [1.1.12](dist/IsaacSpeedrunAI-1.1.12.zip)，中间版是 [1.1.13](dist/IsaacSpeedrunAI-1.1.13.zip)，当前候选是 [1.1.14](dist/IsaacSpeedrunAI-1.1.14.zip)，Lua 指纹依次为 `dbceae310f`、`3e7d9e894f`、`0dbf23d838`。工作区在本轮开始前已有未提交改动，请用固定 ZIP 复查。结果和复现命令见[测试记录](TEST_REPORT.md)。

1.1.13 的首局通关。1.1.14 两局一胜一负，均打到第十层。没有整局无伤。下轮优先看 `KW07 3KY3` t22007–22010 绕行蝇的零报告速度、t20331 高速转向踏板撞带刺石头、t13640 进入 1.1173 后隔坑连续 756 帧未输出。最后一项的射线采样没有标记石头遮挡。原安装和选项已恢复，50 份文件核对一致。

- 先跑 `.\Run-ItemLab.cmd audit` 和 `.\Run-OfflineTests.cmd all`。实验室默认对照 1.1.12。单跑 `--suite escape` 或 `--scenes` 时传两个包。新增 456 个短段中，`blocked` 统计实际击杀和清障，`arc`、`fuse`、`evac`、`chase`、`cohort` 看特定时刻的伤害。不要把这组题的比例当作自然局通关率。
- `7J0C DX4H` 第 2417 帧进入 1.121。普通泪弹被石头挡住，蜘蛛躲在大便后。旧版超过千帧没有输出。新版本从敌人向外找射击点，对暂时可拆的格子只做假设路径，先清掉第一个实际障碍。若改善射击，保留 1.347 的旧绕位测试。过早接管固定射手的路线会导致超时。
- `7J0C DX4H` t256 的 4100 标记对应 TNT 爆炸。t7389、t7554 为 1.1041 的爆炸伤害。复测重点看 `GXXS 4WJM` t144–180、595–622 两个落点和 `M3K1 F6SF` t289、322、388 的窄道。提前碰撞、改向与反弹仍有误差。最终版本在同房 `ABAL 1VS3` t202 还有一次接触伤害。
- 后续可复查 `SBDQ VYEP` t146 的 33.1 红火堆。第一个可观察到的投射物与受伤同帧。过近时应留出回避距离，并保留 1.121 的清障可达性。旧 `hunter` 低移速 16 例、清场追踪 8 例和抛射爆炸 4 例仍受伤。
- 用 `python tools/run_audit.py (Get-ChildItem .offline/runs/full/full111[234]*.log).FullName` 分版统计。按完整进房段计算未掉血，包括最后一个敌人消失后的撤离。实机短段、关闭接管和续关不计完整局。以本机 `.offline/results/1114-lab/`、`1114-extra/`、`1114-traces/`、`1114-wave/` 为最终固定包报告。测试副本、个人存档和原始日志留在 Git 之外。

## 1.1.12 交接原文

本轮固定 [1.1.9](dist/IsaacSpeedrunAI-1.1.9.zip) 为对照，Lua 指纹 `a1808d2151`。保留中间包 [1.1.10](dist/IsaacSpeedrunAI-1.1.10.zip) 复查清场卡门。当前 [1.1.12](dist/IsaacSpeedrunAI-1.1.12.zip) 指纹 `dbceae310f`。参见[测试记录](TEST_REPORT.md)和[道具实验室](docs/item-lab.md)。正式发行包仍为 1.1.0。

- 双击 [Run-ItemLab.cmd](Run-ItemLab.cmd) 只批量估值。执行 `.\Run-ItemLab.cmd audit` 还会对照 3,550 个场景。全量自测另用 `.\Run-OfflineTests.cmd all`。可直接传入两个固定 ZIP，避免把工作区后来的改动计入本轮。用 `--verify-log` 时把日志按包的实际来源分开。
- 在 `coast` 查清场等待的滑行误拾，`bundle` 查实际花钱、购物与清房时间，`finish` 查结局箱，`twin` 查双子转向，`curtain` 查清场弹幕下的出门。重放含 `bundle` 的轨迹时，购物和战斗分段绘制。1.1.9 到 1.1.12 的逐场记录在本机 `.offline/results/1112-lab/`，六场轨迹在 `.offline/results/1112-traces/`。
- 1.1.10 的 `CLJ8 KLJ2` t4555–7622 已确认清场后仍在两扇门之间循环。`run_audit.py` 将持续至少 90 秒、反复放弃路线且两门都有停步证据的退出保留为超时。从 1.1.11 起，只在门已开、角色对齐且短程预测无危险时维持向外输入，横穿门洞的子弹仍应触发避让。
- [1.1.11](dist/IsaacSpeedrunAI-1.1.11.zip) 的 `R1GH 1P28` 在持有 591 号金星时，曾把含有可攻击敌人和红色地面效果的房间判成无目标。1.1.12 区分 `FLAG_FRIENDLY` 和仍锁门的 `FLAG_CHARM`。用 `charm` 复测。另保留第三层 t8027、t8424、t8474 的 `62.2` 受伤样本，后两次接近光束出现帧。
- 1.1.12 的 `3764 PQ9L` 第十层阵亡。优先复查 t15008 的清场后追踪炸弹、t23845 / t23920 / t24545 的 857.0，以及 t27778 在 1.329 撤离途中被 908.0 发射的弹丸命中。用 `.\Run-OfflineTests.cmd report .offline/runs/full/full1112a-3764-PQ9L.log --at 15008` 检查。暂不根据不同种子的单局数据判断胜率。
- 速通策略的购物预估只考虑一对已经符合购买条件的商品。高估牵引和双发组合会损失时间。先对照限制商品的两组，再看自由购买组。模拟没有完整还原道具动画、火星持续冲刺或光柱实际命中帧。四个近距离起步的误拾场景仍然失败。
- 下次实机测试继续用独立本地测试模式，先备份存档、模组数据、选项与原安装目录，退出后校验。停止监控时要精确匹配 `OFF`，避免将 `Offer1` 当成关机指令。手动布置敌人或底座的短段不计入整局胜率。

## 1.1.9 交接原文

当前 [1.1.9 候选包](dist/IsaacSpeedrunAI-1.1.9.zip) Lua 指纹 `a1808d2151`，对照为 [1.1.8](dist/IsaacSpeedrunAI-1.1.8.zip)。1.1.9 仅做离线验证，没有替换游戏中的 Mod。下一轮先看[道具实验室](docs/item-lab.md)和[测试结果](TEST_REPORT.md)。

- 改估值先跑 `.\Run-OfflineTests.cmd items`，需要旧样本时加 `--logs .offline/runs/full`。用 `--item 397` 单查。把新增反例写进用例表，避免只改一个道具就重打一局。
- 对变更前后的 ZIP 或源码跑 `audit --suite loadouts --gate performance`。先看实际碰到哪个底座，再按相同布局分组对比拿前和拿后的战斗帧。单件分数、触碰结果、战斗收益分别验证。
- 下一次隔离实测开启 `logDecisions`。采集后让同版候选重放 `Offer1`，使用 `--verify-log` 检查是否缺少输入。保留 1.1.8 对照。重点核对光柱来源和出现到命中的帧数、火星冲刺、牵引光束转向。未识别光柱来源只记录。低速的 `sky` 1–4 和追加配装 `volley` 157 仍受伤。避开火星降低相关暴露，高速误拾本身仍需复测。

## 1.1.8 及之前的交接记录

更新于 2026-12-14。目标是普通单人主线速通，从第一层接管到当前存档能到达的结局。用户最关心清房速度、卡墙折返和道具资源决策。

## 本轮方向与下一步

先读[大爆眼、普通房和道具复盘](docs/mechanics-115.md)、[验证记录](TEST_REPORT.md)和[探针用法](docs/probe-workflow.md)。以普通以撒自动通关率、受伤次数、无伤率、成功局耗时和手动接管次数为主要指标。暂停按怪物数量扩训，保留原有六组瞄准系数。

- 当前两个独立安装包为 [AI 1.1.8](dist/IsaacSpeedrunAI-1.1.8.zip) 和 [观察模组 1.1.0](dist/IsaacProbe-1.1.0.zip)。AI 可单独运行。打包用 `python tools/package.py`。1.1.4 是本轮基线，1.1.5 保留了第三层漏拿 262 的中间版本，1.1.6 保留了首领冲刺与固定射手两次失败，1.1.7 保留了 565 号跟班代价较高的决策。按 Lua 指纹区分测试副本。
- 运行 `.\Run-OfflineTests.cmd all` 和 `.\Run-OfflineTests.cmd audit dist/IsaacSpeedrunAI-1.1.4.zip dist/IsaacSpeedrunAI-1.1.8.zip --suite mechanics --gate strict`。墙角落地回归在 [57_mechanics.lua](tests/57_mechanics.lua)，滚动怪转弯和首领短段在 [mechanics.lua](tests/bench/mechanics.lua)。在 `0EEL 13BZ` 里高速滚动怪的停滞高于普通组，校准后仍需要自然房复测。关注 `Z04G EWK2` 的 t2923 墙边落地绿水和 `LTGB JAF4` 的 t1298 砸地边界。
- 本机复盘整局用 `python tools/run_audit.py (Get-ChildItem .offline/runs/full/*.log).FullName`。按版本、种子、进房段、终局和人工中断检查分母。先对照 `peakDry` 和 `peakExposed`，再用 `report --at` 核对真实射线、换目标和出弹时机。优先复查普通房较长的可攻击停滞、爆炸伤害和首领战耗时。不要把控制台短段、同一局副本或续关放进整局分母。
- 下一轮先复查 `V9JE 2M9B` 第 22932 帧在恶魔房拒绝 81 后仍入包的[高速误拾](docs/mechanics-115.md#仍未解决的高速误拾)，以及 `MJZR 1J2G` 第 12952 至 13972 帧 `268.0` 的 6 次伤害。后者与大爆眼 `68.1` 不同。保留无接管整局样本，不要用局部击杀代替成功结局。
- 实机使用独立测试槽。仅设置本地存档仍会写到游戏目录的第三方 Mod 数据。测试前连同 `data/` 和选项一起备份，禁用无关模组，退出后核验。工作区里已有未提交的源码、说明和包，不要用 Git 当前提交代替工作区。

## 历史记录　1.1.3 的训练提议（已暂停）

**先扩大观测范围，再按行为共享模型，最后只给确有收益的变种单独拟合。** 接手时先看 [怪物训练方案](docs/monster-training.md) 和 [39 个已观测目标的样本表](docs/monster-coverage.csv)。当前模型只学习瞄准提前量。新敌人和缺少数据的变种仍可用现有规则战斗。

| 交接问题 | 当前结论 |
| --- | --- |
| 能复现哪个版本 | [1.1.3 ZIP](dist/IsaacSpeedrunAI-1.1.3.zip) 与工作区 21 个包内文件逐字节一致，Lua 指纹前十位 `8d7dd2662e`。正式发行包仍为 1.1.0。接手时工作区有未提交文件，单独检出当前 Git 提交会漏掉改动 |
| 现在有多少训练数据 | 同一个种子 `CGWC 868X` 的两份训练记录出现 39 个 `Type.Variant`，36 个有可用位移对，18 个够拟合，6 个通过同种子第三份日志的验证。首领、部件和召唤物也可能计入，不能据此算自然怪物覆盖率 |
| 实机测过什么 | 1.1.2 与提速首测版在第五、六层的战斗时间合计从 253.1 秒降至 212.9 秒，各掉半心。但受击从第六层跳虫变成了第五层首领召唤物。两次都用圣经击败妈妈。单种子结果不能归因于学习模型 |
| 尚未验证什么 | 提速首测版 `7237ddb0b8` 和最终包都显示 1.1.3。最终包又增加长跳落点留距与落地前预射。上次用户按 Esc 停止电脑操作，最终包只完成了离线验证，实机效果待测 |
| 下一个开发任务 | 在 [recorder.lua](isaac_speedrun_ai/speedrun_ai/recorder.lua) 和 [run_summary.py](tools/run_summary.py) 追加向后兼容的多敌人记录。先用同场换目标、召唤和跳跃测试，验证不会串接两只怪，再开始批量采样 |

### 接手后的第一轮检查

先验证两个固定安装包。后续做新改动时，把基线换成 1.1.3 ZIP，待测端改为 `isaac_speedrun_ai`。所有命令均在仓库根目录执行。默认 `audit` 仍以 1.1.0 为基线。

```powershell
$old = 'dist/IsaacSpeedrunAI-1.1.2.zip'
$new = 'dist/IsaacSpeedrunAI-1.1.3.zip'
.\Run-OfflineTests.cmd all
.\Run-OfflineTests.cmd audit $old $new --suite full --gate performance
.\Run-OfflineTests.cmd audit $old $new --suite holdout --gate performance
.\Run-OfflineTests.cmd audit $old $new --suite explore --gate strict
.\Run-OfflineTests.cmd audit $old $new --suite bosses --gate strict
.\Run-OfflineTests.cmd audit $old $new --scenes reinforcements --count 36 --gate strict
```

**实机缺口优先查第 12056 帧。** 本机用 `.\Run-OfflineTests.cmd report .offline/runs/20261214-013405-505167-CGWC-868X.log --at 12056`。当时刚从 1 个敌人变为 4 个，来源为 `61.0`，角色位于下墙。新用例从死亡弹幕推估接触位置。必须另看实机受击、首领战斗帧、清场时间和小怪数量，短段里的存活时间固定。

本次交接仅核对源码、日志和离线结果，没有重新启动游戏。上轮已恢复原选项并核对 27 份文件。以后实测沿用[存档保护](README.md#存档保护)，先备份全部槽位，用隔离的本地测试槽。测试局、个人存档和原始日志都留在 Git 之外。现有 `.offline/live-1214a/floor5/` 是这局的第五层测试快照，只供本机受控复测。别把它写入 Steam 的个人存档目录。

### 决策模块与回退

- [sense.lua](isaac_speedrun_ai/speedrun_ai/sense.lua) 读取敌人和危险。[aim.lua](isaac_speedrun_ai/speedrun_ai/aim.lua) 仅在合适的普通泪弹条件下读取 [lead.lua](isaac_speedrun_ai/speedrun_ai/lead.lua) 中的 6、12、18 帧位移系数。用 [train_lead.py](tools/train_lead.py) 离线训练。模型不直接发按键，也不改写 [danger.lua](isaac_speedrun_ai/speedrun_ai/danger.lua) 的接触速度。道具时间估算仍是经验规则。
- 普通路线保留 [Arena:flood](isaac_speedrun_ai/speedrun_ai/arena.lua)。[SIPP](isaac_speedrun_ai/speedrun_ai/sipp.lua) 按格子和连续安全区间搜索，检查等待和移动边。[patrol.lua](isaac_speedrun_ai/speedrun_ai/patrol.lua) 在 32 帧预测范围内选中间目标，用于移动刺块附近的战斗绕位及局部搜索受阻时的引导。定时地刺仍由 [crossing.lua](isaac_speedrun_ai/speedrun_ai/crossing.lua) 处理。该实现没有给全部弹幕做整房无限时域搜索。
- 遇到未见变种时保留原预测。要隔离模型影响，可在单独的待测 Mod 副本里把 `speedrun_ai/lead.lua` 改为 `return {}`，保持其余文件相同。比较完整包、空系数表和旧基线。勿删除被 `include` 的模块。

以下保留 1.1.2 及更早版本的实测与设计背景。最新包的实测边界和回归数据以本节及[验证记录](TEST_REPORT.md)为准。

## 本地开发入口

Git 标签 `v1.1.0` 保存了原始发行基线。优先运行 `.\Run-OfflineTests.cmd audit`。该命令对比 1.1.0 ZIP 与当前源码，默认只拦截新增退步。用 `audit --suite routes --gate strict` 检查 200 个导航场景，用 `audit --suite full` 检查 1,208 个跨模块场景。可在 [离线工具说明](tests/OFFLINE.md) 查看采样校验、复现、缓存、门槛和报告位置。

1.1.1 候选版已修复两个离线反例。用 `audit --scenes spikes-back --start 13 --count 1 --trace` 对照基线第 209 帧碰刺和候选版第 111 帧抵达。用 `audit --scenes budget --start 2 --count 1 --trace` 对照一把钥匙时基线等待 600 帧和候选版第 91 帧抵达。两版在两例中都从第 4 帧开始分歧。

1.1.2 当时的全量回归为 460 项 Lua 断言和 10 组 Python 工具检查。[实机采集](README.md#本地复盘) 每 3 帧记录一次接管中的输入、目标与附近对象，事件时加采。完整实机逐帧状态采集与开环回放仍未实现。

### CGWC 868X 实机复盘

首局使用 1.1.1，第一次复测使用中间版本，第二次复测使用 [1.1.2 候选版](dist/IsaacSpeedrunAI-1.1.2.zip)。两次均从同一份第五层本地自动存档继续。详细数据见 [验证记录](TEST_REPORT.md)。采用下方命令对比两个安装包，避免将此前版本的改进计入本轮。

```powershell
.\Run-OfflineTests.cmd audit dist/IsaacSpeedrunAI-1.1.1.zip dist/IsaacSpeedrunAI-1.1.2.zip --suite bosses --gate strict
.\Run-OfflineTests.cmd audit dist/IsaacSpeedrunAI-1.1.1.zip dist/IsaacSpeedrunAI-1.1.2.zip --suite full --gate performance
```

- 第二层双子追击，首局第 2128 帧伤害来源 79.0。仅增加正面避让距离在短段测试中反而更容易被追上。`evadeRush` 在直退受阻时选择能从侧面离开的格子，短时保持方向。第二层只做了离线回归。
- 第五层 5.1069，二代肉山的横向激光会在首次观测到的同一帧造成伤害。地面战优先从上方或下方射击，腾空时改为预测落点。连续样本中无敌计数每逻辑帧下降 2 时，按剩余逻辑帧预测。多条光束同时出现时用 `rays` 排查方向、末端和剩余时间。第一轮复测没有激光伤害，但第 11496、11781、12066 帧在上墙被跳跃命中，成为 [landing 用例](tests/bench/cgwc.lua) 的依据。
- 速通时把暗物质计入伤害提升，生命充足时估算猪油桶带来的移动损失。五层起，普通金币额外路程超过 45 帧时会检查是否能刚好凑齐预算，保留店内捡钱、店主与金币转伤害的例外。首局第六层 1.755 曾为一枚普通金币从右侧返回左侧。
- 当前优先研究第五层首领战的速度。1.1.2 无伤，但该战比首局多用 667 个战斗逻辑帧。可分别统计腾空时间、召唤物数量、射线受阻和有效命中。保留两组激光和落地回归，勿用新增伤害换取均值下降。

### 多路径规划与反例搜索

运行 `.\Run-OfflineTests.cmd audit --suite explore --gate strict` 检查 472 场变体。逐场报告可以按房型、移速、装备查看表现，筛选新增失败和新增受伤，按所有正帧差排查慢场。用例编号、复现命令和门槛见[离线工具说明](tests/OFFLINE.md#主动寻找反例)。本机留有本轮改动前的候选版快照 `.offline/baselines/pre-planning-1214.zip`。与该快照的对照结果和正式版对照分开记录于[验证记录](TEST_REPORT.md)。

- 普通房间保留 [Arena:flood](isaac_speedrun_ai/speedrun_ai/arena.lua)。目标受阻时，`Arena:affordable` 保留同一格上用时和钥匙、炸弹消耗无法同时被更优路径替代的方案。执行第一步前检查能否撤离，失败时排除这个接近方向重试。保留目标门所需的钥匙。
- [crossing.lua](isaac_speedrun_ai/speedrun_ai/crossing.lua) 把定时刺通道连接到两端的安全格，比较抵达、等待和通过时间。按角色半径计算每格的占用时段。初始按收起、升起各 60 帧估算，观察切换后更新房间内共用的两段时长，每格相位独立。直道按每格的安全窗口择时，转弯要求共享窗口。移动刺块只用可预测的未来 32 帧。尚未实现任意动态障碍的完整 SIPP，也未验证同房混用多种周期的情况。
- [motion.lua](isaac_speedrun_ai/speedrun_ai/motion.lua) 在紧迫的合围、输出停滞或清场残弹下，每三帧才考虑展开。候选落点受墙和后续威胁影响时，检查第 14 至 21 帧的八个转向，按可用退路、刹车后两次普通泪弹的命中机会或回到目标的进度调整评分。扩大触发范围曾造成新增受击。
- [Items.estimate](isaac_speedrun_ai/speedrun_ai/items.lua) 仅用于速通模式的部分伤害、射速、防御道具和未知道具房。以第六层为短线目标，越过第六层后估算到第九层。每个剩余楼层暂按五场战斗计算，另计一场。估算沿用当前伤害与射击间隔，明确的单一输出提升才会因净收益为负而跳过。支付条件、主动栏保护和保命门槛优先。估值未经实机校准，尚未训练模型。

### XR76 7ZT1 实机复盘

1.1.0 加日志运行至妈妈结局，中间两次手动接管。接管段观察到 7 次血量下降，共 8 个半心。运行 `.\Run-OfflineTests.cmd report` 看本机最新采集，指定本局文件和 `--at 12445` 可检查半速弹片段。日志只保存在本机。

- 第五层 1.447，地图 120，AI 从左门回到 1.1087，玩家打掉中间的大便后向右走过。按截图在 [spike_gate.lua](tests/bench/spike_gate.lua) 模拟两段定时刺及中间障碍。候选版从安全格射击，观察障碍消失后再择时通过。使用 60/60 周期、4 次命中、20 帧飞行的假设，实际时序待复测。
- 第四层 1.240，第 12427–12444 帧，连续观测到附近直线弹报告纵向速度 -8，纵坐标每 3 帧减少 12。候选版在同一弹体连续两个间隔符合半速时修正外推。单个附近对象样本没有唯一 ID，不能仅凭这组日志判定所有弹速。
- 第 1879 帧在下墙被 237.1 撞到。881.0 在第 10726 和 15816 帧造成两次接触伤害，妈妈开场第 20588–20629 帧存在控制空档。候选版评估中途和终点的退路，在突进前预留间距，开场避免向中央滑行。见 [简化短段测试](tests/52_positioning.lua)。5.1021 与 1.321 中 19.0 目标的连续无输出仍需进一步验证。
- 共记录 15 个道具评估，其中 10 个有入包记录。第一层 141 因品质门槛丢失，五层 315 存在吸引敌人的风险，六层 209 标记受阻。新策略考虑散落金币、临近最后商店时可用预算、保留钥匙，以及定时刺后的道具。详见 [资源测试](tests/45_budget.lua)。原始记录缺少 209 的格子布局，无法断定可达。道具效果参见 [忏悔道具表](https://www.tboi.com/repentance)。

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
- [离线用例](tests/bench/entrance.lua) 在 90 单位外解除模拟保护，覆盖近门、远门、天使房和中途接管。两个发行包结果为 4/16 与 16/16。实机已确认远门和一次近门返回能直接下楼。`XR76 7ZT1` 第二层第 5106 帧从上门返回到 (320,160)，向左移开后重新接近第 37 格，第 5171 帧已到第三层，中间未进入其他房间。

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
