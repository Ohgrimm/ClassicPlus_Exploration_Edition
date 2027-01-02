local f=assert(io.open(arg[1] or "cpfix9/Exploration/main.lua"));local src=f:read("*a");f:close()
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
local c=grab("local Field22={}","  -- Keep native engine input")
local F,opened=assert(load(prefix..c.."\nend\nreturn Field22,opened"))()
local game={save={flags={EVENT_GOT_POKEDEX=true,EVENT_GOT_TOWN_MAP=true},inventory={POTION=2,BICYCLE=1},party={{species="TEST"}}},data={items={POTION={name="POTION"},BICYCLE={name="BICYCLE"}}},overworld={map={id="ROUTE_1",def={tileset="OVERWORLD"}},player={}},input={state={}},stack={}}
function game.stack:top()return game.overworld end
local prefs={}
local function pref(_,k)return prefs[k] or "" end
local mod={world={availableFieldActions=function()return {{id="bicycle"}} end,useFieldAction=function(_,id)opened[#opened+1]=id end},ui={push=function(_,id)opened[#opened+1]=id end},log={warn=function(_,_,err)error(err)end}}
local nextCount=0
local function next()nextCount=nextCount+1 end
eq(#F.registerable(game,true),12);eq(#F.registerable(game,false),3)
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
game.input.state.select=true;edge("leftshoulder","pressed");edge("leftshoulder","released");eq(style[1],false);eq(game.cpMapShoulderClaimed,true)
edge("rightshoulder","pressed");edge("rightshoulder","released");eq(style[2],true)
game.input.state.select=false;local native=nextCount;edge("leftshoulder","pressed");edge("leftshoulder","released");eq(nextCount,native+2)
game.input.padAction=function(_,button)if button=="leftshoulder" or button=="triggerleft" then return "speedDown" elseif button=="rightshoulder" or button=="triggerright" then return "speedUp" end end
native=nextCount;edge("leftshoulder","pressed");edge("leftshoulder","released");edge("rightshoulder","pressed");edge("rightshoulder","released");eq(nextCount,native)
zoomOn=false;prefs.registered_r2="";native=nextCount;axis("triggerright",1);axis("triggerright",0);eq(nextCount,native);zoomOn=true
game.input.padAction=function()return nil end;edge("leftshoulder","pressed");edge("leftshoulder","released");eq(nextCount,native+2)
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
