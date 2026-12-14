-- Read the effective weapon, tear flags and stats. Collectibles alone miss
-- character defaults, temporary effects and weapon overrides.
local Build = {}
local C, W, P, T = CollectibleType, WeaponType, PlayerType, TearFlags
local min, max, ceil = math.min, math.max, math.ceil

local weapons = {
    {W.WEAPON_LUDOVICO_TECHNIQUE, "ludo"},
    {W.WEAPON_ROCKETS, "rocket"},
    {W.WEAPON_KNIFE, "knife"},
    {W.WEAPON_BOMBS, "bomb"},
    {W.WEAPON_TECH_X, "ring"},
    {W.WEAPON_BRIMSTONE, "brim"},
    {W.WEAPON_MONSTROS_LUNGS, "lung"},
    {W.WEAPON_SPIRIT_SWORD, "sword"},
    {W.WEAPON_BONE, "bone"},
    {W.WEAPON_NOTCHED_AXE, "axe"},
    {W.WEAPON_UMBILICAL_WHIP, "whip"},
    {W.WEAPON_LASER, "laser"},
}

local function weapon(player)
    for _, row in ipairs(weapons) do
        if player:HasWeaponType(row[1]) then return row[2] end
    end
    return "tears"
end

function Build.read(player)
    local kind, character = weapon(player), player:GetPlayerType()
    local flags = player.TearFlags
    local function tear(mask) return (flags & mask) == mask end
    local function has(id) return player:HasCollectible(id) end
    local delay = max(1, player.MaxFireDelay + 1)
    local short = kind == "brim" and character == P.PLAYER_AZAZEL and not has(C.COLLECTIBLE_BRIMSTONE)
    local melee = kind == "sword" or kind == "bone" or kind == "axe" or kind == "whip"
    local beam = kind == "laser" or kind == "brim"
    local marked = has(C.COLLECTIBLE_MARKED) or has(C.COLLECTIBLE_EYE_OF_THE_OCCULT)
    local remote = marked or kind == "rocket" or kind == "ludo"
    local rapid = has(C.COLLECTIBLE_SOY_MILK) or has(C.COLLECTIBLE_ALMOND_MILK)
    local homing = tear(T.TEAR_HOMING) or has(C.COLLECTIBLE_SACRED_HEART)
        or has(C.COLLECTIBLE_GODHEAD) or has(C.COLLECTIBLE_SPOON_BENDER)
        or has(C.COLLECTIBLE_C_SECTION)
    local spectral = tear(T.TEAR_SPECTRAL) or beam or kind == "knife" or kind == "ring"
        or kind == "rocket" or has(C.COLLECTIBLE_OUIJA_BOARD) or has(C.COLLECTIBLE_C_SECTION)
    local pierce = tear(T.TEAR_PIERCING) or beam or kind == "knife" or kind == "ring"
        or has(C.COLLECTIBLE_CUPIDS_ARROW) or has(C.COLLECTIBLE_DEATHS_TOUCH)
    local blast = kind == "bomb" or kind == "rocket" or tear(T.TEAR_EXPLOSIVE)
        or has(C.COLLECTIBLE_IPECAC)
    local immune = has(C.COLLECTIBLE_HOST_HAT) or has(C.COLLECTIBLE_PYROMANIAC)
    local risky = not immune and (blast or has(C.COLLECTIBLE_FIRE_MIND)
        or has(C.COLLECTIBLE_EXPLOSIVO) or has(C.COLLECTIBLE_BOBS_BRAIN))
    local spread = has(C.COLLECTIBLE_INNER_EYE) or has(C.COLLECTIBLE_MUTANT_SPIDER)
        or character == P.PLAYER_KEEPER or character == P.PLAYER_KEEPER_B
    local close = has(C.COLLECTIBLE_PROPTOSIS)
    local analog = has(C.COLLECTIBLE_ANALOG_STICK)
    local focus = has(C.COLLECTIBLE_TRACTOR_BEAM)
    -- Parallel eyes can share an aiming axis without being a single tear.
    -- Count only familiar ordinary volleys. Do not compound weapon overrides.
    local parallel = kind=="tears" and has(C.COLLECTIBLE_20_20)
    local shots = 1
    if kind=="tears" then
        if has(C.COLLECTIBLE_MUTANT_SPIDER) then shots=4
        elseif has(C.COLLECTIBLE_INNER_EYE) then shots=3
        elseif parallel then shots=2 end
    end
    local wiz = has(C.COLLECTIBLE_THE_WIZ) and not analog and not remote and not focus
    local hp = player:GetHearts() + player:GetSoulHearts() + 2 * player:GetBoneHearts()
    local fragile = hp <= 2 or character == P.PLAYER_THELOST or character == P.PLAYER_THELOST_B

    -- All distances are in game coordinates. Range is a planning estimate,
    -- not an assertion about the exact arc of every possible tear.
    local range = max(85, min(620, player.TearRange * 0.86))
    if short then range = max(98, min(255, player.TearRange * 0.75))
    elseif beam or kind == "rocket" or kind == "ludo" then range = 1100
    elseif kind == "knife" then range = max(88, min(99 + (player.TearRange-260)*0.22, 200))
    elseif kind == "ring" then range = max(range, 350)
    elseif melee then range = kind == "whip" and 122 or 78
    end
    if close and not melee then range = min(range, 220) end
    local near, ideal = 78, min(range * 0.68, 178)
    if beam and not short then ideal = 228 end
    if kind == "knife" then near, ideal = 55, min(range * 0.8, 121) end
    if kind == "lung" or (spread and not homing and not focus) then ideal = min(ideal, 120) end
    if has(C.COLLECTIBLE_LUMP_OF_COAL) and not close then ideal = min(250, range * 0.81) end
    if close then near, ideal = 62, min(ideal, 92) end
    if fragile then near, ideal = near + 15, min(range * 0.82, ideal + 24) end
    if melee then near, ideal = 37, range * 0.73 end
    if risky then
        near = blast and 122 or 100
        ideal = max(near + 44, ideal)
        range = max(range, near + 28)
    end

    -- MaxFireDelay already includes most charge multipliers in Repentance.
    -- Hold to line up the release. These are estimates with a small guard.
    local charge, tap = 0, melee
    if not remote then
        if kind == "brim" or kind == "lung" or has(C.COLLECTIBLE_C_SECTION) then
            charge = ceil(delay) + 2
        elseif kind == "ring" then charge = ceil(delay * 2.9) + 1
        elseif kind == "knife" then charge = ceil(delay * 1.65) + 1
        elseif kind == "tears" and has(C.COLLECTIBLE_CURSED_EYE) then charge = ceil(delay * 2.6)
        elseif kind == "tears" and has(C.COLLECTIBLE_CHOCOLATE_MILK) then charge = ceil(delay * 1.55)
        elseif tear(T.TEAR_WAIT) or has(C.COLLECTIBLE_ANTI_GRAVITY) then charge = ceil(delay * 2.2)
        end
        if rapid and kind ~= "knife" then charge = 0 end
    end
    return {
        kind = kind, character = character, melee = melee, beam = beam, short = short,
        health=hp, keeper=character==P.PLAYER_KEEPER or character==P.PLAYER_KEEPER_B,
        lost=character==P.PLAYER_THELOST or character==P.PLAYER_THELOST_B,
        damage = player.Damage, delay = delay, shotSpeed = max(4, player.ShotSpeed * 10),
        moveSpeed = max(1.5, min(17.4, 8.7 * player.MoveSpeed)), flying = player.CanFly,
        homing = homing, pierce = pierce, spectral = spectral, spread = spread, focus = focus,
        multi = spread or parallel, parallel = parallel, shots = shots,
        analog = analog, wiz = wiz, remote = remote, marked = marked,
        risky = risky, blast = blast, immune = immune, fragile = fragile,
        fireMindOnly=kind=="tears" and has(C.COLLECTIBLE_FIRE_MIND) and not blast
            and not has(C.COLLECTIBLE_EXPLOSIVO) and not has(C.COLLECTIBLE_BOBS_BRAIN),
        charge = charge, tap = tap, range = range, ideal = ideal, near = near,
        accurate = has(C.COLLECTIBLE_DEAD_EYE), steady = has(C.COLLECTIBLE_EPIPHORA),
        shield = tear(T.TEAR_SHIELDED) or has(C.COLLECTIBLE_LOST_CONTACT),
        revelation = has(C.COLLECTIBLE_REVELATION) or has(C.COLLECTIBLE_MAW_OF_THE_VOID),
    }
end

return Build
