local f=assert(io.open("main.lua"));local s=f:read("*a");f:close()
local tail=assert(s:match("( local panel\n local function providers%(game%).*)\nend%s*$"))
local prefix=[[
 local mod,pref,settings,radarOpen,openTownMap,menuViewport,menuChrome,menuColor,menuText,menuBand,menuTheme,panelBorder,avatar,ngplus=...
]]
local hooks,store={},{}
local mod={hooks={wrap=function(_,n,fn)hooks[n]=fn end},ui={push=function()end},save={get=function(_,k,d)return store[k]==nil and d or store[k]end,set=function(_,k,v)store[k]=v end},log={warn=function(_,_,err)error(err)end}}
local stack={states={}}
function stack:top()return self.states[#self.states] end
function stack:push(s)self.states[#self.states+1]=s end
function stack:pop()local s=table.remove(self.states);if s and s.exit then s:exit() end end
local pressed,opened,drawn=nil,nil,{}
local game={save={},cpEditionBridgeV1={},stack=stack,input={wasPressed=function(_,k)return pressed==k end}}
love={graphics={push=function()end,pop=function()end,rectangle=function()end,setColor=function()end,translate=function()end,scale=function()end}}
local function provider(key,label)
 local val="off";return {rows=function()return {{key=key,label=label,choices={{"OFF","off"},{"ON","on"}},help="RULE HELP"}}end,get=function()return val end,set=function(_,v)val=v end}
end
local renamed,ngArmed=0,0
local avatar={rows=function()return {{key="name",label="NAME",choices={{"VIOLA","VIOLA"}}},{key="apply",label="APPLY NAME",action=true}}end,get=function()return "VIOLA"end,apply=function()renamed=renamed+1 end}
local ng={available=function()return true end,rows=function()return {{key="arm",label="PREPARE",action=true}}end,get=function()return "READY"end,arm=function(v)if v then ngArmed=ngArmed+1 end end}
local open=assert(load(prefix..tail.."\nreturn dexOpen"))(mod,function()return 0 end,function(_,page)opened=page or "exploration" end,function()end,function()end,function()return 0,0,280,218,1 end,function(_,_,_,title)drawn[#drawn+1]=title end,function()end,function(_,t,...)drawn[#drawn+1]=t end,function()end,{ink={},selected={}},function()return 90,90 end,avatar,ng)
local checks=0
local function eq(a,b) checks=checks+1;assert(a==b,"check "..checks..": "..tostring(a).." ~= "..tostring(b)) end
local function tap(k)pressed=k;stack:top():update(0);pressed=nil end
local function render()drawn={};hooks["render.hud"](function()end,game,{width=280,height=218});return table.concat(drawn,"|")end
open(game);tap("up");tap("a");eq(stack:top().page,"mods")
-- Existing Controls must remain accessible without installed Items or Battle.
tap("down");tap("down");tap("a");eq(stack:top().page,"ngplus");tap("b")
tap("down");tap("a");eq(stack:top().page,"controls")
tap("a");eq(stack:top().help.text:find("UP, UP, DOWN, DOWN, SELECT",1,true)~=nil,true)
tap("b");tap("down");tap("select");eq(stack:top().help.text:find("SELECT an item",1,true)~=nil,true);tap("b")
tap("down");tap("a");eq(stack:top().help.text:find("LEFT or RIGHT",1,true)~=nil,true);tap("b");tap("b")
-- Player profile manual confirmation and cancel path.
tap("up");tap("up");tap("a");eq(stack:top().page,"avatar");tap("down");tap("right");eq(renamed,0);tap("a");eq(stack:top().confirmName,true);tap("b");eq(renamed,0)
tap("a");tap("a");eq(renamed,1);tap("b")
-- Nuzlocke appears only with the battle provider; independent rules in provider.
local nuz=provider("first","FIRST ENCOUNTER")
game.cpEditionBridgeV1.battle={nuzlocke=nuz,rows=function()return {}end}
stack:top().index=3;tap("a");eq(stack:top().page,"nuzlocke");tap("right");eq(nuz.get(),"on");tap("select");eq(stack:top().help.text,"RULE HELP");tap("b");tap("b")
-- Developer NG+ requires explicit confirmation; B cancels.
stack:top().index=5;tap("a");eq(stack:top().page,"ngplus");tap("a");eq(stack:top().confirmNG,true);tap("b");eq(ngArmed,0);tap("a");tap("a");eq(ngArmed,1)
print("PASS DexNav Fix 7 menu: "..checks.." assertions")
