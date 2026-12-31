-- R31: exercise the actual three entrypoints, hooks and market registry.
-- Original synthetic fixtures only. Run beside exp, items and battle dirs.
local n=0
local function eq(a,b,msg) n=n+1;assert(a==b,debug.traceback((msg or "").." expected "..tostring(b).." got "..tostring(a),2)) end
local function check(a,msg) n=n+1;assert(a,msg or ("check "..n)) end
local function copy(t) local r={} for k,v in pairs(t or {}) do r[k]=v end return r end
local f=assert(io.open("items/main.lua"));local itemSource=f:read("*a");f:close()
local a=assert(itemSource:find("local SHOPS=",1,true));local b=assert(itemSource:find("local function safeRequire",a,true))
local shops,celadon=assert(load(itemSource:sub(a,b-1).."\nreturn SHOPS,CELADON"))()
local function registry(records)
 local r={records=records or {},patches=0,overrides=0}
 function r:get(k)return self.records[k] end
 function r:each() return pairs(self.records) end
 function r:patch(k,fields) self.patches=self.patches+1;local t=copy(self.records[k]);for x,v in pairs(fields)do t[x]=v end;self.records[k]=t end
 function r:register(k,v) self.records[k]=v end
 function r:override(k,v) self.overrides=self.overrides+1;self.records[k]=v end
 return r
end
local function fixture(reverseHooks)
 local hooks,events,mods={},{},{}
 local inv={BICYCLE=1,ITEMFINDER=1,X=1,Y=1,Z=1}
 local pressed,mode,available,allow={}, "ok",true,true
 local actionCount,nativeCount=0,0
 local stack={states={}}
 function stack:top()return self.states[#self.states]end
 function stack:push(s) self.states[#self.states+1]=s end
 function stack:pop()local s=table.remove(self.states);if s and s.exit then s:exit() end;return s end
 local defs,bindings,expected={},{},{}
 local unrelated={custom=true};local original={mart={"JUNK","JUNK","ESCAPE_ROPE"},meta="kept"}
 for id in pairs(inv)do defs[id]={id=id}end
 defs.JUNK={};defs.ESCAPE_ROPE={}
 for map,stock in pairs(shops)do
  bindings[map]={CLERK=original,OTHER=unrelated};expected[map]={CLERK=stock}
  for _,id in ipairs(stock)do defs[id]={id=id}end
 end
 for map,clerks in pairs(celadon) do
  bindings[map]={OTHER=unrelated};expected[map]=clerks
  for key,stock in pairs(clerks)do
   bindings[map][key]=original
   for _,id in ipairs(stock)do defs[id]={id=id}end
  end
 end
 bindings.Extra={CLERK={mart={"JUNK","ESCAPE_ROPE","JUNK"},meta="kept"},OTHER=unrelated}
 expected.Extra={CLERK={"JUNK"}}
 -- R32: simulate a pre-existing oversized stock, not just duplicates.
 local overflow={"ESCAPE_ROPE"};local capped={}
 for i=1,12 do
  local id="TEST_STOCK_"..i;defs[id]={id=id};overflow[#overflow+1]=id
  if i<=10 then capped[#capped+1]=id end
 end
 overflow[#overflow+1]=overflow[2]
 bindings.Oversized={CLERK={mart=overflow,meta="kept"},OTHER=unrelated}
 expected.Oversized={CLERK=capped}
 local content={items=registry(defs),item_effects=registry(),text_pointers=registry(bindings),map_scripts=registry()}
 local ow={map={id="ROUTE_12",def={tileset="OVERWORLD"}},player={},runner={isRunning=function()return false end}}
 local g={overworld=ow,stack=stack,data={items=defs,pokemon={SNORLAX={}},field={}},
   save={inventory=inv,bagOrder={"BICYCLE","ITEMFINDER","X","Y","Z"},party={},flags={},pokedex={owned={}}},
   input={wasPressed=function(_,k)return pressed[k] or false end}}
 function ow:npcAtCell() return {def={text="TEXT_ROUTE12_SNORLAX"}} end
 function ow:bikeAllowed(id) eq(id,self.map.id);if allow=="throw" then error("fixture") end;return allow end
 stack:push(ow)
 local world={current=function()return {mapId=ow.map.id,x=1,y=1,facing="up"}end,
  availableFieldActions=function() if available=="throw" then error("fixture") end;return available and {{id="bicycle"}} or {} end,
  useFieldAction=function(_,id) eq(id,"bicycle");actionCount=actionCount+1;if mode=="throw" then error("fixture") end;if mode=="refuse" then return false end;g.save.onBike=not g.save.onBike;return true end}
 local function mod(key)
  local o,s={},{}
  local m={content=content,world=world,exports={},opts=o,
   options={define=function()end,get=function(_,k)return o[k]end},
   save={get=function(_,k,d)if s[k]==nil then return d end;return s[k]end,set=function(_,k,v)s[k]=v end},
   hooks={wrap=function(_,k,fn)hooks[k]=hooks[k] or {};table.insert(hooks[k],fn)end},
   events={on=function(_,k,fn)events[k]=events[k] or {};table.insert(events[k],fn)end},
   supports=function()return true end,
   log={warn=function()end,info=function()end},
   ui={TextBox={new=function(_,msg)return {msg=msg}end}}}
  mods[key]=m;return m
 end
 local function emit(k,ev)for _,fn in ipairs(events[k] or {})do fn(ev)end end
 local function run(k,native,...)
  local function call(i,...)
   local args={...};local count=select("#",...)
   local list=hooks[k] or {};local fn=list[reverseHooks and (#list-i+1) or i]
   if not fn then return native(...)end
   return fn(function(...)if select("#",...)==0 then return call(i+1,table.unpack(args,1,count))end;return call(i+1,...)end,...)
  end
  return call(1,...)
 end
 local function nativeStep()
  nativeCount=nativeCount+1
  local t=stack:top();if t.update then t:update()end
 end
 local function step(keys,held)
  pressed=keys or {select=true};local before=nativeCount
  if held then g.input.state=held;g.input.pressed=pressed;g.input.isDown=function(self,k)return self.state[k] or false end end
  run("input.step",nativeStep,g,0)
  eq(nativeCount,before+1,"native input once")
  pressed={}
 end
 local function verifyMarkets()
  eq(content.text_pointers.patches,0,"no mart patch")
  local count=0;for _ in pairs(expected)do count=count+1 end
  eq(content.text_pointers.overrides,count,"exactly one full override per changed map")
  for map,clerks in pairs(expected)do
   local t=content.text_pointers:get(map);eq(t.OTHER,unrelated)
   for key,stock in pairs(clerks)do
    eq(t[key].meta,"kept")
    local actual=t[key].mart;eq(#actual,#stock);check(#actual<=10)
    local seen={};for i,id in ipairs(actual)do eq(id,stock[i]);check(not seen[id] and id~="ESCAPE_ROPE");seen[id]=true end
   end
  end
  eq(#original.mart,3);eq(original.mart[1],"JUNK");eq(original.mart[3],"ESCAPE_ROPE")
 end
 return g,ow,stack,mods,mod,emit,run,step,verifyMarkets,function()return actionCount end,
  function(v)mode=v end,function(v)available=v end,function(v)allow=v end
end
package.loaded["src.inventory.Bag"]={rows=function(s)
 local out={};for _,id in ipairs(s.bagOrder)do if (s.inventory[id] or 0)>0 then out[#out+1]={id=id}end end;return out
end}
love={graphics={},math={random=function()return 1 end}}
for _,reverseHooks in ipairs({false,true})do
for _,order in ipairs({{"items","exp","battle"},{"items","battle","exp"},{"exp","items","battle"},{"exp","battle","items"},{"battle","items","exp"},{"battle","exp","items"}})do
 local g,ow,stack,mods,mod,emit,run,step,verifyMarkets,count,setMode,setAvailable,setAllow=fixture(reverseHooks)
 for _,id in ipairs(order)do assert(loadfile(id.."/main.lua"))()(mod(id))end
 emit("game.ready",{game=g});verifyMarkets()
 check(g.cpEditionBridgeV1.exploration);eq(#g.cpEditionBridgeV1.items.rows(),6);eq(#g.cpEditionBridgeV1.battle.rows(),10)
 local function bike(n,b)eq(count(),n);eq(g.save.onBike,b);eq(stack:top(),ow)end
 local function inspect(n)
  eq(count(),n);local t=stack:top();check(t~=ow and t.spec and t.spec.species=="SNORLAX","inspector fallback")
  step({b=true});eq(stack:top(),ow)
 end
 -- All three physical slots independently work, and a press never opens the event.
 for i=1,3 do
  g.save.bagOrder={"ITEMFINDER","X","Y","Z"};table.insert(g.save.bagOrder,i,"BICYCLE")
  step();bike((i-1)*2+1,true);step();bike(i*2,false)
 end
 g.save.bagOrder={"ITEMFINDER","X","Y","BICYCLE","Z"};step();inspect(6)
 -- Old START shortcut still works from slot 4+, and A is native.
 local start={startCloses=true,screenId="StartMenu",game=g,index=1,items={{label="ITEM"}}}
 stack:push(start);step();bike(7,true);stack:push(start);step();bike(8,false)
 g.save.bagOrder={"BICYCLE","ITEMFINDER","X","Y","Z"}
 for _,ts in ipairs({"HOUSE","GYM","CAVERN","GATE","INTERIOR","UNKNOWN"}) do ow.map.def.tileset=ts;step();inspect(8)end
 ow.map.def.tileset="OVERWORLD"
 setAllow(false);step();inspect(8);setAllow("throw");step();inspect(8);setAllow(true)
 setAvailable(false);step();inspect(8);setAvailable("throw");step();inspect(8);setAvailable(true)
 ow.player.surfing=true;step();inspect(8);ow.player.surfing=false
 g.save.forcedBike=true;step();inspect(8);g.save.forcedBike=false
 mods.exp.opts.shortcut_bike=false;step();inspect(8);mods.exp.opts.shortcut_bike=true
 g.save.inventory.BICYCLE=0;step();inspect(8);g.save.inventory.BICYCLE=1
 -- Split physical rows and stale entries retain slot semantics.
 g.save.bagOrder={"X","X","Y","BICYCLE"};step();inspect(8)
 g.save.bagOrder={"MISSING","X","BADGE_1","BICYCLE","ITEMFINDER"};step();bike(9,true);step();bike(10,false)
 -- Late refusal still claims the SELECT; no duplicate action/inspector.
 setMode("refuse");step();bike(11,false);setMode("throw");step();bike(12,false);setMode("ok")
 step({});bike(12,false)
 local function nativeItem(g,b,id,target,list,move,extra)return "native",id,extra end
 local function use(b,id,want)
  local x,y,z=run("item.use",nativeItem,g,b,id,nil,nil,nil,"forwarded")
  eq(x,want);if want then eq(y,id);eq(z,"forwarded")end
 end
 use(nil,"ITEMFINDER","native")
 use(nil,"BICYCLE","native")
 use({kind="wild"},"POTION","native")
 use({kind="wild"},"X_SPEED","native")
 use({kind="trainer"},"POTION",nil);check(stack:top().msg:find("BLOCKED"));stack:pop()
 check(g.cpEditionBridgeV1.battle.set("preset","balanced"));use({kind="trainer"},"POTION","native")
 use({kind="trainer"},"X_SPEED",nil);check(stack:top().msg:find("BLOCKED"));stack:pop()
 eq(g.save.inventory.BICYCLE,1);eq(g.save.inventory.ITEMFINDER,1);eq(stack:top(),ow)
 verifyMarkets()
 -- R34 full-entrypoint held SELECT: both hook nesting orders, all mods.
 local nav=mods.exp.save:get("navigationSettings")
 check(type(nav)=="table")
 nav.registered_up="BICYCLE"
 local nativeSeen=false
 ow.update=function() if g.input:isDown("up") or g.input:wasPressed("up") or g.input:wasPressed("select") then nativeSeen=true end end
 step({select=true},{select=true});bike(12,false);check(not nativeSeen)
 step({},{});bike(13,true);check(not nativeSeen)
 step({select=true},{select=true});step({},{});bike(14,false);check(not nativeSeen)
 step({select=true,up=true},{select=true,up=true});bike(14,false);check(not nativeSeen)
 step({},{});bike(15,true);check(not nativeSeen)
 step({select=true,up=true},{select=true,up=true});step({},{});bike(16,false)
 step({select=true,down=true},{select=true,down=true});step({},{});bike(16,false) -- unassigned chord never triggers single SELECT
 step({up=true},{up=true});check(nativeSeen)
end
end
print("PASS: "..n.." R31 cross-edition assertions; six load orders, both hook nestings, real entrypoints, stocks, SELECT and item-use")
