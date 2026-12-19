local Build = include("speedrun_ai.build")
local Sense = include("speedrun_ai.sense")
local Arena = include("speedrun_ai.arena")
local Route = include("speedrun_ai.route")
local Motion = include("speedrun_ai.motion")
local Forecast = include("speedrun_ai.forecast")
local Objectives = include("speedrun_ai.objectives")
local Resources = include("speedrun_ai.resources")
local Blast = include("speedrun_ai.blast")
local Patrol = include("speedrun_ai.patrol")
local Crossing = include("speedrun_ai.crossing")
local Pilot = {}
Pilot.__index = Pilot
local abs, min, max = math.abs, math.min, math.max

function Pilot.new(cfg)
    local self = setmetatable({cfg=cfg},Pilot)
    self:resetRoom()
    return self
end

function Pilot:resetRoom()
    self.mem = {
        held=0, stale=0, stuck=0, mx=0, my=0, ignore={}, bombed={}, ratings={},
        clearAt=0, nextUse=0, refresh=0, entered=false, progress=0, lastBuild=-100,
    }
    self.frame, self.command, self.arena, self.build = nil,nil,nil,nil
end

function Pilot:resetFloor()
    self.route,self.lastRoomType = nil,nil
    self:resetRoom()
end

local function motionHistory(m,s)
    if m.px and (abs(m.mx)+abs(m.my)>0.45) and (s.p.x-m.px)^2 + (s.p.y-m.py)^2 < 0.42 then
        m.stuck = m.stuck+1
    else
        m.stuck = max(0,m.stuck-2)
    end
    m.px,m.py = s.p.x,s.p.y
end

local function staleGoal(m,g,s,route)
    -- Progress means a shorter remaining route, not a changed waypoint.
    -- Keep per-goal evidence when two choices alternate in the same room.
    local distance=math.sqrt((s.p.x-g.x)^2+(s.p.y-g.y)^2)
    local left=g.distance or distance
    m.watch=m.watch or {}
    local w=m.watch[g.key]
    if not w or s.time-w.last>30 then
        w={at=s.time,dist=distance,left=left}
        m.watch[g.key]=w
    elseif left<w.left-12 or (left<=w.left and distance<w.dist-7) or s.bombAlert then
        w.at,w.dist,w.left=s.time,distance,left
    end
    w.last=s.time
    m.progress,m.key = w.at,g.key
    if s.time-w.at>21 or m.stuck>5 then
        m.tightUntil=s.time+24
        m.planAt=s.time+1
    end
    local timeout=g.type=="breakGrid" and max(99,s.build.charge*3+12) or 68
    if g.ranged then timeout=max(timeout,5*s.build.delay+35) end
    if #s.patrols>0 then timeout=max(timeout,150) end
    if s.time-w.at>timeout or m.stuck>45 then
        m.ignore[g.key] = s.time + (g.type=="pickup" and 420 or 86)
        if g.type == "door" then route:fail(g.key,s.time) end
        m.watch[g.key]=nil
        m.stuck,m.key,m.goal = 0,nil,nil
        m.refresh = 0
        return true
    end
    return false
end

local function travel(self,s,room,player,cost)
    local a,m,cfg = self.arena,self.mem,self.cfg
    if s.hunter then
        -- Evasive movement must not count as failed attempts at a plate.
        m.goal,m.watch,m.stuck=nil,nil,0
        return Motion.combat(s,a,m,cost,cfg)
    end
    if m.lastBarrel then
        local grid=room:GetGridEntity(m.lastBarrel)
        if not grid or grid:GetType()~=GridEntityType.GRID_TNT or room:GetGridCollision(m.lastBarrel)==0 then
            m.lastBarrel,m.goal,m.refresh,m.pauseUntil=nil,nil,0,s.time+15
            return {action="escape"}
        end
    end
    if m.escape then Objectives.retreat(s,a,m,cost) end
    local g = m.goal
    if g and g.type=="timedBend" then
        local input=Crossing.drive(s,g)
        if input then return input end
        g,m.goal,m.refresh=nil,nil,0
    end
    if g and g.type == "pickup" then
        local live = false
        for _,p in ipairs(s.loot) do
            if p.key == g.key and (p.x-g.x)^2+(p.y-g.y)^2<8^2 and p.price==g.price then live=true break end
        end
        if not live then g=nil end
    end
    if not g or s.time >= m.planAt or (g.wx and (g.wx-s.p.x)^2+(g.wy-s.p.y)^2 < 14^2) then
        g = Objectives.plan(s,a,room,player,cfg,m,self.route,cost)
        m.goal,m.planAt = g,s.time+4
    end
    if not g then
        if s.urgent or (not s.clear and #s.hazards>0) then return Motion.combat(s,a,m,cost,cfg) end
        return {action="wait"}
    end
    if g.type == "waitSpikes" then
        m.planAt,m.progress,m.stuck = s.time+1,s.time,0
        if s.urgent then return Motion.combat(s,a,m,cost,cfg) end
        return {action="waitSpikes"}
    end
    if g.type=="timedBend" then
        m.stuck,m.watch,m.key=0,nil,g.key
        return Crossing.drive(s,g)
    end
    if g.type == "use" then
        if s.time < m.nextUse then return {action="wait"} end
        if g.key=="roll" then m.rolled=true
        elseif g.key=="rune" then m.crushed=true
        elseif g.key=="flight" then m.usedFlight=true
        else m.teleported=true end
        m.goal,m.pauseUntil = nil,s.time+9
        return {action=g.action,use=g.use}
    end
    if g.type ~= "escape" and staleGoal(m,g,s,self.route) then return {action="replan"} end
    if g.type=="stepOff" or g.type=="exit" or g.type=="end" then m.planAt=s.time+1 end
    local distance = (s.p.x-g.x)^2+(s.p.y-g.y)^2
    if g.type=="bomb" and distance < 11^2 and s.time >= m.nextUse then
        m.bombed[g.rock],m.goal = true,nil
        local e = g.escape
        m.escape = {x=e.x,y=e.y,i=e.i,started=s.time,untilTime=s.time+68,chain=g.chain}
        return {action="bomb",use="bomb"}
    end
    if g.type=="escape" and distance < 15^2 and not g.precise and not s.urgent
        and not s.incoming then return {action="escape"} end
    if g.type=="breakGrid" and distance < 13^2 and not s.build.risky
        and (not g.ranged or (distance<6^2 and s.p.vx^2+s.p.vy^2<0.35)) then
        if g.barrel then
            if s.p.vx^2+s.p.vy^2>0.035 or distance>4^2 or (g.exit and s.p.fireDelay>=1)
                or (not g.exit and not Blast.clear(g.chain,s.p.x,s.p.y,101)) then
                local mx,my=Motion.follow(s,a,m,g,cfg,cost)
                return {action="chain",mx=mx,my=my}
            end
            if g.exit then
                m.goal=nil
                m.escape={x=g.exit.x,y=g.exit.y,i=g.exit.i,barrel=g.barrel,
                    untilTime=s.time+math.ceil(g.flight)+22}
            else m.lastBarrel=g.barrel end
        end
        local x,y = g.rockX-s.p.x,g.rockY-s.p.y
        if abs(x) >= abs(y) then x,y=x<0 and -1 or 1,0 else x,y=0,y<0 and -1 or 1 end
        if s.build.charge>0 and s.time%(s.build.charge+2)==0 then x,y=0,0 end
        local mx,my
        if not g.barrel and not g.ranged then mx,my=Motion.follow(s,a,m,g,cfg,cost) end
        return {action=g.action,sx=x,sy=y,mx=mx,my=my}
    end
    local mx,my = Motion.follow(s,a,m,g,cfg,cost)
    return {action=g.action,mx=mx,my=my,reason=g.reason}
end

local function finish(self,s,c)
    local m = self.mem
    m.mx,m.my = c.mx or 0,c.my or 0
    if c.use then m.nextUse = s.time+16 end
    if self.cfg.logDecisions and (m.action ~= c.action or c.use or m.loggedKey~=m.key) then
        Isaac.DebugString(("[Speedrun AI] %d / %d  %s  %s  %s"):format(s.stage,self.route.current,
            c.action,tostring(m.key or ""),tostring(c.use or "")))
        m.loggedKey=m.key
    end
    if self.cfg.logDecisions and s.time%90==0 then
        local p,g,t=s.p,m.goal or {},c.target or {}
        Isaac.DebugString(("[Speedrun AI] t%d floor%d room%d %s hp%d (%.0f,%.0f) %s %s (%.0f,%.0f) enemy%d hp%.1f count%d stuck%d dry%d"):format(
            s.time,s.stage,self.route.current,s.build.kind,s.health,p.x,p.y,c.action,tostring(g.key or "-"),
            g.wx or 0,g.wy or 0,t.type or 0,t.hp or 0,#s.foes,m.stuck,m.dry or 0))
    end
    m.action,self.command = c.action,c
    return c
end

function Pilot:tick(game, player)
    local room,level,m,cfg = game:GetRoom(),game:GetLevel(),self.mem,self.cfg
    if not self.route then self.route = Route.new(level) end
    if not m.entered then
        self.route:enter(level)
        m.fromDeal=self.lastRoomType==RoomType.ROOM_DEVIL or self.lastRoomType==RoomType.ROOM_ANGEL
        self.lastRoomType=room:GetType()
        m.entered=true
    end
    local now = game:GetFrameCount()
    if not self.build or now-m.lastBuild >= 5 or player.CanFly ~= self.build.flying
        or player:GetHearts()+player:GetSoulHearts()+2*player:GetBoneHearts() ~= self.build.health
        or player.Damage ~= self.build.damage or player.MaxFireDelay+1 ~= self.build.delay then
        local b = Build.read(player)
        if self.build and b.kind ~= self.build.kind then m.held=0 end
        self.build,m.lastBuild = b,now
    end
    local s = Sense.read(game,room,player,self.build,cfg,self.arena and self.arena.hasTnt)
    self.build.stage=s.stage
    self.build.goalStage=cfg.fastGoalStage
    if cfg.logDecisions then s.health=player:GetHearts()+player:GetSoulHearts() end
    self.frame = s
    s.greed = game:IsGreedMode()
    -- Spending the last key changes the budget before the periodic grid
    -- refresh. Recheck the actual lock before choosing an exit or a second key.
    if m.goal and m.goal.lockIndex then
        local i=m.goal.lockIndex
        local grid=room:GetGridEntity(i)
        if not grid or grid:GetType()~=GridEntityType.GRID_LOCK or room:GetGridCollision(i)==0 then
            m.goal,m.refresh=nil,0
        end
    end
    if not self.arena or self.arena.flying ~= s.build.flying or s.explosions or s.time >= m.refresh then
        self.arena = Arena.new(room,s.build.flying)
        m.refresh = s.time + (s.fight and 13 or 8)
        m.planAt = 0
    end
    Crossing.observeClear(s,self.arena,room,m)
    local cost = Objectives.costs(s,self.arena)
    if #s.patrols>0 then Patrol.prepare(s,self.arena,m,cost) end
    if not s.fight and #s.hazards>0 then
        for _,h in ipairs(s.hazards) do
            if h.anchorX then Forecast.prepare(s,m,self.arena) break end
        end
    end
    motionHistory(m,s)
    local c
    if s.fight then
        -- Ordinary rocks stop motion. Spikes do not. Predict the actual
        -- trajectory through them and charge danger only during raised ticks.
        for _,tile in ipairs(self.arena.spikes) do
            if (tile.x-s.p.x)^2+(tile.y-s.p.y)^2 < (60+15*s.build.moveSpeed)^2 then
                local safeFor=0
                if tile.timed then
                    local grid=room:GetGridEntity(tile.i)
                    if grid and grid.State==1 then safeFor=math.max(0,grid:ToSpikes().Timeout-4) end
                end
                s.hazards[#s.hazards+1]={x=tile.x,y=tile.y,vx=0,vy=0,r=18,
                    weight=1.6,hazard="spike",safeFor=safeFor}
            end
        end
        m.goal,m.key,m.wasFighting,m.ratings = nil,nil,true,{}
        s.recovery=Resources.recovery(s,player,self.arena,cost)
        local deploy = false
        if s.stomp and s.time>=m.nextUse and not (cfg.autoActive and Resources.charged(player)==CollectibleType.COLLECTIBLE_BIBLE) then
            m.withdraw = Objectives.stompBomb(s,self.arena,player,cfg,cost)
            deploy = m.withdraw~=nil
        end
        if m.withdraw and s.time<m.withdraw.untilTime then s.withdraw=m.withdraw end
        c = Motion.combat(s,self.arena,m,cost,cfg)
        if deploy then c.use="bomb" end
    else
        if m.wasFighting or m.clearAt==0 then
            m.clearAt,m.wasFighting,m.refresh,m.held = s.time,false,0,0
            m.pauseUntil = s.time + (s.roomType==RoomType.ROOM_BOSS and 18 or 3)
        end
        if s.time < (m.pauseUntil or 0) and not s.urgent then
            c = {action="wait"}
        else
            c = travel(self,s,room,player,cost)
        end
        if c.action=="wait" or c.action=="reroll" then
            c.mx,c.my=Motion.hold(s,self.arena,m,cfg,cost)
        end
    end
    if not c.use and s.time >= m.nextUse and not m.escape and s.frame > 4 and not player:IsHoldingItem() then
        c.use = Resources.use(s,player,cfg)
    end
    return finish(self,s,c)
end
return Pilot
