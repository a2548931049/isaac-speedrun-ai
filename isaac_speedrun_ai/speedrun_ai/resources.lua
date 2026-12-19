local Items = include("speedrun_ai.items")
local R = {}
local C, K, H, D, E, T = CollectibleType, PickupVariant, HeartSubType, Card, PillEffect, TrinketType
local min, max = math.min, math.max

local cards = {
    [D.CARD_HIEROPHANT]=95, [D.CARD_SUN]=94, [D.CARD_EMPEROR]=93, [D.CARD_HOLY]=90,
    [D.CARD_JUSTICE]=78, [D.CARD_STARS]=76, [D.CARD_CHARIOT]=69, [D.CARD_DEVIL]=65,
    [D.CARD_EMPRESS]=65, [D.CARD_MAGICIAN]=60, [D.CARD_STRENGTH]=70, [D.CARD_DEATH]=71,
    [D.CARD_LOVERS]=52, [D.CARD_HEARTS_2]=55, [D.CARD_SPADES_2]=62, [D.CARD_CLUBS_2]=55,
    [D.CARD_DIAMONDS_2]=65, [D.RUNE_ALGIZ]=88, [D.RUNE_DAGAZ]=89, [D.RUNE_BERKANO]=65,
    [D.RUNE_PERTHRO]=77, [D.RUNE_JERA]=74, [D.RUNE_HAGALAZ]=49, [D.CARD_HANGED_MAN]=58,
}
local pills = {
    [E.PILLEFFECT_BALLS_OF_STEEL]=90, [E.PILLEFFECT_FULL_HEALTH]=74, [E.PILLEFFECT_HEALTH_UP]=75,
    [E.PILLEFFECT_PRETTY_FLY]=68, [E.PILLEFFECT_RANGE_UP]=51, [E.PILLEFFECT_SPEED_UP]=67,
    [E.PILLEFFECT_TEARS_UP]=80, [E.PILLEFFECT_LUCK_UP]=60, [E.PILLEFFECT_FRIENDS_TILL_THE_END]=52,
    [E.PILLEFFECT_SMALLER]=53, [E.PILLEFFECT_IM_DROWSY]=70, [E.PILLEFFECT_PERCS]=69,
}
local trinkets = {
    [T.TRINKET_CURVED_HORN]=92, [T.TRINKET_CANCER]=94, [T.TRINKET_PERFECTION]=91,
    [T.TRINKET_CRACKED_CROWN]=90, [T.TRINKET_BRAIN_WORM]=84, [T.TRINKET_PAPER_CLIP]=66,
    [T.TRINKET_STORE_KEY]=51, [T.TRINKET_NOSE_GOBLIN]=72, [T.TRINKET_TAPE_WORM]=48,
    [T.TRINKET_FLAT_FILE]=70, [T.TRINKET_SIGIL_OF_BAPHOMET]=85, [T.TRINKET_CHEWED_PEN]=64,
    [T.TRINKET_RUSTED_KEY]=50, [T.TRINKET_FLAT_PENNY]=54, [T.TRINKET_COUNTERFEIT_PENNY]=57,
    [T.TRINKET_FLAT_WORM]=55, [T.TRINKET_TEARDROP_CHARM]=72, [T.TRINKET_BLESSED_PENNY]=73,
    [T.TRINKET_GOLDEN_HORSE_SHOE]=63, [T.TRINKET_CRYSTAL_KEY]=71, [T.TRINKET_BROKEN_ANKH]=60,
}
local function trinket(id)
    return (trinkets[id & 0x7fff] or 0) * ((id & T.TRINKET_GOLDEN_FLAG) ~= 0 and 1.3 or 1)
end

local function pillEffect(player, color)
    local pool = Game():GetItemPool()
    if color > 0 and pool:IsPillIdentified(color) then return pool:GetPillEffect(color,player) end
end

local function heart(player, sub)
    local red = player:CanPickRedHearts()
    local soul = player:CanPickSoulHearts()
    if sub == H.HEART_BLACK then return player:CanPickBlackHearts() and 90 end
    if sub == H.HEART_SOUL or sub == H.HEART_HALF_SOUL then return soul and (sub == H.HEART_SOUL and 86 or 68) end
    if sub == H.HEART_BLENDED then return (red or soul) and 77 end
    if sub == H.HEART_BONE then return player:CanPickBoneHearts() and 79 end
    if sub == H.HEART_GOLDEN then return player:CanPickGoldenHearts() and 42 end
    if sub == H.HEART_ETERNAL then return (player:GetMaxHearts() < 24) and 72 end
    if red then return player:GetHearts() <= 2 and 92 or 58 end
end

function R.recovery(s,player,a,cost)
    if not s.build.fragile then return nil end
    local best,nearest=nil,220^2
    for _,p in ipairs(s.loot) do
        local heal=not s.build.keeper and not s.build.lost and p.variant==K.PICKUP_HEART
            and p.sub~=H.HEART_GOLDEN and p.sub~=H.HEART_ETERNAL and heart(player,p.sub)
        if s.build.keeper and player:GetHearts()<player:GetMaxHearts() then
            heal=p.variant==K.PICKUP_COIN and p.sub~=CoinSubType.COIN_STICKYNICKEL
        end
        if heal and p.price==0 and p.group==0 and p.wait<=5 then
            local d=(p.x-s.p.x)^2+(p.y-s.p.y)^2
            if d<nearest and a:walkable(s.p.x,s.p.y,p.x,p.y,10,cost) then
                best,nearest=p,d
            end
        end
    end
    return best
end

local activeValue = {
    [C.COLLECTIBLE_D6]=89, [C.COLLECTIBLE_BOOK_OF_BELIAL]=81, [C.COLLECTIBLE_BOOK_OF_REVELATIONS]=86,
    [C.COLLECTIBLE_BOOK_OF_SHADOWS]=85, [C.COLLECTIBLE_YUM_HEART]=62, [C.COLLECTIBLE_CRACK_THE_SKY]=77,
    [C.COLLECTIBLE_TAMMYS_HEAD]=73, [C.COLLECTIBLE_GUPPYS_HEAD]=70, [C.COLLECTIBLE_BOX_OF_FRIENDS]=63,
    [C.COLLECTIBLE_HEAD_OF_KRAMPUS]=75, [C.COLLECTIBLE_BIBLE]=58, [C.COLLECTIBLE_HOURGLASS]=60,
    [C.COLLECTIBLE_TELEPATHY_BOOK]=63, [C.COLLECTIBLE_MOMS_BRA]=61, [C.COLLECTIBLE_BOX_OF_SPIDERS]=64,
    [C.COLLECTIBLE_SPIDER_BUTT]=59, [C.COLLECTIBLE_SHARP_STRAW]=78,
    [C.COLLECTIBLE_BOOK_OF_SIN]=61, [C.COLLECTIBLE_CRYSTAL_BALL]=79, [C.COLLECTIBLE_DECK_OF_CARDS]=65,
    [C.COLLECTIBLE_PRAYER_CARD]=70, [C.COLLECTIBLE_WOODEN_NICKEL]=56, [C.COLLECTIBLE_MONSTER_MANUAL]=64,
    [C.COLLECTIBLE_SATANIC_BIBLE]=86, [C.COLLECTIBLE_THE_NAIL]=76, [C.COLLECTIBLE_BOOK_OF_THE_DEAD]=75,
    [C.COLLECTIBLE_ISAACS_TEARS]=61,
}
local function activeScore(id, b)
    if id == 0 then return 0 end
    if id==C.COLLECTIBLE_BIBLE and b.stage and b.stage>=4 and b.stage<=8 then
        return b.stage>=5 and 97 or 81
    end
    if id == C.COLLECTIBLE_TAMMYS_HEAD and b.beam then return 97 end
    if id == C.COLLECTIBLE_WOODEN_NICKEL and (b.character == PlayerType.PLAYER_KEEPER
        or b.character == PlayerType.PLAYER_KEEPER_B) then return 90 end
    if id == C.COLLECTIBLE_BOX_OF_FRIENDS and b.character == PlayerType.PLAYER_LILITH then return 98 end
    return activeValue[id] or 44
end

function R.collectible(pick, s, player, cfg, detour, risk)
    local id = pick.sub
    if id <= 0 or s.blind or s.build.character == PlayerType.PLAYER_CAIN_B then return nil end
    local info = Isaac.GetItemConfig():GetCollectible(id)
    if not info then return nil end
    local value, reason = Items.rate(id,s.build,player,cfg,info)
    local minimum = Items.price(pick.price,player,s.build,cfg)
    -- RKQ2 KXE8: the quality-1 boss drop was rerolled even though it
    -- improves a low stat and drops resources. Keep the free upgrade,
    -- without paying extra for it or assuming a particular stat roll.
    if id==C.COLLECTIBLE_CONSOLATION_PRIZE and pick.price==0 and value<50 then
        value,reason=50,"补足低属性和资源"
    end
    -- ZMHF V1LT: the quality-zero pedestal scored 24, one below
    -- the cutoff, despite room for the full black heart it grants.
    if id==C.COLLECTIBLE_MISSING_PAGE_2 and pick.price==0 and not s.build.lost
        and not s.build.keeper and s.build.health<=22 and player:CanPickBlackHearts() then
        value,reason=max(value,50),"补充黑心"
    end
    -- GZA0 BMWS: picking up a loose red heart should not make the D6
    -- discard an affordable extra container while health is still low.
    if cfg.route=="fast" and pick.price==0 and info.Type==ItemType.ITEM_PASSIVE
        and (info.AddMaxHearts or 0)>0 and player:GetMaxHearts()<20
        and not s.build.lost and not s.build.keeper and s.build.health<=4 and value>=25 and value<48 then
        value,reason=48,"低血量保留生命上限"
    end
    if info.Type == ItemType.ITEM_ACTIVE then
        local held = player:GetActiveItem()
        value = activeScore(id, s.build)
        if not cfg.autoActive and held~=0 then return nil,value,"保留手动主动" end
        if held ~= 0 and value <= activeScore(held,s.build) + 4 then
            return nil, value, "保留主动"
        end
        if not activeValue[id] then return nil, value, "暂不使用" end
        reason = id==C.COLLECTIBLE_BIBLE and value>=81 and "保留首领速杀" or "替换主动"
    end
    if minimum and pick.price>0 and s.stage and s.stage>=5 and s.stage<=6 and value>=50 then
        -- There are few remaining shops. Spend spare coins on a useful
        -- upgrade, but don't lower the threshold for health trades.
        if player:GetNumCoins()>=pick.price+5 or s.stage==6 then minimum=math.max(50,minimum-12) end
    end
    if not minimum or value < minimum then return nil, value, "不宜交易" end
    if value < 25 then return nil, value, reason end
    if cfg.route=="fast" and info.Type~=ItemType.ITEM_ACTIVE and detour then
        local estimate=Items.estimate(id,s.build,s.stage,pick.price,detour,risk)
        if estimate then
            if estimate.skip then
                local why=id==C.COLLECTIBLE_BUCKET_OF_LARD and "血量充足，保留移速" or "预计耗时超过收益"
                return nil,value,why,estimate
            end
            return value+22+estimate.bonus,value,reason,estimate
        end
    end
    return value + 22, value, reason
end

function R.pickup(pick, s, player, cfg, detour)
    local v, sub, price = pick.variant, pick.sub, pick.price
    if v == K.PICKUP_COLLECTIBLE then return R.collectible(pick,s,player,cfg,detour) end
    local minimum = Items.price(price,player,s.build,cfg)
    if not minimum then return nil end
    local free = minimum == 0
    local value
    if v == K.PICKUP_HEART then
        if s.build.lost or s.build.keeper then return nil end
        value = heart(player,sub)
        if not free and value and value < 68 and not s.build.fragile then return nil end
        if value and s.build.fragile and sub~=H.HEART_GOLDEN and sub~=H.HEART_ETERNAL then
            value=value+58
        end
    elseif v == K.PICKUP_COIN and free and sub ~= CoinSubType.COIN_STICKYNICKEL then
        if s.build.keeper and player:GetHearts()<player:GetMaxHearts() then value=146
        elseif player:GetNumCoins()<99 then
            if detour and detour>45 and s.stage>=5 and sub==CoinSubType.COIN_PENNY
                and s.roomType~=RoomType.ROOM_SHOP and not s.build.keeper
                and player:GetNumCoins()+1~=Items.shopBudget(player)
                and not player:HasCollectible(C.COLLECTIBLE_MONEY_EQUALS_POWER) then return nil end
            local short=s.stage<=6 and player:GetNumCoins()<Items.shopBudget(player)
            value = (sub == CoinSubType.COIN_PENNY and 26 or 57) + (short and 24 or 0)
        end
    elseif v == K.PICKUP_KEY then
        local keys = player:GetNumKeys()
        if keys>=99 or (sub==KeySubType.KEY_GOLDEN and player:HasGoldenKey()) then return nil end
        if not free and (keys > 0 or player:HasGoldenKey()) then return nil end
        value = keys < 2 and 79 or (keys < 6 and 49 or 25)
        if sub==KeySubType.KEY_DOUBLEPACK or sub==KeySubType.KEY_CHARGED then value=value+10 end
        if sub==KeySubType.KEY_GOLDEN and s.stage<=6 then value=86 end
    elseif v == K.PICKUP_BOMB and (sub <= 2 or sub == BombSubType.BOMB_GOLDEN) then
        if player:GetNumBombs()>=99 or (sub==BombSubType.BOMB_GOLDEN and player:HasGoldenBomb()) then return nil end
        if not cfg.autoBomb and not free then return nil end
        local saveForMom = cfg.autoBomb and s.stage>=4 and s.stage<=6 and player:GetNumBombs()<5
        if not free and not saveForMom and player:GetNumBombs() > 0 then return nil end
        value = saveForMom and 71 or (player:GetNumBombs() < 2 and 58 or 30)
    elseif v == K.PICKUP_LIL_BATTERY and player:GetActiveItem() ~= 0 and player:NeedsCharge()
        and sub ~= BatterySubType.BATTERY_GOLDEN then
        value = free and 56 or nil
    elseif v == K.PICKUP_GRAB_BAG then value = free and 69 or nil
    elseif v == K.PICKUP_CHEST or v == K.PICKUP_WOODENCHEST or v == K.PICKUP_REDCHEST
        or v == K.PICKUP_LOCKEDCHEST or v == K.PICKUP_OLDCHEST or v == K.PICKUP_MOMSCHEST then
        if sub == ChestSubType.CHEST_OPENED or not free then return nil end
        if v==K.PICKUP_REDCHEST and not s.mantle and
            (s.build.fragile or (cfg.route=="fast" and not s.build.immune)) then return nil end
        if (v == K.PICKUP_LOCKEDCHEST or v == K.PICKUP_OLDCHEST) and not player:HasGoldenKey()
            and not player:HasTrinket(T.TRINKET_PAPER_CLIP)
            and player:GetNumKeys() <= (s.reserveKeys or (s.stage <= 6 and 1 or 0)) then return nil end
        value = v == K.PICKUP_REDCHEST and 39 or 67
    elseif v == K.PICKUP_TRINKET and free then
        local current = player:GetTrinket(0)
        if current == T.TRINKET_TICK or trinket(sub) <= trinket(current) + 5 then return nil end
        value = trinket(sub)
    elseif (v == K.PICKUP_TAROTCARD or v == K.PICKUP_PILL) and free and cfg.autoPocket then
        local held = max(cards[player:GetCard(0)] or 0, pills[pillEffect(player,player:GetPill(0))] or 0)
        value = v == K.PICKUP_TAROTCARD and cards[sub] or nil
        if v == K.PICKUP_PILL then value = pills[pillEffect(player,sub)] end
        if not value or value <= held + 3 then return nil end
    end
    if value and value >= minimum then return value end
end

-- Multiple-choice knapsack. When a complementary pair is reserved, its
-- groups (including mutually exclusive alternatives) cannot be reused.
local function basket(groups,coins,skipA,skipB)
    local plan={[0]={gain=0}}
    local best=plan[0]
    for _,group in ipairs(groups) do
        if group~=skipA and group~=skipB then
            local nextPlan={}
            for n,row in pairs(plan) do nextPlan[n]=row end
            for n,row in pairs(plan) do
                for _,o in ipairs(group) do
                    local spent=n+o.pick.price
                    local gain=row.gain+o.utility
                    if spent<=coins and gain>0 and (not nextPlan[spent] or gain>nextPlan[spent].gain) then
                        local first=row.first
                        if not first or first.utility<o.utility then first=o end
                        local choice={gain=gain,first=first}
                        nextPlan[spent]=choice
                        if gain>best.gain then best=choice end
                    end
                end
            end
            plan=nextPlan
        end
    end
    return best
end

-- Only already-eligible coin offers enter the plan. Execute one purchase,
-- then re-read the real stock, wallet and stats before the next one.
function R.shopping(offers,coins,s,player,cfg)
    local groups,byKey={},{}
    local items={}
    for _,o in ipairs(offers) do
        local p=o.pick
        if p.price>0 and p.price<=coins then
            local key=p.group~=0 and ("g"..p.group) or p.key
            if p.group==0 and not o.score then key="supply"..p.variant end
            local group=byKey[key]
            if not group then group={} byKey[key]=group groups[#groups+1]=group end
            local utility=o.score and (o.score*1.35-14) or o.value*0.49
            if o.estimate then utility=utility+o.estimate.bonus end
            if p.variant==K.PICKUP_HEART and s.build.fragile and o.value>=100 then utility=250 end
            if p.variant==K.PICKUP_KEY and s.stage<=5 then utility=utility+17 end
            o.utility=utility-1.25*p.price
            group[#group+1]=o
            if o.score and player and cfg.route=="fast" then
                items[#items+1]={offer=o,group=group}
            end
        end
    end
    local best=basket(groups,coins)
    -- Credit at most one pair. Bound extra work in large modded stores.
    if #items>=2 and #items<=8 then
        for _,a in ipairs(items) do
            for _,b in ipairs(items) do
                local first,second=a.offer,b.offer
                local left=coins-first.pick.price-second.pick.price
                if a.group~=b.group and left>=0 then
                    local bonus=Items.volleyBonus(first.pick.sub,second.pick.sub,s.build,player,cfg)
                    if bonus>0 then
                        local rest=basket(groups,left,a.group,b.group)
                        -- A simulated second purchase is less certain than
                        -- one already in the inventory. A full bonus made
                        -- the shop favour slower volleys over direct damage.
                        local gain=first.utility+second.utility+1.35*0.5*bonus+rest.gain
                        if gain>best.gain then
                            if rest.first and rest.first.utility>first.utility then first=rest.first end
                            best={gain=gain,first=first}
                        end
                    end
                end
            end
        end
    end
    return best.first
end

function R.charged(player)
    local id = player:GetActiveItem()
    if id == 0 or player:HasTrinket(T.TRINKET_BROKEN_REMOTE) then return 0 end
    local data = Isaac.GetItemConfig():GetCollectible(id)
    if data and data.MaxCharges > 0 and player:GetActiveCharge() >= data.MaxCharges then return id end
    return 0
end

-- Only request a normal key press. No inventory edits, forced uses or
-- simulated consumables. In particular, never use the Bible against Satan.
function R.use(s, player, cfg, reason)
    local boss, fight = s.boss, s.fight
    local active = cfg.autoActive and R.charged(player) or 0
    local big = boss or #s.foes >= 5 or (#s.foes >= 3 and s.build.fragile)
    local missing = player:GetMaxHearts() - player:GetHearts()
    if active ~= 0 then
        if (active == C.COLLECTIBLE_BIBLE and s.bibleTarget)
            or (active == C.COLLECTIBLE_D6 and reason == "reroll")
            or (active == C.COLLECTIBLE_YUM_HEART and (missing >= 2 or (missing > 0 and s.build.fragile)))
            or (active == C.COLLECTIBLE_BOOK_OF_REVELATIONS and player:CanPickSoulHearts())
            or (active == C.COLLECTIBLE_SATANIC_BIBLE and player:CanPickBlackHearts()
                and (s.build.fragile or (s.roomType == RoomType.ROOM_BOSS and s.clear)))
            or (active == C.COLLECTIBLE_PRAYER_CARD and not fight and player:GetMaxHearts()<24)
            or (active == C.COLLECTIBLE_WOODEN_NICKEL and not fight and player:GetNumCoins()<99)
            or (active == C.COLLECTIBLE_BOOK_OF_THE_DEAD and s.clear and s.frame>60)
            or (active == C.COLLECTIBLE_ISAACS_TEARS and fight and not s.build.risky and s.nearest < 160)
            or (active == C.COLLECTIBLE_BOOK_OF_SHADOWS and fight and (big or s.urgent))
            or (active == C.COLLECTIBLE_TAMMYS_HEAD and fight and not s.build.risky and (big or s.nearest < 145))
            or ((active == C.COLLECTIBLE_BOX_OF_SPIDERS or active == C.COLLECTIBLE_GUPPYS_HEAD) and fight)
            or ((active == C.COLLECTIBLE_CRYSTAL_BALL or active == C.COLLECTIBLE_DECK_OF_CARDS
                or active == C.COLLECTIBLE_BOOK_OF_SIN) and not fight)
            or (active == C.COLLECTIBLE_SHARP_STRAW and fight and #s.foes > 0)
            or (fight and big and (active == C.COLLECTIBLE_BOOK_OF_BELIAL or active == C.COLLECTIBLE_MOMS_BRA
                or active == C.COLLECTIBLE_HOURGLASS or active == C.COLLECTIBLE_CRACK_THE_SKY
                or active == C.COLLECTIBLE_SPIDER_BUTT or active == C.COLLECTIBLE_BOX_OF_FRIENDS
                or active == C.COLLECTIBLE_HEAD_OF_KRAMPUS or active == C.COLLECTIBLE_TELEPATHY_BOOK
                or active == C.COLLECTIBLE_THE_NAIL or active == C.COLLECTIBLE_MONSTER_MANUAL)) then
            return "item"
        end
    end
    if not cfg.autoPocket then return nil end
    local card = player:GetCard(0)
    if card > 0 then
        if (card == D.CARD_SUN and (missing >= 4 or (missing > 0 and s.build.fragile)))
            or (card == D.CARD_HEARTS_2 and missing >= 2)
            or (card == D.CARD_HOLY and not s.mantle)
            or (card == D.RUNE_PERTHRO and reason == "reroll")
            or (card == D.RUNE_HAGALAZ and reason == "rocks")
            or (card == D.CARD_EMPEROR and reason == "boss")
            or (card == D.CARD_STARS and reason == "treasure")
            or (card == D.CARD_SPADES_2 and (player:GetNumKeys() == 0 or player:GetNumKeys() >= 2))
            or (card == D.CARD_CLUBS_2 and (player:GetNumBombs() == 0 or player:GetNumBombs() >= 2))
            or (card == D.CARD_DIAMONDS_2 and (player:GetNumCoins() >= 8 or s.roomType == RoomType.ROOM_SHOP))
            or (not fight and (card == D.CARD_HIEROPHANT or card == D.RUNE_DAGAZ or card == D.CARD_JUSTICE
                or (card == D.CARD_LOVERS and missing > 0) or (card == D.RUNE_JERA and s.freeLoot >= 3)))
            or (fight and big and (card == D.CARD_EMPRESS or card == D.CARD_DEVIL or card == D.CARD_MAGICIAN
                or card == D.CARD_STRENGTH or card == D.CARD_CHARIOT or card == D.RUNE_ALGIZ
                or card == D.CARD_DEATH or card == D.RUNE_BERKANO)) then return "pocket" end
    else
        local pill = pillEffect(player,player:GetPill(0))
        if pills[pill] then
            if pill == E.PILLEFFECT_FULL_HEALTH and missing < 2 then return nil end
            if (pill == E.PILLEFFECT_IM_DROWSY or pill == E.PILLEFFECT_PERCS) and not (fight and big) then return nil end
            return "pocket"
        end
    end
end
return R
