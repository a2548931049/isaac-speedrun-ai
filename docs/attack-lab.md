# 特异攻击离线实验室

从项目根目录双击 [Run-AttackLab.cmd](../Run-AttackLab.cmd)。默认将 [1.1.14 固定包](../dist/IsaacSpeedrunAI-1.1.14.zip) 与 [工作区](../isaac_speedrun_ai/) 比较，自动打开 `.offline/results/attacks/index.html`。两版内容相同时会核对结果能否重复。命令行也可以使用 `.\Run-OfflineTests.cmd attacks`。

实验室使用现有 Python、Lua 5.3、`lupa` 和本地 API 枚举缓存。换机按[缓存重建步骤](../HANDOFF.md#换电脑或重建缓存)准备一次。运行中不启动游戏、不联网、不读写存档。只传入可信的本地 Mod 目录或 ZIP，工具会执行其中的 Lua。

## 从一次实测到一条回归

### 无伤通关专项

[整局记录](no-hit/README.md)和短段测试分开核验。短段只重建受伤附近的部分实体。控制器只接收当前观测。每个变体的初始惯性、移速和镜像方向可以不同，怪物之后按固定记录移动。用下表选取片段，运行结果和已知失败见[测试报告](../TEST_REPORT.md)。

| 用例 | 变体数 | 主要检查 |
|---|---:|---|
| [windows](../tests/attacks/windows.json) | 168 | 跳跃中途、滑行落地、陷坑张开、水平光束和刺块折返 |
| [crossfire](../tests/attacks/crossfire.json) | 264 | 十字弹释放、蓄力冲刺和移动面具 |
| [retreat](../tests/attacks/retreat.json) | 48 | 死角中的撤离空间和转向加速 |
| [waves](../tests/attacks/waves.json) | 72 | 变速弹、显式减速、生成火焰和墙边窄缝 |
| [opening](../tests/attacks/opening.json) | 150 | 首伤采集中的冲刺、跳跃、追击和蓄力光束 |
| [approach](../tests/attacks/approach.json) | 144 | 原速记录中的大体型敌人、突然加速和墙角射击 |
| [pursuit](../tests/attacks/pursuit.json) | 96 | 高速移动后的弹流、跟随光束、非接触爆炸和近墙追击 |
| [fire](../tests/attacks/fire.json) | 168 | 同一枚燃烧炸弹在 7 个起始时刻的近身接触，使用 1.1.26 作为直接对照 |

```powershell
$old = 'dist/IsaacSpeedrunAI-1.1.18.zip'
$new = 'dist/IsaacSpeedrunAI-1.1.27.zip'
.\Run-OfflineTests.cmd attacks $old $new --pack tests/attacks/waves.json --out .offline/results/waves
.\Run-OfflineTests.cmd attacks $old $new --pack tests/attacks/crossfire.json --case k1kcltsz-12902 --variant 4
```

弹体可附加整数 `flags` 和非负整数 `age`，分别为第一次观察时的 `ProjectileFlags` 和 `FrameCount`。后续帧龄逐帧增加。控制器仍需自行预测位移。几何判定器只看实际轨迹与生效区间。镜像 44.1 时，V1 是原点坐标，TargetPosition 是相对方向。99.0 冲刺时的 TargetPosition 也按方向镜像。

身体轨迹可以用 `passive: true` 表示无接触伤害，用 `invulnerable: true` 表示无法攻击。两者分别控制接触和可攻击性。被动实体的爆炸范围另外用 `blast` 做末帧评分。可见炸弹使用 `bomb`，会向控制器提供当前坐标、速度和类型，测试只判定所设接触范围。

追踪炸弹会跟随当前走位，另用闭环模拟测试。`pincer` 有两枚起始时隔开的追踪炸弹，`chest` 有一枚从玩家脚下出现的追踪炸弹。两组分离后都模拟重新贴近时的推挤。后者用旋转后的合成布局复查纵向通道，另检查地刺接触。爆炸只在设定的爆炸帧按距离判定，控制器无法读取该时刻。用 `--scenes chest --count 768` 运行两批起点、速度、追踪强度和计时不同的测试。

### 早期回归组

[高速冲刺专项](../tests/attacks/rush.json)包括两段原速训练场的 55.2 本体接触和一段自然局的击杀后爆炸。执行 `.\Run-OfflineTests.cmd attacks dist/IsaacSpeedrunAI-1.1.15.zip isaac_speedrun_ai --pack tests/attacks/rush.json --out .offline/results/rush` 跑 78 对。每个实体可用 `health` 指定按帧生效的血量读数。只在判定器中使用 `blast` 圆形范围，控制器无法预先看见爆炸。实际爆心和半径仍为估计值。

[绕行蝇专项](../tests/attacks/orbit.json)含 3 场原速实测中 6 次 96.0 掉血的最后 16 帧。执行 `.\Run-AttackLab.cmd --pack tests/attacks/orbit.json --out .offline/results/orbit` 查看 144 对短段。只有实测的 `parent` 编号会建立父子关系，原始 `kw073ky3-22010` 在观测缺失时仍保留零速度。玩家初速由上一帧位移估计，敌人的血量和玩家冷却采用假设值，固定轨迹不会响应新输入。

1. 先用 `--quick` 看原起点。点左侧片段，观察蓝色当前轨迹和橙色实录点何时分开。只有原起点显示实录采样。相同 Lua 在简化环境里也可能走出不同路线。
2. 点“定位首触”回看前几帧。每帧先检查接触，再调用控制器。红色表示重叠，虚线表示已出现但尚未生效的对象。绿线是从当前轨迹分出的参考方向。若需要在危险对象首次出现前转向，优先检查更早的动画、站位与预警信号。
3. 在下方把范围改为“所有片段”，筛选“新增接触”或“未找到可避路径”。点击表格行进入对应变体。复制命令可复测当前输入。点“导出场景”得到一个能编辑的 JSON 数组。
4. 改过控制器后先重跑旧接触，再跑全组检查新退步。最后使用原有[全量回归和综合场景](../tests/OFFLINE.md)验证通行、输出与清场。短段的无接触数量不能替代整局结果。

```powershell
.\Run-AttackLab.cmd --quick
.\Run-AttackLab.cmd --case r1gh1p28-8424 --variant 1
.\Run-AttackLab.cmd --rerun .offline/results/attacks/report.json
.\Run-AttackLab.cmd --jobs 4
.\Run-AttackLab.cmd dist/IsaacSpeedrunAI-1.1.8.zip dist/IsaacSpeedrunAI-1.1.14.zip --out .offline/results/attack-pair
```

默认 `--gate regressions` 在任意一对从无接触变为接触时返回 1。`--gate strict` 要求候选全组无接触。`--gate off` 只观察差异。错误输入或运行失败也会返回非零。上面最后一条命令有 4 个已知反例，见[验证记录](../TEST_REPORT.md)。

## 导入掉血记录

```powershell
.\Run-AttackLab.cmd --logs .offline/runs/full
.\Run-AttackLab.cmd --pack .offline/results/attack-import/scenes.json --case kw073ky3-22010
.\Run-AttackLab.cmd --rerun .offline/results/attack-import/report.json
```

`--logs` 可传一个或多个文件、目录。目录只取第一层的 `*.log`。使用[采集工具](../tools/capture_run.py)保存的决策日志，也可传含有相同标记的 `log.txt`。以后采集时需要开启 `logDecisions`。导入不依赖 IsaacProbe。

- [提取器](../tests/attack_log.py)复用已有的接管段划分、伤害请求和血量变化匹配。只保留同一段内、掉血前 0–2 帧有唯一可关联请求的案例。截取请求前至多 15 帧和请求当帧。遇到采样间隔超过 3 帧、无敌期或换房会截断。种子和帧号相同的记录只保留一份。
- 普通接触与弹体需要相同类型和实体 ID 的连续坐标。保留原来报告的速度，包括零。缺末帧时用最近两次观测的位置差外推一帧。地面残留按实体分开保留，激光只导入有实体 ID 的射线。旧策略预测出的 ID 0 射线不会传给新控制器。
- 先核对简化几何是否覆盖当时的记录点。来源不清、碰撞假设与掉血点不符、缺网格或时间证据不足时跳过。报告列出原因，`skipped.csv` 保留种子、版本、接管段、帧号和来源。固定样本仅含重建所需数值，原始日志和衍生报告留在 `.offline`。
- 导入只表示观测支持一个局部假设。日志的最近威胁随玩家位置变化，未入选的对象可能已经存在。首见帧仅指该对象在本片段首次提供给控制器的时刻。库存组合、完整敌人列表和进段前的控制器记忆无法恢复。

## 测量接触时间的不确定性

```powershell
.\Run-AttackLab.cmd --case sky-edge --shift -3 -2 -1 0 1 2 3 4 5
```

将片段中所有显式 `active` 区间同时平移指定帧数，其他字段保持不变。每档独立报告，区间必须在对象可见期内。可配合 `--quick` 只检查原起点。若判断对一两帧的误差很敏感，优先采集更准确的接触帧。实测空缺时保留多组假设。

## 编辑或新增场景

参考 [14 个内置片段](../tests/attacks/cases.json)。将下面的最小示例保存为 `.offline/my-attack.json`，运行 `.\Run-AttackLab.cmd --pack .offline/my-attack.json`。它有一束延时生效的光柱和一枚横穿的弹体。

```json
[
  {
    "id": "cross-light",
    "name": "光柱与横穿弹",
    "ticks": 18,
    "player": [320,280,0,0],
    "speed": 1.0,
    "actors": [
      {"kind":"sky","source":102,"sub":2,"r":10,"radius":15,"path":[[1,320,280,0,0]],"active":[10,11]},
      {"kind":"shot","r":6,"path":[[1,220,253,8,0],[18,356,253,8,0]]}
    ]
  }
]
```

| 字段 | 约定 |
| --- | --- |
| `id`、`ticks` | 唯一英文数字 ID，可含短横线和下划线。时长 2–300 帧，从 1 计数 |
| `player`、`speed`、`drift` | 初始位置 X、Y、速度 X、Y。移速。扰动轴默认 x，设为 y 可改为纵向。1 号固定原输入。原移速加 0.8、1.0、1.3、1.75 去重，分别配合 0、−1.5、+1.5 初速偏移及水平镜像 |
| `grid` | 可选含边界的字符串数组，默认 15 × 9。格中心从 (40,120) 起，间距 40。`#` 墙、`.` 空地、`x` 石块、`~` 坑、`p` 可破坏障碍、`s` 地刺、`!` 带刺石块、`+` 踏板。片段内地形不变化 |
| `kind` | `body` 需填 NPC 的 `type`，可填 `variant`、`sub`、`boss`、`anim`、起始动画帧 `frame`、`v1`、`target` 和开头无碰撞的帧数 `air`。其余支持 `shot`、`beam`、`ring`、`sky`、`pool`、`spike` |
| `path` | 普通关键帧为 [帧号, X, Y, 报告速度 X, 报告速度 Y]。激光专用 [帧号, X, Y, 观测端点偏移 X, 偏移 Y, 剩余时间]。按帧号严格递增，线性插值，末点保持至 `end` 或片段末帧。移动对象需给出后续位置 |
| `r`、`radius`、`active` | `r` 为提供给控制器的大小。可用 `radius` 单独指定接触半径。闭区间 `[开始,结束]` 仅用于判定，默认整个可见期。角色半径固定为 10 |
| 其他参数 | `sky` 需给出敌方 `source`。`pool` 使用效果变体，如 22 或 23。`ring` 需给出圆环半径 `ring`。`beam` 的 `axis` 可单独指定判定端点相对起点的偏移，`turn` 为报告的每帧旋转角度 |

## 运行与报告

[模拟器](../tests/attacks/sim.lua)为每场重建房间、角色和控制器。每次调用真实的 `Pilot:tick`，用已有[惯性与墙体模型](../tests/bench/movement.lua)推进玩家。攻击轨迹固定，改变输入会改变后续玩家位置。判定器只在逻辑帧采样圆、有限线段和空心圆环的边界。高速运动可能在两个采样点间穿过。未模拟敌人响应、无敌帧结算、真实扣血或击杀。

找到首次接触后从前一帧开始向前搜索，每个起点试 16 个等角方向和一次松开方向键，保持到段尾。首先选择最晚可行帧，再选该帧中最小余量最大的方向。使用未来轨迹的搜索只在事后进行。找不到恒定输入时仍可能存在多次转向的解。

结果目录位于 `.offline/results/`。默认、快测、日志导入、自定义、单段、时间扫描和失败重跑分别写入 `attacks`、`attack-quick`、`attack-import`、`attack-custom`、`attack-case`、`attack-timing`、`attack-rerun`。每组更新同名文件，用 `--out` 单独保存重要基线。每份报告包含可离线打开的 `index.html`、`cases.csv`、可再输入的 `scenes.json` 和含逐帧数据、版本与输入指纹的 `report.json`。重跑读取报告中冻结的场景与接触变体，默认重新比较 1.1.14 和工作区。复测其他组合时请一并指定两个版本。
