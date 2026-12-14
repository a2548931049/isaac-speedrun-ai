-- Offline instrumentation. Positions are observations immediately before input.
local loadModule=include
function include(name)
    local module=loadModule(name)
    if name=="speedrun_ai.pilot" then
        local tick=module.tick
        function module:tick(game,p)
            local c=tick(self,game,p)
            local g=self.mem.goal or {}
            local offers={}
            for _,pick in ipairs(self.frame and self.frame.loot or {}) do
                if pick.variant==PickupVariant.PICKUP_COLLECTIBLE then
                    offers[#offers+1]=table.concat({pick.sub,pick.x,pick.y,g.key==pick.key and 1 or 0},",")
                end
            end
            TRACE[#TRACE+1]={tick=world.time,x=p.Position.X,y=p.Position.Y,
                vx=p.Velocity.X,vy=p.Velocity.Y,action=c.action,goal=g.key or "",
                offers=table.concat(offers,"|"),
                target=c.target and c.target.id or "",use=c.use or "",reason=c.reason or "",
                mx=c.mx or 0,my=c.my or 0,sx=c.sx or 0,sy=c.sy or 0,
                stuck=self.mem.stuck or 0,dry=self.mem.dry or 0}
            return c
        end
    end
    return module
end
