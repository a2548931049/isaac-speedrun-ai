-- Load only on the clean first floor in a disposable test run.
-- Append include("parity")(clock,true) for scripted inputs (AI off),
-- or include("parity")(clock,false) with Speedrun AI set to auto-start.
-- A third true argument selects the Host and incoming projectiles.
return function(clock,scripted,dodge)
    local m,g = RegisterMod("Training parity trial",1),Game()
    local active,command,world,half,effect,players=false,0,0,0,0,0
    local mode=scripted and "keys" or dodge and "dodge" or "ai"
    local function out(s) Isaac.DebugString("[ITEST] "..s) end
    local function xy(v) return ("%.4f,%.4f"):format(v.X,v.Y) end
    m:AddCallback(ModCallbacks.MC_POST_GAME_STARTED,function(_,continued)
        if continued or g:GetNumPlayers()~=1 or g:GetLevel():GetStage()~=1 then return end
        active=true
        out(("start mode=%s rate=%d"):format(mode,clock.rate))
    end)
    local function stop(reason)
        active=false
        clock:setRate(1)
        out("done "..reason)
    end
    m:AddCallback(ModCallbacks.MC_POST_NEW_ROOM,function()
        if active and world>0 then stop("room changed") end
    end)
    if scripted then
        local A=ButtonAction
        local function held(a,t)
            if a==A.ACTION_RIGHT then return t>=6 and t<65 end
            if a==A.ACTION_LEFT then return t>=75 and t<134 end
            if a==A.ACTION_SHOOTUP then return t>=6 and t<119 end
            if a==A.ACTION_UP or a==A.ACTION_DOWN or a==A.ACTION_SHOOTDOWN or
                a==A.ACTION_SHOOTLEFT or a==A.ACTION_SHOOTRIGHT then return false end
        end
        m:AddCallback(ModCallbacks.MC_INPUT_ACTION,function(_,e,h,a)
            if not active or not e or e.Type~=1 then return end
            local down=held(a,command)
            if down==nil then return end
            if h==InputHook.GET_ACTION_VALUE then return down and 1 or 0 end
            if h==InputHook.IS_ACTION_PRESSED then return down end
            if h==InputHook.IS_ACTION_TRIGGERED then return down and not held(a,command-1) end
        end)
    end
    m:AddCallback(ModCallbacks.MC_POST_PLAYER_UPDATE,function(_,p)
        if not active then return end
        players=players+1
        if p:HasEntityFlags(EntityFlag.FLAG_INTERPOLATION_UPDATE) then half=half+1 end
    end)
    m:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE,function() if active then effect=effect+1 end end)
    m:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR,function(_,e)
        if active then out(("tear t=%d p=%s v=%s"):format(g:GetFrameCount(),xy(e.Position),xy(e.Velocity))) end
    end)
    m:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG,function(_,e,n,flags,src)
        if active then out(("hurt t=%d who=%d.%d amount=%.2f flags=%d src=%d"):format(
            g:GetFrameCount(),e.Type,e.Variant,n,flags,src and src.Type or 0)) end
    end)
    m:AddPriorityCallback(ModCallbacks.MC_POST_UPDATE,CallbackPriority.EARLY,function()
        if not active then return end
        local p,t=Isaac.GetPlayer(0),g:GetFrameCount()
        if t==1 then
            if scripted then
                g:Spawn(5,20,Vector(430,380),Vector.Zero,nil,1,93801)
                g:Spawn(12,0,Vector(380,180),Vector.Zero,nil,0,93802)
            elseif dodge then
                p.Position,p.Velocity=Vector(200,280),Vector.Zero
                g:Spawn(27,0,Vector(480,280),Vector.Zero,nil,0,445610)
            else
                p.Position,p.Velocity=Vector(160,280),Vector.Zero
                g:Spawn(10,0,Vector(470,190),Vector.Zero,nil,0,445601)
                g:Spawn(10,0,Vector(470,365),Vector.Zero,nil,0,445602)
                g:Spawn(12,0,Vector(520,280),Vector.Zero,nil,0,445603)
            end
        end
        if scripted and (t==30 or t==48 or t==99) then
            g:Spawn(9,0,p.Position+Vector(0,-14),Vector(0,5),nil,0,93803+t)
        end
        if dodge and t%28==1 then
            local offset=t%56==1 and 0 or 22
            for i=0,4 do
                g:Spawn(9,0,Vector(390,175+i*50+offset),Vector(-7,0),nil,0,13570+t+i)
            end
        end
    end)
    m:AddPriorityCallback(ModCallbacks.MC_POST_UPDATE,CallbackPriority.LATE+50,function()
        if not active then return end
        local p=Isaac.GetPlayer(0)
        command=g:GetFrameCount()
        world=world+1
        local list={}
        for _,e in ipairs(Isaac.GetRoomEntities()) do
            local npc=e:ToNPC()
            if npc or e.Type==2 or e.Type==9 or e.Type==5 then
                local shot=e:ToProjectile() or e:ToTear()
                list[#list+1]=("%d.%d.%d/%d/%s/%s/%.3f/%s"):format(e.Type,e.Variant,e.SubType,
                    e.FrameCount,xy(e.Position),xy(e.Velocity),e.HitPoints,
                    shot and ("%.4f"):format(shot.Height) or npc and tostring(npc.State) or "-")
            end
        end
        table.sort(list)
        out(("state t=%d time=%d room=%d pf=%d n=%d h=%d e=%d p=%s v=%s cd=%.4f hp=%d inv=%d coins=%d entities=%s"):format(
            command,g.TimeCounter,g:GetRoom():GetFrameCount(),p.FrameCount,players,half,effect,
            xy(p.Position),xy(p.Velocity),p.FireDelay,p:GetHearts(),p:GetDamageCooldown(),
            p:GetNumCoins(),table.concat(list,"|")))
        if world==150 then stop("complete") end
    end)
end
