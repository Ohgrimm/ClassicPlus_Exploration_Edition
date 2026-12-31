-- Original synthetic tests. Uses the exact R35 block, not a second implementation.
local n=0
local function eq(a,b,m)n=n+1;assert(a==b,(m or n)..": "..tostring(a).." ~= "..tostring(b))end
local function check(a,m)n=n+1;assert(a,m or n)end
local f=assert(io.open("main.lua"));local src=f:read("*a");f:close()
local a=assert(src:find("local R35=(function()",1,true));local b=assert(src:find("for map,spec in pairs(R35.addedNPCs)",a,true))
local prefix=[[local function isYellowGame(g)return g.save.version=="yellow"end
local function nativeItemOwned(s,id)return (s.inventory[id] or 0)>0 or (s.pcItems[id] or 0)>0 end
]]
local M=assert(load(prefix..src:sub(a,b-1).."\nreturn R35"))()
local prices={EEVEE=2500,SNORLAX=5000,LAPRAS=5000,CHANSEY=5000,KANGASKHAN=5000,TAUROS=7500,DRATINI=7500,PORYGON=9999,ABRA=500,
 HITMONLEE=5000,HITMONCHAN=5000,BULBASAUR=3500,CHARMANDER=3500,SQUIRTLE=3500,EXEGGCUTE=2500,RHYHORN=2500,SCYTHER=5500,PINSIR=5500,
 MR_MIME=3500,JYNX=5000,FARFETCHD=2500,LICKITUNG=2500,SANDSHREW=1000,VULPIX=1000,MEOWTH=1000,BELLSPROUT=1000,MAGMAR=5000,
 EKANS=1000,ODDISH=1000,MANKEY=1000,GROWLITHE=1000,ELECTABUZZ=5000,WEEDLE=500,KOFFING=1000,RAICHU=3000}
local items={MOON_STONE=50,LINK_CORD=100,SAFARI_BALL=150,BOTTLE_CAP=200,RARE_CANDY=1000,HELIX_FOSSIL=2500,DOME_FOSSIL=2500,OLD_AMBER=5000,GOLD_BOTTLE_CAP=5000}
local tms={TM_MEGA_PUNCH=6000,TM_RAZOR_WIND=3000,TM_SWORDS_DANCE=20000,TM_WHIRLWIND=2000,TM_MEGA_KICK=10000,TM_TAKE_DOWN=6000,TM_DOUBLE_EDGE=12000,TM_SUBMISSION=10000,TM_REFLECT=15000,TM_DRAGON_RAGE=15000,TM_HYPER_BEAM=40000,TM_SUBSTITUTE=25000}
local pairExpected={red={[1]="EKANS:SANDSHREW",[2]="ABRA:MR_MIME",[4]="GROWLITHE:VULPIX",[5]="FEAROW:FARFETCHD",[6]="SLOWBRO:LICKITUNG",[7]="POLIWHIRL:JYNX",[8]="ELECTABUZZ:MAGMAR",[9]="SCYTHER:PINSIR",[10]="MANKEY:MEOWTH",[11]="ODDISH:BELLSPROUT"},blue={[1]="SANDSHREW:EKANS",[2]="ABRA:MR_MIME",[4]="VULPIX:GROWLITHE",[5]="FEAROW:FARFETCHD",[6]="SLOWBRO:LICKITUNG",[7]="POLIWHIRL:JYNX",[8]="MAGMAR:ELECTABUZZ",[9]="PINSIR:SCYTHER",[10]="MEOWTH:MANKEY",[11]="BELLSPROUT:ODDISH"},yellow={[1]="SANDSHREW:EKANS",[2]="CLEFAIRY:MR_MIME",[4]="MUK:KANGASKHAN",[6]="MANKEY:MEOWTH",[8]="ELECTRODE:ELECTABUZZ",[9]="GROWLITHE:MAGMAR",[10]="CATERPIE:WEEDLE",[11]="TANGELA:KOFFING",[12]="DROWZEE:JYNX",[13]="ELECTRODE:RAICHU"}}
local function fixture(v)
 local d={pokemon={},items={},field={trades={}},sprites={SPRITE_YOUNGSTER={},SPRITE_GAMBLER={},SPRITE_HIKER={},SPRITE_CLERK={}}}
 for k in pairs(prices)do d.pokemon[k]={name=k}end
 for k in pairs(items)do d.items[k]={name=k}end
 for k in pairs(tms)do d.items[k]={name=k,price=0,keyItem=true}end
 for _,pairList in pairs(pairExpected)do for _,pair in pairs(pairList)do for k in pair:gmatch("[^:]+")do d.pokemon[k]={name=k}end end end
 for i=1,10 do d.field.trades[i]={give="ABRA",get="ABRA",nickname="OLD",dialogset=2}end
 -- Exact, unchanged trade preserves nickname, dialogue, flags.
 if v~="yellow" then d.field.trades[2]={give="ABRA",get="MR_MIME",nickname="MILES",dialogset=1} end
 return {data=d,save={version=v,flags={EVENT_TRADED_ABRA_FOR_MR_MIME=true},inventory={COIN_CASE=1},pcItems={},money=100000,coins=9999}}
end
for _,v in ipairs({"red","blue","yellow"})do
 local g=fixture(v);eq(M.version(g),v);M.patchTrades(g)
 local flags=g.save.flags;eq(flags.EVENT_TRADED_ABRA_FOR_MR_MIME,true)
 for idx,p in pairs(pairExpected[v])do local r=g.data.field.trades[idx];eq(r.give..":"..r.get,p,v.." slot "..idx);if idx~=2 or v=="yellow" then eq(r.nickname,r.get)end end
 if v~="yellow" then eq(g.data.field.trades[2].nickname,"MILES");eq(g.data.field.trades[12],nil);eq(g.data.field.trades[13],nil) else eq(g.data.field.trades[5].get,"ABRA");eq(g.data.field.trades[7].get,"ABRA")end
 local identity=g.data.field.trades[11];M.patchTrades(g);eq(g.data.field.trades[11],identity)
 local before={};for w=1,2 do for _,p in ipairs(M.catalog(g,w))do check(not before[p.species]);before[p.species]=true;eq(p.cost,prices[p.species]);eq(p.champion,false)end end
 local count=0;for _ in pairs(before)do count=count+1 end;eq(count,v=="yellow" and 9 or 8)
 for _,sp in ipairs({"SCYTHER","PINSIR","EXEGGCUTE","RHYHORN","MR_MIME","JYNX","FARFETCHD","LICKITUNG","HITMONLEE","BULBASAUR","CHARMANDER","SQUIRTLE"})do eq(before[sp],nil)end
 g.save.flags.EVENT_BEAT_CHAMPION_RIVAL_THIS_RUN=true;check(not M.champion(g));g.save.flags.EVENT_BEAT_CHAMPION_RIVAL=true;check(M.champion(g))
 local after={};count=0
 for w=1,2 do for _,p in ipairs(M.catalog(g,w))do check(not after[p.species],"duplicate "..p.species);after[p.species]=true;count=count+1;eq(p.cost,prices[p.species]);eq(p.champion,not before[p.species]);if p.species=="BULBASAUR"or p.species=="CHARMANDER"or p.species=="SQUIRTLE" then eq(p.level,5)end end end
 eq(count,v=="yellow" and 29 or 26)
 for _,sp in ipairs({"SCYTHER","PINSIR","EXEGGCUTE","RHYHORN","MR_MIME","JYNX","FARFETCHD","LICKITUNG","HITMONLEE","HITMONCHAN","BULBASAUR","CHARMANDER","SQUIRTLE"})do check(after[sp],sp) end
 for _,pair in pairs(pairExpected[v])do local to=pair:match(":(.+)$");if to~="ABRA" then check(after[to] or to=="POLIWHIRL",to) end end
 eq(#M.catalog(g,3),9);for _,p in ipairs(M.catalog(g,3))do eq(p.cost,items[p.item])end
 for w=1,2 do local ps=M.tmCatalog(g,w);eq(#ps,w==1 and 9 or 3);for _,p in ipairs(ps)do eq(p.cost,tms[p.item]);eq(g.data.items[p.item].price,0)end end
 g.data.items.LINK_CORD=nil;eq(#M.catalog(g,3),8)
end
-- Exercise live script handlers with native-shaped stubs.
local g=fixture("red");local regs,hooks,events={},{},{}
local stack={states={}};function stack:top()return self.states[#self.states]end;function stack:push(t)self.states[#self.states+1]=t end;function stack:pop()local t=table.remove(self.states);if t and t.exit then t:exit()end;return t end
local pressed={};g.input={wasPressed=function(_,k)return pressed[k] end};g.stack=stack
local ow={map={id="GAME_CORNER_PRIZE_ROOM"},runner={}};g.overworld=ow;stack:push(ow)
local done=0;local grantOK=true;local lastRows;local bagFull=false
function ow.runner:run(rows,opts)
 lastRows=rows; if rows[1][1]=="give_pokemon" then if grantOK then for _,r in ipairs(rows)do if r[1]=="take_coins"then g.save.coins=g.save.coins-r[2] elseif r[1]=="set_flag"then g.save.flags[r[2]]=true end end end end;opts.onDone()
end
package.preload["src.render.TextBox"]=function()return {new=function(_,msg,cb,opts)return {msg=msg,cb=cb,opts=opts}end}end
package.preload["src.inventory.Bag"]=function()return {add=function(save,id,q)if bagFull then return false end;save.inventory[id]=(save.inventory[id] or 0)+q;return true end}end
local mod={content={map_scripts={register=function(_,id,t)regs[id]=t end}},events={on=function(_,k,f)events[k]=f end},hooks={wrap=function(_,k,f)hooks[k]=f end},world={}}
M.install(mod,function()return 0 end)
local function open(w,tm)
 local k=tm and (w==1 and "TEXT_CELADONMART2F_CLERK2" or "CP_R35_TM_VENDOR_2") or "TEXT_GAMECORNERPRIZEROOM_PRIZE_VENDOR_"..w
 regs[tm and "CELADON_MART_2F" or "GAME_CORNER_PRIZE_ROOM"].talk[k](g,ow,nil,function()done=done+1 end)
 return stack:top()
end
local function press(k)pressed={[k]=true};stack:top():update();pressed={}end
local function choose(yes)local top=stack:pop();check(top.opts and top.opts.choice);top.opts.choice(yes)end
local function finish()local top=stack:pop();check(top.cb);top.cb()end
local s=open(2);eq(#s.prizes,5);eq(s.index,1);press("right");eq(s.index,4);press("left");eq(s.index,1);press("select");eq(s.index,1);press("a");check(ow.prizeWindow);eq(g.save.coins,9999);choose(false);eq(g.save.coins,9999);eq(ow.prizeWindow,nil);eq(stack:top(),ow)
s=open(2);press("a");grantOK=false;choose(true);eq(g.save.coins,9999);eq(g.save.flags[M.prizeFlag("CHANSEY")],nil);eq(ow.prizeWindow,nil)
s=open(2);press("a");grantOK=true;choose(true);eq(g.save.coins,4999);eq(g.save.flags[M.prizeFlag("CHANSEY")],true);eq(lastRows[1][2],"CHANSEY");eq(ow.prizeWindow,nil)
g.save.flags.EVENT_BEAT_CHAMPION_RIVAL=true;s=open(2);check(#s.prizes>12);press("right");eq(s.index,4);press("right");eq(s.index,7);press("left");eq(s.index,4);press("b");eq(stack:top(),ow)
s=open(3);eq(#s.prizes,9);press("a");bagFull=true;choose(true);eq(g.save.coins,4999);finish();eq(g.save.inventory.MOON_STONE,nil)
s=open(3);press("a");bagFull=false;choose(true);finish();eq(g.save.coins,4949);eq(g.save.inventory.MOON_STONE,1)
s=open(1,true);eq(#s.prizes,9);press("a");choose(true);finish();eq(g.save.money,94000);eq(g.save.inventory.TM_MEGA_PUNCH,1);eq(g.data.items.TM_MEGA_PUNCH.price,0)
s=open(1,true);press("a");choose(true);finish();eq(g.save.money,94000);eq(g.save.inventory.TM_MEGA_PUNCH,1)
g.save.pcItems.TM_DRAGON_RAGE=1;s=open(2,true);press("a");choose(true);finish();eq(g.save.money,94000);eq(g.save.inventory.TM_DRAGON_RAGE,nil)
-- Low balance, a lost unlock, repeated fossils, and stable key-item values.
local cash=g.save.money;g.save.money=100;s=open(2,true);press("down");press("a");choose(true);finish();eq(g.save.money,100);eq(g.save.inventory.TM_HYPER_BEAM,nil);g.save.money=cash
local coins=g.save.coins;g.save.coins=0;s=open(2);press("a");choose(true);finish();eq(g.save.coins,0);g.save.coins=coins
-- Enter champion catalog, select a champion row, then lose the flag before confirm.
s=open(2);for i=1,5 do press("down")end;check(s.prizes[s.index].prize.champion);press("a");g.save.flags.EVENT_BEAT_CHAMPION_RIVAL=nil;choose(true);finish();eq(g.save.coins,coins);g.save.flags.EVENT_BEAT_CHAMPION_RIVAL=true
-- Two independent fossil purchases are handed to the native Bag.
g.save.coins=9999;for i=1,2 do s=open(3);for j=1,5 do press("down")end;eq(s.prizes[s.index].prize.item,"HELIX_FOSSIL");press("a");choose(true);finish()end;eq(g.save.inventory.HELIX_FOSSIL,2);eq(g.save.coins,4999)
g.save.inventory.COIN_CASE=nil;s=open(1);check(s.msg:find("COIN CASE"));finish();eq(stack:top(),ow)
-- Shape-only collision tests on original synthetic grids, no game maps.
local map={id="ROUTE_24",widthCells=10,heightCells=10,def={objects={{x=4,y=4}},warps={{x=2,y=2}},signs={{x=7,y=7}}}}
function map:isWalkableCell(x,y)return x>=1 and y>=1 and x<=8 and y<=8 end
function map:isGrassCell(x,y)return x==1 and y~=1 end
local player={cellX=5,cellY=5};local x,y=M.safeCell({map=map,player=player});check(x and y);check(not (x==4 and y==4));check(not (x==5 and y==5));check(not (math.abs(x-2)<=1 and math.abs(y-2)<=1));check(not map:isGrassCell(x,y));check(x>0 and x<9 and y>0 and y<9)
-- A single-width route has no safe interior blocking cell.
local corridor={widthCells=10,heightCells=10,def={objects={},warps={},signs={}},isWalkableCell=function(_,x,y)return y==5 end}
eq(M.safeCell({map=corridor,player={cellX=0,cellY=5}}),nil)
-- Actual spawn hook keeps the object and restores collision on repeat calls.
ow.map=map;ow.player=player;g.save.inventory.COIN_CASE=1;local spawns,collision=0,0
function mod.world:spawnNpc(id,obj)spawns=spawns+1;obj.index=99;obj.runtime=true;table.insert(map.def.objects,obj);return id.."_obj_99"end
function mod.world:npc(id,npc)return {setPassable=function(_,p)eq(p,false);collision=collision+1 end}end
hooks["input.step"](function()end,g,0);eq(spawns,1);hooks["input.step"](function()end,g,0);eq(spawns,1);eq(collision,2);eq(map.def.objects[#map.def.objects].text,"CP_R35_TRADE_ROUTE24")
regs.ROUTE_24.talk.CP_R35_TRADE_ROUTE24(g,ow,{},function()end);eq(lastRows[2][1],"trade");eq(lastRows[2][2],11);eq(lastRows[2][3],"mod:cp_r35_trade_route24")
print("PASS: "..n.." R35 catalog, approved prices, trade slots, unlocks, payment, paging, ownership and collision assertions")
