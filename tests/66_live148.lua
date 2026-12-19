-- Regression coverage for 1.1.48 live-calibrated mechanics and soft fields.
local Pilot = include("speedrun_ai.pilot")
local Arena = include("speedrun_ai.arena")
local Items = include("speedrun_ai.items")
local Build = include("speedrun_ai.build")
local cfg = include("speedrun_ai.config")

local function spriteOf(anim, frame, playing)
    return {
        GetAnimation=function() return anim end,
        GetFrame=function() return frame end,
        IsPlaying=function(_, name) return playing==name or anim==name end,
    }
end

-- 1. Experimental Treatment (240) is rejected on fast route.
do
    local p = fakePlayer()
    local b = Build.read(p)
    local score = Items.rate(CollectibleType.COLLECTIBLE_EXPERIMENTAL_TREATMENT, b, p, cfg, {Quality=1})
    check("1.1.48 skips Experimental Treatment on fast route", score == 0)
end

-- 2. Arena:pocketMap scores corners and creep U-pockets while leaving single walls free.
do
    local r = fakeRoom()
    local a = Arena.new(r, false)
    local center = a:index(320, 280)
    local wallMid = a:index(80, 280)
    local corner = a:index(80, 160)
    local avoid = {
        {x=280, y=160, r=24, hazard="pool"},
        {x=360, y=160, r=24, hazard="pool"},
    }
    local pockets = a:pocketMap(avoid)
    check("1.1.48 pocketMap keeps center zero", pockets[center] == 0)
    check("1.1.48 pocketMap keeps single wall open", pockets[wallMid] == 0)
    check("1.1.48 pocketMap penalizes 90-degree room corner", (pockets[corner] or 0) >= 64)
    check("1.1.48 pocketMap penalizes creep U-pocket against wall", (pockets[a:index(320, 160)] or 0) >= 140)
end

-- 3. Sympathetic chain explosion (1000.1 -> GRID_TNT -> GRID_ROCK_BOMB) blocks plate rush.
do
    local p, r, l = fakePlayer(), fakeRoom(), fakeLevel()
    r.clear = false
    r:put(6, 4, GridEntityType.GRID_TNT, GridCollisionClass.COLLISION_SOLID)        -- (280, 280)
    r:put(8, 4, GridEntityType.GRID_ROCK_BOMB, GridCollisionClass.COLLISION_SOLID)  -- (360, 280)
    r:put(9, 4, GridEntityType.GRID_PRESSURE_PLATE, GridCollisionClass.COLLISION_NONE, 0) -- (400, 280)
    p.Position = Vector(428, 280)
    local blast = fakeEntity(EntityType.ENTITY_EFFECT, 200, 280)
    blast.Variant, blast.FrameCount, blast.ToEffect = EffectVariant.BOMB_EXPLOSION, 2, function(self) return self end
    blast.Scale = 1
    world.p, world.room, world.level, world.entities, world.time = p, r, l, {blast}, 500
    local pilot = Pilot.new(cfg)
    local c = pilot:tick(Game(), p)
    check("1.1.48 sympathetic TNT chain sets bombAlert", pilot.frame.bombAlert == true)
    check("1.1.48 sympathetic TNT chain retreats from chained bomb rock", (c.mx or 0) > 0.2)
end

-- 4. Patrol.steer unpins player grazing a rock edge while Wall Hugger approaches.
do
    local p, r, l = fakePlayer(), fakeRoom(), fakeLevel()
    r.clear = true
    r:door(2, 85, RoomType.ROOM_DEFAULT, false)
    l:add(85, 1, RoomType.ROOM_DEFAULT, false)
    r:put(8, 2, GridEntityType.GRID_ROCK, GridCollisionClass.COLLISION_SOLID) -- (360, 200)
    -- Position at y=229.6 grazes rock at (360,200) with r=10 (>20+9.6 overlap if padded/exact).
    p.Position = Vector(360, 229.5)
    local hugger = fakeEntity(EntityType.ENTITY_WALL_HUGGER, 310, 228)
    hugger.Velocity = Vector(5.5, 0)
    hugger.Size = 13
    world.p, world.room, world.level, world.entities, world.time = p, r, l, {hugger}, 600
    local pilot = Pilot.new(cfg)
    local c = pilot:tick(Game(), p)
    check("1.1.48 Patrol.steer unpins from rock edge under patrol threat", math.abs(c.mx or 0) + math.abs(c.my or 0) > 0.2)
end

-- 5. Active Dingle long-range dash triggers perpendicular sidestep instead of running down lane.
do
    local p, r, l = fakePlayer(), fakeRoom(), fakeLevel()
    r.clear = false
    p.Position = Vector(320, 280)
    local dingle = fakeEntity(EntityType.ENTITY_DINGLE, 150, 280)
    dingle.Velocity, dingle.Size, dingle.HitPoints = Vector(13.5, 0), 20, 120
    dingle.IsBoss = function() return true end
    dingle.GetSprite = function() return spriteOf("Slide", 8) end
    dingle.TargetPosition = Vector(320, 280)
    world.p, world.room, world.level, world.entities, world.time = p, r, l, {dingle}, 700
    local pilot = Pilot.new(cfg)
    local c = pilot:tick(Game(), p)
    check("1.1.48 Dingle dash lane triggers perpendicular sidestep", math.abs(c.my or 0) > 0.35)
end

-- 6. Squirt Attack01 windup registers Forecast preparation.
do
    local p, r, l = fakePlayer(), fakeRoom(), fakeLevel()
    r.clear = false
    p.Position = Vector(260, 280)
    local squirt = fakeEntity(EntityType.ENTITY_SQUIRT, 160, 280)
    squirt.Size, squirt.HitPoints = 18, 45
    squirt.GetSprite = function() return spriteOf("Attack01", 33) end
    squirt.TargetPosition = Vector(260, 280)
    world.p, world.room, world.level, world.entities, world.time = p, r, l, {squirt}, 750
    local pilot = Pilot.new(cfg)
    pilot:tick(Game(), p)
    check("1.1.48 Squirt Attack01 windup prepares lateral dodge", pilot.frame.preparing ~= nil)
end

-- 7. Super Gluttony (49.1), Satan (84.0 / 84.10), and Cage (265.0) hazard predictions.
do
    local p, r, l = fakePlayer(), fakeRoom(), fakeLevel()
    r.clear, r.kind = false, RoomType.ROOM_BOSS
    p.Position = Vector(320, 380)
    local gluttony = fakeEntity(EntityType.ENTITY_GLUTTONY, 220, 380)
    gluttony.Variant, gluttony.IsBoss = 1, function() return true end
    gluttony.GetSprite = function() return spriteOf("Attack01Horiz", 18) end
    gluttony.ToNPC = function() return {V1=Vector(1, 0)} end
    world.p, world.room, world.level, world.entities, world.time = p, r, l, {gluttony}, 800
    local pilot = Pilot.new(cfg)
    pilot:tick(Game(), p)
    local beams = 0
    for _, h in ipairs(pilot.frame.hazards) do
        if h.hazard == "beam" then beams = beams + 1 end
    end
    check("1.1.48 Super Gluttony projects front and rear beams", beams == 2)

    local satan = fakeEntity(EntityType.ENTITY_SATAN, 320, 244)
    satan.Variant, satan.Size, satan.HitPoints = 0, 32, 600
    satan.IsBoss = function() return true end
    world.entities, world.time = {satan}, 820
    local c = pilot:tick(Game(), p)
    check("1.1.48 Satan Phase 2 steers out of central mouth column", math.abs(c.mx or 0) > 0.25)

    local foot = fakeEntity(EntityType.ENTITY_SATAN, 320, 380)
    foot.Variant, foot.Size = 10, 28
    foot.EntityCollisionClass = EntityCollisionClass.ENTCOLL_NONE
    foot.GetSprite = function() return spriteOf("Stomp", 12, "Stomp") end
    local cage = fakeEntity(EntityType.ENTITY_CAGE, 240, 260)
    cage.EntityCollisionClass = EntityCollisionClass.ENTCOLL_NONE
    cage.GetSprite = function() return spriteOf("Jump", 10) end
    cage.TargetPosition = Vector(240, 300)
    world.entities, world.time = {satan, foot, cage}, 840
    pilot:tick(Game(), p)
    local landings = 0
    for _, h in ipairs(pilot.frame.hazards) do
        if h.hazard == "landing" then landings = landings + 1 end
    end
    check("1.1.48 Satan foot and Cage jump register landing shadows", landings >= 2)
end
