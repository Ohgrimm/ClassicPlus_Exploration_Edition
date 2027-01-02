local f=assert(io.open(arg[1] or "main.lua"));local src=f:read("*a");f:close()
local function grab(a,b)local i=assert(src:find(a,1,true));local j=assert(src:find(b,i+#a,true));return src:sub(i,j-1)end
local n=0;local function eq(a,b)n=n+1;assert(a==b,"check "..n..": "..tostring(a).." ~= "..tostring(b))end
local prefix=[[
local function bagHas(game,id)return (game.save.inventory[id] or 0)>0 end
local function cpLabel(s)return s end
local function normLabel(s)return s end
local function hasTownMap(g)return g.save.flags.EVENT_GOT_TOWN_MAP end
local dexUnlocked={}
local opened={}
local function dexOpen(g,_,p)opened[#opened+1]=p or "DEXNAV" end
local function openTownMap(g)opened[#opened+1]="MAP"end
]]
local c=grab("local Field22={}","  local function face(game,ow)")
local F,opened=assert(load(prefix..c.."\nend\nreturn Field22,opened"))()
local game={save={flags={EVENT_GOT_POKEDEX=true,EVENT_GOT_TOWN_MAP=true},inventory={POTION=2,BICYCLE=1},party={{species="TEST"}}},data={items={POTION={name="POTION"},BICYCLE={name="BICYCLE"}}},overworld={map={id="ROUTE_1",def={tileset="OVERWORLD"}},player={}},input={state={}},stack={}}
function game.stack:top()return game.overworld end
local prefs={}
local function pref(_,k)return prefs[k] or "" end
local mod={world={availableFieldActions=function()return {{id="bicycle"}} end,useFieldAction=function(_,id)opened[#opened+1]=id end},ui={push=function(_,id)opened[#opened+1]=id end},log={warn=function(_,_,err)error(err)end}}
local nextCount=0
local function next()nextCount=nextCount+1 end
eq(#F.registerable(game,true),13);eq(#F.registerable(game,false),3)
local raw=F.rawController(mod,pref)
local joy={}
local function edge(button,phase)raw(next,game,{button=button,phase=phase,joystick=joy})end
for _,row in ipairs({{"@MENU_DEXNAV","root"},{"@MENU_DEX","PokedexMenu"},{"@MENU_MAP","MAP"},{"@MENU_PARTY","PartyMenu"},{"@MENU_BAG","BagMenu"},{"@MENU_PC","pc"},{"BICYCLE","bicycle"}}) do
 prefs.registered_x=row[1];local ct=#opened;edge("x","pressed");eq(#opened,ct);edge("x","released");eq(opened[#opened],row[2])
end
prefs.registered_x="@MENU_PC";game.save.safari={};local ct=#opened;edge("x","pressed");edge("x","released");eq(#opened,ct);game.save.safari=nil
game.overworld.map.id="SILPH_CO_1F";eq(F.context(game),"dungeon")
prefs.registered_dungeon_x="@MENU_BAG";eq(F.registered(mod,pref,game,"x"),"@MENU_BAG")
game.overworld.map.id="ROUTE_1";prefs.registered_x="@MENU_DEX";game.save.flags.EVENT_GOT_POKEDEX=nil;ct=#opened;edge("x","pressed");edge("x","released");eq(#opened,ct);game.save.flags.EVENT_GOT_POKEDEX=true
-- The triggers and shoulders dispatch only owned, eligible actions.
local zoom,style={},{};local zoomOn=true
F.mapZoom=function(g,b,probe)if not zoomOn then return false end;if not probe then zoom[#zoom+1]=b end;return true end
F.mapStyle=function(g,dragon)style[#style+1]=dragon;return true end
game.input.triggerAxis=function(_,axis,v)return axis,v>0.5 and "pressed" or "released"end
local function axis(b,v)raw(next,game,{axis=b,phase="axis",value=v,joystick=joy})end
axis("triggerleft",1);axis("triggerleft",0);eq(zoom[1],"triggerleft")
prefs.registered_r2="@MENU_BAG";axis("triggerright",1);eq(#zoom,2);axis("triggerright",0);eq(#zoom,2);zoomOn=false;axis("triggerright",1);axis("triggerright",0);eq(#zoom,2);eq(opened[#opened],"BagMenu");zoomOn=true;edge("l2","pressed");eq(#zoom,3);edge("l2","released");eq(#zoom,3)

-- Bare shoulders change style; held SELECT is exclusive, with execution
-- deferred until both physical controls have been released.
local styleOn=true
F.mapStyle=function(g,dragon)if not styleOn then return false end;style[#style+1]=dragon;return true end
local input=game.input;input.pressed={};input.aliasHeld={}
function input:isDown(k)return not not self.state[k] end
function input:wasPressed(k)return not not self.pressed[k] end
local poll=F.selectController(mod,pref)
local function tick()local result=poll(function()end,game,0);input.pressed={};return result end
local function hold()input.state.select=true;input.pressed.select=true;eq(tick(),"suppress")end
local function unhold()input.state.select=false;input.aliasHeld.select=nil;return tick()end
local function bare(b)edge(b,"pressed");edge(b,"released")end
local native=nextCount;bare("leftshoulder");eq(style[#style],false);bare("rightshoulder");eq(style[#style],true);eq(nextCount,native);eq(tick(),"native")
local sc,zc=#style,#zoom
prefs.registered_select_l1="BICYCLE";prefs.registered_select_r1="@MENU_BAG";prefs.registered_select_l2="@MENU_DEX";prefs.registered_select_r2="@MENU_MAP"
for _,v in ipairs({{"leftshoulder","bicycle"},{"rightshoulder","BagMenu"},{"triggerleft","PokedexMenu"},{"triggerright","MAP"}}) do
  local count=#opened
  hold();edge(v[1],"pressed");eq(#opened,count);tick()
  edge(v[1],"released");eq(#opened,count);eq(tick(),"suppress")
  eq(unhold(),"suppress");eq(#opened,count+1);eq(opened[#opened],v[2]);eq(#zoom,zc);eq(#style,sc)
  eq(tick(),"native");eq(#opened,count+1)
  -- Opposite release order.
  count=#opened;hold();edge(v[1],"pressed");tick();eq(unhold(),"suppress");eq(#opened,count)
  edge(v[1],"released");eq(tick(),"suppress");eq(#opened,count+1);eq(opened[#opened],v[2]);eq(#zoom,zc);eq(#style,sc)
end
-- Logical SELECT + START is a registered shortcut; START alone remains native.
prefs.registered_start="@MENU_BAG"
local countBefore=#opened
hold();input.state.start=true;input.pressed.start=true;eq(tick(),"suppress");eq(#opened,countBefore)
input.state.start=false;eq(tick(),"suppress");eq(#opened,countBefore)
eq(unhold(),"suppress");eq(#opened,countBefore+1);eq(opened[#opened],"BagMenu")
countBefore=#opened;hold();input.state.start=true;input.pressed.start=true;tick()
eq(unhold(),"suppress");eq(#opened,countBefore);input.state.start=false;eq(tick(),"suppress");eq(#opened,countBefore+1)
input.state.start=true;input.pressed.start=true;eq(tick(),"native");input.state.start=false;eq(tick(),"native")
prefs.registered_start="";countBefore=#opened;hold();input.state.start=true;input.pressed.start=true;tick();input.state.start=false;tick();eq(unhold(),"suppress");eq(#opened,countBefore)
-- Real triggers use axis hysteresis. Partial values and held repeats do not
-- fire twice; the native axis method is called only through the owning path.
local edges={};local axisCalls=0
function input:triggerAxis(b,v)axisCalls=axisCalls+1;local old=edges[b];if not old and v>=.6 then edges[b]=true;return b,"pressed" elseif old and v<=.4 then edges[b]=nil;return b,"released" end;return b,nil end
for _,v in ipairs({{"triggerleft","PokedexMenu"},{"triggerright","MAP"}})do
  local count=#opened;hold();axis(v[1],.2);axis(v[1],.9);axis(v[1],.9);tick();eq(#opened,count);axis(v[1],0);tick();eq(#opened,count);unhold();eq(#opened,count+1);eq(opened[#opened],v[2]);eq(#zoom,zc)
end
-- SELECT-only tap is preserved and unassigned modified buttons never map,
-- zoom, open the inspector, or activate a legacy bare trigger registration.
hold();eq(unhold(),"tap")
local count=#opened;prefs.registered_select_l2="";hold();axis("triggerleft",1);axis("triggerleft",0);eq(unhold(),"suppress");eq(#opened,count);eq(#zoom,zc)
prefs.registered_select_l2="@MENU_DEX";prefs.registered_select_l1="NOT_OWNED";hold();bare("leftshoulder");eq(unhold(),"suppress");eq(#opened,count);eq(#style,sc)
prefs.registered_select_l1="BICYCLE";game.overworld.map.id="ROCK_TUNNEL";game.overworld.map.def.tileset="CAVERN"
prefs.registered_cave_select_l1="@MENU_BAG";hold();bare("leftshoulder");unhold();eq(opened[#opened],"BagMenu")
prefs.registered_cave_select_l1="@NONE";count=#opened;hold();bare("leftshoulder");unhold();eq(#opened,count)
prefs.registered_cave_select_l1="";hold();bare("leftshoulder");unhold();eq(opened[#opened],"bicycle")
-- Owned non-transport items enter the actual native BagMenu USE flow.
-- Its mocked native callback records the item, and TOSS must never run.
local originalTop=game.stack.top
game.stack.states={game.overworld}
function game.stack:top()return self.states[#self.states] end
function game.stack:push(o)table.insert(self.states,o)end
function game.stack:pop()return table.remove(self.states)end
game.save.inventory.ITEMFINDER=1;game.data.items.ITEMFINDER={name="ITEMFINDER"}
package.preload["src.core.Strings"]=function()return function(k)return k end end
package.preload["src.ui.BagMenu"]=function()return {new=function(g)
 local id="ITEMFINDER"
 local list={items={{value=id}}}
 list.onChoose=function(row)g.stack:push({items={{label="USE",onSelect=function()opened[#opened+1]=row.value;g.stack:pop()end},{label="TOSS",onSelect=function()error("TOSS invoked")end}}})end
 return list
end}end
game.overworld.map.id="ROUTE_1";game.overworld.map.def.tileset="OVERWORLD"
prefs.registered_select_l1="ITEMFINDER";count=#opened;hold();bare("leftshoulder");eq(unhold(),"suppress");eq(#opened,count+1);eq(opened[#opened],"ITEMFINDER");eq(game.save.inventory.ITEMFINDER,1);eq(game.stack:top(),game.overworld)
game.save.inventory.ITEMFINDER=nil;count=#opened;hold();bare("leftshoulder");unhold();eq(#opened,count)
game.stack.top=originalTop;game.stack.states=nil;prefs.registered_select_l1="BICYCLE"
-- Map/context change, busy world, changed registration, multiple keys.
game.overworld.map.id="ROUTE_1";game.overworld.map.def.tileset="OVERWORLD"
count=#opened;hold();edge("leftshoulder","pressed");game.overworld.map={id="ROUTE_2",def={tileset="OVERWORLD"}};edge("leftshoulder","released");unhold();eq(#opened,count)
hold();game.overworld.player.moving=true;bare("leftshoulder");game.overworld.player.moving=false;unhold();eq(#opened,count)
hold();edge("leftshoulder","pressed");prefs.registered_select_l1="@MENU_BAG";edge("leftshoulder","released");unhold();eq(#opened,count);prefs.registered_select_l1="BICYCLE"
hold();edge("leftshoulder","pressed");edge("rightshoulder","pressed");edge("leftshoulder","released");edge("rightshoulder","released");unhold();eq(#opened,count)
-- Disabled map style falls through for a non-speed remap; native speed is
-- always suppressed, even outside the field and regardless of SELECT.
styleOn=false;game.input.padAction=function(_,b)if b=="leftshoulder" or b=="triggerleft" then return "speedDown" elseif b=="rightshoulder" or b=="triggerright" then return "speedUp" end end
native=nextCount;bare("leftshoulder");bare("rightshoulder");eq(nextCount,native);eq(#style,sc)
zoomOn=false;prefs.registered_r2="";native=nextCount;axis("triggerright",1);axis("triggerright",0);eq(nextCount,native);zoomOn=true
local oldTop=game.stack.top;function game.stack:top()return {screenId="BattleMenu"} end
input.state.select=true;native=nextCount;axis("triggerleft",1);axis("triggerleft",0);eq(nextCount,native);bare("leftshoulder");eq(nextCount,native);eq(#opened,count);input.state.select=false;game.stack.top=oldTop
game.input.padAction=function()return nil end;native=nextCount;bare("leftshoulder");eq(nextCount,native+2);styleOn=true
-- Use the native-poll wrapper as well: raw events occur before input.step,
-- and input predicates are masked only for the corresponding logic tick.
input.pressQueue={};local pendingPress={}
function input:step()self.pressed=pendingPress;pendingPress={} end
local nativePoll=F.selectController(mod,pref)
local function ntick()return nativePoll(function(g)g.input:step()end,game,0)end
local function nselect(on)
 input.state.select=on
 if on then pendingPress.select=true end
end
local beforeNative=#opened
nselect(true);edge("leftshoulder","pressed");ntick()
eq(input:isDown("select"),false);eq(#opened,beforeNative)
edge("leftshoulder","released");ntick();eq(#opened,beforeNative)
nselect(false);ntick();eq(#opened,beforeNative+1);eq(opened[#opened],"bicycle")
eq(ntick(),"suppress");eq(ntick(),"native")
beforeNative=#opened;nselect(true);axis("triggerright",1);ntick();nselect(false);ntick();eq(#opened,beforeNative)
axis("triggerright",0);ntick();eq(#opened,beforeNative+1);eq(opened[#opened],"MAP");eq(ntick(),"suppress");eq(ntick(),"native")
-- A menu visited and closed while the button is down must invalidate the
-- pending action, even if the final world/context matches the initial one.
beforeNative=#opened;nselect(true);edge("leftshoulder","pressed");ntick()
local tempTop=game.stack.top;function game.stack:top()return {screenId="BagMenu"}end;ntick()
game.stack.top=tempTop;edge("leftshoulder","released");nselect(false);ntick();eq(#opened,beforeNative)
ntick();ntick()
input.step=nil;input.pressQueue=nil
-- Actual registration rows: default and every field context have four new
-- slots. Battle retains its original four directions, no shoulder slots.
local menuCode=grab("  extraPages.registereditems={}","  for _,p in ipairs({\"local\",\"world\"}) do")
local pages=assert(load("local extraPages={};extraPages.fieldshortcuts={}\n"..menuCode.."\nreturn extraPages"))()
for _,ctx in ipairs({"overworld","cave","surf","forest","dungeon"})do
  local page=pages["reg_"..ctx];eq(#page,15)
  local found={};for _,r in ipairs(page)do found[r[1]]=r[2] end
  eq(found["SELECT + START"],"registered_"..(ctx=="overworld" and "" or ctx.."_").."start")
  for _,b in ipairs({"l1","r1","l2","r2"})do eq(found["SELECT + "..b:upper()],"registered_"..(ctx=="overworld" and "" or ctx.."_").."select_"..b) end
end
eq(#pages.reg_trainerbattle,4);eq(#pages.reg_wildbattle,4)
print("PASS field menu registrations / pad arbitration: "..n.." assertions")
local base=n
local z=grab("  Field22.mapZoom=function(game,button,probe)","  return function(game,k) loadPreference(game)")
local c=assert(load([[
local Field22={};local custom={start_preview_mode=1};local values={trigger_zoom=true,shoulder_style=true,zoom_tiles=24,zoom_indoor=12,start_preview=true,start_zoom_tiles=24,start_zoom_indoor=12};local mode=3;local dexUnlocked=setmetatable({},{__index=function()return true end});local previewLocal=false;local function mapItemfinderActive()return false end
local function loadPreference()end
local function value(k)return values[k]end
local function opt(k)return values[k]end
local function put(k,v)values[k]=v end
local function clamp(n,l,h)return math.max(l,math.min(n,h))end
local function hasTownMap()return true end
local function persist()end
]]..z.."\nreturn Field22,values,custom"))()
local Z,vals,custom=assert(load([[
local Field22={};local custom={start_preview_mode=1};local values={trigger_zoom=true,shoulder_style=true,zoom_tiles=24,zoom_indoor=12,start_preview=true,start_zoom_tiles=24,start_zoom_indoor=12};local mode=3;local dexUnlocked=setmetatable({},{__index=function()return true end});local previewLocal=false;local function mapItemfinderActive()return false end
local function loadPreference()end
local function value(k)return values[k]end
local function opt(k)return values[k]end
local function put(k,v)values[k]=v end
local function clamp(n,l,h)return math.max(l,math.min(n,h))end
local function hasTownMap()return true end
local function persist()end
]]..z.."\nreturn Field22,values,custom"))()
Z.mapZoom(game,"triggerleft",true);eq(vals.zoom_tiles,24);Z.mapZoom(game,"triggerleft",false);eq(vals.zoom_tiles,26);eq(vals.zoom_mode,0);eq(vals.local_size_auto,false)
Z.mapZoom(game,"triggerright",false);eq(vals.zoom_tiles,24)
for i=1,50 do Z.mapZoom(game,"triggerright",false) end;eq(vals.zoom_tiles,8)
game.overworld.map.id="SILPH_CO";Z.mapZoom(game,"triggerleft",false);eq(vals.zoom_indoor,14)
Z.mapStyle(game,false);eq(custom.circle_map,false);Z.mapStyle(game,true);eq(custom.circle_map,true)
local oldTop=game.stack.top;function game.stack:top()return {startCloses=true,items={}}end;game.overworld.map.id="ROUTE_1";eq(Z.mapZoom(game,"triggerright",false),true);eq(vals.start_zoom_tiles,22);eq(vals.start_zoom_mode,0);eq(vals.start_local_size_auto,false);eq(vals.zoom_tiles,8);game.stack.top=oldTop
vals.trigger_zoom=false;eq(Z.mapZoom(game,"triggerleft",true),false)
print("PASS zoom and map styles: "..(n-base).." assertions")
-- Extract actual navigation branch, not a rewritten state machine.
local code=grab('      if self.mode=="current" then\n        local n=#mon.moves','      if self.mode=="result" then if i:wasPressed("a")')
local press;local mon={moves={{id="TACKLE"},{id="GROWL"}}};local state={mode="current",slot=1,index=1}
local check=assert(load("return function(self,i,mon,game,initial)\n"..code.."\nend"))()
local fake={wasPressed=function(_,k)return k==press end};local stack={pop=function()error("unexpected pop")end}
local function tap(k)press=k;check(state,fake,mon,{stack=stack},"current")end
tap("right");eq(state.mode,"catalog");tap("left");eq(state.mode,"current");tap("left");eq(state.mode,"catalog");tap("right");eq(state.mode,"current");tap("down");eq(state.slot,2)
print("PASS MOVESET bidirectionality: 5 assertions")
print("PASS TOTAL "..n.." assertions")
