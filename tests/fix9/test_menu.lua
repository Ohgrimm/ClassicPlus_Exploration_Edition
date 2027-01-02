local path=arg[1] or "cpfix9/Exploration/main.lua";local f=assert(io.open(path));local s=f:read("*a");f:close()
-- On integrated Complete, isolate ExplorationFactory before later factories.
local a=s:find("local function ExplorationFactory()",1,true);if a then local b=assert(s:find("local function BattleFactory()",a,true));s=s:sub(a,b-1):gsub("\nend%s*$","") end
local tail=assert(s:match("( local panel\n local function providers%(game%).*)\nend%s*$"))
local prefix=[[
 local cpLabel=function(x)return x end; local mod,pref,settings,radarOpen,openTownMap,menuViewport,menuChrome,menuColor,menuText,menuBand,menuTheme,panelBorder,avatar,ngplus,advanced=...
]]
local hooks,store={},{}
local mod={hooks={wrap=function(_,n,fn)hooks[n]=fn end},ui={push=function()end},save={get=function(_,k,d)return store[k]==nil and d or store[k]end,set=function(_,k,v)store[k]=v end},log={warn=function(_,_,err)error(err)end}}
local stack={states={}};function stack:top()return self.states[#self.states] end;function stack:push(s)self.states[#self.states+1]=s end;function stack:pop()local s=table.remove(self.states);if s and s.exit then s:exit()end end
local pressed,opened,drawn=nil,nil,{}
local game={save={},cpEditionBridgeV1={},stack=stack,input={wasPressed=function(_,k)return pressed==k end}}
love={graphics={push=function()end,pop=function()end,rectangle=function()end,setColor=function()end,translate=function()end,scale=function()end}}
local function provider(rows)
 local vals={};return {rows=function()return rows end,get=function(k)return vals[k] or "off" end,set=function(k,v)vals[k]=v end}
end
local renamed,ngArmed=0,0
local unlocked=false
local function advanced(v)if type(v)=="boolean" then unlocked=v end;return unlocked end
local avatar={rows=function()return {{key="name",label="NAME",choices={{"VIOLA","VIOLA"}}},{key="apply",label="APPLY NAME",action=true}}end,get=function()return "VIOLA"end,apply=function()renamed=renamed+1 end}
local ng={available=function()return unlocked end,rows=function()return {{key="arm",label="PREPARE",action=true}}end,get=function()return "READY"end,arm=function(v)if v then ngArmed=ngArmed+1 end end}
local open=assert(load(prefix..tail.."\nreturn dexOpen"))(mod,function()return 0 end,function(_,page,fromDex,full)opened={page=page or "exploration",full=full} end,function()end,function()end,function()return 0,0,280,218,1 end,function(_,_,_,title)drawn[#drawn+1]=title end,function()end,function(_,t,...)drawn[#drawn+1]=t end,function()end,{ink={},selected={}},function()return 90,90 end,avatar,ng,advanced)
local checks=0;local function eq(a,b)checks=checks+1;assert(a==b,"check "..checks..": "..tostring(a).." ~= "..tostring(b))end
local function tap(k)pressed=k;stack:top():update(0);pressed=nil end
local function render()drawn={};hooks["render.hud"](function()end,game,{width=280,height=218});return table.concat(drawn,"|")end
local function has(t)return render():find(t,1,true)~=nil end
local function choose(index)stack:top().index=index;tap("a")end
local function unlock()for _,k in ipairs({"up","up","down","down","select"})do tap(k)end end
local opts={{"OFF","off"},{"ON","on"}}
local items=provider({{key="auto_repel",label="AUTO REPEL",choices=opts},{key="custom_rewards",label="CUSTOM GIFTS",choices=opts}})
local battle=provider({{key="preset",label="RULESET",choices=opts},{key="custom_badges",label="CUSTOM BADGES",choices=opts}})
battle.nuzlocke=provider({{key="mode",label="NUZLOCKE MODE",choices=opts},{key="first",label="FIRST ENCOUNTER",choices=opts}})
game.cpEditionBridgeV1={items=items,battle=battle,language="en"}
open(game);tap("up");tap("a");eq(stack:top().page,"mods")
choose(1);eq(opened.full,false)
choose(2);eq(stack:top().page,"items");eq(has("AUTO REPEL"),true);eq(has("CUSTOM GIFTS"),false);tap("right");eq(items.get("auto_repel"),"on");tap("b")
choose(3);eq(has("RULESET"),true);eq(has("CUSTOM BADGES"),false);tap("b")
choose(4);eq(has("NUZLOCKE MODE"),true);eq(has("FIRST ENCOUNTER"),false);tap("b")
choose(5);eq(stack:top().page,"avatar");tap("down");tap("a");eq(stack:top().confirmName,true);tap("b");eq(renamed,0);tap("a");tap("a");eq(renamed,1);tap("b")
choose(6);eq(stack:top().page,"controls");tap("a");eq(stack:top().help.text:find("UP, UP, DOWN, DOWN, SELECT",1,true)~=nil,true);tap("b");tap("b")
choose(8);eq(unlocked,false);eq(stack:top().help~=nil,true);tap("b")
unlock();eq(unlocked,true);eq(stack:top().help~=nil,true);tap("b")
-- Regular pages stay simple even after global unlock.
choose(2);eq(has("CUSTOM GIFTS"),false);tap("b")
choose(8);eq(stack:top().page,"advanced_hub")
choose(1);eq(opened.full,true)
choose(2);eq(stack:top().page,"items_full");eq(has("CUSTOM GIFTS"),true);tap("down");tap("right");eq(items.get("custom_rewards"),"on");tap("b")
choose(3);eq(has("CUSTOM BADGES"),true);tap("b")
choose(4);eq(has("FIRST ENCOUNTER"),true);tap("down");tap("right");eq(battle.nuzlocke.get("first"),"on");tap("b")
choose(5);eq(stack:top().page,"ngplus");tap("a");eq(stack:top().confirmNG,true);tap("b");eq(ngArmed,0);tap("a");tap("a");eq(ngArmed,1);tap("b");tap("b")
unlock();eq(unlocked,false);tap("b");choose(8);eq(stack:top().page,"mods");eq(stack:top().help~=nil,true)
eq(items.get("custom_rewards"),"on");eq(battle.nuzlocke.get("first"),"on")
print("PASS global advanced hub, module filtering, controls, avatar and NG+: "..checks.." assertions ["..path.."]")
