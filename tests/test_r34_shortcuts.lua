-- Original synthetic input state and native API fixtures. No game data/assets.
local n=0
local function check(v,msg)n=n+1;assert(v,msg or tostring(n))end
local function eq(a,b,msg)check(a==b,(msg or "").." expected "..tostring(b).." got "..tostring(a))end
local f=assert(io.open("main.lua"));local src=f:read("*a");f:close()
local a=assert(src:find("local Field22={}",1,true));local b=assert(src:find("local function navigation",a,true))
local Field=assert(load([[
local function bagHas(g,id)return (g.save.inventory[id] or 0)>0 end
local function normLabel(s)return tostring(s):upper() end
]]..src:sub(a,b-1).."\nreturn Field22"))()
local input={}
function input:isDown(k)return self.state[k] or self.aliasHeld[k] or false end
function input:wasPressed(k)return self.pressed[k] or false end
function input:softResetHeld()return self.state.a and self.state.b and self.state.start and self.state.select and not (self.state.up or self.state.down or self.state.left or self.state.right)end
local keys={"up","down","left","right","a","b","start","select"}
local slots={up="BICYCLE",down="OLD_ROD",left="ITEMFINDER",right="ESCAPE_ROPE",a="POTION",b="SUPER_ROD"}
local mod={world={},log={warn=function(_,_,err)error(err)end}}
local game={input=input,save={inventory={}},data={items={}},overworld={map={id="TEST"},player={}}}
local ow=game.overworld
local stack={states={ow}};game.stack=stack
function stack:top()return self.states[#self.states]end
function stack:push(x)self.states[#self.states+1]=x end
function stack:pop()table.remove(self.states)end
for _,id in pairs(slots)do game.save.inventory[id]=1;game.data.items[id]={name=id}end
game.data.items.BADGE={badge=true};game.save.inventory.BADGE=1
local available=true;local invoked={}
function mod.world:availableFieldActions()return available and {{id="bicycle"},{id="fish",rods={{id="OLD_ROD"},{id="SUPER_ROD"}}}} or {}end
function mod.world:useFieldAction(id,opts)invoked[#invoked+1]={id=id,rod=opts and opts.rod};return true end
package.loaded["src.ui.BagMenu"]={new=function()return {items={{value="OTHER"},{value="POTION"},{value="ITEMFINDER"},{value="ESCAPE_ROPE"},{cancel=true}}}end}
local pref=function(_,k)return slots[k:match("^registered_(.*)$")] or nil end
local controller=Field.selectController(mod,pref)
local counts,raw={},{}
local function step(state,pressed,alias)
 input.state=state or {};input.pressed=pressed or {};input.aliasHeld=alias or {}
 local down,edge=input.isDown,input.wasPressed
 local result=controller(function(g)
  counts={};raw={}
  for _,k in ipairs(keys)do
   counts[k]=input:isDown(k) or input:wasPressed(k)
   raw[k]=input.state[k] or input.pressed[k] or input.aliasHeld[k]
  end
 end,game,0)
 eq(input.isDown,down);eq(input.wasPressed,edge)
 for _,k in ipairs(keys)do eq(input.state[k],(state or {})[k]);eq(input.pressed[k],(pressed or {})[k]);eq(input.aliasHeld[k],(alias or {})[k])end
 return result
end
local function masked()for _,k in ipairs(keys)do check(not counts[k],"unmasked "..k);check(not raw[k],"raw unmasked "..k)end end
local rows=Field.registerable(game);eq(#rows,7);eq(rows[1].id,false)
-- Single tap is delayed to release; no native SELECT event.
eq(step({select=true},{select=true}),"suppress");masked();eq(step({select=true}),"suppress");masked();eq(step(),"tap");masked()
-- All six independent registered controls, no native movement/interactions.
for _,k in ipairs({"up","down","left","right","a","b"})do
 local before=#invoked
 eq(step({select=true},{select=true}),"suppress");masked()
 eq(step({select=true,[k]=true},{[k]=true}),"suppress");masked()
 eq(step({select=true,[k]=true}),"suppress");masked()
 eq(step({[k]=true}),"suppress");masked()
 eq(step(),"suppress");masked()
 if k=="up" then eq(#invoked,before+1);eq(invoked[#invoked].id,"bicycle")
 elseif k=="down" or k=="b" then eq(#invoked,before+1);eq(invoked[#invoked].id,"fish");eq(invoked[#invoked].rod,slots[k])
 else eq(stack:top().items[stack:top().index].value,slots[k]);stack:pop() end
 eq(stack:top(),ow)
end
-- Press SELECT while already walking: no accidental newly registered Up.
eq(step({up=true},{up=true}),"native");check(counts.up)
eq(step({select=true,up=true},{select=true}),"suppress");masked()
eq(step({up=true}),"suppress");check(counts.up)
eq(step(),"native")
-- Finishes current step while held; no action until idle at release.
ow.player.moving=true;eq(step({select=true},{select=true}),"suppress");masked()
eq(step({select=true,up=true},{up=true}),"suppress");masked();ow.player.moving=false
local before=#invoked;eq(step(),"suppress");eq(#invoked,before+1)
-- Unassigned, removed, unavailable, multi-key and context change do nothing.
slots.a=nil
before=#invoked;eq(step({select=true,a=true},{select=true,a=true}),"suppress");eq(step(),"suppress");eq(#invoked,before)
game.save.inventory.BICYCLE=nil;eq(step({select=true,up=true},{select=true,up=true}),"suppress");eq(step(),"suppress");eq(#invoked,before)
game.save.inventory.BICYCLE=1;available=false;eq(step({select=true,up=true},{select=true,up=true}),"suppress");eq(step(),"suppress");eq(#invoked,before);available=true
eq(step({select=true,up=true,down=true},{select=true,up=true,down=true}),"suppress");eq(step(),"suppress");eq(#invoked,before)
eq(step({select=true,up=true},{select=true,up=true}),"suppress");ow.map={id="OTHER"};eq(step(),"suppress");eq(#invoked,before)
-- Native menus, ordinary START and four-key reset remain unmasked.
stack:push({isMenu=true});eq(step({select=true},{select=true}),"native");check(counts.select);stack:pop()
eq(step({select=true,start=true},{select=true,start=true}),"suppress");check(counts.start);eq(step(),"native")
eq(step({select=true,start=true,a=true,b=true},{select=true,start=true,a=true,b=true}),"suppress");for _,k in ipairs({"select","start","a","b"})do check(counts[k])end
-- Alias input masks held directions as well; native physical data restored.
eq(step({select=true},{select=true},{left=true}),"suppress");masked();eq(step(),"suppress")
-- Errors restore native input methods and physical state.
input.state={select=true};input.pressed={select=true};input.aliasHeld={}
local ok=pcall(controller,function()error("native failure")end,game,0);check(not ok);check(input:isDown("select"));check(input:wasPressed("select"))
-- The real engine's hook is BEFORE the physical poll and world/menu update.
-- Reproduce that exact ordering, including raw physical reset and promotion.
local real={state={},pressed={},aliasHeld={},pressQueue={}}
function real:isDown(k)return self.state[k] or self.aliasHeld[k] or false end
function real:wasPressed(k)return self.pressed[k] or false end
function real:softResetHeld()return self.state.select and self.state.a and self.state.b and self.state.start and not self.state.up end
local rawDown,rawPressed=real.isDown,real.wasPressed
function real:step()self.pressed={};for _,k in ipairs(self.pressQueue)do self.pressed[k]=true end;self.pressQueue={}end
local rawStep=real.step
game.input=real;local nativeController=Field.selectController(mod,pref)
local function tick(state,queue)
 real.state=state or {};real.pressQueue=queue or {}
 local res=nativeController(function()end,game,0)
 real:step()
 return res
end
before=#invoked
eq(tick({select=true},{"select"}),"native");check(not real:isDown("select"));check(not real:wasPressed("select"));check(real.state.select)
eq(tick({select=true,up=true},{"up"}),"suppress");check(not real:isDown("up"));check(not real:wasPressed("up"));check(real.state.up)
eq(tick({up=true}),"suppress");check(not real:isDown("up"))
eq(tick(),"suppress");eq(#invoked,before+1);eq(invoked[#invoked].id,"bicycle")
eq(tick({up=true},{"up"}),"suppress");check(real:isDown("up"));check(real:wasPressed("up"));eq(real.isDown,rawDown);eq(real.wasPressed,rawPressed)
eq(tick({select=true},{"select"}),"native");check(not real:isDown("select"))
eq(tick(),"suppress");eq(tick(),"tap")
eq(tick({select=true,start=true,a=true,b=true},{"select","start","a","b"}),"native");check(real:softResetHeld());check(not real:isDown("a"));check(real.state.a);check(real.state.select)
-- Native Bag USE callback (select row then select USE), never TOSS.
local used,tossed=0,0
package.loaded["src.core.Strings"]=function(k)return k end
package.loaded["src.ui.BagMenu"]={new=function(g)
 local list={items={{value="ITEMFINDER"},{value="POTION"},{cancel=true}}}
 list.onChoose=function(row)
  g.stack:push({items={{label="USE",onSelect=function()used=used+1;eq(row.value,"ITEMFINDER")end},{label="TOSS",onSelect=function()tossed=tossed+1 end}}})
 end
 return list
end}
tick();eq(real.step,rawStep);eq(real.isDown,rawDown);tick({select=true,left=true},{"select","left"});tick();eq(used,1);eq(tossed,0);check(stack:top().items~=nil);stack:pop()
-- Disable between steps: native one-shot cleanup restores unmasked methods.
tick({select=true},{"select"});check(not real:isDown("select"))
real.state={up=true};real.pressQueue={"up"};real:step();eq(real.step,rawStep);eq(real.isDown,rawDown);eq(real.wasPressed,rawPressed);check(real:isDown("up"));check(real:wasPressed("up"))
print("PASS: "..n.." R34 registered items, SELECT arbitration and native state assertions")
