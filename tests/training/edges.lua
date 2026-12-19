-- Test copy only. Stage 4 room 1.19 has a continuous rock face,
-- isolated corners, perimeter pits and an unobstructed top wall.
return function(clock)
    local m,g=RegisterMod("Training edge trial",1),Game()
    local C,A=ModCallbacks,ButtonAction
    local phase,rate,start,stamp,steps,extra,players,half,effects
    local x,y=0,0
    local length=48
    -- Start position and velocity, then input changes indexed from zero.
    local routes={
        {"wall",240,215,0,0,{0,0,-1},{31,0,1}},
        {"along",235,150.5,0,0,{0,1,0},{21,-1,0}},
        {"rock",240,280,0,0,{0,-1,0},{30,1,0}},
        {"slide",169.5,206,0,0,{0,0,1},{20,0,-1},{38,-1,0}},
        {"pit",150,225,0,0,{0,-1,0},{18,0,1},{26,1,0}},
        {"corner",254,288,0,0,{0,1,-1},{14,0,1},{25,-1,0}},
        {"turn",235,210,0,0,{0,1,-1},{12,-1,0},{20,0,1},{37,1,0}},
        {"coast",169.8,280,-2,0,{0,0,0},{22,1,0}},
        {"fast",256,295,-19,0,{0,-1,0},{19,1,0}},
        {"flight",120,235,0,0,{0,-1,0},{10,1,0},{43,-1,0}},
    }
    local function log(fmt,...) Isaac.DebugString("[ITEST] "..fmt:format(...)) end
    local function stop(reason)
        phase=nil
        clock:setRate(1)
        log("done %s",reason)
    end
    m:AddCallback(C.MC_POST_GAME_STARTED,function(_,continued)
        if continued or g:GetNumPlayers()~=1 or g:GetLevel():GetStage()~=1 then return end
        rate,phase=clock.rate,"floor"
        clock:setRate(1)
    end)
    m:AddCallback(C.MC_POST_NEW_ROOM,function()
        if phase=="measure" then stop("room changed") end
    end)
    -- A random room-clear reward can be picked up on the centre line
    -- and interrupt firing for the rest of the comparison.
    m:AddCallback(C.MC_POST_PICKUP_UPDATE,function(_,e)
        if phase=="settle" or phase=="measure" then e:Remove() end
    end)
    m:AddCallback(C.MC_INPUT_ACTION,function(_,e,hook,action)
        if not phase or not e or e.Type~=1 then return end
        local n
        if action==A.ACTION_LEFT then n=-x
        elseif action==A.ACTION_RIGHT then n=x
        elseif action==A.ACTION_UP then n=-y
        elseif action==A.ACTION_DOWN then n=y
        elseif action==A.ACTION_SHOOTUP then n=phase=="measure" and 1 or 0
        elseif action==A.ACTION_SHOOTDOWN or action==A.ACTION_SHOOTLEFT or action==A.ACTION_SHOOTRIGHT then n=0
        else return end
        if hook==InputHook.GET_ACTION_VALUE then return math.max(0,n) end
        if hook==InputHook.IS_ACTION_PRESSED then return n>0 end
        if hook==InputHook.IS_ACTION_TRIGGERED then return false end
    end)
    m:AddCallback(C.MC_POST_PLAYER_UPDATE,function(_,p)
        if phase~="measure" then return end
        players=players+1
        if p:HasEntityFlags(EntityFlag.FLAG_INTERPOLATION_UPDATE) then half=half+1 end
    end)
    m:AddCallback(C.MC_POST_PEFFECT_UPDATE,function()
        if phase=="measure" then effects=effects+1 end
    end)
    local function steer(p)
        local route=routes[steps//length+1]
        if steps%length==0 then
            if route[1]=="flight" then p:AddCollectible(CollectibleType.COLLECTIBLE_TRANSCENDENCE,0,false) end
            p.Position,p.Velocity=Vector(route[2],route[3]),Vector(route[4],route[5])
        end
        for i=6,#route do
            local v=route[i]
            if steps%length==v[1] then
                local d=math.max(1,math.sqrt(v[2]^2+v[3]^2))
                x,y=v[2]/d,v[3]/d
            end
        end
    end
    m:AddPriorityCallback(C.MC_POST_UPDATE,CallbackPriority.LATE+50,function()
        if not phase or g:IsPaused() then return end
        local p,t=Isaac.GetPlayer(0),g:GetFrameCount()
        if phase=="measure" then
            steps=steps+1
            if clock.inside then extra=extra+1 end
            if t~=start+steps then stop("frame gap") return end
            log("state t=%d case=%s p=%.4f,%.4f v=%.4f,%.4f cd=%.4f hp=%d fly=%d grid=%d size=%.2f n=%d h=%d e=%d hold=%d control=%d",
                steps,routes[(steps-1)//length+1][1],p.Position.X,p.Position.Y,p.Velocity.X,p.Velocity.Y,
                p.FireDelay,p:GetHearts(),p.CanFly and 1 or 0,p.GridCollisionClass,p.Size,players,half,effects,
                p:IsHoldingItem() and 1 or 0,p:AreControlsEnabled() and 1 or 0)
            if steps==length*#routes then
                log("window ticks=%d ms=%d extra=%d",steps,Isaac.GetTime()-stamp,extra)
                stop("complete")
            else steer(p) end
        elseif phase=="floor" and t>=5 then
            phase="room"
            Isaac.ExecuteCommand("stage 4")
        elseif phase=="room" and g:GetLevel():GetStage()==4 and t>=10 then
            phase="setup"
            Isaac.ExecuteCommand("goto d.19")
        elseif phase=="setup" and g:GetRoom():GetFrameCount()>=2 and p:AreControlsEnabled() then
            local data=g:GetLevel():GetCurrentRoomDesc().Data
            if not data or data.Type~=1 or data.Variant~=19 then stop("wrong room") return end
            for _,e in ipairs(Isaac.GetRoomEntities()) do
                if e:ToNPC() or e.Type==9 or e.Type==5 then e:Remove() end
            end
            phase="settle"
        elseif phase=="settle" and g:GetRoom():GetFrameCount()>=9 then
            log("start mode=edges rate=%d",rate)
            phase,start,stamp="measure",t,Isaac.GetTime()
            steps,extra,players,half,effects=0,0,0,0,0
            steer(p)
            clock:setRate(rate)
        end
    end)
end
