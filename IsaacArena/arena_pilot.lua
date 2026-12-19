-- Use the production decision engine with a new pilot for each room.
local Pilot=include("speedrun_ai.pilot")
local config=include("speedrun_ai.config")
local A,H=ButtonAction,InputHook
local driver={}
local function axis(n) return n<0.025 and 0 or math.min(n,1) end

function driver.reset()
    driver.pilot=Pilot.new(config)
    driver.keys,driver.prev=nil,nil
end

function driver.hold()
    driver.prev,driver.keys=driver.keys,nil
end

function driver.step(game,p)
    local c=driver.pilot:tick(game,p)
    local x,y,u,v=c.mx or 0,c.my or 0,c.sx or 0,c.sy or 0
    driver.prev=driver.keys
    driver.keys={
        [A.ACTION_LEFT]=axis(-x),[A.ACTION_RIGHT]=axis(x),
        [A.ACTION_UP]=axis(-y),[A.ACTION_DOWN]=axis(y),
        [A.ACTION_SHOOTLEFT]=axis(-u),[A.ACTION_SHOOTRIGHT]=axis(u),
        [A.ACTION_SHOOTUP]=axis(-v),[A.ACTION_SHOOTDOWN]=axis(v),
        [A.ACTION_BOMB]=c.use=="bomb" and 1 or 0,
        [A.ACTION_ITEM]=c.use=="item" and 1 or 0,
        [A.ACTION_PILLCARD]=c.use=="pocket" and 1 or 0,
        [A.ACTION_DROP]=0,
    }
end

local actions={}
for _,a in ipairs({A.ACTION_LEFT,A.ACTION_RIGHT,A.ACTION_UP,A.ACTION_DOWN,
    A.ACTION_SHOOTLEFT,A.ACTION_SHOOTRIGHT,A.ACTION_SHOOTUP,A.ACTION_SHOOTDOWN,
    A.ACTION_BOMB,A.ACTION_ITEM,A.ACTION_PILLCARD,A.ACTION_DROP}) do actions[a]=true end

function driver.input(hook,action)
    if not actions[action] then return end
    local n=driver.keys and driver.keys[action] or 0
    if hook==H.GET_ACTION_VALUE then return n end
    if hook==H.IS_ACTION_PRESSED then return n>0 end
    if hook==H.IS_ACTION_TRIGGERED then return n>0 and (not driver.prev or driver.prev[action]==0) end
end

return driver
