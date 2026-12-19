-- 修改后重启游戏。快捷键使用游戏自带的 Keyboard 枚举。
return {
    toggleKey = Keyboard.KEY_F7,   -- 主开关，也可以改成 Keyboard.KEY_K
    alternateKey = Keyboard.KEY_F8,-- 备用开关，改为 false 可关闭
    detailKey = Keyboard.KEY_F6,   -- 切换战术详情和道具评分说明
    startEnabled = false,          -- 每局默认关闭，跨房间保留本局选择
    showDetails = false,
    showRatings = true,            -- AI 开启时在可见道具上方显示适配分
    route = "fast",                -- fast 速通，light 天堂线，dark 地狱线
    fastGoalStage = 10,            -- 估值用的主线终点，妈妈 6、妈妈的心 8、教堂或阴间 10
    autoActive = true,             -- 满充能的主动道具按用途使用
    autoPocket = true,             -- 使用已知效果的卡牌、符文和药丸
    autoBomb = true,               -- 炸标记石头、解围，预先寻找撤退点
    allowDevilDeals = false,       -- 无伤优先，不用生命交易。设为 true 可在余量充足时交易
    logDecisions = false,          -- 在游戏 log.txt 记录接管时的房间用时、血量、移动和目标
    attackWindows = true,          -- 预判眼球和大爆眼攻击、长跳落点与绕障滚动轨迹
    caution = 1.0,                 -- 建议 0.8 到 1.4，越高越重视留出躲避空间
    hudX = 6,
    hudY = 2,
}
