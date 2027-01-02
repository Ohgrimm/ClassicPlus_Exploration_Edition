-- Exercise actual inspector input and HUD rendering with mocked engine/graphics.
local path=assert(arg[1],"usage: texlua test_select_inspector.lua path/to/main.lua")
local f=assert(io.open(path));local src=f:read("*a");f:close()
local function grab(a,b)
 local i=assert(src:find(a,1,true),a);local j=assert(src:find(b,i+#a,true),b)
 return src:sub(i,j-1)
end
local code=grab("local function menuViewport(vp,mode,rows,compact)","-- Shared decorative borders")
 ..grab("local menuTheme={","local dexUnlocked=")
 ..grab("local function summaryPartyIndex(game,top)","-- R11: only read existing native")
 ..[[
local Field22={selectController=function()return function(next,g,dt)next(g,dt);return g.input:wasPressed("select") and "tap" or nil end end}
]]
 ..grab("local function eventInspector(mod,pref,openRelearn)","-- R37: original pass-selection UI")
 .."\nreturn eventInspector,function(v)cpPortuguese=v end"
local install,lang=assert(load(code))()
local n=0
local function eq(a,b,msg)
 n=n+1;assert(a==b,(msg or "assertion")..": "..tostring(a).." ~= "..tostring(b))
end
local prints,warnings={},{}
local font={getWidth=function(_,s)assert(type(s)=="string");return #s*6 end,getHeight=function()return 10 end}
local function numeric(...)for i=1,select("#",...) do assert(type(select(i,...))=="number","non-numeric drawing coordinate") end end
love={graphics={
 getFont=function()return font end, push=function()end,pop=function()end,
 setColor=numeric,translate=numeric,scale=numeric,
 rectangle=function(_,...)numeric(...)end,
 print=function(s,x,y,rot,sx,sy)numeric(x,y,rot,sx,sy);prints[#prints+1]={s=s,x=x,y=y}end
}}
local hooks={}
local mod={hooks={wrap=function(_,k,fn)hooks[k]=fn end},events={on=function()end},log={warn=function(_,fmt,err)warnings[#warnings+1]=string.format(fmt,err)end}}
local pressed,route=nil,nil
local stack={states={}}
function stack:top()return self.states[#self.states]end
function stack:push(s)self.states[#self.states+1]=s end
function stack:pop()local s=table.remove(self.states);if s.exit then s:exit()end end
local mon={species="TEST",level=20,dvs={attack=15,defense=14,speed=13,special=12},stats={hp=60,attack=31,defense=32,speed=33,special=34},statExp={hp=65535,attack=1,defense=2,speed=3,special=4}}
local game={stack=stack,save={party={mon}},overworld={},data={pokemon={TEST={baseStats={hp=40,attack=41,defense=42,speed=43,special=44}}}},input={wasPressed=function(_,k)return k==pressed end}}
local party={game=game,screenId="PartyMenu",index=1,party={mon}}
local summary={game=game,screenId="SummaryMenu",page=1,mon=mon}
install(mod,function(_,k)if k=="menu_layout" then return 0 end end,function(_,idx,origin,mode)route={idx=idx,origin=origin,mode=mode}end)
local function input(k)
 pressed=k;hooks["input.step"](function()local s=stack:top();if s.update then s:update()end end,game,0);pressed=nil
end
local function render()
 prints={};hooks["render.hud"](function()end,game,{width=280,height=218})
end
local function checkPanel(origin,pt)
 route=nil;input("select");local panel=stack:top();eq(panel.spec.kind,"PARTY","SELECT opens real panel");eq(panel.mon,mon,"native identity")
 local before=#warnings;render()
 assert(#warnings==before,table.concat(warnings,"\n"))
 eq(stack:top(),panel,"panel remains open after render")
 local headers=pt and {"ATRIBUTO","BASE","ATUAL","DV","STAT EXP"} or {"STAT","BASE","CURRENT","DV","STAT EXP"}
 -- Compare actual translated labels via positions, not a duplicated translator.
 local hx={.03,.28,.43,.59,.74}
 for j,x in ipairs(hx) do
  local found
  for _,p in ipairs(prints) do if math.abs(p.x-280*x)<.01 and p.y>=47 and p.y<65 then found=p.s end end
  eq(found~=nil,true,"header column "..j)
  if j==3 then eq(found,headers[3],"language") end
 end
 local seen={}
 for _,p in ipairs(prints)do seen[p.s]=true end
 eq(seen["15/15"],true,"actual DV");eq(seen["65535"],true,"actual stat exp");eq(seen["60"],true,"actual max HP");eq(seen["40"],true,"actual base HP")
 render();eq(stack:top(),panel,"second frame")
 -- Model normal state updates; native SELECT should no longer enter the same
 -- inspector on the same press after a panel exits (real bridge routes MOVE7).
 pressed="a";panel:update();pressed=nil
 eq(stack:top(),origin,"A leaves inspector");eq(route.mode,"current","A opens moveset");eq(route.idx,1,"selected mon")
 input("select");panel=stack:top();render()
 pressed="select";panel:update();pressed=nil
 eq(route.mode,"nickname","SELECT opens rename");eq(route.idx,1,"rename selected mon")
 input("select");panel=stack:top();render();input("b");eq(stack:top(),origin,"B returns")
end
for _,pt in ipairs({false,true}) do
 lang(pt);stack.states={party};checkPanel(party,pt)
 stack.states={party,summary};summary.page=1;checkPanel(summary,pt)
 summary.page=2;route=nil;input("select");eq(stack:top(),summary,"moves page stays native");eq(route.idx,1,"moves page selected mon");eq(route.origin,summary,"moves page origin")
end
eq(#warnings,0,"no HUD warnings")
print("PASS actual SELECT inspector: "..n.." assertions ["..path.."]")
