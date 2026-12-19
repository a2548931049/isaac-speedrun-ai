-- Contextual value for a run, not a universal tier list. All scores are
-- marginal: an item's value depends on the build *before* picking it up.
local Items = {}
local C, P = CollectibleType, PlayerType
local max, min = math.max, math.min
local function group(...)
    local result = {}
    for _,id in ipairs({...}) do result[id] = true end
    return result
end

local damage = group(C.COLLECTIBLE_CRICKETS_HEAD, C.COLLECTIBLE_MAGIC_MUSHROOM,
    C.COLLECTIBLE_STEVEN, C.COLLECTIBLE_GROWTH_HORMONES, C.COLLECTIBLE_MARK, C.COLLECTIBLE_PACT,
    C.COLLECTIBLE_STAPLER, C.COLLECTIBLE_GLASS_EYE, C.COLLECTIBLE_MEAT, C.COLLECTIBLE_SYNTHOIL,
    C.COLLECTIBLE_CEREMONIAL_ROBES, C.COLLECTIBLE_CAT_O_NINE_TAILS, C.COLLECTIBLE_BLOOD_CLOT,
    C.COLLECTIBLE_HALO, C.COLLECTIBLE_SMB_SUPER_FAN,
    C.COLLECTIBLE_SACRED_HEART, C.COLLECTIBLE_POLYPHEMUS, C.COLLECTIBLE_CROWN_OF_LIGHT,
    C.COLLECTIBLE_IMMACULATE_HEART, C.COLLECTIBLE_SMALL_ROCK, C.COLLECTIBLE_BLOOD_OF_THE_MARTYR,
    C.COLLECTIBLE_DEATHS_TOUCH, C.COLLECTIBLE_CHAMPION_BELT, C.COLLECTIBLE_PENTAGRAM,
    C.COLLECTIBLE_DARK_MATTER)
local tears = group(C.COLLECTIBLE_SAD_ONION, C.COLLECTIBLE_SCREW, C.COLLECTIBLE_WIRE_COAT_HANGER,
    C.COLLECTIBLE_TOOTH_PICKS, C.COLLECTIBLE_BLUE_CAP, C.COLLECTIBLE_PISCES, C.COLLECTIBLE_ACT_OF_CONTRITION,
    C.COLLECTIBLE_TORN_PHOTO, C.COLLECTIBLE_BINKY, C.COLLECTIBLE_EYE_DROPS, C.COLLECTIBLE_DIVORCE_PAPERS)
local homing = group(C.COLLECTIBLE_SPOON_BENDER, C.COLLECTIBLE_GODHEAD, C.COLLECTIBLE_SACRED_HEART)
local pierce = group(C.COLLECTIBLE_CUPIDS_ARROW, C.COLLECTIBLE_DEATHS_TOUCH, C.COLLECTIBLE_EYE_OF_BELIAL)
local spread = group(C.COLLECTIBLE_INNER_EYE, C.COLLECTIBLE_MUTANT_SPIDER, C.COLLECTIBLE_20_20)
local flight = group(C.COLLECTIBLE_TRANSCENDENCE, C.COLLECTIBLE_SPIRIT_OF_THE_NIGHT,
    C.COLLECTIBLE_HOLY_GRAIL, C.COLLECTIBLE_DEAD_DOVE, C.COLLECTIBLE_LORD_OF_THE_PIT, C.COLLECTIBLE_REVELATION)
local explosive = group(C.COLLECTIBLE_DR_FETUS, C.COLLECTIBLE_EPIC_FETUS, C.COLLECTIBLE_IPECAC,
    C.COLLECTIBLE_FIRE_MIND, C.COLLECTIBLE_BOBS_BRAIN,C.COLLECTIBLE_EXPLOSIVO)
local speed = group(C.COLLECTIBLE_BELT,C.COLLECTIBLE_WOODEN_SPOON,C.COLLECTIBLE_SPEED_BALL,
    C.COLLECTIBLE_GROWTH_HORMONES,C.COLLECTIBLE_BLOOD_BAG,C.COLLECTIBLE_MARK)
local economy = group(C.COLLECTIBLE_STEAM_SALE,C.COLLECTIBLE_RESTOCK,C.COLLECTIBLE_HUMBLEING_BUNDLE,
    C.COLLECTIBLE_MOMS_KEY,C.COLLECTIBLE_SKELETON_KEY,C.COLLECTIBLE_BOGO_BOMBS)
local defense = group(C.COLLECTIBLE_HOLY_MANTLE, C.COLLECTIBLE_PSY_FLY, C.COLLECTIBLE_LIL_DUMPY,
    C.COLLECTIBLE_WAFER, C.COLLECTIBLE_STOP_WATCH, C.COLLECTIBLE_BOT_FLY, C.COLLECTIBLE_BOOK_OF_SHADOWS)
local proc = group(C.COLLECTIBLE_GHOST_PEPPER, C.COLLECTIBLE_HOLY_LIGHT, C.COLLECTIBLE_JACOBS_LADDER,
    C.COLLECTIBLE_TECHNOLOGY_ZERO, C.COLLECTIBLE_LITTLE_HORN, C.COLLECTIBLE_MUCORMYCOSIS)
local guppy = group(C.COLLECTIBLE_GUPPYS_PAW, C.COLLECTIBLE_GUPPYS_TAIL, C.COLLECTIBLE_GUPPYS_HEAD,
    C.COLLECTIBLE_GUPPYS_HAIRBALL, C.COLLECTIBLE_GUPPYS_COLLAR, C.COLLECTIBLE_DEAD_CAT, C.COLLECTIBLE_GUPPYS_EYE)
local support = group(C.COLLECTIBLE_INCUBUS, C.COLLECTIBLE_TWISTED_PAIR, C.COLLECTIBLE_LIL_BRIMSTONE)

-- Route selection and loose-coin collection should agree on what a useful
-- shopping budget looks like. Actual shop prices always take precedence.
function Items.shopBudget(player)
    return player:HasCollectible(C.COLLECTIBLE_STEAM_SALE) and 7 or 15
end

-- Rough logic-tick equivalents for a short run. A nil id represents an
-- unseen treasure room. Keep unusual synergies on the existing rating rules.
local simple=group(C.COLLECTIBLE_STEVEN,C.COLLECTIBLE_PENTAGRAM,C.COLLECTIBLE_STAPLER,
    C.COLLECTIBLE_SYNTHOIL,C.COLLECTIBLE_BLOOD_OF_THE_MARTYR,C.COLLECTIBLE_SAD_ONION,
    C.COLLECTIBLE_WIRE_COAT_HANGER,C.COLLECTIBLE_TORN_PHOTO)

-- Effective hits per volley are planning priors. Engine damage and delay
-- already include their own penalties. A fan rarely lands every tear.
function Items.output(b)
    local hits=1
    if (b.shots or 1)>1 and b.kind=="tears" and b.charge==0 and not b.remote and not b.wiz then
        local fraction=b.focus and 1 or (b.homing or b.parallel and not b.spread) and 0.75 or 0.25
        hits=1+fraction*(b.shots-1)
    end
    return b.damage*hits*30/max(1,b.delay)
end

function Items.estimate(id,b,stage,price,detour,risk)
    local lard=id==C.COLLECTIBLE_BUCKET_OF_LARD
    if id and not (damage[id] or tears[id] or defense[id] or lard) then return end
    local floor=stage or b.stage or 1
    local goal=b.goalStage or 10
    -- Normal fast runs go straight from 8 to 10. Fall back to the
    -- next ending if the actual run has already passed a shorter goal.
    if goal<floor then goal=floor<=8 and 8 or 10 end
    local remaining=max(0,goal-floor-(floor<9 and goal>=10 and 1 or 0))
    local fights=1+5*remaining
    local dps=Items.output(b)
    local combatTime=110*fights*min(1.5,10/max(1,dps))
    local gain,survival=0,0
    if lard then
        -- The extra containers can rescue a weak build. With ample health,
        -- charge the time lost walking the remaining rooms at lower speed.
        survival=b.health<=6 and 260 or b.health<10 and 120 or 30
        local slower=max(1.5,b.moveSpeed-1.74)
        risk=(risk or 0)+fights*60*(b.moveSpeed/slower-1)
    elseif not id then
        gain=0.09
        survival=b.fragile and 90 or 24
    elseif damage[id] then gain=0.8/(max(1,b.damage)+0.8)
    elseif tears[id] then gain=min(0.15,max(0,b.delay-5)/max(1,b.delay))
    elseif defense[id] then survival=b.fragile and 260 or 70+3*fights end
    local combat=math.floor(combatTime*gain+0.5)
    local acquisition=8+max(0,price or 0)*(floor>=5 and 1 or 3)
    if price and price<0 and price~=PickupPrice.PRICE_FREE then acquisition=acquisition+90 end
    detour,risk=math.ceil(detour or 0),math.ceil(risk or 0)
    local net=combat+survival-detour-acquisition-risk
    return {combat=combat,survival=survival,detour=detour,acquisition=acquisition,risk=risk,
        net=net,skip=(simple[id] or lard and b.health>=10) and net<0,bonus=min(2,max(-10,math.floor(net/120)))}
end

function Items.rate(id, b, player, cfg, info)
    -- T9AJ FS0A: half of the observed losses followed hits from this
    -- familiar's hostile forms. Leave it for a reroll on the fast route.
    if cfg.route=="fast" then
        if id==C.COLLECTIBLE_BLOOD_PUPPY then return 0,"避免跟班转为敌对" end
        if id==C.COLLECTIBLE_EXPERIMENTAL_TREATMENT then return 0,"避免随机扣减血上限" end
        -- Explosivo can detonate during pickup and clear delays, when
        -- no target remains and the projectile can no longer be recalled.
        if explosive[id] and not b.immune then return 0,"避免爆炸自伤" end
        -- Rapid direction changes can trigger unplanned dashes past a
        -- rejected deal. Reconsider when there is a dash controller.
        if id==C.COLLECTIBLE_MARS then return 0,"避免误触冲刺" end
        -- Only suppress single-effect offers. Other flight, homing and
        -- speed items can still grant damage, health or shot speed.
        if (id==C.COLLECTIBLE_BELT or id==C.COLLECTIBLE_WOODEN_SPOON) and b.moveSpeed>=17.4 then
            return 0,"移速已满"
        end
        if id==C.COLLECTIBLE_TRANSCENDENCE and b.flying then return 0,"已有飞行" end
        if id==C.COLLECTIBLE_SPOON_BENDER and b.homing then return 0,"已有追踪" end
        if id==C.COLLECTIBLE_MORE_OPTIONS then
            if player:HasCollectible(id) then return 0,"效果重复" end
            if b.treasureAhead==false then return 0,"后续没有道具房" end
        end
    end
    if id == C.COLLECTIBLE_POLAROID or id == C.COLLECTIBLE_NEGATIVE then
        -- For a short run take a photo of the opposite path to end at Isaac/Satan.
        local match = (id == C.COLLECTIBLE_POLAROID) == (cfg.route == "light")
        return match and 100 or 90, "路线照片"
    end
    local q = info and info.Quality or 2
    local value, reason, strongest = 16 + q * 17, "品质 " .. q, 0
    local function mod(delta, why)
        value = value + delta
        if math.abs(delta) > strongest then reason, strongest = why, math.abs(delta) end
    end
    local function has(v) return player:HasCollectible(v) end
    if info then
        local extra = (info.AddSoulHearts or 0) + (info.AddBlackHearts or 0)
        if extra > 0 and not b.lost and not b.keeper and player:CanPickSoulHearts() then
            mod(min(24,extra * (b.fragile and 9 or 4)), "补充护心")
        end
        if (info.AddMaxHearts or 0) > 0 and player:GetMaxHearts() < 20
            and b.character ~= P.PLAYER_THELOST and b.character ~= P.PLAYER_THELOST_B then
            mod(b.fragile and 23 or 10, "增加血量")
        end
        if (info.AddKeys or 0)>0 and player:GetNumKeys()==0 then mod(13,"补充钥匙") end
        if (info.AddBombs or 0)>0 and player:GetNumBombs()==0 then mod(11,"补充炸弹") end
        if (info.AddCoins or 0)>0 and player:GetNumCoins()<15 then mod(12,"商店预算") end
    end
    if damage[id] then mod(b.damage < 5 and 14 or 9, "提高伤害") end
    if speed[id] then
        if b.moveSpeed<8.5 then mod(19,"弥补移速")
        elseif b.moveSpeed>=16.2 then
            -- A capped stat contributes no extra utility, but it does not
            -- erase damage (The Mark, Growth Hormones) or a health upgrade.
            if id==C.COLLECTIBLE_BELT or id==C.COLLECTIBLE_WOODEN_SPOON then mod(-22,"移速接近上限") end
        else mod(6,"加快赶路") end
    end
    if economy[id] and b.stage then
        if b.stage<=3 then mod(12,"前期积累资源")
        elseif b.stage>=6 then mod(-27,"后续商店少") end
    end
    if id==C.COLLECTIBLE_PAGEANT_BOY and player:GetNumCoins()<99 then
        -- The coins spawn on the floor, so AddCoins does not reflect them.
        local short=player:GetNumCoins()<Items.shopBudget(player)
        mod(short and (b.stage or 1)<=5 and 36 or 12, "补充商店预算")
    end
    if id==C.COLLECTIBLE_BUTT_BOMBS and cfg.autoBomb then
        mod(player:GetNumBombs()<5 and 21 or 12,"补充炸弹和群伤")
    end
    if id==C.COLLECTIBLE_STRANGE_ATTRACTOR and not b.melee then
        mod(-22,"避免引怪贴身")
    end
    if id==C.COLLECTIBLE_SKELETON_KEY and player:GetNumKeys()<2 then mod(25,"解除钥匙短缺") end
    if id==C.COLLECTIBLE_PYRO and player:GetNumBombs()<3 and cfg.autoBomb then mod(19,"补足炸弹") end
    if id==C.COLLECTIBLE_BLACK_CANDLE and has(C.COLLECTIBLE_CURSED_EYE) then mod(28,"抑制受伤传送") end
    if id==C.COLLECTIBLE_GUPPYS_TAIL and player:HasTrinket(TrinketType.TRINKET_PAPER_CLIP) then
        mod(21,"免费开金箱")
    end
    if id == C.COLLECTIBLE_BOX then mod(player:GetNumKeys()==0 and 34 or 22,"补充多种资源") end
    if id == C.COLLECTIBLE_SQUEEZY or id==C.COLLECTIBLE_BAR_OF_SOAP then mod(18,"射速与魂心") end
    if id == C.COLLECTIBLE_LATCH_KEY and player:GetNumKeys()<2 then mod(17,"钥匙与魂心") end
    if id == C.COLLECTIBLE_MONEY_EQUALS_POWER then mod(min(23,math.floor(player:GetNumCoins()/3)),"金币转伤害") end
    if id == C.COLLECTIBLE_GUPPYS_TAIL and player:GetNumKeys()==0
        and not player:HasTrinket(TrinketType.TRINKET_PAPER_CLIP) then mod(-12,"缺少开箱钥匙") end
    if id == C.COLLECTIBLE_SAD_BOMBS and b.kind=="bomb" then mod(25,"炸弹附加弹幕") end
    if tears[id] then mod(b.delay > 6.2 and 16 or -5, b.delay > 6.2 and "提高射速" or "接近射速上限") end
    if homing[id] then
        if b.homing then mod(-8,"已有追踪")
        elseif b.multi or b.pierce or b.kind == "ring" then mod(25,"追踪配合多段")
        else mod(14,"提高命中") end
    end
    if pierce[id] then mod(b.pierce and -14 or 13, b.pierce and "已有穿透" or "穿透清群") end
    if flight[id] then mod(b.flying and -11 or 18, b.flying and "已有飞行" or "飞越障碍") end
    if defense[id] then mod(b.fragile and 23 or 9, "提升容错") end
    if spread[id] then
        if (b.parallel and id~=C.COLLECTIBLE_20_20) or (id==C.COLLECTIBLE_20_20 and
            (has(C.COLLECTIBLE_INNER_EYE) or has(C.COLLECTIBLE_MUTANT_SPIDER))) then
            mod(25,"双发缓解多发射速损失")
        elseif b.homing or b.focus or b.beam then mod(23,"多发集中")
        elseif b.charge > 25 and id ~= C.COLLECTIBLE_20_20 then mod(-11,"蓄力太慢")
        else mod(10,"多发输出") end
    end
    if support[id] then mod(b.damage > 5 and 20 or 12,"跟班补伤") end
    if proc[id] and (b.delay <= 5 or b.multi or player.Luck >= 4) then mod(19,"高频触发") end
    if explosive[id] then
        if b.immune then mod(28,"爆炸免疫")
        elseif b.melee or b.short or b.fragile or has(C.COLLECTIBLE_MY_REFLECTION) then mod(-80,"近身自伤")
        else mod(-12,"留意自伤") end
    end
    if (id == C.COLLECTIBLE_PYROMANIAC or id == C.COLLECTIBLE_HOST_HAT) and b.risky then mod(42,"消除自爆风险") end
    if id == C.COLLECTIBLE_MY_REFLECTION and b.risky then mod(-64,"回弹自伤") end
    if id == C.COLLECTIBLE_TRACTOR_BEAM and (b.multi or has(C.COLLECTIBLE_THE_WIZ)) then mod(33,"合并弹道") end
    if id == C.COLLECTIBLE_THE_WIZ then mod((b.homing or b.focus) and 39 or -25,"斜向双发") end
    if id == C.COLLECTIBLE_PROPTOSIS and (b.beam or b.kind == "knife") then mod(15,"近距爆发") end
    if id == C.COLLECTIBLE_LUMP_OF_COAL and (b.kind == "ring" or b.pierce) then mod(16,"远距多段") end
    if id == C.COLLECTIBLE_SOY_MILK or id == C.COLLECTIBLE_ALMOND_MILK then
        if has(C.COLLECTIBLE_ROCK_BOTTOM) then mod(45,"保留伤害")
        elseif has(C.COLLECTIBLE_HOLY_LIGHT) or has(C.COLLECTIBLE_JACOBS_LADDER) then mod(23,"高频特效")
        elseif b.risky or b.damage > 6 then mod(-27,"损失单发伤害") end
    end
    if id == C.COLLECTIBLE_BFFS and (has(C.COLLECTIBLE_INCUBUS) or has(C.COLLECTIBLE_TWISTED_PAIR)
        or b.character == P.PLAYER_LILITH) then mod(28,"强化跟班") end
    if (id == C.COLLECTIBLE_MAGIC_MUSHROOM and has(C.COLLECTIBLE_CRICKETS_HEAD))
        or (id == C.COLLECTIBLE_CRICKETS_HEAD and has(C.COLLECTIBLE_MAGIC_MUSHROOM)) then
        mod(-34,"倍率重复")
    end
    if guppy[id] and not player:HasPlayerForm(PlayerForm.PLAYERFORM_GUPPY) then
        local count = 0
        for k in pairs(guppy) do if has(k) then count = count + 1 end end
        if count >= 2 and not has(id) then mod(40,"接近猫套")
        elseif count == 1 then mod(9,"猫套进度") end
    end
    if id == C.COLLECTIBLE_DEAD_CAT and player:GetMaxHearts() >= 6 then mod(-48,"红心降至一颗") end
    if id == C.COLLECTIBLE_CURSED_EYE and not has(C.COLLECTIBLE_BLACK_CANDLE) then mod(-38,"受伤传送") end
    if id==C.COLLECTIBLE_LIBRA and (b.damage>6 or b.delay<5) then mod(-50,"保留输出属性") end
    if id==C.COLLECTIBLE_MAGNETO then mod(-27,"防止吸入危险掉落") end
    if id==C.COLLECTIBLE_GUILLOTINE then mod(-48,"射击原点漂移") end
    if id==C.COLLECTIBLE_BLOOD_OATH and player:GetMaxHearts()>2 then mod(-60,"留住下层血量") end
    if id == C.COLLECTIBLE_MISSING_NO or id == C.COLLECTIBLE_TMTRAINER
        or id == C.COLLECTIBLE_ISAACS_HEART or id == C.COLLECTIBLE_CURSE_OF_THE_TOWER then
        mod(-80,"打乱当前打法")
    end
    if id == C.COLLECTIBLE_COMPASS or id == C.COLLECTIBLE_TREASURE_MAP or id==C.COLLECTIBLE_BLUE_MAP then
        mod(-42,"路线已知")
    end
    if id == C.COLLECTIBLE_BRIMSTONE or id == C.COLLECTIBLE_C_SECTION or id == C.COLLECTIBLE_TECH_X
        or id == C.COLLECTIBLE_MOMS_KNIFE then mod(14,"核心输出") end
    if has(id) and (flight[id] or id == C.COLLECTIBLE_HOLY_MANTLE or id == C.COLLECTIBLE_HOST_HAT
        or id == C.COLLECTIBLE_PYROMANIAC or id == C.COLLECTIBLE_SPOON_BENDER) then mod(-65,"效果重复") end
    return max(0, min(100, value)), reason
end

-- Preview only the targeting changes we can infer without changing the
-- live player. Damage, fire rate and the price gate stay at observed values.
-- Reuse the real scoring rules so a bonus cannot exceed the score cap.
function Items.volleyBonus(first,second,b,player,cfg)
    if b.kind~="tears" or b.charge~=0 or b.remote or b.wiz or first==second then return 0 end
    local nextBuild
    if spread[first] and not b.multi and
        (second==C.COLLECTIBLE_TRACTOR_BEAM or homing[second] or proc[second]) then
        nextBuild={multi=true,parallel=first==C.COLLECTIBLE_20_20}
    elseif first==C.COLLECTIBLE_TRACTOR_BEAM and not b.focus and spread[second] then
        nextBuild={focus=true}
    elseif homing[first] and not b.homing and spread[second] then
        nextBuild={homing=true}
    else return 0 end
    local info=Isaac.GetItemConfig():GetCollectible(second)
    if not info then return 0 end
    setmetatable(nextBuild,{__index=b})
    local before=Items.rate(second,b,player,cfg,info)
    local after=Items.rate(second,nextBuild,player,cfg,info)
    return max(0,after-before)
end

-- Return the minimum acceptable score for a deal or nil for an unsafe price.
-- Be conservative about heart containers (bone hearts are not counted as cash).
function Items.price(price, player, b, cfg)
    local D = PickupPrice
    if price == 0 or price == D.PRICE_FREE then return 0 end
    if price > 0 then
        if player:GetNumCoins() < price then return nil end
        return min(86, 23 + price * 2.5)
    end
    if not cfg.allowDevilDeals or b.fragile then return nil end
    local red, soul = 0, 0
    if price == D.PRICE_ONE_HEART then red = 2
    elseif price == D.PRICE_TWO_HEARTS then red = 4
    elseif price == D.PRICE_THREE_SOULHEARTS then soul = 6
    elseif price == D.PRICE_ONE_SOUL_HEART then soul = 2
    elseif price == D.PRICE_TWO_SOUL_HEARTS then soul = 4
    elseif price == D.PRICE_ONE_HEART_AND_TWO_SOULHEARTS then red, soul = 2, 4
    elseif price == D.PRICE_ONE_HEART_AND_ONE_SOUL_HEART then red, soul = 2, 2
    else return nil end
    local maxRed = player:GetMaxHearts() - red
    local afterSoul = player:GetSoulHearts() - soul
    if maxRed < 0 or afterSoul < 0 or min(maxRed, player:GetHearts()) + afterSoul < 5 then return nil end
    return 65 + 4 * (red + soul)
end
return Items
