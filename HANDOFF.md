# Isaac Speedrun AI 1.1.49 交接

新对话先读 [阶段任务与当前进度](PROGRESS.md)。下文保留各版本的技术细节和历史记录。

**2026-12-20 · 1.1.49 完成 s48/a48 实机反例逐帧归因、双子精修与三代同条件对照验证，测试已停止。** [本轮完整报告](docs/four-149/README.md) · [45 局三代加速筛选明细](docs/four-149/runs.csv) · [AI 1.1.49 包](dist/IsaacSpeedrunAI-1.1.49.zip)（SHA-256 `79cb3c3cc27eea92586e2b80110b10dc9bd0e4f622d95e20e1a6080071e2d14a`，Lua 指纹 `08ce46a620`）· [配套 7 倍训练场](dist/IsaacArena-0.1.4-AI-1.1.49.zip)（SHA-256 `c356179f8ca1e043d3e233f8bed20700cd61f6eacbe0c98606dd130cd7d379eb`）。

- **安全与隔离状态**：本轮 2 批演武场（16 场）与 15 局 7 倍随机新局（`s49_01..15`）全部在隐藏 Win32 桌面 `IsaacTestDesktop`、存档只读与关闭 SteamCloud 条件下运行，游戏进程已全部退出，`.offline/eval149/originals.csv` 的 **91 份原文件哈希** 与 `modstate.csv` 的 **8 组模组开关** 每次运行前后 100% 一致（本机日常安装目录 `mods/isaac_speedrun_ai` 仍保持 1.1.47 原状未覆盖），已写入 `.offline/eval149/STOP`（实体目录通过 NTFS Junction 落盘于 `E:\C盘迁移\luoli-20261217\Isaac-test-history\eval149`；上一轮 `.offline/eval148/STOP` 保持未改动）。
- **关键实机取证与改动**：
  1. **无伤刚体与高空落石过滤（`sense.lua`）**：将 `CollisionDamage == 0`、`ENTCOLL_PLAYERONLY` 的 `302.0`（Stoney）建模为 `"slot"` 刚体阻挡（消除 `s48_01 / s48_13` 闪避时被顶回弹幕）；将 `Height < -48` 高空弹体的垂向落地 `safeFor` 计算泛化至所有非爆炸非全高度弹体（消除 `s48_04` `916.0` Bumbino 无碰撞天花板碎石误导角色撞向贴地横石）。
  2. **推进毒液波与毒液权重修正（`sense.lua`）**：`304.0`（Blind Creep）在 `PutAway` 前 `12` 帧保持走廊预警，并根据新刷出的成对红毒液池沿推进向量外推未来 `+40 / +80 / +120` 像素 `"landing"` 区（`s48_14`）；将伤害型 `CREEP_RED / GREEN / YELLOW` 权重由 `1.0` 提至 `1.55`，对齐追兵本体权重（消除 `s48_12` 为躲飞虫外扩缓冲而踩进真毒液）。
  3. **精英冲刺非对称脱离、飞蝇圆弧与清房永恒苍蝇（`sense.lua`, `forecast.lua`, `pilot.lua`, `objectives.lua`）**：红精英 `261.0.2` 冲刺速度上限提至 `22.8`（`dashPace = 21`），`prepareAttack` 在贴墙蓄力单侧净空不足时设置 `w.side` 朝向房间内侧引导（`s48_09` 回放最小间距 `-2.51 -> +103.99`）；`222.0` 新增绕 `TargetPosition` 圆弧轨道预测 `ringFly`（`s48_02 / s48_13`）；`96.0` 在 `follow` 清房态提前调用 `Forecast.prepare` 预热锚点角速度记忆并对锚点 `76` 像素内网格加价绕行（`s48_15`）。
  4. **双子软顶、Steven 追击与 L 房边界墙 `localSpan`（`twins.lua`, `motion.lua`, `arena.lua`）**：`Twins.approach` 在 `79.2` 已处 `< 60` 像素墙带时禁止反向锁死 `s.ghost`，并将 `s.ghost` 单步惩罚封顶为 `80 * min(3.2, max(0, 4 - gap))^2`（`<= 819`）；`79.1`（Steven）及高速 `79.10 / 79.11` 纳入 `s.pursuit`（`s48_10`）；`Arena:localSpan` 仅检测 2 格内真实墙壁 `z.wall`（兼顾 L 房内凹墙夹角与 `guts / blocked / recovery` 室内岩石射击轴线零减速）。
- **离线门禁与 7 倍实机结果边界**：965 处枚举检查、1,190 条 Lua 断言（新增 `tests/67_live149.lua`）、89 项 Python 工具测试全过；`4,006` 对 `lab` 通过 `--gate performance`（0 新增失败、0 新增受击、0 超阈值变慢，38 组耗时全数 `0/0/N` 对齐）；`twins-60` `872 -> 897 / 1,024`（`+25 / -0`），`twins-entry/slide/pulse` `975 -> 984 / 1,152`（`+10 / -1`，保留 `#1064`），`attacks` `216 -> 216`（0 退步），`s48` `IR2` 回放接触 `4 -> 3`（0 退步）。7 倍 `IsaacArena` `2a / 5.3321` 16 场保持 `16/16` 清房、受击 `30 -> 18`（`-40%`）、全程无伤 `3/16 (18.8%) -> 7/16 (43.8%)`；7 倍随机新局筛选（目标 `7x`，实测 `2.50x`）首层普通房 `15/15 (100%)` 零伤、无伤进三层 `7/15 -> 9/15 (60.0%)`、无伤抵三层首领或四层 `5/15 -> 7/15 (46.7%)`、无伤进四层 `4/15 (26.7%)`、中位无伤帧 `4,256 -> 4,665`。上述加速数据不折算为原速达标率；下一轮优先攻克 `1.471` 刚进房双连 `GRID_SPIKES_ONOFF` 盲周期过桥（`s49_15`）及首领专项（`63.0`、`79.0`、`237.2`、`261.1`、`28.2`）。

---

## 1.1.48 历史交接

**2026-12-20 · 1.1.48 完成 7 倍实机校准、软势场重构与同条件成长验证，测试已停止。** [本轮完整报告](docs/four-148/README.md) · [30 局加速筛选明细](docs/four-148/runs.csv) · [AI 1.1.48 包](dist/IsaacSpeedrunAI-1.1.48.zip)（SHA-256 `ba4a1dae04b2daacbb9d8f33579c10134d766456466f46b29b860d67783a0162`，Lua 指纹 `cbf4924692`）· [配套 7 倍训练场](dist/IsaacArena-0.1.4-AI-1.1.48.zip)（SHA-256 `0b7404c6b9f948d0e6a6228f7a6980b9045896d234252969add422973b84fc72`）。

- **安全与隔离状态**：存档已通过 `tools/Backup-IsaacSaves.ps1` 备份至 `Documents\Isaac-Backups\Repentance-20261220-043257-822`；1.1.47 初始仓库状态已保存至本地 Git 标签 `v1.1.47-base`（`71de8af`）。本轮全部 6 批演武场（48 场）与 30 局 7 倍随机新局均在隐藏 Win32 桌面 `IsaacTestDesktop`、存档只读与 SteamCloud 关闭条件下运行，游戏进程已全部退出，`.offline/eval148/originals.csv` 的 **91 份原文件哈希** 与 `modstate.csv` 的 **8 组模组开关** 100% 一致（本机日常安装目录 `mods/isaac_speedrun_ai` 仍保持 1.1.47 原状未覆盖），已写入 `.offline/eval148/STOP`（实体目录通过 NTFS Junction 落盘于 `E:\C盘迁移\luoli-20261217\Isaac-test-history\eval148` 以保护 C 盘余量）。
- **关键实机发现与改动**：
  1. `2a / 5.3321` 中 `79.2` 首帧自动生成 `79.12`，追击速度 `p90 = 7.33`、`max = 9.03`；1.1.47 中 `s.gemini` 仅匹配 `79.0`，导致 `Twins.prepare` 让位期间丢失 `s.pursuit` 转向预测，且 `79.12` 全房宽 `1.25` 权重猜测线反压 `79.2` 本体（`1.0`），加之 `steer` 无 60 帧后退出条件，造成实机阵亡翻倍（`8/16` 阵亡）。1.1.48 为 `79.2` 常驻保持非掩体态 `s.pursuit`（`pace = max(6.6, speed)`，本体权重 `1.55`），将 `79.12` 未证实水平线改为单侧朝玩家延伸、权重 `0.38`，支持 `<= 9` 帧短中断净空续接（解决 `twins-pulse #1046`）与 `62` 帧绕石交还，实机 16 场达 `16/16` 清房、`0` 阵亡、受击 `80 -> 30`、无伤 `0/16 -> 3/16`。
  2. `arena.lua` 新增 `Arena:pocketMap(avoid)` 识别岩石/墙壁/毒液火堆构成的 L 形墙角与三面 U 形袋（贯通直走廊为 `0`），在自由风筝（`not point` 且让位 `s.coverX / s.bloat / s.touchdown`）中抑制无弹幕退入死角。
  3. 补齐 `220.0` `Attack01` 前摇、`261.0 / 220.0` 高速冲刺前方 `285` 像素横向脱离走廊、`1000.1` 触发 `Blast.chain` 的 `GRID_TNT / GRID_ROCK_BOMB` 连环爆炸避险、非绿胖抛射爆心 `lead = 11`、速通屏蔽 `240` 实验性治疗、`Patrol.steer` 贴石可行半径收缩，以及 `49.1`、`265.0`、`268.0`、`84.0`、`84.10` 首领危险预判。
- **离线与加速结果边界**：955 处枚举检查、1,180 条 Lua 断言、全部 Python 工具测试通过；`4,006` 对 `lab` 综合回归 `Gate regressions: OK`（0 新增失败/受击/超阈值变慢）；`twins-60` `466 -> 872 / 1024`，`twins-entry/slide/pulse` `592 -> 976 / 1152`；7 倍随机新局筛选无伤进四层 `2/15 (13.3%) -> 4/15 (26.7%)`（目标 `7x`，实测有效倍率 `2.82x` 与 `2.61x`）。上述加速数据不折算为原速达标率；下一轮优先查 `s48_09` 红精英 `261.0.2`（`21.7` 像素/帧）、`s48_15` 清房后 `96.0` 环绕苍蝇、`s48_02/13` `222.0` 飞蝇急转及 `twins-60 #6434`。

---

## 1.1.47 历史交接

**2026-12-17 · 日常 AI 已从 1.1.27 升至 1.1.47。** [安装复核](TEST_REPORT.md)通过。安装版 Lua 指纹 `0fa275126c`，与工作区和候选包 `8b58e74e67` 仅差原有的 `logDecisions = true`。本机 `.offline/install-20261217-1.1.47/` 保留 `isaac_speedrun_ai-1.1.27/` 备份、安装哈希、开关清单和离线测试日志。旧批次 `.offline/four132/originals.csv` 记录的是 1.1.27，下次获准实机时按当时安装重新建立核对清单，保留旧记录与 STOP。此次没有启动游戏或追加实机授权，开发仍从光束 #1046 继续。

**开发测试默认使用用户编写的 Isaac Training。** 按[加速测试流程](docs/training.md#开发默认流程)执行。已获准的批量实机开发先用 7 倍档，指定敌人用内置时钟的 Arena，随机局用独立时钟。上轮六局是原速对照，历史启动脚本会拒绝加速日志，不能照搬。正式验收、关键时序复核和用户明确指定的测试保留原速。

**2026-12-17 · 1.1.47 停在光束 #1046，按用户要求总结交接。** [结果](docs/four-146/README.md) · [逐帧图](docs/four-146/index.html) · [复测](tests/OFFLINE.md)。1.1.45 `9d3bc7ceb5` 是对照，1.1.46 `20bb5a4acd` 是中间包，1.1.47 `8b58e74e67` 是工作区和冻结候选。新增 `speedrun_ai/twins.lua`，从 motion.lua 拆出双首领逻辑，复用原瞄准和输入。Twins.prepare 识别 79.2 与 79.12 组合，approach 保留旧走位，steer 选择靠外墙的石头，drive 处理惯性，clearStep 检查接下来两帧。晚到时用 sheltered 按观察速度推演 54 帧再决定是否进入。没有修改伤害或游戏物理。

4,006 对综合回归通过，逐行一致，保留 53 场受伤和 4 场选择失败。

**恢复点**　`twins-pulse #1046` 在 1.1.45 全程安全。1.1.46 与 1.1.47 第 13 帧出现模拟光束时让位给正常规划，光束本身没碰到，结束后第 33 帧追兵接触。普通无光束时三版都安全。旧版第 12 帧追兵卡在岩石左侧，新版已经开始绕过去。查 `mem.twinSlide.last` 与 `mem.twinCover.at` 的连续性、照射前的入场角度和光束消失后的退路。保持真实光束、弹幕、其他敌人优先。勿直接恢复过时输入。检查 #548、#656、#991、#1024 的预警风险和 #477、#5492。新一轮保留 24/36/48/60 帧分段，不能把同一起点重复相加。

**文件与授权**　C 盘曾满，已回写主要代码和发行包。测试树在 `D:\Temp\IsaacAI-opt146`，`verify` 是运行 all 的隔离副本，`.offline/opt146` 下有各版本的完整报告与脚本。项目根目录 `.offline/opt146` 保留关键逐场 CSV、日志与原型。对照和候选的 `qxsl-45.zip`、`qxsl-47.zip` 均为手动开始的 7 倍单场配置，`stage47` 为独立时钟随机局副本。仅核对文件，没有实机、安装、发布或新增授权。保留 `.offline/show135/STOP`，下轮先查磁盘余量。

## 1.1.45 历史交接

**2026-12-17 · 1.1.45 仅离线。** [结果与退步](docs/four-140/README.md) · [走位对照](docs/four-140/corner.html) · [命令](tests/OFFLINE.md)。对照 1.1.39 `a9ecb9a747`，最终包与工作区 `9d3bc7ceb5`。1.1.40–44 是离线中间包。Hunt.mixed 检查移动段间的最小距离，在可保留退出时机时微调方向。Forecast 对单个 55.1 预留冲刺末段，Aim 用加速估计泪弹交点，Danger 前四帧加强火堆内圈检查。Motion.twinCover 借石头阻挡 79.2，同时保留 79.12 的横向预警，看到实际光束或弹幕时交还常规规划。

1,150 条 Lua 断言和 89 项配套测试均通过，4,006 对综合逐行一致。本轮批次及原始逐场 CSV 见 `.offline/opt140`，最终包复测以 `45-*` 命名。开发组追踪数据在 `mixed-dev`（1.1.40），冲刺在 `42-dash-dev` 与 `42-dash-second`，后续版本仅调整双首领。双首领 #1–3832 用于开发，#3833–4856 是 1.1.45 冻结后的新组。追踪用至 #10516，冲刺用至 #5184。下一步优先看 36 帧接触与预警带穿越，不要把同一起点的 24、36 帧相加。缺少其他真实 79.2 遭遇，不能按 QXSL 的重算结果估计原速达标率。

只核对了文件。随机局副本 `.offline/opt140/stage45` 为独立 AI 加 7 倍时钟。定点两份 `.offline/opt140/qxsl-39.zip`、`qxsl-45.zip` 各自内置 7 倍时钟，手动开始、单场配置、房间 5.3321，放置 79.2，检查是否自行生成子体和真实部署位置。默认发行训练场仍用 1.121。实机授权没有增加，未安装或启动。保留 `.offline/show135/STOP`。本轮 C 盘一度满，恢复后已核验上轮报告和本轮发行包，实机前复查余量。

## 1.1.39 历史交接

**2026-12-17 · 1.1.39 仅离线。** [复盘与边界](docs/four-139/README.md) · [命令](tests/OFFLINE.md)。1.1.37 对照 `9ede70ae21`，中间包 1.1.38 `356f3a398c`，1.1.39 工作区与包 `a9ecb9a747`。Hunt.mixed 在普通炸弹滑动且仅剩混合二弹时，模拟先位移再转向，快追搜索 20 帧，慢追 16 帧并细分方向。Forecast 给 55.1 的冲刺终点留出转向空间，Danger 在冲刺与爆炸预警重合时给火堆多留 6 个单位。没有改变引擎实体或伤害结算。

原七例、1.1.38 的两个新反例、多起点回放和新组回归已完成。下一步查 #6953、#8732 的低阈值接触，#3222 中途最近 26.94，冲刺 #1793 和 #2452 终点更近。已用到 chain #8980、dash #2880。测试目录 `.offline/opt138/39-*`，逐场 CSV 仍在各子目录，本轮生成的 HTML 和 JSON 压缩留在 `.offline/opt138/audit-views.zip`。7 倍随机副本 `.offline/opt138/stage39` 与 Arena 一体包只核对文件，默认房间未改为专项。未安装或开局，保留 STOP。C 盘余量不到 1 GiB，实机前复查。

## 1.1.37 历史交接

**2026-12-16 · YAEN 前台展示结束，实机停止。** [实录与复测](docs/four-137/README.md) · [命令](tests/OFFLINE.md)。1.1.35 原速新局 YAEN XV27，t9777 无伤进第四层，t10699 在 1.990 首伤，t38763 第十层阵亡。13 次伤害和掉血。仅 1 局，已退出，保留 `.offline/show135/STOP` 和旧停止标记。退出返回菜单时生成的三份本地 persistentgamedata 已存入 `.offline/show135/A1/`。show.err 是归档前的额外文件告警，之后另行核对了原件、文件清单和开关，见 status.json 和 checked.json。不要直接复用该单次脚本。

工作区及 1.1.37 包 Lua 指纹 `9ede70ae21`，原速对照 1.1.35 为 `b803c18a08`。1.1.36 仅中间实验。最终对照在本机 `.offline/inspect136/v37-*`。已核对 7 倍 Arena 和随机局副本，未投入实机。优先修复高惯性追踪方向反转的 7 个新增接触，保留 #3222 和 55.1 短起点。不要用模拟 90 的距离推断真实伤害。下次实机前先检查 C 盘余量，演示期间曾低于 300 MiB。

## 1.1.35 历史交接

**2026-12-16 · 1.1.35 仅离线。** [测试证据](docs/four-135/README.md) · [复测命令](tests/OFFLINE.md)。AI 固定包与工作区指纹 `b803c18a08`。对照 1.1.34 的 `15843a93c3`，只改前摇准备和移动爆炸源逼近时的终点走位评分。两组 3,456 个窗口分别从 7、10 个接触减至 0，少 713 次出手机会。提前 7 帧压力组仍有三个 68.0 接触。L197 从首伤前 33–60 帧重算，最近中心距均超过 93，短起点仍有风险。没有实测爆炸半径。

下一步先查 1,200 个新起点里的五个新增近距离反例和 267.0 出手损失。保留 93 以内的 23 个新增退步。追兵随玩家转向的模拟在 [burst.lua](tests/bench/burst.lua)，只测单个移动爆炸源，QXSL 的混战并未覆盖。全部新场景今后按开发组使用。输出在本机 `.offline/inspect135/`，其中 `preflight` 是淘汰的试验版，`original` 和 `extra` 才是最终两包的前摇结果。7 倍随机局副本在 `natural-7x`。未安装，未启动游戏，保留 `.offline/four132/STOP` 和旧停止标记。

## 1.1.34 历史交接

**2026-12-16 · 1.1.34 仅离线。** [报告与反例](docs/four-134/README.md) · [复测](tests/OFFLINE.md)。工作区与固定包 Lua 指纹 `15843a93c3`，仅延长 267.0 低速 Charge 的末端预警。#923、#1049 均在第 22 帧避免了反向输入。3,456 对前摇窗口接触 10 → 7，无新增接触，出手机会 11,174 → 11,120。优先查提前释放的 7 例。两版的综合、单双追兵和围堵结果逐行一致。本机输出在 `.offline/inspect134/final-*`，另有 7 倍随机局副本 `natural-7x`。未安装，未启动游戏，保留所有停止标记，实机授权未追加。

[离线时机与退路检查](tests/replay/windows.py)用三段开发实录。1YKY 的反向输入和实际反向移动差两帧。QXSL 从 t3441 重算，前半段按 AI 行走，后半段还有 8/16 个固定方向可避让。L197 在 t4535 才开始改向，256 条两段路线没有一条全程达到规划预留，提前到 t4523 则有 58 条。后续需加入跟随转向。没有实测射线宽度或爆炸半径，不要用规划余量替代接触计分。

## 1.1.33 历史交接

**2026-12-16 · 攻击前摇和围堵脱围实验已停止。** 本轮 1.1.31 与 1.1.32 各三局已跑完。用户限定的实机次数已用尽，首伤或进入第四层即停。88 份文件和 8 组开关均已复核，本机日常安装仍为 1.1.27。保留 `.offline/four132/STOP` 和之前各批的停止标记。不自动续跑，不提交本机日志、备份或启动脚本。

- [逐局结论](docs/four-132/README.md) · [六局数据](docs/four-132/runs.csv) · [历史受伤前 36 帧](docs/four-132/replay/index.html)。1.1.31（A，`71c985759f`）2/3 无伤进第四层，1.1.32（B，`997c60d50a`）1/3。原速记录在本机 `.offline/four132/` 的 A1、B1、A2、B2、A3、B3。测试中没有记录到新版覆盖的三个首领前摇，追兵数量也不能证明改道真正发生。不要把专项模拟折算成达标率。
- 当前工作区和 [1.1.33 离线包](dist/IsaacSpeedrunAI-1.1.33.zip) 的 Lua 指纹为 `c21e6e3c66`。相对实测版进一步按移速和半径预留侧移距离，加入 260.0 移动发射者的准备动作。未装入游戏。固定包和回归条件见 [测试说明](tests/OFFLINE.md)。对 1.1.32 的 2,160 个前摇窗口减少 92 次接触并新增 2 次，保留 #923、#1049 反例，另有 #510、#1512 两版都接触。注意牺牲的出手机会。
- 下轮优先验证 `1YKY VXL6` 的 t5871–5888。实录提供了移动发射者的横坐标，没有实测射线宽度或释放后的持续方向。若再获准实机，用受控场景采集预警触发、取消和误躲，先验证方向、启动时刻与是否继续移动。检查 `QXSL C2SQ` t3465 的追击、光束预警与残留叠加，`L197 D0A8` t4559 的墙角爆炸。简单把追击模型推广到所有混战在 300 个模拟中新增 3 次接触，没有合入。上述种子已用于开发。

---

## 1.1.31 历史交接

**2026-12-16 · 本轮原速对照已完成并停止。** 用户授权 1.1.28 和候选组各三次，首伤或进入第四层即停，六次均已使用。游戏已退出，原件 88 份和模组开关 8 组一致。日常安装仍为 1.1.27。保留本机 `.offline/four129/STOP`、`.offline/normal127/STOP` 和旧的 `.offline/flawless/stop-after-current`。本机数据、备份和启动脚本不进 Git。

- [实测和离线复查](docs/four-130/README.md) · [六局明细](docs/four-130/runs.csv) · [走位对照](docs/four-130/first-hit/index.html)。1.1.28 和 [1.1.30](dist/IsaacSpeedrunAI-1.1.30.zip) 各 1/3 无伤进入第四层。1.1.29 只是中间实验，追击专项新增 20 个接触，未进游戏。1.1.30 加入条件式转向预判，修正了该退步，Lua 指纹 `2c27aef493`。原速样本为本机 `.offline/four129/` 中的 A1、B1、A2、B2、A3、B3，A 为 1.1.28，B 为 1.1.30。所有这些样本及变体以后只用于开发。
- 当前工作区和 [1.1.31 原包](dist/IsaacSpeedrunAI-1.1.31.zip) 一致，Lua 指纹 `71c985759f`。修正 `09VY X9LC` 暴露的清房残弹与地刺路径冲突。[192 个合成变体](docs/four-130/detour.csv)中踩刺 48 → 0，尚未实机复核。新一轮若获准实机，先固定此包，保持原速随机开局和原来的无伤口径。不要把 1.1.30 的结果写到新版名下。
- 下一轮先验证两类攻击准备阶段。`PMM2 BJJT` 的 t3119 已能看到冲撞前摇，t3139 才高速接近，t3143 接触。`HDAA L1WY` 的 t6008 已在攻击动画中，t6036 才出现 1000.24，t6038 首伤。先检查多种子下前摇是否真的可预测方向与释放时间，同时纳入未受伤的攻击。避免按种子或房号加分支。现有 [回放计分](tools/replay_eval.py)不支持 1000.24，不应算作成功避开。
- 跑 [离线复查](tests/OFFLINE.md) 的 `steering`、`detour` 和综合组。保留 `KDD4` 第 6 次的 36 帧反例。仅加大墙角惩罚曾让 `MKYN` 在多个起点退步，未采用。仓库已有大量未提交的旧改动，使用固定 ZIP 作对照，不要重置或整树提交。

---

## 1.1.28 历史交接

**2026-12-15，实机已按用户要求停止。先读这一节，下面的旧交接仅供追溯。** 本轮没有继续开局。原速 30 局计划已暂停，不能直接续跑。以后获准实机验证时，优先在后台用训练场和控制台复现具体问题，再做原速复核。不要切换用户桌面或用个人续关测试。

## 当前代码与实测边界

- 本机日常安装仍为 **1.1.27**。新生成的 [AI 1.1.28 候选包](dist/IsaacSpeedrunAI-1.1.28.zip) 与工作区 24 个文件逐字节一致，Lua 指纹 `6731c0687a`。[配套训练场](dist/IsaacArena-0.1.4-AI-1.1.28.zip) 已打包。**1.1.28 尚未实机验收**，不要用它覆盖原安装来做版本对照。
- 当前 Git 提交为 `250faf0`，对应 1.1.14。工作区有大量已有的未提交及未跟踪文件。不要重置、清理工作树或把整个目录提交。对照必须用 [1.1.27 原包](dist/IsaacSpeedrunAI-1.1.27.zip)（`220b8e58fc`）和 1.1.28 原包。注意新增的 [forecast.lua](isaac_speedrun_ai/speedrun_ai/forecast.lua)。
- [原速逐局战报](docs/normal-127/index.html)记录 1.1.27 的 6 次独立接管。前 5 次 1 胜、2 次阵亡、2 次确认停滞。第六次 `34T0 V0S0` 第五层因用户要求停止，单列为中断。唯一胜局 `BG11 2911` 用时 15 分 14.2 秒、掉血 9 次。不能估计新版胜率。旧版加速无伤记录仍属 1.1.22。
- [退化和停滞复查](docs/normal-127/README.md)列出 412 次进房、两处卡死、两处自行恢复的拖延、同场对照及已知缺口。1,000 条 Lua 断言和 78 项配套测试通过。综合 4,006 对少 3 场受伤，无新增失败或受伤，仍有 57 个已知问题。旧攻击组 1,674 对的无接触数没有增长。二代肉山落地后有 **8 个冷却变体少命中一次**，不能概括为零退化。

## 下一步先验收什么

1. **先分清两种闭壳行为。** 27.0 宿主需要从敌人一侧确认视线。221.0 在视线畅通时仍可能闭壳，候选版会对齐并尝试触发。旧训练记录反复覆盖 27.0 的 `4 / 1.19`，没有给 221.0 建立对应的实机验收。首局 `MKYN S1SZ` 在 `7b / 1.188` 已出现约 24 秒停火，第四局 `MDCS 4Y7R` 在 `8b / 1.187` 停火近 200 秒。以后第一次长时间无进展就单独复测，清房了也保留反例。
2. **用固定站位直接对照。** [训练场与控制台复测单](docs/normal-127/arena.md)含 5 个场景、两版、两档共 20 份手动启动配置。[离线检查](tests/arena/check_shells.py)调用了训练场控制台回调和输入驱动。221.0 的两个站位均由 120 帧无射击指令变成首帧给出指令。没有实机开壳或清房证明。控制台重新输入阵容会清掉指定坐标，精确对照请用已构建的配置。
3. **复查 309.0 和射击走位。** `KDD4 X9EG` 第五层 `5b / 1.1298` 顶墙约 196 秒。候选版区分减速地面与实际伤害，必要时清障找正交射击位。合成测试 2/48 → 48/48。再查 `BG11 2911` 第四层 `1.139` 的 15.0，曾移动 953 帧没观察到敌人掉血。前者验证能否通过，后者验证是否绕行过久。
4. **隔离局部退步。** `recovery #31` 首次分歧在 t28。只在临时副本中撤回 [dodgeRadius](isaac_speedrun_ai/speedrun_ai/motion.lua#L293) 新增的 `s.urgent` 条件，抽查 7 例回到旧结果。直接撤回会有贴墙光柱风险。下一次对照同时看 #13–16、#31、#103、`MKYN` t34340 和 1.1.28 的弹幕组。保留原碰撞半径、伤害回调和判定标准。

## 工具与停止状态

- 观察器按伤害请求保存至多 60 帧。前 5 局 55 次请求有 54 个非空窗口，3,091 帧逐帧和连续重算均与原版指令一致。1 个空窗口发生在 `GLBR 7Z2Q` t18437 的旧清障分支。当前工具还支持 `--stalls`，本轮冻结的 1.1.27 副本没有该数据。[复查说明](docs/decision-replay.md) · [示例回放](docs/normal-127/replay/index.html) · [快速查看器](Run-ReplayLab.cmd)
- `.\Run-OfflineTests.cmd all` 会用工作区现有代码构建临时 Arena，自动检查两处 221.0 能否发出对齐射击指令、两处 27.0 会不会误射，以及控制台能否接受 5 组房间配置。这个检查在本地模拟观测上运行，不验证游戏引擎的开壳逻辑。后续修改不能只跑 4,006 对综合组，那里未包含 `worm`、`gush` 和新的驱动检查。
- [追击位移拟合](tools/train_chase.py)已实现，样本不足，未完成预定的独立种子验证，也没有把拟合参数写入正式策略。已用于调试的种子及其变体不可再当作独立验证。
- 本机 `.offline/normal127/run002` 至 `run007` 是本次日志，`run001` 为 Steam 重拉的零操作启动，未计入。停止时用户原件 88 份、模组开关 8 组一致，临时模组和开发标识已移除。保留 `.offline/normal127/STOP` 和旧的 `.offline/flawless/stop-after-current`。最后的 `AssertionError: requested` 来自批处理把主动停止当成未完成，发生在恢复原文件以后。不要把旧脚本当作可直接复跑的入口，也不要提交原始日志和个人备份。

---

## 1.1.27 交接原文（历史）

本轮从工作区的 [1.1.18](dist/IsaacSpeedrunAI-1.1.18.zip) 继续。请保留这些未提交改动，Git 当前提交不是本轮基线。先看[无伤整局记录](docs/no-hit/README.md)和[验证记录](TEST_REPORT.md)。

**停止位置**　按用户要求已在 `KFW1 HP23` 结束后停止开局。最后实机为 1.1.26，第 1,407 帧掉半颗魂心。主模组和停用中的训练场已同步为 [AI 1.1.27](dist/IsaacSpeedrunAI-1.1.27.zip)，指纹 `220b8e58fc`。保留本机 `logDecisions = true`、`startEnabled = false`，使用 `allowDevilDeals = false`。没有再次启动游戏。安装前的两个模组备份在本机 `.offline/flawless/mods-before-1.1.27.zip`，更新清单在 `.offline/flawless/installed127.csv`，旧哈希清单对应 1.1.18，不能用于恢复新安装。

最新回归是 [fire.json](tests/attacks/fire.json) 的 7 个起点。t1404 起步的 24 个变体均接触，下一步优先采集 404.0 投掷前的动画、角度与炸弹出生时刻，再检查 1.1.26 的 `X1FM LPE1` 第三层 1.596，绿色地面效果连续向玩家方向出现。组合回归见本机 `.offline/flawless/lab127`。原速 20 次中 19 次止于首伤，1 次超时。不要把加速胜局计为原速胜局。

- [1.1.22](dist/IsaacSpeedrunAI-1.1.22.zip) 的 Lua 指纹为 `8df3fc33f0`。在隔离普通单人随机新局 `Z4Z8 ZMPP` 从 t1 到 t25809 自动完成教堂结局，0 次伤害回调、掉血、生命支付、接管中断。使用独立时钟 0.1.1 的 7 倍档，实际 2.646 倍。[逐房轨迹](docs/no-hit/z4z8zmpp.html)包括全部 8,389 个决策采样。日志副本在本机 `.offline/flawless/s122a006/game.log`。完整原始文件、个人存档和测试目录都留在 Git 之外。
- [1.1.24](dist/IsaacSpeedrunAI-1.1.24.zip) 的 Lua 指纹为 `4a1e37e0a8`。配置默认关闭恶魔交易。要复现旧的生命交易行为，请显式开启 `allowDevilDeals`。单独的实验场应使用 `python -B tools/arena.py build --ai dist/IsaacSpeedrunAI-1.1.24.zip --zip .offline/arena-test-124.zip` 并指定未占用的输出名。不要覆盖包含旧 AI 的 0.1.4 包。
- [1.1.25](dist/IsaacSpeedrunAI-1.1.25.zip) 的 Lua 指纹为 `8a45cd23fd`。新增 [hunt.lua](isaac_speedrun_ai/speedrun_ai/hunt.lua)，升级时请完整复制。1.1.24 的 `C1W8 NLWM` 暴露了推挤问题，`chest` 已改为 384 个场景，旧模型的成绩作废。`YRTN SRSC` 第五层需要选择 5a 的 1.950，普通 5 的 1.950 是另一个房间。复测 `bends` 需实际触发踏板并返回。原速受控测试见本机 `.offline/flawless/spikes950e/game.log`，只作通行证据。
- [1.1.26](dist/IsaacSpeedrunAI-1.1.26.zip) 的 Lua 指纹为 `bf40b80526`。配套 [Arena 0.1.4 / AI 1.1.26](dist/IsaacArena-0.1.4-AI-1.1.26.zip)。`chest` 现在测试 768 场，前后各 384 场。调整追踪路径时请复查第 91、92、187、188 场的低速接近，并检查 `pincer` 与 `hunter`。用 `--pack tests/attacks/pursuit.json` 检查 79.12 的光束、16.2 的爆炸和贴墙反例。
- 运行 `.\Run-OfflineTests.cmd all` 和 [1.1.24 回归命令](TEST_REPORT.md)。实测片段在 [tests/attacks](tests/attacks)，另测 `chest`、`pincer`、`hunter` 三种追踪场景。优先看 0.8 移速冲刺的四个残留反例、`3Y1G KWJ4` 的 16.0 近身爆炸、第七层 5.4040 的 66.20 负血停滞。不要改伤害回调或放宽验收来消除失败。
- 用 `python -B tools/run_audit.py --no-hit` 读取一局未拼接的原速日志，带训练时钟的加 `--training`。支持 `.log.gz`，指定 `--html` 输出交互式单局报告。比较整局仍可用原先的通关统计命令。首伤就退出的尝试记入[逐局清单](docs/no-hit/attempts.csv)，不能代替完整胜负样本。

## 1.1.18 交接原文

本地 AI 已更新至 [1.1.18](dist/IsaacSpeedrunAI-1.1.18.zip)，Lua 指纹 `6d8b557637`。保留本机决策日志开关，当前独立时钟为 0.1.1，停用的 [训练场 0.1.4](dist/IsaacArena-0.1.4.zip) 已同步。原局 `FXSY XL42` 在 1.778 热重载后通过，见[验证记录](TEST_REPORT.md)。现场日志副本在本机 `.offline/plate118/after1.log`，检索最后一个 `1.1.18 loaded` 之后的片段。此前的旧版测试快照和哈希清单对应不同的安装，不要用它们恢复新安装。

## 1.1.17 交接原文

新发现的停滞见本机 `.offline/arena/clock117check/game.log`。种子 `01BD 8E01` 的第五层 1.908 从 t14595 开始。最后的 309.0 在 (320,600)，玩家停在 (570,445) 向右输入。追查 L 形内墙附近的战斗绕位与地面残留，保留同版原速复核。该段是中止的时钟测试，不并入下方整局版本对照。

2026-12-15 更新 [Isaac Training 0.1.1](dist/IsaacTraining-0.1.1.zip) 和 [Isaac Arena 0.1.3](dist/IsaacArena-0.1.3.zip)，AI 仍是 1.1.17。只沿前进方向预留地形余量，按实际飞行碰撞类型检查坑与普通岩石。不要跳过插值更新、迎面碰撞和超高速起步的保护。实测数据和命令见[验证记录](TEST_REPORT.md)与[加速说明](docs/training.md)。后续调整速度优先复测 `keys` 和 `edges`，前者看射击、伤害和拾取，后者看贴墙、转向和障碍。训练场不应与独立时钟同时启用。

2026-12-15。[1.1.17](dist/IsaacSpeedrunAI-1.1.17.zip) 的 Lua 指纹为 `bb38ecb67e`。对照为 [1.1.15](dist/IsaacSpeedrunAI-1.1.15.zip)，独立训练场为 [0.1.2](dist/IsaacArena-0.1.2.zip)。先看[自然局战报](docs/natural-results/index.html)、[冲刺专项](docs/rush-results/index.html)和[测试记录](TEST_REPORT.md)。

- 固定 55.2 × 3 的每版 24 场实机中，总受伤从 32 降到 15 次，成功场平均耗时在三个分组中都增加。速度预测集中在 `danger.lua`，`motion.lua` 只在冲刺逼近时让出瞄准和开阔空间偏好。用 `tests/attacks/rush.json` 测 78 对固定短段，另跑 `orbit.json` 和默认组。短段仍有 6 次低速贴墙接触和 8 次爆炸覆盖。新训练场可额外记录血量、玩家速度、冷却和受伤标记。
- 两版各 4 次 7 倍档自然尝试，基线 1 胜 2 负 1 超时，新版 3 胜 1 负。胜局游戏均时短了 83.5 秒，平均实耗多 4.2 秒。自然局抽样未见 55.2。下一步优先复查 `76YG FAQ8` 第五层 5.5064 的 265.0，以及 `7S1P JQEF` 二、五、八层首领房。后续独立新局继续用 `tools/run_audit.py --training`，保留失败和确认超时。
- `2BZB RRR9` 的 1.703 需要在同步地刺间分段绕行，回归用 `--scenes islands --count 192 --gate strict`。第七层 1.826 修正 236.0 被误用作落脚点，隔离实机没能重现原局连伤。不要以短段替代完整结局。游戏已退出，原安装、选项和存档核验一致。

## 1.1.16 候选版交接原文

实战先用 [1.1.15](dist/IsaacSpeedrunAI-1.1.15.zip)。工作区保留 1.1.16 做提前转向研究。三组绕行蝇实机对照中，1.1.15 总受伤分别为 5、17、10 次，1.1.16 为 6、19、14 次。需扩大独立原速样本再判断。训练场可用 `--ai dist/IsaacSpeedrunAI-1.1.15.zip` 切换到实战建议版。

2026-12-15。基线 [1.1.14](dist/IsaacSpeedrunAI-1.1.14.zip) 的 Lua 指纹为 `0dbf23d838`，中间版 [1.1.15](dist/IsaacSpeedrunAI-1.1.15.zip) 为 `9e5866713c`，候选 [1.1.16](dist/IsaacSpeedrunAI-1.1.16.zip) 为 `00da757b92`。[训练场 0.1.1](dist/IsaacArena-0.1.1.zip) 含候选决策模块。实机结果按布局、出生坐标、版本和档位分开，见[对照战报](docs/arena-comparison/index.html)和[验证记录](TEST_REPORT.md)。本轮仅在隔离环境做受控房，没有新跑完整自然局。

- `KFJF NEYQ` 第四层 1.19。玩家在 (238,266)，27.0 在 (358,262)。旧版普通射线通过，敌人视角却被石头挡住。新版本用敌人视角确认站位并处理同格内小幅移动。先跑 `.\Run-OfflineTests.cmd audit dist/IsaacSpeedrunAI-1.1.14.zip isaac_speedrun_ai --scenes host-edge --count 32 --gate strict`，再跑旧 `shell`。
- `KW07 3KY3` 第十层 1.437。只对实测有 55.2 父实体的 96.0 启用 [orbit.lua](isaac_speedrun_ai/speedrun_ai/orbit.lua)，保留报告速度用于日志和瞄准。不同父体、子体、跳变以及漏帧都不能继承相对位移。见[采集与离线训练](docs/arena.md#采集和训练绕行蝇模型)。模型拟合源为本机 `.offline/arena/orbit114a/game.log`，验证为 `.offline/arena/fly114v1/game.log`。前者使用先导采集脚本，后者使用新版训练场参数。
- 1.1.15 在原速验证样本的专项回放中新增两个镜像接触。1.1.16 在冲刺和绕行蝇叠加且普通方案代价高时，允许首段只走两帧。运行 `.\Run-OfflineTests.cmd attacks --pack tests/attacks/orbit.json --out .offline/results/orbit`。仍有 `arena-jbfsvlef-301` 的 6、18 和 `arena-aytthbww-507` 的 5、17，总计 4 个低速反例。原日志 `kw073ky3-22010` 缺少父子关联，保留原有回放条件。
- 下一轮优先复测 55.2 的高速转弯和掉血前最后几帧。训练时记录的 `track` 不含玩家速度、冷却或敌人血量，精确回放仍有缺口。另看 1.988 踏板和 1.1173 隔坑射击。三版受控包的原始日志、测试副本和个人备份均留在本机 `.offline/arena/`。不要同时启用训练场与单独的 AI 或时钟。

## 1.1.14 候选版交接原文

2026-12-15 已完成 [Isaac Arena 0.1.0 循环训练场](docs/arena.md)。训练场独立打包，含 AI 1.1.14 决策模块和加速时钟。用 `python -B tools/arena.py build` 构建，`.\Run-OfflineTests.cmd all` 包括六项训练场测试。不要同时启用独立 AI 与时钟。请先看[实机验证](TEST_REPORT.md)和[分场报告](docs/arena-results/index.html)。

下一轮可用 `arena 1 5.4014 20x1 10 6 60` 复测首领房，或用 `arena 1 start 96x4,10x2 10 7 23` 看混战。先用 1 倍复核掉血点。指定种子只作用于生成，不能锁定玩家和全局随机状态。首领子型可能被游戏替换，开战前排除的尝试见 `reject`。攻击实验室仍负责固定轨迹的短段回归。后续优先把每场受伤前的轨迹与实体事件对齐。当前训练场只记录开局、生成、掉血和结算事件，不会导出完整 `Trace`。

2026-12-15 新增[独立训练模组](docs/training.md)和[实机对照](TEST_REPORT.md)。AI 1.1.14 版本保持不变。加速做样本采集，原速承担结局和安全验收。首次验证最容易踩到两个问题。玩家额外更新必须使用插值标记，否则射击提前。碰墙、碰障碍和超快移动时保留原版更新，否则可能出现一帧越界。相关回归在 [tests/training](tests/training/)。

推荐先以 6 或 7 倍跑实机，关注有效样本数和整局实耗。7 倍档的一局自动通关实际为 2.504 倍。追查 `KFJF NEYQ` 第四层 1.19 对缩壳怪 27.0 的停滞时，另用原速复测。原速重复已观察到泪弹起点和战斗轨迹差异。下一步优先做受控开局和多实体采集，保留现有离线小场景，不扩大完整引擎仿真范围。实验程序与发行包分别用 `python tools/training.py stage` 和 `python tools/package.py --training` 准备。

新增[攻击实验室](docs/attack-lab.md)。当前工作区与 1.1.14 的 Lua 指纹仍相同。改闪避时先双击 [Run-AttackLab.cmd](Run-AttackLab.cmd)，定位首触后回看接触对象第一次出现和最后能恒定转向的时刻。优先看 `r1gh1p28-8424`、`mjzr1j2g-12952` 和 `sky-edge`。后者相对 1.1.8 多出四次合成接触。实录导入、时机扫描、重复测试的边界和具体数字见[测试记录](TEST_REPORT.md)。没有修改安装目录或存档。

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
