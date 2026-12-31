-- Original synthetic fixtures for possession, activation, map drawing and bag use.
local n=0
local function check(v,msg)n=n+1;assert(v,msg or ("check "..n))end
local function eq(a,b,msg)check(a==b,(msg or "").." expected "..tostring(b).." got "..tostring(a))end
local f=assert(io.open("main.lua","rb"));local src=f:read("*a");f:close()
local a=assert(src:find("local function bagHas",1,true))
local b=assert(src:find("-- R19: reserve",a,true))
local active=assert(load(src:sub(a,b-1).."\nreturn mapItemfinderActive"))()
local function game(inv,order,pc)
 return {save={inventory=inv,bagOrder=order,pcItems=pc or {}},data={items={}}}
end
local function state(g,manual,auto,on,isAuto)
 local x,y=active(g,manual,auto);eq(x,on);eq(y,isAuto)
end
for _,manual in ipairs({true,false}) do
 for _,auto in ipairs({true,false}) do
  state(game({},{"ITEMFINDER"},{ITEMFINDER=1}),manual,auto,false,false)
  state(game({ITEMFINDER=0},{"ITEMFINDER"}),manual,auto,false,false)
 end
end
for slot=1,4 do
 local inv={ITEMFINDER=1,X=1,Y=1,Z=1}
 local order={"X","Y","Z"};table.insert(order,slot,"ITEMFINDER")
 for _,manual in ipairs({true,false}) do
  for _,auto in ipairs({true,false}) do
   local autoOn=auto and slot<=3
   state(game(inv,order),manual,auto,manual or autoOn,autoOn)
  end
 end
end
-- Test actual renderer body: only pending ground item markers, not NPCs,
-- hidden markers or malformed coordinates. Respect both toggle and ownership.
local c=assert(src:find("    local function drawGroundItems()",1,true))
local d=assert(src:find("    local function drawHiddenTargets(",c,true))
local make=assert(load("return function(finderView,value,live,x,y,sx,sy,a,markerOps,inside,color,g)\n"..src:sub(c,d-1).."\nreturn drawGroundItems end"))()
local marks={{kind="item",x=1,y=2},{kind="hidden",x=1,y=2},{kind="item",x=99,y=99},{kind="item",x="bad",y=2},{kind="npc",x=1,y=2}}
for _,view in ipairs({"off","ground","hidden"}) do
 for _,toggle in ipairs({true,false}) do
  local painted=0
  local g={circle=function()end,arc=function() painted=painted+1 end,rectangle=function()end}
  local draw=make(view,function(k)eq(k,"show_items");return toggle end,{markers=marks},0,0,1,1,1,
   {styled=function(_,r,a)return r,a end},function(x,y)return x<10 and y<10 end,function()end,g)
  draw();eq(painted,view=="ground" and toggle and 1 or 0)
 end
end
-- Ordinary positions run only outside the Hidden branch; the two modes
-- share activation, not their markers.
local after=src:sub(d)
check(after:match("if finder then.-drawHiddenTargets%(true%).-return%s+end"))
check(after:match("if not hiddenMode then.-drawGroundItems%(%)"))
check(src:find('if hiddenMode then',1,true))
check(src:find('if base:match("^local_grid") then',1,true))
-- Native Bag use cycles the selected profiles, auto stays active and
-- manual activation still has an OFF state. Native callbacks pass through.
local h=assert(src:find('  mod.hooks:wrap("item.use",function(next,game,battle,id,target,...)\n    if not battle and id=="ITEMFINDER"',1,true))
local j=assert(src:find('  return function(game,k) loadPreference',h,true))
local source=src:sub(h,j-1)
local helpers=assert(src:find("local function mapItemfinderView",1,true))
local run=assert(load([[return function(mod,custom,profile,startProfile,loadPreference,persist,bagHas,bagPassiveHas)
]]..src:sub(helpers,b-1)..source.."\nend"))()
local onUse;local saved=0;local passed=0
local custom={circle_map=false,start_circle_map=true}
local op={};local sp={}
local fake={hooks={wrap=function(_,key,fn)eq(key,"item.use");onUse=fn end}}
run(fake,custom,function()return op end,function()return sp end,function()end,function()saved=saved+1 end,
 function(g,id)return g.owned end,function(g,id)return g.passive end)
local function native(g,b,id,target,extra)passed=passed+1;return "native",extra end
local gg={owned=true,passive=false}
local function use()
 local result,extra=onUse(native,gg,nil,"ITEMFINDER",nil,"forwarded")
 eq(result,"native");eq(extra,"forwarded")
end
-- Manual: both profiles move through OFF -> GROUND -> HIDDEN -> OFF.
use();eq(op.local_itemfinder,true);eq(sp.start_local_itemfinder,true);eq(op.local_itemfinder_view,1);eq(sp.start_local_itemfinder_view,1)
use();eq(op.local_itemfinder,true);eq(sp.start_local_itemfinder,true);eq(op.local_itemfinder_view,2);eq(sp.start_local_itemfinder_view,2)
use();eq(op.local_itemfinder,false);eq(sp.start_local_itemfinder,false)
eq(saved,3)
-- Auto: preserve manual OFF flags, alternate without disabling.
gg.passive=true
op.local_itemfinder_view=0;sp.start_local_itemfinder_view=0
use();eq(op.local_itemfinder_view,2);eq(sp.start_local_itemfinder_view,2);eq(op.local_itemfinder,false);eq(sp.start_local_itemfinder,false)
use();eq(op.local_itemfinder_view,1);eq(sp.start_local_itemfinder_view,1);eq(op.local_itemfinder,false);eq(sp.start_local_itemfinder,false)
-- Moving below slot 3 recovers manual OFF; the next use is GROUND.
gg.passive=false;use();eq(op.local_itemfinder_view,1);eq(op.local_itemfinder,true);eq(sp.start_local_itemfinder,true)
-- Disabled shortcut preserves that profile and falls back to START.
op.local_itemfinder_bag=false
use();eq(op.local_itemfinder_view,1);eq(sp.start_local_itemfinder_view,2);eq(sp.start_local_itemfinder,true)
use();eq(op.local_itemfinder,true);eq(sp.start_local_itemfinder,false)
sp.start_local_itemfinder_bag=false
local before=saved
use();eq(saved,before)
-- Opposite auto settings: primary manual OFF cannot deactivate other auto.
op.local_itemfinder_bag=true;sp.start_local_itemfinder_bag=true
op.local_itemfinder_first=false;gg.passive=true;op.local_itemfinder=true;op.local_itemfinder_view=2
sp.start_local_itemfinder=false;sp.start_local_itemfinder_view=2
use();eq(op.local_itemfinder,false);eq(sp.start_local_itemfinder_view,1);eq(sp.start_local_itemfinder,false)
-- Native behavior passes through unchanged without ownership, in battle,
-- and for unrelated items.
before=saved
gg.owned=false;use();eq(saved,before)
gg.owned=true;eq(onUse(native,gg,true,"ITEMFINDER"),"native");eq(saved,before)
eq(onUse(native,gg,nil,"POTION"),"native");eq(saved,before)
eq(passed,13)
print("PASS: "..n.." Itemfinder assertions (synthetic possession, activation, markers and Bag view cycle)")
