-- Pure trial rules shared by the mod and the offline tests.
local Arena={}
local function integer(n,a,b)
    return type(n)=="number" and n%1==0 and n>=a and n<=b
end
local function point(v)
    return type(v)=="table" and #v==2 and integer(v[1],0,2000) and integer(v[2],0,2000)
end

function Arena.parse(args,defaults)
    local words={}
    for word in args:lower():gmatch("%S+") do words[#words+1]=word end
    assert(#words==6,"arena 2a 1.121 10x3,12x2 10 7 60")
    local cfg={stage=words[1],room=words[2],rounds=tonumber(words[4]),speed=tonumber(words[5]),
        timeout=tonumber(words[6]),seed=defaults.seed,fixed=defaults.fixed,autoStart=false,enemies={},
        trackNpcs=defaults.trackNpcs,aiVersion=defaults.aiVersion}
    for item in (words[3]..","):gmatch("(.-),") do
        local code,count=item:match("^([%d%.]+)x(%d+)$")
        assert(code,"use TYPE.VARIANT.SUBTYPExCOUNT or TYPExCOUNT")
        local row={0,0,0,tonumber(count)}
        local i=0
        for part in (code.."."):gmatch("(.-)%.") do
            i=i+1
            assert(i<=3 and part:match("^%d+$"),"invalid NPC code")
            row[i]=tonumber(part)
        end
        cfg.enemies[#cfg.enemies+1]=row
    end
    return cfg,Arena.validate(cfg)
end

function Arena.validate(c)
    assert(integer(c.rounds,1,10000),"rounds: 1..10000")
    assert(integer(c.speed,1,60),"speed: 1..60")
    assert(integer(c.timeout,1,1800),"timeout: 1..1800 seconds")
    assert(integer(c.seed,1,2000000000),"invalid seed")
    assert(type(c.fixed)=="boolean" and type(c.autoStart)=="boolean","invalid switch")
    local n,suffix=tostring(c.stage):match("^([1-9]%d?)([abcd]?)$")
    n=tonumber(n)
    assert(n and n<=12 and (n<=6 or suffix~="c" and suffix~="d")
        and (n<=8 or suffix=="" or suffix=="a"),"invalid stage")
    local stageType=({[""]=0,a=1,b=2,c=4,d=5})[suffix]
    local roomCommand
    if c.room~="start" then
        local kind,id=c.room:match("^([156])%.(%d+)$")
        local prefix=({["1"]="d.",["5"]="s.boss.",["6"]="s.miniboss."})[kind]
        assert(prefix and integer(tonumber(id),0,65535) and tostring(tonumber(id))==id,
            "room: start, 1.ID, 5.ID or 6.ID")
        roomCommand="goto "..prefix..id
    end
    assert(c.player==nil or point(c.player),"invalid player start")
    assert(c.trackNpcs==nil or type(c.trackNpcs)=="boolean","invalid trackNpcs")
    local enemies,names={},{}
    for _,e in ipairs(c.enemies) do
        assert(integer(e[1],10,999) and integer(e[2],0,65535) and integer(e[3],0,65535)
            and integer(e[4],1,64) and #e==4,"invalid enemy group")
        assert(#enemies+e[4]<=64,"at most 64 enemies")
        names[#names+1]=("%d.%d.%dx%d"):format(table.unpack(e))
        for i=1,e[4] do enemies[#enemies+1]=e end
    end
    assert(#enemies>0,"empty enemy list")
    if c.spawns~=nil then
        assert(type(c.spawns)=="table" and #c.spawns==#enemies,"need one position per enemy")
        for _,pos in ipairs(c.spawns) do assert(point(pos),"invalid NPC start") end
    end
    return {stage=n,stageType=stageType,roomCommand=roomCommand,enemies=enemies,
        label=table.concat(names,",")}
end

function Arena.seed(c,round,index)
    return c.seed+(c.fixed and 0 or (round-1)*4099)+index-1
end

local function distance(a,b)
    return (a.X-b.X)^2+(a.Y-b.Y)^2
end

-- Stable grid order breaks ties. Spread enemies across usable floor cells.
function Arena.positions(cells,origin,count,spawns)
    local chosen,nearest={},{}
    if spawns then
        for j,pos in ipairs(spawns) do
            local v=Vector(pos[1],pos[2])
            assert(distance(v,origin)>=100^2,"NPC too close to player: "..j)
            for _,other in ipairs(chosen) do
                assert(distance(v,other)>=48^2,"NPCs too close: "..j)
            end
            chosen[j]=v
        end
        return chosen
    end
    for i,v in ipairs(cells) do nearest[i]=distance(v,origin) end
    for n=1,count do
        local best,score=nil,-1
        for i,v in ipairs(cells) do
            if distance(v,origin)>=100^2 and nearest[i]>=48^2 and nearest[i]>score then
                best,score=v,nearest[i]
            end
        end
        assert(best,"not enough free spawn cells")
        chosen[n]=best
        for i,v in ipairs(cells) do nearest[i]=math.min(nearest[i],distance(v,best)) end
    end
    return chosen
end

function Arena.newRound(t,ms,hp)
    return {start=t,ms=ms,hp=hp,hits=0,lost=0,requests=0,decisions=0}
end

function Arena.observe(r,t,hp)
    local loss=r.hp-hp
    r.hp=hp
    if loss>0 then
        r.lost=r.lost+loss
        if r.hitTick~=t then r.hits=r.hits+1 end
        r.hitTick=t
        return loss
    end
end

-- Require three more clear updates to reject brief gaps during transformations.
-- Charge hits during confirmation but time a clear at the first clear update.
function Arena.outcome(r,t,ms,dead,clear,limit)
    if dead then return "dead",t-r.start,ms-r.ms end
    if clear then
        if not r.clearTick then r.clearTick,r.clearMs=t,ms end
        if t-r.clearTick>=3 then return "clear",r.clearTick-r.start,r.clearMs-r.ms end
    else
        r.clearTick,r.clearMs=nil,nil
    end
    if t-r.start>=limit and (not r.clearTick or r.clearTick-r.start>limit) then
        return "timeout",t-r.start,ms-r.ms
    end
end

function Arena.totals()
    return {n=0,clear=0,dead=0,timeout=0,clean=0,hits=0,lost=0,ticks=0,times={}}
end

function Arena.add(s,r,result,frames)
    s.n=s.n+1
    s[result]=s[result]+1
    s.hits,s.lost=s.hits+r.hits,s.lost+r.lost
    if result=="clear" then
        if r.hits==0 then s.clean=s.clean+1 end
        s.ticks=s.ticks+frames
        s.times[#s.times+1]=frames
    end
end

function Arena.summary(s)
    table.sort(s.times)
    local mid=(s.clear+1)/2
    return ("n=%d clear=%d dead=%d timeout=%d hits=%d lost=%d clean=%d rate=%.2f "..
        "mean=%s median=%s p95=%s"):format(s.n,s.clear,s.dead,s.timeout,s.hits,s.lost,s.clean,
        s.clean*100/math.max(1,s.n),
        s.clear>0 and ("%.3f"):format(s.ticks/(30*s.clear)) or "-",
        s.clear>0 and ("%.3f"):format((s.times[math.floor(mid)]+s.times[math.ceil(mid)])/60) or "-",
        s.clear>0 and ("%.3f"):format(s.times[math.ceil(0.95*s.clear)]/30) or "-")
end

return Arena
