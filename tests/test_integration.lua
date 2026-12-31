-- Synthetic original fixtures, no engine/ROM.
local checks=0
local function check(v,msg) checks=checks+1;assert(v,msg or ("check "..checks)) end
local function eq(a,b,msg) check(a==b,(msg or "").." expected "..tostring(b).." got "..tostring(a)) end
local function close(a,b,msg) check(math.abs(a-b)<1e-7,(msg or "").." expected "..b.." got "..a) end
local function src(path) local f=assert(io.open(path));local s=f:read("*a");f:close();return s end
local exp=src("exp/main.lua")
local search=assert(load("local passiveBagSlots=function(g) return g.save.bagOrder end\n"..exp:match("(local Search21={}.-)\nlocal function swapRodRewards21").."\nreturn Search21"))()
local function env()
 local h,e={},{}
 local function mk()
  local store,opts={},{};
  local reg={get=function() end,each=function() return function() end end,register=function() end,patch=function() end}
  return {hooks={wrap=function(_,n,f) h[n]=h[n] or {};table.insert(h[n],f) end},
    events={on=function(_,n,f) e[n]=e[n] or {};table.insert(e[n],f) end},
    content={items=reg,item_effects=reg,text_pointers=reg},
    options={define=function(_,rows) opts.rows=rows end,get=function(_,k) return opts[k] end},
    save={get=function(_,k,d) if store[k]==nil then return d end;return store[k] end,set=function(_,k,v) store[k]=v end},
    log={info=function()end,warn=function()end},exports={},opts=opts,store=store}
 end
 local function emit(n,v) for _,fn in ipairs(e[n] or {}) do fn(v) end end
 local function run(n,native,...)
  local function call(i,...)
   local args={...};local count=select("#",...)
   if not h[n] or not h[n][i] then return native(...) end
   return h[n][i](function(...) if select("#",...)==0 then return call(i+1,table.unpack(args,1,count)) end;return call(i+1,...) end,...)
  end
  return call(1,...)
 end
 return mk,emit,run,h
end
package.loaded["src.inventory.Bag"]={rows=function(save)
 local rows={};for _,id in ipairs(save.bagOrder) do if (save.inventory[id] or 0)>0 then rows[#rows+1]={id=id} end end;return rows
end}
love={math={random=function() return 1 end}}
local mons={A={types={"FIRE"},evolutions={{item="FIRE_STONE",species="C"}}},B={types={"WATER"},evolutions={}},C={types={"FIRE"},evolutions={}}}
local raw={rate=25,buckets={51,102,256},slots={{species="A",level=2},{species="A",level=4},{species="B",level=3}}}
local fish={{species="A",level=5},{species="B",level=6}}
local function game()
 return {data={items={},pokemon=mons},save={inventory={},party={},bagOrder={},pokedex={owned={}}}}
end
local function bag(g,...)
 g.save.bagOrder={...};g.save.inventory={};for _,id in ipairs(g.save.bagOrder) do g.save.inventory[id]=1 end
end
local function aggregate(rows)
 local w={};for _,r in ipairs(rows) do w[r.species]=(w[r.species] or 0)+r.weight end;return w
end
for _,reverse in ipairs({false,true}) do
 local g=game();local mk,emit,run,h=env()
 local im,em,bm=mk(),mk(),mk()
 local enabled=true
 local function pref() return enabled end
 if reverse then search.install(em,pref);assert(loadfile("items/main.lua"))()(im)
 else assert(loadfile("items/main.lua"))()(im);search.install(em,pref) end
 assert(loadfile("battle/main.lua"))()(bm)
 emit("game.ready",{game=g})
 check(g.cpEditionBridgeV1.exploration)
 local items,battle=g.cpEditionBridgeV1.items,g.cpEditionBridgeV1.battle
 check(items and battle)
 eq(#items.rows(),6);eq(#battle.rows(),10)
 eq(battle.get("preset"),"competitive");check(battle.set("preset","balanced"));eq(bm.exports.rules().badges,"half")
 check(battle.set("preset","custom"));check(battle.set("custom_rematch","off"));eq(bm.exports.rules().rematch,false)
 check(not battle.set("preset","invalid"));eq(battle.get("preset"),"custom")
 bm.opts.preset="classic";eq(battle.get("preset"),"classic")
 bag(g,"FIRE_STONE");g.save.party={{species="A",hp=10}}
 local rows,changed=search.model(g,raw,false,true);check(changed)
 local w=aggregate(rows);close(w.A,102*4*3);close(w.B,154)
 -- Conditional level distribution is unchanged.
 close(rows[1].weight,rows[2].weight)
 enabled=false;w=aggregate(search.model(g,raw,false,false));close(w.A,102*3);close(w.B,154)
 check(items.set("bag_encounters","off"));w=aggregate(search.model(g,raw,false,false));close(w.A,102);close(w.B,154)
 enabled=true;w=aggregate(search.model(g,raw,false,true));close(w.A,102*4);close(w.B,154)
 check(items.set("bag_encounters","on"));check(not items.set("INVALID","off"))
 -- Native generation is invoked only once; only one reroll consumes RNG.
 local n,r=0,0
 local ctx={rng=function() r=r+1;return 1 end}
 local function native() n=n+1;return {species="B",level=3} end
 local selected=run("encounter.roll",native,raw,ctx)
 eq(n,1);eq(r,1);eq(selected.species,"A");eq(selected.level,2)
 -- No duplicate encounter.table transform callback.
 eq(h["encounter.table"],nil)
 -- Native absence remains absence, including fishing.
 eq(run("encounter.roll",function() return nil end,raw,ctx),nil)
 -- Max Repel blocks owned species; zero total means no battle, even fishing.
 enabled=false;bag(g,"MAX_REPEL","POKE_FLUTE");g.save.pokedex.owned.A=true
 rows=search.model(g,raw,false,false);w=aggregate(rows);eq(w.A,0);eq(w.B,154)
 local sig=search.signature(g,pref);g.save.pokedex.owned.B=true
 check(sig~=search.signature(g,pref));w=aggregate(search.model(g,raw,false,false));eq(w.A,0);eq(w.B,0)
 eq(run("encounter.roll",native,raw,ctx),nil)
 eq(run("encounter.fishing",function()return {species="A",level=5} end,"OLD_ROD","MAP",nil),nil)
 eq(run("encounter.fishing",function()return {species="A",level=5} end,"GOOD_ROD","MAP",fish),nil)
 -- Other bag effects still work when Party affinity is off.
 bag(g,"RARE_CANDY");w=aggregate(search.model(g,raw,false,false));eq(w.A,154);eq(w.B,102)
 bag(g,"POKE_FLUTE");g.save.pokedex.owned.B=nil;w=aggregate(search.model(g,raw,false,false));eq(w.A,204);eq(w.B,154)
 -- Unowned species and non-evolution stone targets remain neutral.
 bag(g,"FIRE_STONE");w=aggregate(search.model(g,{rate=10,buckets={128,256},slots={{species="A",level=2},{species="C",level=2}}},false,false));eq(w.A,384);eq(w.C,128)
 -- Repeated leaders retain the R25 bonus with no bag modifiers.
 bag(g);enabled=true;g.save.party={{species="A"},{species="A"}}
 w=aggregate(search.model(g,raw,false,true));close(w.A/(w.A+w.B),.9)
 -- Terrain selection uses shared live player state or explicit native context.
 local d={grass=raw,water={rate=10,buckets={256},slots={{species="B",level=3}}}}
 eq(search.raw(d,{terrain="water"},{species="B",level=3},g),d.water)
 g.overworld={player={surfing=false}};eq(search.raw(d,{}, {species="B",level=3},g),d.grass)
 g.overworld.player.surfing=true;eq(search.raw(d,{}, {species="B",level=3},g),d.water)
end
-- Items standalone; no Exploration needed for passive effects.
do
 local g=game();local mk,emit,run=env();local im=mk();assert(loadfile("items/main.lua"))()(im);emit("game.ready",{game=g})
 bag(g,"MAX_REPEL");g.save.pokedex.owned={A=true,B=true}
 eq(run("encounter.roll",function() return {species="B",level=3} end,raw,{}),nil)
 eq(run("encounter.fishing",function() return {species="A",level=5} end,"OLD_ROD","MAP",nil),nil)
end
-- Exploration standalone retains prior R25 affinity/stone behavior.
do
 local g=game();g.save.party={{species="A"}};bag(g,"FIRE_STONE")
 local w=aggregate(search.model(g,raw,false,true));eq(w.A,816);eq(w.B,154)
 w=aggregate(search.model(g,raw,false,false));eq(w.A,102);eq(w.B,154)
end
-- Exercise Radar's real aggregation and display helpers; retain zero rows.
do
 local subset=exp:match("(  local function addLevel.-)\n  local staticSpots")
 local queried=exp:match("(  local function searchedRows.-)\n  local function read")
 local rate=exp:match("(  local function rateText.-)\n  local function tint")
 local f=assert(load("local Search21,pref=...\n"..subset.."\n"..queried.."\n"..rate.."\nreturn searchedRows,rateText"))
 local sr,rt=f(search,function() return false end)
 local g=game();local mk,emit=env();local im=mk();assert(loadfile("items/main.lua"))()(im);emit("game.ready",{game=g})
 bag(g,"MAX_REPEL");g.save.pokedex.owned={A=true,B=true}
 local rows,total,baseTotal=sr(g,raw,false)
 eq(total,0);eq(baseTotal,256);eq(#rows,2);eq(rows[1].weight,0);eq(rows[2].weight,0)
 eq(rt(g,rows[1],{search=true,total=total,baseTotal=baseTotal},false),"39.8>0.0%")
end
print("PASS: "..checks.." integration assertions; simulated native hooks, both load orders, standalone, menus' providers and Radar")
