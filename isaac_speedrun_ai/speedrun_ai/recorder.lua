-- Diagnostics only. Keep counters and values, never engine objects, between ticks.
local Recorder = {}
local visit
local firstLoss
local HISTORY=60
function Recorder.start()
    visit,firstLoss=nil,false
end
local function write(fmt,...)
    Isaac.DebugString("[Speedrun AI] "..fmt:format(...))
end

local function totals()
    return ("active=%d uncleared=%d combat=%d peakDry=%d peakStuck=%d replans=%d peakExposed=%d"):format(
        visit.active,visit.uncleared,visit.combat,visit.peakDry,visit.peakStuck,visit.replans,visit.peakExposed)
end

function Recorder.close(reason)
    if not visit then return end
    write("Leave t%d reason=%s %s",visit.last,reason,totals())
    visit=nil
end

-- A damage callback is an attempt. Shields, other mods and payments can all
-- make the observed change in hearts different from the requested amount.
function Recorder.health(game,player)
    if not visit then return end
    local red,soul,bone=player:GetHearts(),player:GetSoulHearts(),player:GetBoneHearts()
    if red==visit.red and soul==visit.soul and bone==visit.bone then return end
    write("Health t%d before=%d,%d,%d after=%d,%d,%d at=%.0f,%.0f",game:GetFrameCount(),
        visit.red,visit.soul,visit.bone,red,soul,bone,player.Position.X,player.Position.Y)
    -- A callback alone can be cancelled. Require a nearby observed loss,
    -- and keep the damage flags so payments can be reviewed separately.
    if not firstLoss and visit.request and game:GetFrameCount()-visit.request<=2
        and (red+soul<visit.red+visit.soul or bone<visit.bone) then
        firstLoss=true
        for i=math.max(1,visit.active-HISTORY+1),visit.active do
            local row=visit.history[1+(i-1)%HISTORY]
            if row then write("BeforeLoss %s",row) end
        end
        visit.history=nil
    end
    visit.red,visit.soul,visit.bone=red,soul,bone
    visit.force=true
end

local function closest(s)
    local best,distance=nil,math.huge
    for _,h in ipairs(s.hazards) do
        local d=(h.x-s.p.x)^2+(h.y-s.p.y)^2
        if d<distance then best,distance=h,d end
    end
    if not best then return "-",0 end
    return ("%s:%d.%d,%.0f,%.0f,%.1f,%.1f"):format(best.hazard,best.type or 0,
        best.variant or 0,best.x,best.y,best.vx or 0,best.vy or 0),best.id or 0
end

-- A compact room sketch explains why an otherwise desirable item or door
-- was unreachable. Only use the existing arena, never rescan the room.
local function terrain(pilot)
    local a,s=pilot.arena,pilot.frame
    local cells={}
    for i=0,a.size-1 do
        local c=a.cells[i]
        cells[i+1]=c.wall and "#" or c.timed and "t" or c.spikes and "s"
            or c.kind==GridEntityType.GRID_POOP and c.blocked and "p"
            or c.kind==GridEntityType.GRID_PIT and "~" or c.blocked and "x"
            or c.trap and "e" or "."
    end
    for _,fire in ipairs(s.fires) do
        local i=a:index(fire.x,fire.y)
        if a.cells[i] then cells[i+1]="f" end
    end
    write("Grid t%d width=%d origin=%.0f,%.0f cells=%s",s.time,a.width,a.x0,a.y0,table.concat(cells))
    if s.roomType==RoomType.ROOM_ANGEL then
        local locks={}
        for _,c in ipairs(a.locks) do locks[#locks+1]=c.i..(c.wall and "w" or "s") end
        write("Locks t%d count=%d cells=%s",s.time,#locks,table.concat(locks,","))
    end
end

-- The nearest entity may be a projectile even while a more distant
-- laser crosses the player. Include its ray and observed remaining time.
local function beams(s)
    local rays={}
    for _,h in ipairs(s.hazards) do
        if h.hazard=="beam" then
            rays[#rays+1]=("%d,%.0f,%.0f,%.0f,%.0f,%.1f,%d,%d"):format(
                h.id or 0,h.x,h.y,h.dx,h.dy,h.r,h.beamTimeout or -1,h.safeFor or 0)
        end
    end
    return #rays>0 and (" rays="..table.concat(rays,"|")) or ""
end

-- Reuse the existing decision and hazard samples. Store immutable numbers
-- and strings only, and never stitch two visits together.
local function remember(s,c,m)
    if firstLoss then return end
    local p,f=s.p,c.aim
    local near,id=closest(s)
    local warnings={}
    for _,h in ipairs(s.hazards) do
        if h.hazard=="beam" or h.hazard=="landing" then
            -- Projected impacts can be a fractional number of ticks away.
            warnings[#warnings+1]=("%s:%s,%.0f,%.0f,%g"):format(h.hazard,h.sourceId or h.id or 0,
                h.x,h.y,h.safeFor or 0)
        end
    end
    visit.history[1+(visit.active-1)%HISTORY]=(
        "t%d pos=%.1f,%.1f vel=%.2f,%.2f move=%.2f,%.2f fire=%.2f,%.2f action=%s goal=%s "..
        "target=%s aim=%s estimate=%.1f,%.1f cooldown=%.1f near=%s nearId=%s warnings=%s"):format(
        s.time,p.x,p.y,p.vx,p.vy,c.mx or 0,c.my or 0,c.sx or 0,c.sy or 0,c.action,
        m.goal and m.goal.key or "-",c.target and c.target.probeKey or "-",f and f.probeKey or "-",
        f and f.tx or 0,f and f.ty or 0,p.fireDelay,near,id,#warnings>0 and table.concat(warnings,"|") or "-")
end

-- One self-contained valuation input per changed pedestal. No engine
-- handles or player names. Capture the inventory once per sampled tick.
local function offers(s,player,cfg)
    local state
    for _,p in ipairs(s.loot) do
        if p.sampleOffer then
            if not state then
                local held={}
                for id=1,CollectibleType.NUM_COLLECTIBLES-1 do
                    if player:HasCollectible(id) then held[#held+1]=id end
                end
                local function bit(value) return value and 1 or 0 end
                local flags=0
                for i,mask in ipairs({TearFlags.TEAR_HOMING,TearFlags.TEAR_SPECTRAL,TearFlags.TEAR_PIERCING,
                    TearFlags.TEAR_EXPLOSIVE,TearFlags.TEAR_WAIT,TearFlags.TEAR_SHIELDED}) do
                    if (player.TearFlags & mask)==mask then flags=flags | (1<<(i-1)) end
                end
                local b=s.build
                state=table.concat({
                    "stage="..s.stage,"room="..s.roomType,"route="..cfg.route,"goal="..(cfg.fastGoalStage or 10),
                    "treasure="..bit(b.treasureAhead),"autoActive="..bit(cfg.autoActive),
                    "autoBomb="..bit(cfg.autoBomb),"deals="..bit(cfg.allowDevilDeals),
                    "red="..player:GetHearts(),"maxRed="..player:GetMaxHearts(),"soul="..player:GetSoulHearts(),
                    "bone="..player:GetBoneHearts(),"canSoul="..bit(player:CanPickSoulHearts()),
                    "canBlack="..bit(player:CanPickBlackHearts()),"coins="..player:GetNumCoins(),
                    "keys="..player:GetNumKeys(),"bombs="..player:GetNumBombs(),"active="..player:GetActiveItem(),
                    "paper="..bit(player:HasTrinket(TrinketType.TRINKET_PAPER_CLIP)),
                    "guppy="..bit(player:HasPlayerForm(PlayerForm.PLAYERFORM_GUPPY)),
                    "char="..b.character,"kind="..b.kind,"flags="..flags,"fly="..bit(b.flying),
                    "luck="..player.Luck,"damage="..b.damage,"delay="..b.delay,
                    "speed="..player.MoveSpeed,"shotSpeed="..player.ShotSpeed,"range="..player.TearRange,
                    "held="..(#held>0 and table.concat(held,",") or "-")
                }," ")
            end
            local data=Isaac.GetItemConfig():GetCollectible(p.sub)
            local info={data.Type,data.Quality or 2,data.AddSoulHearts or 0,data.AddBlackHearts or 0,
                data.AddMaxHearts or 0,data.AddKeys or 0,data.AddBombs or 0,data.AddCoins or 0}
            write("Offer1 t%d id=%d price=%d score=%d eligible=%d detour=%s info=%s %s",s.time,p.sub,
                p.price,p.score,p.sampleOffer.accepted and 1 or 0,tostring(p.sampleOffer.detour or -1),
                table.concat(info,","),state)
        end
    end
end

local function decisions(s,c,m)
    local goal=m.goal and m.goal.key or "-"
    for _,p in ipairs(s.loot) do
        if p.probeKey then
            local action=p.decision
            if s.fight then action="COMBAT"
            elseif c.action=="reroll" then action="REROLL"
            elseif goal==p.key and p.decision then action="SELECT"
            elseif c.action=="replan" then action="REPLAN" end
            if action then
                local signature=table.concat({p.sub,action,goal,p.score or "-",p.reason or "-",p.price,
                    p.group,p.wait>0 and "waiting" or "ready"},"/")
                if visit.decisions[p.probeKey]~=signature then
                    write("IP1|DECISION|%d|%s|%d|%s|goal=%s score=%s priority=%s wait=%d group=%d price=%d %s",
                        s.time,p.probeKey,p.sub,action,goal,p.score or "-",
                        p.priority and ("%.1f"):format(p.priority) or "-",p.wait,p.group,p.price,
                        (p.reason or ""):gsub("[|\r\n]"," "))
                    visit.decisions[p.probeKey]=signature
                end
            end
        end
    end
end

local function snapshot(pilot)
    local s,m,c=pilot.frame,pilot.mem,pilot.command
    if not s or not visit or visit.sample==s.time then return end
    local p,g,t=s.p,m.goal or {},c.target
    local near,nearId=closest(s)
    local target=t and ("%d.%d,%.1f,%.0f,%.0f,%.1f,%.1f,%d,%d"):format(
        t.type,t.variant,t.hp,t.x,t.y,t.vx,t.vy,t.targetable and 1 or 0,t.clear and 1 or 0) or "-"
    write("Trace t%d %s clear=%d pos=%.0f,%.0f vel=%.1f,%.1f move=%.2f,%.2f fire=%.2f,%.2f "..
        "action=%s goal=%s via=%.0f,%.0f count=%d dry=%d stuck=%d target=%s near=%s inv=%d targetId=%d nearId=%d "..
        "focusKey=%s aimKey=%s cooldown=%.1f%s",
        s.time,totals(),s.clear and 1 or 0,p.x,p.y,p.vx,p.vy,c.mx or 0,c.my or 0,c.sx or 0,c.sy or 0,
        c.action,g.key or "-",g.wx or g.x or 0,g.wy or g.y or 0,#s.foes,
        s.fight and m.dry or 0,m.stuck,target,near,p.inv,t and t.id or 0,nearId,
        t and t.probeKey or "-",c.aim and c.aim.probeKey or "-",p.fireDelay,beams(s))
    visit.sample=s.time
end

function Recorder.damage(game,e,amount,flags,source,pilot)
    write("Damage t%d amount %.1f source %d.%d flags %d at %.0f,%.0f",
        game:GetFrameCount(),amount,source and source.Type or 0,source and source.Variant or 0,
        flags,e.Position.X,e.Position.Y)
    if visit then
        visit.request=game:GetFrameCount()
        snapshot(pilot) -- last command before contact, even between regular samples
        visit.force=true
    end
end

function Recorder.tick(game,player,pilot)
    local s,m,c=pilot.frame,pilot.mem,pilot.command
    if not visit then
        local level=game:GetLevel()
        local desc=level:GetCurrentRoomDesc()
        local data=desc and desc.Data
        visit={active=0,uncleared=0,combat=0,peakDry=0,peakStuck=0,replans=0,peakExposed=0,history={},decisions={},
            red=player:GetHearts(),soul=player:GetSoulHearts(),bone=player:GetBoneHearts()}
        write("Visit t%d room=%d/%d grid=%d layout=%d.%d frame=%d hp=%d,%d,%d "..
            "build=%s speed=%.2f dmg=%.2f delay=%.1f fly=%d coins=%d keys=%d bombs=%d",s.time,s.stage,pilot.route.current,
            level:GetCurrentRoomIndex(),s.roomType,data and data.Variant or -1,s.frame,
            visit.red,visit.soul,visit.bone,s.build.kind,player.MoveSpeed,s.build.damage,s.build.delay,
            s.build.flying and 1 or 0,player:GetNumCoins(),player:GetNumKeys(),player:GetNumBombs())
        terrain(pilot)
    end
    -- Count only updates on which the pilot actually supplied input.
    visit.last,visit.active=s.time,visit.active+1
    -- Observe unclassified sources as well. Future calibration needs the
    -- interval from first sighting to contact for each individual effect.
    for _,h in ipairs(s.sky or {}) do
        if h.age<=1 or h.age%5==0 then
            write("Sky t%d id=%s sub=%d age=%d pos=%.1f,%.1f size=%.1f source=%d parent=%d hostile=%d",
                s.time,h.id,h.sub,h.age,h.x,h.y,h.size,h.source,h.parent,h.hostile and 1 or 0)
        end
    end
    remember(s,c,m)
    offers(s,player,pilot.cfg)
    decisions(s,c,m)
    if not s.clear then visit.uncleared=visit.uncleared+1 end
    if s.fight then
        visit.combat=visit.combat+1
        visit.peakDry=math.max(visit.peakDry,m.dry or 0)
        visit.peakExposed=math.max(visit.peakExposed,m.exposedDry or 0)
    end
    visit.peakStuck=math.max(visit.peakStuck,m.stuck)
    if c.action=="replan" then visit.replans=visit.replans+1 end
    if not visit.sample or visit.force or visit.clear~=s.clear or s.time-visit.sample>=3 or c.action=="replan"
        or m.stuck==15 or (s.fight and m.dry==90) then
        snapshot(pilot)
    end
    visit.clear,visit.force=s.clear,false
end

return Recorder
