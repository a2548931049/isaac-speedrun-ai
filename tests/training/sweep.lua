-- Test copy only. Append include("sweep")(clock,{1,2,3,4,6,8,10,12},false)
-- to main.lua. Run with Speedrun AI 1.1.14 auto-start and recording on.
return function(clock, rates, barrage)
    local m,g = RegisterMod("Training performance trial",1),Game()
    local mode = barrage and "barrage" or "chase"
    local index, first, begin, halves, players, effects, calls, batches
    local last, drops, tears, shots, hurt, active = 0,0,0,0,0,false
    local function out(s)
        Isaac.DebugString("[ITEST] "..s)
    end
    local function stop(reason)
        active=false
        clock:setRate(1)
        out("done "..reason)
    end
    local function resetWave()
        for _,e in ipairs(Isaac.GetRoomEntities()) do
            if e.Type==2 or e.Type==9 or e.Type==5 or e:ToNPC() then e:Remove() end
        end
        local p=Isaac.GetPlayer(0)
        p.Position,p.Velocity=Vector(160,280),Vector.Zero
        g:Spawn(10,0,Vector(470,190),Vector.Zero,nil,0,445601)
        g:Spawn(10,0,Vector(470,365),Vector.Zero,nil,0,445602)
        g:Spawn(12,0,Vector(520,280),Vector.Zero,nil,0,445603)
    end
    local function nextWindow()
        index=index+1
        if not rates[index] then stop("complete") return end
        clock:setRate(rates[index])
        first,begin=g:GetFrameCount(),Isaac.GetTime()
        halves,players,effects,calls,batches=0,0,0,0,0
        tears,shots,hurt,drops=0,0,0,0
    end
    m:AddCallback(ModCallbacks.MC_POST_GAME_STARTED,function(_,continued)
        if continued or g:GetNumPlayers()~=1 or g:GetLevel():GetStage()~=1 then return end
        active,index,last=true,0,0
        clock:setRate(1)
        out("start "..mode)
    end)
    m:AddCallback(ModCallbacks.MC_POST_NEW_ROOM,function()
        if active and index>0 then stop("room changed") end
    end)
    m:AddCallback(ModCallbacks.MC_POST_PLAYER_UPDATE,function(_,p)
        if active and index>0 then
            players=players+1
            if p:HasEntityFlags(EntityFlag.FLAG_INTERPOLATION_UPDATE) then halves=halves+1 end
        end
    end)
    m:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE,function()
        if active and index>0 then effects=effects+1 end
    end)
    m:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR,function() tears=tears+1 end)
    m:AddCallback(ModCallbacks.MC_POST_PROJECTILE_INIT,function() shots=shots+1 end)
    m:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG,function() hurt=hurt+1 end,EntityType.ENTITY_PLAYER)
    m:AddPriorityCallback(ModCallbacks.MC_POST_UPDATE,CallbackPriority.EARLY,function()
        if not active then return end
        local t=g:GetFrameCount()
        if t~=last+1 then drops=drops+1 end
        last=t
        local step=(t-1)%60
        if step==0 then resetWave() end
        if barrage and step%20==0 then
            for i=0,7 do
                g:Spawn(9,0,Vector(280+20*(i%2),165+32*i),Vector(-5.5,0),nil,0,567812+i)
            end
        end
    end)
    m:AddPriorityCallback(ModCallbacks.MC_POST_UPDATE,CallbackPriority.LATE+50,function()
        if not active then return end
        if index==0 then
            if last==60 then nextWindow() end
            return
        end
        calls=calls+1
        if not clock.inside then batches=batches+1 end
        if calls==60*rates[index] then
            local ms=Isaac.GetTime()-begin
            out(("block mode=%s id=%d rate=%d first=%d last=%d ms=%d ticks=%d gap=%d "..
                "player=%d half=%d effect=%d batches=%d tears=%d shots=%d damage=%d hp=%d"):format(
                mode,index,rates[index],first,last,ms,calls,drops,players,halves,effects,batches,
                tears,shots,hurt,Isaac.GetPlayer(0):GetHearts()))
            nextWindow()
        end
    end)
end
