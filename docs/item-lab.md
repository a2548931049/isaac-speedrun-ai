# 道具实验室

改规则后先双击 [Run-ItemLab.cmd](../Run-ItemLab.cmd)，默认对比 [1.1.12 ZIP](../dist/IsaacSpeedrunAI-1.1.12.zip) 和工作区。程序自动读取本机 `.offline/runs/full` 的日志，输出 `.offline/results/items/index.html`、`decisions.csv` 和 `report.json`。可按道具编号、场景、结果和理由筛选，展开编号能看到输入。终端分别显示配对估值和含文件读写的耗时，均不计解释器启动。

运行 `.\Run-ItemLab.cmd audit` 会先估值，再跑 4,006 场逐场对照，第二份报告在 `.offline/results/lab/index.html`。两阶段都在本机运行，不启动 Steam、游戏或安装程序。策略检查未通过、任一场新增失败、受伤、超时、折返、钥匙问题，或者双方都通过但候选慢了至少 15 帧，命令都会返回非零。原来就没解决的反例仍列在“待查问题和变慢”中。

## 一次改动的验证顺序

| 要回答的问题 | 入口 | 判据 |
| --- | --- | --- |
| 改动会影响哪些道具 | `items` | 先查退步和未过，再查取舍变化。没有预设答案的行只用来发现意料外的行为 |
| AI 会不会拿错 | `choice`、`coast` | 观察首次接触的底座、离店或实际请求的重置，覆盖清场时仍在高速滑行的情况 |
| 拿到后会不会打 | `volley`、`bundle` | 分别测预设配装和真正走到商品后组成的配装，比较受伤、超时、购物和战斗时间 |
| 有没有引入受伤或卡死 | `audit --suite lab --gate performance` | 用相同场景与序号逐场配对。看新增受伤、超时、折返、误拾和逐场变慢 |
| 是否改善整局 | 隔离实机验证 | 同版本、同解锁进度，单列无接管、无复活、无伤胜局与耗时。先核对种子，不能配对的局单独统计 |

在项目根目录执行。程序会执行指定包内的 Lua，只传入受信任的本地版本。只查某一场时也应传入两个版本，普通 `audit --scenes` 的默认基线仍为 1.1.0。

```powershell
$base = 'dist/IsaacSpeedrunAI-1.1.12.zip'
$candidate = 'dist/IsaacSpeedrunAI-1.1.14.zip'
.\Run-OfflineTests.cmd items $base $candidate --logs .offline/runs/full
.\Run-OfflineTests.cmd items $base $candidate --item 397 --out .offline/results/tractor
.\Run-OfflineTests.cmd audit $base $candidate --suite loadouts --gate performance
.\Run-OfflineTests.cmd audit $base $candidate --suite escape --gate performance
.\Run-OfflineTests.cmd compare $base $candidate --scenes chase evac --start 1 --count 1 --trace
.\Run-OfflineTests.cmd compare $base $candidate --scenes coast bundle finish twin curtain charm --start 1 --count 1 --trace
.\Run-OfflineTests.cmd audit $base $candidate --suite lab --gate performance
```

## 追踪、撤离与弹幕

[escape](../tests/bench/escape.lua) 按相同输入比较两个安装包。其中 96 场清障测试检查击杀和用时，另有 360 段固定时长的避险题。看 `damage`、`contact` 和结尾的 `gap`。通关率仍应按完整实机日志统计。

| 组别 | 条件 | 观察内容 |
| --- | --- | --- |
| `chase` 1–72 | 根据 `3764 PQ9L` 1.10017 的起步状态，模拟四档移速、左右镜像、三个时长和三种干扰 | 观察沿途碰撞与最后时刻的间距。简化了绕行敌人、场地物体和追踪速度。旧 `hunter` 另测单枚、双枚追击和返回踏板 |
| `evac` 1–96 | 1.329 放置之后的状态，四档速度、左右镜像、六种相位和两个纵向弹道 | 两版都从已经放置的状态起步，沿途按相对位移检查碰撞，40 帧后检查间距。让 AI 不去放置无法绕过这题 |
| `cohort` 1–48 | 取实测 `Jump` 第 7–25 帧的相对位移，变化初速度、移速、方向和其他目标 | 从第 22 帧起检查与 857.0 的接触。仅重建一次跳跃 |
| [`blocked`](../tests/bench/blocked.lua) 1–96 | 复现 1.121 蛛房、移除大便的对照、仅能从侧面打开通道的变体，各 32 场 | 每堆假设需 4 发。看实际破坏数 `broken`、撞石数 `stone`、击杀所需的 6 次命中和清房用时。500 帧后超时，模拟不会自动开门 |
| [`arc`](../tests/bench/impact.lua) 1–96 | 四档速度、两侧来弹、四种偏移，地面投影进入角色附近，12、16 或 20 帧后爆炸 | 核对预定时刻的间距，按半径 80 加角色半径判定。用受控下降段测试，未模拟敌人完整攻击周期 |
| [`fuse`](../tests/bench/impact.lua) 1–48 | 从 1.1008 第 247 帧的起步速度和位置出发，镜像摆放石头与 TNT | 假设已有一颗泪弹飞向 TNT，分别在 9、12、15 帧后触发。原始日志没有该泪弹的逐帧轨迹 |

原来的 `cross`、`waves`、`curve` 在 `full` 和 `holdout` 中各有合计 120 场。可在这两组之外用 `--scenes cross waves curve after --start 8001 --count 180` 复查追加样本。场景编号用于选择模拟输入。

## 怎样加一个新用例

编辑 [item-lab.json](../tests/fixtures/item-lab.json)。评分来自实际的 [Build.read](../isaac_speedrun_ai/speedrun_ai/build.lua) 和 [Resources.pickup](../isaac_speedrun_ai/speedrun_ai/resources.lua)，两个版本各有独立的 Lua 运行环境。输入只使用数字、列表和普通文本。

- `offers` 按道具 ID 填写测试用的 [ItemConfig](https://wofsauge.github.io/IsaacDocs/rep/ItemConfig_Item.html) 数值，顺序为类型、品质、魂心、黑心、心之容器、钥匙、炸弹、金币。类型 1、3、4 分别为被动、主动、跟班。省略的奖励按零处理。这里可以控制品质和价格，不能据此推断真实道具池或出现率。
- `profiles` 中每种背包都会生成免费、15 枚金币、一颗红心三种报价。默认模拟普通以撒，属性、持有物和可支付资源都能单独修改。持有物列表只改变持有判断，伤害、移速、射击间隔等需要填写已结算值。
- `checks` 每行依次填写说明、道具 ID、覆盖字段和预期。`take`、`skip` 检查单件道具是否可选。`higher`、`lower` 比较移除持有物、飞行和回形针标记后的对照分数，其余属性保持不变。已有真实反例优先加成对检查，例如第六层有道具房和没有道具房两种状态。
- 用 `--pack 文件路径` 指定单独的试验集。默认 `--gate strict` 要求所有选中的检查通过，`regressions` 只拦截从对变错，`off` 只显示结果。过滤后检查数可能是零，留意输出分母。

以下两行可以放在 `checks` 数组中。第一项验证考虑双发之后是否更愿意取得牵引光束，第二项验证它不能突破余额限制。

```json
[
  ["双发配牵引", 397, {"held":[245], "damage":2.8}, "higher"],
  ["差一枚金币", 397, {"held":[245], "damage":2.8, "price":15, "coins":14}, "skip"]
]
```

## 一局实测，多次复用

1. 在隔离测试副本里开 `logDecisions`，按[原采集流程](../README.md#本地复盘)保留日志。AI 仍默认手动开启。没有打开日志时不会为了实验扫描持有物。
2. 1.1.9 的 [Recorder](../isaac_speedrun_ai/speedrun_ai/recorder.lua) 在底座首次评估或日志中的状态、评分、理由、位置、资源改变时写入 `Offer1`。同一时刻的底座共用一次持有物采样。记录主攻击、相关泪弹标记、已结算属性、生命、主动栏、原版道具持有状态、价格、道具配置和本次绕路估计。记录按单次估值独立使用。仅绕路长度改变时不会每帧重复写。
3. 用 `--logs` 指定日志文件或目录，目录只读直接下属的 `*.log`。在原版本上加 `--verify-log` 要求记录条数大于零且每条评分和可选性一致。未还原的背包状态、道具覆盖、配置差异应先查清。之后比较不同版本时移除该参数，保留预期的变化。

```powershell
$v = 'dist/IsaacSpeedrunAI-1.1.9.zip'
$sample = '.offline/runs/full/full119b-GZA0-BMWS.log'
.\Run-OfflineTests.cmd items $v $v --logs $sample --verify-log --gate off
.\Run-OfflineTests.cmd items $v isaac_speedrun_ai --logs .offline/runs/full
```

做同版回放时只选该版本的日志。示例中的文件仅在采集机器上存在。`--gate off` 用于单独校验原包的日志一致性，跳过后来添加的策略要求。`--verify-log` 仍会对空记录或分数、可选性不一致返回非零。

| 报告来源 | 实际含义 |
| --- | --- |
| 实录回放 | 用 `Offer1` 原始输入重算单个底座，显示当时的可选性与分数。尚未还原完整房间路径、相邻商品、拾取和后续随机数 |
| 实录道具试算 | 新记录的道具配置与内置样例不同，自动套入每个测试背包，生成独立的免费样本 |
| 属性试算 | 从普通泪弹进房记录提取楼层、伤害与射击间隔，按三元组去重，测试绕路 40 帧的八种免费道具。旧日志缺少完整背包，不能还原当时的真实决策 |

## 战斗实验的边界

[choice](../tests/bench/choice.lua) 使用控制器真正给出的移动和道具指令。模拟器以距离 25 为触碰条件，重置只验证按键，不预测重置结果。12 组选择题的预期是设计目标，镜像和速度变体用于排查执行问题。测试房中可以出现人为搭配的不同品质或价格。

[coast](../tests/bench/coast.lua) 使用 4 个入场位置与初速度、4 档移速、左右镜像和 2 类选择。用每次位移形成的线段检查碰撞。第一个位置取自 `V9JE 2M9B` 第 22930 帧，之后使用普通阻尼，没有重现火星持续冲刺。

[volley](../tests/bench/scenes.lua) 每连续四个编号依次为基础、20/20、牵引光束、两者同持。模拟 20/20 双发和伤害修正、牵引光束随角色移动和转向，参考 [20/20](https://bindingofisaacrebirth.wiki.gg/wiki/20%2F20) 与 [Tractor Beam](https://bindingofisaacrebirth.wiki.gg/wiki/Tractor_Beam)。眼距、飞行寿命、移动轨迹和碰撞均为近似。两发逐颗计数。保留原 288 场的射程假设，以便和 1.1.9 对照。

[bundle](../tests/bench/bundle.lua) 给 14 枚金币，每件 7 枚。每次实际触碰才扣款、移除商品并结算持有物。1–48 号让 AI 在三件中选两件，49–96 号只提供双发和牵引，97–144 号只提供双发和增伤。间隔 48 的三场使用相同敌人和初始条件。这里采用实测牵引射程 360，增伤按 +1，刻意提高了竞争商品的测试品质。比较实际购买、购物帧、战斗帧、命中和受伤。未模拟动画锁定时间。完整回归里的 `volley` 和 `bundle` 不能直接跨组相减。

[finish](../tests/bench/finish.lua) 检查普通宝箱和需要离开触发区再接触的宝箱。暂按离开 90 单位计算，实际距离未测定。[curtain](../tests/bench/curtain.lua) 用 `CLJ8 KLJ2` 的地形和弹速，左右出口各试 29 种相位和 4 档移速。[twin](../tests/bench/twin.lua) 从 `GZA0 BMWS` 的四段受伤前状态开始，只模拟追击主体 26 帧。

[charm](../tests/bench/charm.lua) 来自 `R1GH 1P28` 的 1.10006 房。固定一个处于魅惑状态、仍阻止开门的敌人和它留下的红色地面效果，检查是否及时离开危险区并至少对准一次。模拟不把瞄准记为命中，实机用独立测试局验证能否清房。永久友方、玩家来源的地面效果和不会阻止开门的魅惑对象在 [46_loadouts.lua](../tests/46_loadouts.lua) 单独检查。

[sky](../tests/bench/sky.lua) 假设光柱提前 7、10、13 或 16 帧可见。1.1.9 只避开可判断为敌方来源的效果，出现后按持续威胁处理。后续实测用 `Sky` 记录核对来源、子类型、大小和首次命中帧，未知来源不会自动当成敌方。相关说明见[光柱枚举](https://wofsauge.github.io/IsaacDocs/rep/enums/EffectVariant.html)。

