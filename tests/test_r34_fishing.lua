-- Original test fixtures for the shared fishing pool, hook and display.
local n=0
local function eq(a,b,msg)n=n+1;assert(a==b,(msg or "").." expected "..tostring(b).." got "..tostring(a))end
local function check(x,msg)n=n+1;assert(x,msg or n)end
local f=assert(io.open("main.lua"));local src=f:read("*a");f:close()
local a=assert(src:find("local Search21={}",1,true));local b=assert(src:find("local function swapRodRewards21",a,true))
local Search=assert(load("local passiveBagSlots=function()return {}end\n"..src:sub(a,b-1).."\nreturn Search21"))()
local game={data={pokemon={MAGIKARP={types={"WATER"}},POLIWAG={types={"WATER"}}}},save={party={}}}
local native={{species="MAGIKARP",level=5}}
local hooks,events={},{}
local mod={hooks={wrap=function(_,k,v)hooks[k]=v end},events={on=function(_,k,v)events[k]=v end}}
local enabled=false
Search.install(mod,function()return enabled end);events["game.ready"]({game=game})
local rng,calls,roll=1,0,0
love={math={random=function()roll=roll+1;return rng end}}
local function fish(rod,map,source,pool)
 return hooks["encounter.fishing"](function()calls=calls+1;return source end,rod,map,pool)
end
for _,id in ipairs({"VIRIDIAN_CITY","ROUTE_6","ROUTE_25"})do
 local pool,extra=Search.fishingPool(game,"OLD_ROD",id,native)
 check(extra);eq(#pool,2);eq(#native,1);eq(pool[1],native[1]);eq(pool[2].species,"POLIWAG");eq(pool[2].level,5)
 local rows=Search.model(game,pool,true,false);eq(rows[1].weight,1);eq(rows[2].weight,1)
 rng=1;local before=calls;local r=fish("OLD_ROD",id,native[1],nil);eq(calls,before+1);eq(r.species,"MAGIKARP")
 rng=1000000;r=fish("OLD_ROD",{id=id},native[1],nil);eq(r.species,"POLIWAG");eq(r.level,5)
 local count=roll;eq(fish("OLD_ROD",id,nil,nil),nil);eq(roll,count)
 local again=Search.fishingPool(game,"OLD_ROD",id,pool);eq(#again,2)
 for _,rod in ipairs({"GOOD_ROD","SUPER_ROD"})do local p,e=Search.fishingPool(game,rod,id,native);eq(p,native);eq(e,false)end
end
for _,id in ipairs({"ROUTE_7","ROUTE_24","PALLET_TOWN","OTHER"})do
 local p,e=Search.fishingPool(game,"OLD_ROD",id,native);eq(p,native);eq(e,false)
 local before=roll;eq(fish("OLD_ROD",id,native[1],nil),native[1]);eq(roll,before)
end
-- The same augmented pool participates in Party and Items weights, no extra bite roll.
game.save.party={{species="POLIWAG"}}
local pool=Search.fishingPool(game,"OLD_ROD","ROUTE_6",native);local rows=Search.model(game,pool,true,true)
eq(rows[1].weight,2);eq(rows[2].weight,4)
local recorded
game.cpEditionBridgeV1.items={bagWeights=function(_,w)return {MAGIKARP=0,POLIWAG=w.POLIWAG}end,record=function(x,fish)recorded=x;check(fish)end}
rng=1;enabled=false;local r=fish("OLD_ROD","ROUTE_25",native[1],nil);eq(r.species,"POLIWAG");eq(r,recorded)
game.cpEditionBridgeV1.items.bagWeights=function()return {}end
eq(fish("OLD_ROD","ROUTE_25",native[1],nil),nil);eq(recorded,nil)
game.cpEditionBridgeV1.items=nil;game.data.pokemon.POLIWAG=nil
local p,e=Search.fishingPool(game,"OLD_ROD","ROUTE_25",native);eq(p,native);eq(e,false)
check(src:find("pool,extended=Search21.fishingPool(game,rod,id,pool)",1,true),"Radar uses same pool")
print("PASS: "..n.." R34 Old Rod pool, real hook and passive integration assertions")
