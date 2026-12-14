-- Optional standalone diagnostic mod. Do not enable it twice.
local observer = RegisterMod("Isaac Probe", 1)
local probe = include("ip_probe")
probe.attach(observer, {
    onlyType = nil, -- Set to 39 to focus on Vis and variants.
    timeline = true, -- NPC transitions, spawns, observed HP drops and fired tears.
    pickups = true,
    damageMarkers = true
})
