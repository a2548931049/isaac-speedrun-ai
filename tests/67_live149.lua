-- Regression coverage for 1.1.49 live forensics fixes (s48_01..15 & 5.3321).
local Pilot = include("speedrun_ai.pilot")
local Arena = include("speedrun_ai.arena")
local Sense = include("speedrun_ai.sense")
local Build = include("speedrun_ai.build")
local cfg = include("speedrun_ai.config")

local function spriteOf(anim, frame, playing)
    return {
        GetAnimation=function() return anim end,
        GetFrame=function() return frame end,
        IsPlaying=function(_, name) return playing==name or anim==name end,
    }
end

-- 1. Stoney (302.0) registers as a solid moving obstacle despite 0 CollisionDamage.
do
    local p, r, l = fakePlayer(), fakeRoom(), fakeLevel()
    r.clear = false
    p.Position = Vector(260, 306)
    local stoney = fakeEntity(EntityType.ENTITY_STONEY, 256, 286)
    stoney.CollisionDamage, stoney.EntityCollisionClass = 0, EntityCollisionClass.ENTCOLL_PLAYERONLY
    stoney.CanShutDoors = function() return false end
    stoney.IsVulnerableEnemy = function() return false end
    local horf = fakeEntity(EntityType.ENTITY_HORF, 237, 401)
    local shot = fakeEntity(EntityType.ENTITY_PROJECTILE, 253, 347)
    shot.Velocity, shot.Size = Vector(1.9, -6.7), 5
    world.p, world.room, world.level, world.entities, world.time = p, r, l, {stoney, horf, shot}, 1000
    local pilot = Pilot.new(cfg)
    local c = pilot:tick(Game(), p)
    local foundSlot = false
    for _, h in ipairs(pilot.frame.hazards) do
        if h.type == EntityType.ENTITY_STONEY and h.hazard == "slot" then foundSlot = true end
    end
    check("1.1.49 Stoney is modeled as a solid obstacle", foundSlot)
    check("1.1.49 Dodge avoids ramming upward into Stoney", (c.my or 0) > -0.6)
end

-- 2. High-altitude Bumbino ceiling rock (Height < -48) defers safeFor vs live ground shot.
do
    local p, r, l = fakePlayer(), fakeRoom(), fakeLevel()
    r.clear = false
    p.Position = Vector(430, 304)
    local highRock = fakeEntity(EntityType.ENTITY_PROJECTILE, 430, 304)
    highRock.Variant, highRock.Height, highRock.FallingSpeed, highRock.FallingAccel = 9, -130, 2.0, 0.9
    local lowShot = fakeEntity(EntityType.ENTITY_PROJECTILE, 455, 315)
    lowShot.Variant, lowShot.Velocity = 9, Vector(-7.5, 2.5)
    world.p, world.room, world.level, world.entities, world.time = p, r, l, {highRock, lowShot}, 1020
    local s = Sense.read(Game(), r, p, Build.read(p), cfg, false)
    local highSafe, lowSafe = 0, 0
    for _, h in ipairs(s.hazards) do
        if h.x == 430 then highSafe = h.safeFor or 0 end
        if h.x == 455 then lowSafe = h.safeFor or 0 end
    end
    check("1.1.49 High ceiling rock defers collision window", highSafe >= 6 and lowSafe == 0)
end

-- 3. Blind Creep (304.0) wave projects advancing creep front even during PutAway.
do
    local p, r, l = fakePlayer(), fakeRoom(), fakeLevel()
    r.clear = false
    p.Position = Vector(350, 316)
    local thing = fakeEntity(EntityType.ENTITY_THE_THING, 350, 145)
    thing.GetSprite = function() return spriteOf("PutAway", 6) end
    thing.ToNPC = function() return {V1=Vector(-5, 0)} end
    local c1 = fakeEntity(EntityType.ENTITY_EFFECT, 321, 225)
    c1.Variant, c1.SpawnerType, c1.FrameCount, c1.Scale = EffectVariant.CREEP_RED, EntityType.ENTITY_THE_THING, 2, 1.4
    c1.ToEffect = function(self) return self end
    local c2 = fakeEntity(EntityType.ENTITY_EFFECT, 321, 265)
    c2.Variant, c2.SpawnerType, c2.FrameCount, c2.Scale = EffectVariant.CREEP_RED, EntityType.ENTITY_THE_THING, 0, 1.4
    c2.ToEffect = function(self) return self end
    world.p, world.room, world.level, world.entities, world.time = p, r, l, {thing, c1, c2}, 1040
    local pilot = Pilot.new(cfg)
    local c = pilot:tick(Game(), p)
    local waveAhead = false
    for _, h in ipairs(pilot.frame.hazards) do
        if h.hazard == "landing" and math.abs(h.x - 321) < 2 and h.y >= 304 then waveAhead = true end
    end
    check("1.1.49 Blind Creep projects advancing floor wave", waveAhead)
    check("1.1.49 Player does not run left into advancing creep wave", (c.mx or 0) > -0.5)
end

-- 4. Red Champion Dingle (261.0.2) near north wall steers south into open interior.
do
    local p, r, l = fakePlayer(), fakeRoom(), fakeLevel()
    r.clear = false
    p.Position = Vector(365, 184)
    local dingle = fakeEntity(EntityType.ENTITY_DINGLE, 538, 177)
    dingle.SubType, dingle.Size, dingle.HitPoints = 2, 20, 150
    dingle.IsBoss = function() return true end
    dingle.GetSprite = function() return spriteOf("Slide", 2) end
    dingle.TargetPosition = Vector(365, 184)
    world.p, world.room, world.level, world.entities, world.time = p, r, l, {dingle}, 1060
    local pilot = Pilot.new(cfg)
    local c = pilot:tick(Game(), p)
    check("1.1.49 Wall-side Dingle windup steers toward open interior", (c.my or 0) > 0.25)
end

-- 5. Ring of Flies (222.0) projects curved circular orbit around TargetPosition.
do
    local p, r, l = fakePlayer(), fakeRoom(), fakeLevel()
    r.clear = false
    p.Position = Vector(510, 260)
    local fly = fakeEntity(EntityType.ENTITY_RING_OF_FLIES, 415, 321)
    fly.Velocity, fly.Size = Vector(7.9, 0), 17
    fly.GetSprite = function() return spriteOf("Fly", 1) end
    fly.TargetPosition = Vector(415, 256)
    world.p, world.room, world.level, world.entities, world.time = p, r, l, {fly}, 1080
    local pilot = Pilot.new(cfg)
    pilot:tick(Game(), p)
    local h = pilot.frame.hazards[1]
    check("1.1.49 Ring of Flies curves inward along orbit", h and h.pathY and h.pathY[12] < 290)
end

-- 6. Post-clear Eternal Fly (96.0) pre-warms anchor tracking and prices orbit tiles.
do
    local p, r, l = fakePlayer(), fakeRoom(), fakeLevel()
    r.clear = true
    r:door(2, 85, RoomType.ROOM_DEFAULT, false)
    l:add(85, 1, RoomType.ROOM_DEFAULT, false)
    p.Position = Vector(200, 250)
    local efly = fakeEntity(EntityType.ENTITY_ETERNALFLY, 320, 330)
    efly.Size, efly.CanShutDoors, efly.IsVulnerableEnemy = 13, function() return false end, function() return false end
    efly.GetSprite = function() return spriteOf("Fly", 0) end
    efly.TargetPosition = Vector(320, 280)
    world.p, world.room, world.level, world.entities, world.time = p, r, l, {efly}, 1100
    local pilot = Pilot.new(cfg)
    pilot:tick(Game(), p)
    check("1.1.49 Post-clear Eternal Fly pre-warms anchor memory", pilot.mem.anchorAt == 1100)
end

-- 7. Steven (79.1) activates turning pursuit and Arena:localSpan detects L-room inner walls.
do
    local p, r, l = fakePlayer(), fakeRoom(), fakeLevel()
    r.clear = false
    r:put(6, 3, GridEntityType.GRID_WALL, GridCollisionClass.COLLISION_WALL) -- (280, 240)
    r:put(7, 2, GridEntityType.GRID_WALL, GridCollisionClass.COLLISION_WALL) -- (320, 200)
    local a = Arena.new(r, false)
    local dx, dy = a:localSpan(315, 245, 10)
    check("1.1.49 Arena:localSpan detects L-room inner wall corner", dx < 30 and dy < 30)

    p.Position = Vector(120, 300)
    local steven = fakeEntity(EntityType.ENTITY_GEMINI, 165, 315)
    steven.Variant, steven.Velocity, steven.Size = 1, Vector(-5.8, 2.0), 13
    steven.IsBoss = function() return true end
    world.p, world.room, world.level, world.entities, world.time = p, r, l, {steven}, 1120
    local pilot = Pilot.new(cfg)
    pilot:tick(Game(), p)
    check("1.1.49 Steven (79.1) engages turning pursuit", pilot.frame.pursuit ~= nil)
end
