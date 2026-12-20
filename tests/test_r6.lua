-- Headless UI behavior/geometry test. Does not require any game data or ROM.
local hooks, data, draws, currentColor = {}, {}, {}, {1,1,1,1}
local font={getWidth=function(_,s) return #s*6 end,getHeight=function() return 12 end}
local g=setmetatable({
  getFont=function() return font end,
  setColor=function(...) currentColor={...} end,
  rectangle=function(mode,x,y,w,h) draws[#draws+1]={kind="rect",x=x,y=y,w=w,h=h,c=currentColor} end,
  print=function(t,x,y,r,sx,sy) draws[#draws+1]={kind="text",text=t,x=x,y=y,w=font:getWidth(t)*(sx or 1),h=12*(sy or 1),c=currentColor} end,
}, {__index=function() return function() end end})
love={graphics=g}
local mod={
  hooks={wrap=function(_,k,f) hooks[k]=hooks[k] or {}; table.insert(hooks[k],f) end},
  events={on=function()end}, options={define=function(_,schema)
    local keys={}; for _,v in ipairs(schema) do assert(not keys[v.key],"duplicate key "..v.key);keys[v.key]=true end
  end,get=function()end},
  save={get=function(_,k,d) if data[k]~=nil then return data[k] else return d end end,set=function(_,k,v) data[k]=v end},
  world={current=function() return {mapId="PALLET_TOWN",x=1,y=1} end,effectiveEncounters=function()return nil end},
  ui={push=function()end,insertAfter=function()end},
  log={warn=function(_,...) error(string.format(...)) end}
}
local function up(fn,name)
  for i=1,200 do local n,v=debug.getupvalue(fn,i);if n==name then return v end;if not n then break end end
  error("missing upvalue "..name)
end
local init=assert(loadfile(arg[1] or "main.lua"))()
local navigation=up(init,"navigation")
local pref,open,setPref=navigation(mod)
local stack={}
local key
local game={save={flags={},inventory={}},overworld={},
  input={wasPressed=function(_,k)return key==k end},
  stack={push=function(_,s) stack[#stack+1]=s end,top=function()return stack[#stack] end,pop=function()local s=table.remove(stack);if s and s.exit then s:exit()end end}}
open(game)
local state=stack[#stack]; local visible=up(state.update,"visibleRows")
local pages=up(visible,"pages"); local compact=up(visible,"compactPages")
local function keys(rows)
  local k={};for _,r in ipairs(rows) do k[r[2]]=true end;return k
end
local total,small=0,0
local compactNames={}
for name,rows in pairs(pages) do
  if name~="legendpage" then
    total=total+1;local k=keys(rows);local n=#rows-(k.customize_menu and 1 or 0)-((k.reset or k.reset_page) and 1 or 0)
    if name~="main" and n<=3 then assert(compact[name] and not k.customize_menu and not k.reset_page,name);small=small+1;table.insert(compactNames,name)
    else assert(not compact[name] and k.customize_menu and (k.reset or k.reset_page),name) end
  end
end
table.sort(compactNames)
print("Menus:",total,"compact:",small,table.concat(compactNames,", "))
assert(small>0)
-- Simulate an old save with every option hidden on a compact page; must still be editable.
local custom=up(visible,"custom")
custom.menuHidden=custom.menuHidden or {};custom.menuOrder=custom.menuOrder or {}
for _,name in ipairs(compactNames) do
  local before=visible(name);custom.menuHidden[name]={};custom.menuOrder[name]={}
  for i,r in ipairs(pages[name]) do custom.menuHidden[name][r[2]]=true;table.insert(custom.menuOrder[name],1,r[2]) end
  local after=visible(name)
  assert(#before==#after,"lost compact options: "..name)
  for i,r in ipairs(before) do assert(r[2]==after[i][2],"compact order changed") end
end
-- A larger menu retains recovery regardless of customized visible count.
custom.menuHidden.main={}
for _,r in ipairs(pages.main) do custom.menuHidden.main[r[2]]=true end
local root=keys(visible("main"));assert(root.customize_menu and root.reset)
custom.menuHidden.main=nil
-- Render each page, including empty conditional pages, at a mock viewport.
local drawSettings=up(hooks["render.hud"][1],"drawSettings")
local function same(c,r,g,b) return c[1]==r and c[2]==g and c[3]==b end
local function bands(w,h)
  local top,bottom=false,false
  for _,d in ipairs(draws) do if d.kind=="rect" and same(d.c,.12,.22,.15) and d.x==3 and d.w==w-6 and d.h==23 then
    if d.y==3 then top=true elseif d.y==h-26 then bottom=true end
  end end
  assert(top and bottom,"missing common bands")
end
for name in pairs(pages) do
  state.page=name;state.index=1;draws={};drawSettings({width=1536,height=691})
  bands(290,#visible(name)*20+58)
  key="down";state:update(0);key=nil
end
state.page="main"; state.index=1
key="select";state:update(0);key=nil
assert(state.help)
draws={};drawSettings({width=320,height=144})
assert(#draws>0)
key="b";state:update(0);key=nil;assert(not state.help)
game.stack:pop()
-- Run actual combined mod setup, open DexNav and radar and invoke their render hooks.
hooks={};init(mod)
local dex=up(init,"dexOpen");assert(dex)
dex(game,function()end)
local vp={width=1536,height=691}
draws={};hooks["render.hud"][#hooks["render.hud"]](function()end,game,vp);bands(280,210)
local dexState=game.stack:top()
key="down";dexState:update(0);key="a";dexState:update(0);key=nil
draws={};hooks["render.hud"][2](function()end,game,vp);bands(320,218)
print("PASS: menu catalog, saved visibility, root recovery, navigation, shared chrome, DexNav and radar")
