# 离线测试与逐场复盘

在项目根目录使用 PowerShell。全程使用本机的 Python、Lua 5.3 和枚举缓存。工具不会启动游戏、操作存档或安装 Mod。换机时见 [缓存重建步骤](../HANDOFF.md#换电脑或重建缓存)。

## 日常改动

1. 双击 [Run-OfflineAudit.cmd](../Run-OfflineAudit.cmd)，或运行 `.\Run-OfflineTests.cmd audit`。打开 `.offline/results/smoke/index.html`，按场景或移速看退步。两份代码的 Lua 指纹一致时，只能验证结果是否可重复。
2. 在报告的“逐场复现”里点“复制命令”，粘贴到项目 PowerShell。单场轨迹保存在 `.offline/results/trace/index.html`。拖动进度可看两版的位置、目标和首次分歧。数字是用例序号。
3. 修改后用 `--rerun` 快速重测上一批未通过、受击、回退或变慢的用例。再跑原组，避免漏掉新退步。交付前跑 `all` 和 `audit --suite full`。改变地图规划时另跑 `routes` 和 `cycle`。

```powershell
.\Run-OfflineTests.cmd quick
.\Run-OfflineTests.cmd audit
.\Run-OfflineTests.cmd audit --scenes spikes-back --start 13 --count 1 --trace
.\Run-OfflineTests.cmd audit --scenes budget --start 2 --count 1 --trace
.\Run-OfflineTests.cmd audit --rerun .offline/results/smoke/report.json
.\Run-OfflineTests.cmd audit --suite routes --gate strict
.\Run-OfflineTests.cmd audit --suite cycle --gate strict
.\Run-OfflineTests.cmd audit --suite full
.\Run-OfflineTests.cmd all
```

| 命令或 `audit --suite` 参数 | 覆盖范围 |
| --- | --- |
| `quick`、`all`、`tools` | 137 项快测、364 项 Lua 回归加 5 组工具自检、只跑工具自检。工具自检使用冻结的发行包验证旧故障能复现 |
| `smoke` | 17 场重点用例，含低速追踪、多波弹幕 1002、追兵 1017 和两个寻路问题 |
| `routes` | 16 个入口、正反各 48 个错峰地刺、24 个资源绕路、64 个移动刺块 |
| `cycle` | 960 场，四档移速 × 120 个起步时刻 × 两个方向，适用于原样本周期 |
| `full` | 1,208 场，包含 routes、144 个追踪场景及 9 组战斗和残弹场景，各 96 场（1001–1096）。不含其余起步时刻 |
| `holdout` | 216 场预留验证，9 组各 24 场（2001–2024）。避免用这些序号反复调参 |

## 对照与门槛

`audit` 默认比较 1.1.0 ZIP 和工作目录，每次重算待测版本。旧命令 `compare` 仍然从 1.0.0 开始，默认不缓存、不阻断。两者都能在参数前传入两个本地 ZIP 或 Mod 目录，自定义场景默认从 1 开始、每组 24 场。测试会运行其中的 Lua，仅使用自己信任的文件。

```powershell
.\Run-OfflineTests.cmd compare dist/IsaacSpeedrunAI-1.0.0.zip dist/IsaacSpeedrunAI-1.1.0.zip --scenes waves pursuit --start 1001 --count 96 --csv .offline/results/history
.\Run-OfflineTests.cmd audit --scenes hunter --count 144 --slow 10 --gate performance
.\Run-OfflineTests.cmd audit --suite smoke --fresh --jobs 1
.\Run-OfflineTests.cmd audit --help
```

- `--gate regressions` 是 audit 默认值。任一配对出现新增失败、超时、更多受击或更多折返帧，命令返回 1。旧问题继续列出。
- `--gate strict` 还要求待测的每一场都通过且无伤。适合导航专项。防守场景存活到时限即可算通过，必须另看无伤。
- `--gate performance` 还拦截两版都通过且变慢至少 15 帧的场次，可用 `--slow N` 调整。慢场次按帧差排序。`--gate off` 只观察。参数错误或运行失败也会返回非零，需检查输出。
- P95 取排序后第 ⌈0.95 × 场数⌉ 项。均值、P95 均包含超时。ms/tick 包含框架开销，受并行负载影响，测耗时宜用 `--jobs 1 --fresh`。模拟帧无法换算成实机 FPS。

每个预设报告都在 `.offline/results/<组名>/`，临时场景为 `custom`，重跑为 `rerun`，逐帧为 `trace`。同组输出会更新。用 `--csv 目录` 指定独立目录。包含两版逐场 CSV、差异 `diff.csv`、机器可读的 `report.json` 和无需联网的 `index.html`。逐帧模式还生成双方的输入 CSV，建议配合 `--count 1`。重跑仅读取报告中的场景和编号，默认用当前的 audit 版本组合。若之前传了其他版本、样本或 `--legacy`，重跑时也需传入。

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
```

`samples` 校验两种受支持的片段。可以给 `audit` 或 `compare` 传相同的日志选项。报告只使用抽取的字段，复现命令会包含自定义输入的路径。分享前检查路径。普通运行日志仍用 `report`，默认关闭的日志开关及采样频率见 [README](../README.md#本地复盘)。

- 入口验证交易房返回、采样位置、入口格和 replan 事件。场景模拟 15×9 房间，离开 90 单位解除保护。该阈值没有经过近门实机复测。
- 地刺使用 1.953 房间的 12 个格子，按房间帧推断收起、升起各自时长及相位，再逐格验证全部观测。需要同次进房内间隔不超过 30 帧的两种状态切换。房间几何仍由测试定义，正反方向只交换出生门与目标门。前 48 个编号保留原来的十帧采样，49–480 补齐其余偏移。碰刺按首次接触记 1，折返数为选择返回动作的帧数。
- 资源绕路中，连续两把锁和单石头通道竞争。每组三例依次持有 0、1、2 把钥匙，均有一枚炸弹。四档速度、上下镜像各测一遍。只在角色实际到达范围时支付资源，简化了开锁与破障动画。
- 逐帧模式展示合成场景的闭环模拟。对照动作、目标及按键找出首次分歧，之后两版位置可不同。旧日志每 90 帧一次的采样不足以恢复实机逐帧输入，也不能凭游戏种子生成完整楼层。
