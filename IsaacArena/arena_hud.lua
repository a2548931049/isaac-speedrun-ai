local font
local reasons={grid="地形",fast="移速",hold="动作",budget="耗时"}
local names={next="重置",restart="重开",stage="换层",room="选房",enter="布置",fight="战斗",
    idle="待机",["end"]="完成",abort="已停止",error="配置或运行错误"}
local function line(y,text,color)
    font:DrawStringUTF8(text,9,y+1,KColor(0,0,0,0.95),0,false)
    font:DrawStringUTF8(text,8,y,color,0,false)
end
return function(cfg,plan,state,active,s,r,message,reason)
    if not font then font=Font() font:Load("font/cjk/lanapixel.fnt") end
    local y=Isaac.GetScreenHeight()-47
    local mint=KColor(0.5,1,0.8,1)
    local cream=KColor(1,0.95,0.72,1)
    local setting=plan and plan.label or ""
    if setting=="" and type(cfg.enemies)=="table" then
        for _,e in ipairs(cfg.enemies) do
            if type(e)=="table" then
                setting=setting..("%s.%s.%sx%s "):format(tostring(e[1]),tostring(e[2]),
                    tostring(e[3]),tostring(e[4]))
            end
        end
    end
    if #setting>32 then setting=setting:sub(1,29).."..." end
    line(y,("训练场  %s   %s / %s    %s    %sx"):format(names[state] or state,
        tostring(cfg.stage),tostring(cfg.room),setting,tostring(cfg.speed)),mint)
    if active then
        local seconds=r and (Game():GetFrameCount()-r.start)/30 or 0
        local ms=r and Isaac.GetTime()-r.ms or 0
        local rate=ms>=500 and ("   实测 %.1fx"):format(seconds*1000/ms) or ""
        if reasons[reason] then rate=rate.."  "..reasons[reason] end
        line(y+13,("F3 停止   场次 %d/%d    受伤 %d    %.2f 秒%s"):format(
            math.min(s.n+1,cfg.rounds),cfg.rounds,r and r.hits or 0,seconds,rate),cream)
    elseif state=="error" then
        line(y+13,"请检查 log.txt   "..message:sub(-50),KColor(1,0.5,0.45,1))
    else
        line(y+13,"F2 重开并训练 "..tostring(cfg.rounds).." 场    请使用独立测试存档",cream)
    end
    if s and s.n>0 then
        local mean=s.clear>0 and ("%.2f 秒"):format(s.ticks/30/s.clear) or "--"
        line(y+26,("清房 %d/%d    总受伤 %d    无伤 %.1f%%    平均 %s"):format(
            s.clear,s.n,s.hits,s.clean*100/s.n,mean),cream)
    end
end
