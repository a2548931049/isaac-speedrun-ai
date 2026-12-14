local Hud = {}
local font
local actions = {
    fight="战斗", dodge="闪避", flank="调整射线", wait="观察", replan="重新寻路",
    shop="前往商店", treasure="寻找道具房", boss="前往首领房", explore="探索",
    angel="天使房", devil="恶魔房", library="图书馆", ["return"]="返回主路",
    advance="前进", loot="收集资源", itemPickup="选择道具", descend="进入下层",
    ascend="进入光柱", finish="通关宝箱", plate="触发机关", bomb="放炸弹",
    escape="远离爆炸", breakGrid="清理障碍", rocks="破坏岩石", reroll="重置道具",
    stageSpikes="靠近地刺", waitSpikes="等待地刺收起", cross="穿过地刺",
    heal="战斗中补血", chain="远距离清理炸药桶",
    flight="使用倒吊人", unlock="打开锁块",
    stepOff="离开入口后重踩",
}
local weapons = {
    tears="眼泪", brim="硫磺火", laser="科技", ring="科技 X", knife="妈刀",
    lung="萌死戳", bone="骨棒", sword="圣剑", whip="脐带", axe="斧头",
    bomb="婴儿博士", rocket="史诗胎儿", ludo="遥控泪",
}
local function label(str,x,y,r,g,b)
    Isaac.RenderText(str,x+1,y+1,0,0,0,0.85)
    Isaac.RenderText(str,x,y,r,g,b,1)
end

local function caption(str,x,y,center)
    if not font then
        font = Font()
        font:Load("font/cjk/lanapixel.fnt")
    end
    if center then x = x - font:GetStringWidthUTF8(str)/2 end
    font:DrawStringUTF8(str,x+1,y+1,KColor(0,0,0,0.93),0,false)
    font:DrawStringUTF8(str,x,y,KColor(1,0.95,0.75,1),0,false)
end

function Hud.draw(state,cfg)
    local on,pilot = state.enabled,state.pilot
    local r,g = on and 0.4 or 1,on and 1 or 0.7
    label(on and "AI: ON" or "AI: OFF",cfg.hudX,cfg.hudY,r,g,0.72)
    if state.err then label("AI ERROR - log.txt",cfg.hudX+44,cfg.hudY,1,0.38,0.32) end
    if not on or not pilot or not pilot.frame then return end
    local s,m,c = pilot.frame,pilot.mem,pilot.command
    if state.details and c then
        local b = s.build
        local description = actions[c.action] or c.action
        local name = b.short and "短硫磺火" or weapons[b.kind] or b.kind
        local traits = (b.homing and " 追踪" or "") .. (b.pierce and " 穿透" or "")
            .. (b.flying and " 飞行" or "") .. (b.risky and " 防自伤" or "")
        if b.charge>0 then traits=traits.." 蓄力 "..math.min(m.held,b.charge).."/"..b.charge end
        caption(description.."  |  "..name..traits,cfg.hudX+48,cfg.hudY,false)
    end
    if cfg.showRatings and not s.fight then
        for _,rating in ipairs(m.ratings) do
            local pos = Isaac.WorldToScreen(Vector(rating.x,rating.y))
            local str = (rating.chosen and "> " or "")..tostring(rating.score)
            local x,y = pos.X,pos.Y-46
            label(str,x-#str*2.6,y,rating.chosen and 0.45 or 1,rating.score<32 and 0.47 or 1,0.58)
            if state.details and (rating.chosen or #m.ratings==1) then
                local net=rating.estimate and ("  预计%+d帧"):format(rating.estimate.net) or ""
                caption(rating.reason..net,x,y-13,true)
            end
        end
    end
end

return Hud
