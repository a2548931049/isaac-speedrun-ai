local mod = RegisterMod("Isaac Speedrun AI", 1)
local cfg = include("speedrun_ai.config")
local Pilot = include("speedrun_ai.pilot")
local Hud = include("speedrun_ai.hud")
local recorder = cfg.logDecisions and include("speedrun_ai.recorder")
local game = Game()
local A, H = ButtonAction, InputHook
local state = {enabled=false, details=cfg.showDetails}
local previousToggle,previousDetail = false,false

-- A recording failure must never change the commands sent to the player.
local function record(event,...)
    if not recorder then return end
    local ok,err = pcall(recorder[event],...)
    if not ok then
        recorder = nil
        Isaac.DebugString("[Speedrun AI] Recording stopped: "..tostring(err))
    end
end

local function release()
    state.values,state.last,state.owner = nil,nil,nil
end

local function enable(value)
    if state.enabled then record("close","off") end
    release()
    state.enabled,state.err = value,nil
    state.pilot = value and Pilot.new(cfg) or nil
end

local function fault(message)
    enable(false)
    state.err = tostring(message)
    Isaac.DebugString("[Speedrun AI] Disabled after error: " .. state.err)
end

local function magnitude(n)
    if not n or n < 0.025 then return 0 end
    return math.min(1,n)
end

local function publish(player,c)
    local mx,my,sx,sy = c.mx or 0,c.my or 0,c.sx or 0,c.sy or 0
    state.owner = GetPtrHash(player)
    state.last = state.values
    state.values = {
        [A.ACTION_LEFT]=magnitude(-mx), [A.ACTION_RIGHT]=magnitude(mx),
        [A.ACTION_UP]=magnitude(-my), [A.ACTION_DOWN]=magnitude(my),
        [A.ACTION_SHOOTLEFT]=magnitude(-sx), [A.ACTION_SHOOTRIGHT]=magnitude(sx),
        [A.ACTION_SHOOTUP]=magnitude(-sy), [A.ACTION_SHOOTDOWN]=magnitude(sy),
        [A.ACTION_BOMB]=c.use=="bomb" and 1 or 0,
        [A.ACTION_ITEM]=c.use=="item" and 1 or 0,
        [A.ACTION_PILLCARD]=c.use=="pocket" and 1 or 0,
        [A.ACTION_DROP]=0,
    }
end

-- No input polling, room scans or planning inside this high-frequency hook.
local function onInput(_,entity,hook,action)
    local keys = state.values
    if not keys or keys[action] == nil or not entity or entity.Type ~= EntityType.ENTITY_PLAYER
        or GetPtrHash(entity) ~= state.owner or game:IsPaused() then return nil end
    local n = keys[action]
    if hook == H.GET_ACTION_VALUE then return n end
    if hook == H.IS_ACTION_PRESSED then return n > 0 end
    if hook == H.IS_ACTION_TRIGGERED then return n>0 and (not state.last or state.last[action] == 0) end
end

local function update()
    if game:IsPaused() or game:GetNumPlayers() < 1 then release() return end
    local player = Isaac.GetPlayer(0)
    if recorder and player then record("health",game,player) end
    if not player or player:IsDead() or not player:AreControlsEnabled() or player:IsHoldingItem() then
        release()
        return
    end
    publish(player,state.pilot:tick(game,player))
    if recorder then record("tick",game,player,state.pilot) end
end

mod:AddCallback(ModCallbacks.MC_POST_UPDATE,function()
    -- The console's luamod command can reload this file midway through a run.
    if state.running == nil then state.running = true end
    if not state.running or not state.enabled then return end
    local ok,err = pcall(update)
    if not ok then fault(err) end
end)

local function down(key)
    return key and (Input.IsButtonTriggered(key,0) or Input.IsButtonPressed(key,0))
end

mod:AddCallback(ModCallbacks.MC_POST_RENDER,function()
    if not state.running then return end
    local toggle = down(cfg.toggleKey) or down(cfg.alternateKey)
    local detail = down(cfg.detailKey)
    if toggle and not previousToggle then
        enable(not state.enabled)
        Isaac.DebugString("[Speedrun AI] "..(state.enabled and "ON" or "OFF"))
    end
    if detail and not previousDetail then
        state.details = not state.details
        Isaac.DebugString("[Speedrun AI] Details "..(state.details and "ON" or "OFF"))
    end
    previousToggle,previousDetail = toggle,detail
    local ok,err = pcall(Hud.draw,state,cfg)
    if not ok and not state.err then fault(err) end
end)

mod:AddCallback(ModCallbacks.MC_INPUT_ACTION,onInput)
mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED,function(_,continued)
    state.running = true
    record("start")
    state.details = cfg.showDetails
    enable(cfg.startEnabled)
    if cfg.logDecisions then
        Isaac.DebugString("[Speedrun AI] Seed "..game:GetSeeds():GetStartSeedString().." continued="..tostring(continued))
    end
end)
mod:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL,function()
    record("close","level")
    release()
    if state.pilot then state.pilot:resetFloor() end
end)
mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM,function()
    record("close","room")
    release()
    if state.pilot then state.pilot:resetRoom() end
end)
if cfg.logDecisions then
    mod:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG,function(_,e,amount,flags,source)
        if state.enabled and game:GetNumPlayers()>0 and GetPtrHash(Isaac.GetPlayer(0))==GetPtrHash(e) then
            record("damage",game,e,amount,flags,source,state.pilot)
        end
    end, EntityType.ENTITY_PLAYER)
end
local function stop()
    state.running = false
    enable(false)
end
mod:AddCallback(ModCallbacks.MC_POST_GAME_END,function(_,dead)
    record("close","end")
    if state.enabled or cfg.logDecisions then
        Isaac.DebugString("[Speedrun AI] "..(dead and "Game over" or "Win").." at tick "..game.TimeCounter)
    end
    stop()
end)
mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT,function()
    record("close","exit")
    if cfg.logDecisions and state.running then Isaac.DebugString("[Speedrun AI] Exit") end
    stop()
end)
Isaac.DebugString("[Speedrun AI] 1.1.14 loaded")
