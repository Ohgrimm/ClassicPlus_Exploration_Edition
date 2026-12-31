-- R33: execute the real menus and Start-menu hooks with original stubs.
-- debug.getupvalue is used only in this external test to inspect visible rows.
local n=0
local function check(v,msg)n=n+1;assert(v,msg or tostring(n))end
local function eq(a,b,msg)check(a==b,(msg or "").." expected "..tostring(b).." got "..tostring(a))end
local hooks,events,store,opts={},{},{},{}
local reg={get=function()end,each=function()return function()end end,register=function()end,patch=function()end}
local mod={hooks={wrap=function(_,k,f)hooks[k]=hooks[k]or{};table.insert(hooks[k],f)end},
 events={on=function(_,k,f)events[k]=events[k]or{};table.insert(events[k],f)end},
 content={items=reg,item_effects=reg,text_pointers=reg,map_scripts=reg},
 options={define=function(_,v)opts.schema=v end,get=function(_,k)return opts[k]end},
 save={get=function(_,k,d)if store[k]==nil then return d end;return store[k]end,set=function(_,k,v)store[k]=v end},
 log={warn=function()end,info=function()end},exports={},world={current=function()return nil end},
 ui={push=function()end},supports=function()return true end}
local stack={states={}}
function stack:push(s)self.states[#self.states+1]=s end
function stack:top()return self.states[#self.states]end
function stack:pop()local s=table.remove(self.states);if s and s.exit then s:exit()end;return s end
local key
local ow={map={id="TEST",def={tileset="OVERWORLD"}},player={},runner={isRunning=function()return false end}}
local game={save={player={name="TEST"},flags={},inventory={TOWN_MAP=1},bagOrder={"TOWN_MAP"},pokedex={owned={}},party={}},
 overworld=ow,stack=stack,data={items={},pokemon={},field={}},input={wasPressed=function(_,k)return key==k end}}
stack:push(ow)
love={graphics={},math={random=function()return 1 end}}
assert(loadfile("main.lua"))()(mod)
local function run(h,base,...)
 local list=hooks[h]or{}
 local function call(i,...)
  local args={...};local count=select("#",...)
  if not list[i]then return base(...)end
  return list[i](function(...)if select("#",...)==0 then return call(i+1,table.unpack(args,1,count))end;return call(i+1,...)end,...)
 end
 return call(1,...)
end
local function rows()
 return run("ui.start_menu.items",function(_,v)return v end,game,{{label="POKEDEX",onSelect=function()end},{label="ITEM",onSelect=function()end}})
end
local function tap(k)key=k;stack:top():update(0);key=nil end
local function upvalue(fn,name)
 for i=1,100 do local k,v=debug.getupvalue(fn,i);if not k then break end;if k==name then return v end end
 error("missing upvalue "..name)
end
local function menuRows(page)
 local state=stack:top()
 return upvalue(state.update,"visibleRows")(page or state.page)
end
local function findRow(page,k)
 for i,r in ipairs(menuRows(page))do if r[2]==k then return i end end
end
local function choose(k)
 local state=stack:top();state.index=assert(findRow(state.page,k),"row absent "..k);tap("a")
end
local function openSettings()
 local r=rows();eq(r[1].label,"DEXNAV");r[1].onSelect()
 eq(stack:top().page,"root");tap("up");tap("a");eq(stack:top().page,"mods")
 tap("a");eq(stack:top().page,"main")
end
openSettings()
eq(store.navigationSettings.dexnav_enabled,true)
eq(game.save.flags.CLASSIC_PLUS_DEXNAV_INITIALIZED,true)
eq(game.save.inventory.TOWN_MAP,nil)
check(not findRow("main","dexnav_enabled"));check(not findRow("fullmain","dexnav_enabled"))
-- A legacy customized quick order cannot resurrect the relocated switch.
store.navigationSettings.quickMenu={active=true,enabled={dexnav_enabled=true},order={"dexnav_enabled","local"}}
check(not findRow("quickpage","dexnav_enabled"));check(findRow("quickpage","local"))
check(findRow("main","overworldpage"));check(findRow("main","startmenupage"));check(findRow("main","customize_menu"))
choose("startmenupage");eq(stack:top().page,"startmenupage");check(not findRow("startmenupage","dexnav_enabled"))
choose("startmenuadvanced");eq(stack:top().page,"startmenuadvanced");check(findRow("startmenuadvanced","dexnav_enabled"))
local found=0
local visible=upvalue(stack:top().update,"visibleRows")
local pages=upvalue(visible,"pages")
for page,rs in pairs(pages)do for _,r in ipairs(rs)do if r[2]=="dexnav_enabled"then eq(page,"startmenuadvanced");found=found+1 end end end
eq(found,1)
choose("dexnav_enabled");eq(store.navigationSettings.dexnav_enabled,false)
eq(rows()[1].label,"POKEDEX")
-- Restore Defaults on advanced page must never turn the feature OFF.
choose("reset_page");eq(store.navigationSettings.dexnav_enabled,true);eq(rows()[1].label,"DEXNAV")
-- Explicit OFF is respected, and SELECT on native POKEDEX is a recovery path.
choose("dexnav_enabled");eq(store.navigationSettings.dexnav_enabled,false)
while stack:top()~=ow do stack:pop()end
local start={startCloses=true,items=rows(),index=1,game=game}
stack:push(start);eq(start.items[1].label,"POKEDEX")
key="select";run("input.step",function()end,game,0);key=nil
eq(stack:top().page,"root");tap("up");tap("a");tap("a");eq(stack:top().page,"main")
choose("startmenupage");choose("startmenuadvanced");choose("dexnav_enabled")
eq(store.navigationSettings.dexnav_enabled,true);eq(rows()[1].label,"DEXNAV")
-- R34 six persisted item assignments and reset from the real settings UI.
tap("b");tap("b")
eq(stack:top().page,"main")
game.save.inventory.BICYCLE=1;game.data.items.BICYCLE={name="BICYCLE"}
game.save.inventory.ITEMFINDER=1;game.data.items.ITEMFINDER={name="ITEMFINDER"}
choose("fieldshortcuts");choose("registereditems");eq(stack:top().page,"registereditems")
for _,key in ipairs({"up","down","left","right","a","b"})do
 choose("registered_"..key);eq(store.navigationSettings["registered_"..key],"BICYCLE")
end
choose("registered_up");eq(store.navigationSettings.registered_up,"ITEMFINDER")
choose("registered_up");eq(store.navigationSettings.registered_up,"")
choose("reset_page")
for _,key in ipairs({"up","down","left","right","a","b"})do eq(store.navigationSettings["registered_"..key],"")end
-- Default schema aligned with ON after prerequisites.
local def
for _,r in ipairs(opts.schema)do if r.key=="dexnav_enabled"then def=r end end
check(def and def.default==true)
print("PASS: "..n.." R33 DexNav placement, default, reset and recovery assertions")
