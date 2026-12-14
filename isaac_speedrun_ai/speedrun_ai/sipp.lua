-- Safe Interval Path Planning on a four-connected grid, in logic ticks.
-- clear(i,j,t,u) tests the complete swept edge, including both endpoints.
-- A later arrival in the same interval is dominated: we can wait there.
local Sipp={}
local min,max,abs=math.min,math.max,math.abs

local function push(q,node)
    local index=#q+1
    while index>1 do
        local parent=index//2
        if q[parent].score<=node.score then break end
        q[index],index=q[parent],parent
    end
    q[index]=node
end

local function pop(q)
    local first,last=q[1],table.remove(q)
    if #q==0 then return first end
    local i=1
    while 2*i<=#q do
        local j=2*i
        if j<#q and q[j+1].score<q[j].score then j=j+1 end
        if last.score<=q[j].score then break end
        q[i],i=q[j],j
    end
    q[i]=last
    return first
end

function Sipp.find(a,start,goal,horizon,stride,allowed,clear)
    local cache,queue={},{}
    local target=a.cells[goal]
    if not target or not a.cells[start] or stride<1 or horizon<0 then return end
    local function intervals(i)
        if cache[i] then return cache[i] end
        local list,current={}
        cache[i]=list
        if not allowed(i) then return list end
        for t=0,horizon do
            if current and clear(i,i,t-1,t) then
                current.last=t
            elseif clear(i,i,t,t) then
                -- Even two free integer samples can be separated by a
                -- moving obstacle. In that case they are distinct states.
                current={i=i,first=t,last=t}
                list[#list+1]=current
            else current=nil end
        end
        return list
    end
    local function add(window,time,previous,depart)
        local c=a.cells[window.i]
        local bound=time+(abs(c.x-target.x)+abs(c.y-target.y))*stride/40
        if bound>horizon then return end
        local node={i=window.i,time=time,window=window,prev=previous,depart=depart,score=bound}
        window.best=time
        push(queue,node)
    end
    local source=intervals(start)[1]
    if not source or source.first~=0 then return end
    add(source,0)
    while #queue>0 do
        local node=pop(queue)
        if node.time==node.window.best then
            if node.i==goal then
                local route={}
                while node do
                    table.insert(route,1,{i=node.i,arrival=node.time,depart=node.depart})
                    node=node.prev
                end
                return route
            end
            for _,step in ipairs(a.dirs) do
                local j=node.i+step
                if a.cells[j] and abs(a.cells[j].x-a.cells[node.i].x)<=40 then
                    for _,w in ipairs(intervals(j)) do
                        local first=max(node.time,w.first-stride)
                        local last=min(node.window.last,w.last-stride,(w.best or math.huge)-stride-1)
                        for t=first,last do
                            if clear(node.i,j,t,t+stride) then
                                add(w,t+stride,node,t)
                                break
                            end
                        end
                    end
                end
            end
        end
    end
end
return Sipp
