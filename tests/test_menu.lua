local f=assert(io.open("exp/main.lua"));local s=f:read("*a");f:close()
local tail=assert(s:match("( local panel\n local function providers%(game%).*)\nend%s*$"))
local prefix=[[
 local mod,pref,settings,radarOpen,openTownMap,menuViewport,menuChrome,menuColor,menuText,menuBand,menuTheme,panelBorder=...
]]
local hooks={}
local mod={hooks={wrap=function(_,n,fn) hooks[n]=fn end},ui={push=function()end},log={warn=function(_,_,err) error(err) end}}
local stack={states={}}
function stack:top() return self.states[#self.states] end
function stack:push(s) self.states[#self.states+1]=s end
function stack:pop() local s=table.remove(self.states);if s and s.exit then s:exit() end end
local pressed,opened,drawn=nil,nil,{}
local game={cpEditionBridgeV1={},stack=stack,input={wasPressed=function(_,k)return pressed==k end}}
local g={push=function()end,pop=function()end,rectangle=function()end,setColor=function()end,translate=function()end,scale=function()end}
love={graphics=g}
local rows={}
for i=1,9 do rows[i]={key="k"..i,label="ROW "..i,choices={{"ON","on"},{"OFF","off"}}} end
local values={};for _,r in ipairs(rows) do values[r.key]="on" end
local provider={rows=function()return rows end,get=function(k)return values[k] end,set=function(k,v)values[k]=v end}
local open=assert(load(prefix..tail.."\nreturn dexOpen"))(mod,function()return 0 end,function(_,page)opened=page or "exploration"end,function()opened="radar"end,function()opened="map"end,function()return 0,0,280,218,1 end,function(_,_,_,title)drawn[#drawn+1]=title end,function()end,function(_,t,...)drawn[#drawn+1]=t end,function()end,{ink={},selected={}},function()return 90,90 end)
local checks=0
local function eq(a,b) checks=checks+1;assert(a==b,tostring(a).." ~= "..tostring(b)) end
local function tap(k) pressed=k;stack:top():update(0);pressed=nil end
local function render() drawn={};hooks["render.hud"](function()end,game,{width=280,height=218});return table.concat(drawn,"|") end
open(game);eq(stack:top().page,"root");eq(render():find("MOD SETTINGS")~=nil,true)
tap("up");eq(stack:top().index,4);tap("a");eq(stack:top().page,"mods")
eq(render():find("ITEMS EDITION")~=nil,false)
tap("a");eq(opened,"exploration")
game.cpEditionBridgeV1.items=provider;game.cpEditionBridgeV1.battle=provider
eq(render():find("ITEMS EDITION")~=nil,true);eq(render():find("BATTLE EDITION")~=nil,true)
tap("down");tap("a");eq(stack:top().page,"items")
eq(render():find("ROW 1")~=nil,true);tap("right");eq(values.k1,"off")
tap("left");eq(values.k1,"on")
tap("up");eq(stack:top().index,9);eq(render():find("ROW 9")~=nil,true);tap("a");eq(values.k9,"off")
tap("b");eq(stack:top().page,"mods");eq(stack:top().index,2)
tap("down");tap("a");eq(stack:top().page,"battle");tap("b");eq(stack:top().page,"mods")
tap("b");eq(stack:top().page,"root");eq(stack:top().index,4);tap("b");eq(stack:top(),nil)
print("PASS: "..checks.." DexNav input/render assertions; optional providers and menu return paths")
