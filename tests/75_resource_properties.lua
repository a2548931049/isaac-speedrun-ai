-- Independently enumerate every feasible bundle in small synthetic shops.
-- The first requested purchase must be part of a best affordable bundle.
local Resources=include("speedrun_ai.resources")
local Items=include("speedrun_ai.items")
local K=PickupVariant
local rng=123764
local function nextInt(n)
    rng=(rng*48271)%2147483647
    return rng%n
end
local function validFirst(list,budget,result)
    local best,valid=0,result==nil
    for mask=1,(1<<#list)-1 do
        local price,utility,can,found,groups=0,0,true,false,{}
        for i,o in ipairs(list) do
            if mask & (1<<(i-1))~=0 then
                local p=o.pick
                if p.group~=0 and groups[p.group] then can=false break end
                groups[p.group]=true
                price=price+p.price
                -- Integer hundredths avoid rounding ties.
                utility=utility+135*o.score-1400-125*p.price
                if result==o then found=true end
            end
        end
        if can and price<=budget and utility>=best then
            if utility>best then best,valid=utility,found else valid=valid or found end
        end
    end
    return valid
end
local verified=0
for n=1,120 do
    local list,coins={},nextInt(31)
    for j=1,2+nextInt(6) do
        local p={variant=K.PICKUP_COLLECTIBLE,key="slot"..j,group=nextInt(4),price=1+nextInt(15)}
        list[j]={pick=p,score=35+nextInt(66)}
    end
    local first=Resources.shopping(list,coins,{stage=3,build={fragile=false}})
    assert(validFirst(list,coins,first),"Budget mismatch in synthetic shop "..n)
    verified=verified+1
end
check("120 small shop plans agree with exhaustive enumeration",verified==120)

-- Never count an empty container as current health in a trade.
local p=fakePlayer()
local cfg={allowDevilDeals=true}
local D=PickupPrice
for _,price in ipairs({
    {D.PRICE_ONE_HEART,2,0},{D.PRICE_TWO_HEARTS,4,0},
    {D.PRICE_ONE_SOUL_HEART,0,2},{D.PRICE_TWO_SOUL_HEARTS,0,4},
    {D.PRICE_THREE_SOULHEARTS,0,6},{D.PRICE_ONE_HEART_AND_TWO_SOULHEARTS,2,4},
    {D.PRICE_ONE_HEART_AND_ONE_SOUL_HEART,2,2},
}) do
    local accepted,tested=0,0
    for capacity=0,24,2 do
        for red=0,capacity do for soul=0,24-capacity do
            tested=tested+1
            p.maxRed,p.red,p.soul=capacity,red,soul
            local threshold=Items.price(price[1],p,{fragile=red+soul<=2},cfg)
            if threshold then
                accepted=accepted+1
                assert(capacity>=price[2] and soul>=price[3],"Unaffordable trade")
                local loss=math.max(0,price[2]-(capacity-red))+price[3]
                assert(red+soul-loss>=5,"Insufficient post-trade reserve")
            end
        end end
    end
    check("Safety reserve across all health splits for price "..price[1],
        tested==1469 and accepted>0 and accepted<tested)
end
