local n=0
local function ck(v,msg)n=n+1;assert(v,msg or tostring(n))end
local function eq(a,b)ck(a==b,tostring(a).." != "..tostring(b))end
local f=assert(io.open("main.lua"));local s=f:read("*a");f:close()
local a=assert(s:find("local R36={}",1,true));local b=assert(s:find("local R35=(function()",a,true))
local T=assert(load(s:sub(a,b-1).."\nreturn R36"))()
local g={save={},overworld={player={}}};local trail={}
eq(T.mode(g),"walk");g.save.onBike=true;eq(T.mode(g),"bike");g.overworld.player.surfing=true;eq(T.mode(g),"surf")
T.sample(trail,0,0,"walk");T.sample(trail,1,0,"bike");T.sample(trail,2,0,"surf");T.sample(trail,2,0,"walk")
eq(#trail,3);eq(trail[1].mode,"walk");eq(trail[2].mode,"bike");eq(trail[3].mode,"surf");eq(trail[3].dx,1)
T.sample(trail,6,0,"walk");eq(#trail,1)
for i=7,150 do T.sample(trail,i,0,"bike")end;eq(#trail,120)
local lines=0
local graphic={setColor=function()end,setLineWidth=function()end,line=function(...)lines=lines+1;ck(select("#",...)>=4)end}
for _,mode in ipairs({"bike","surf"})do
 lines=0;T.glyph(graphic,{mode=mode,dx=1,dy=0},10,10,3,{1,1,1},1,{0,0,0},1,1,1,.1);eq(lines,4)
end
local a=assert(s:find("local R37=(function()",1,true));local b=assert(s:find("\nreturn function(mod)",a,true))
local M=assert(load("local R35={version=function(g)return g.save.version end}\n"..s:sub(a,b-1).."\nreturn R37"))()
local function fixture(version,money)
 local regs,events,hooks={},{},{}
 local mod={content={map_scripts={register=function(_,k,v)regs[k]=v end}},
 events={on=function(_,k,fn)events[k]=fn end},hooks={wrap=function(_,k,fn)hooks[k]=fn end}}
 M.install(mod,function()return 0 end)
 local stack={};function stack:push(v)self[#self+1]=v end
 function stack:pop()return table.remove(self)end;function stack:top()return self[#self]end
 local w={def={id="north"}};local ow={player={cellX=4,cellY=2},map={warpAtCell=function(_,x,y)if y==0 and (x==3 or x==4) then return w end end},moves={}}
 function ow:scriptMove(p,d,steps,cb)self.moves[#self.moves+1]={d,steps};cb()end
 function ow:takeWarp(def)self.warped=def end
 function ow:refreshStandingOnWarp()self.refreshed=true end
 function ow:inSafariStepZone()return true end
 local game={save={version=version,money=money},overworld=ow,stack=stack,input={}}
 function game.input:wasPressed(k)return self.key==k end
 stack:push(ow)
 package.loaded["src.render.TextBox"]={new=function(_,msg,done,opts)return{msg=msg,done=done,opts=opts}end}
 local function enter()return regs.SAFARI_ZONE_GATE.onStep(game,ow,4,2)end
 local function key(k)game.input.key=k;stack:top():update();game.input.key=nil end
 local function confirm(yes)local box=stack:pop();box.opts.choice(yes)end
 return {game=game,ow=ow,stack=stack,enter=enter,key=key,confirm=confirm,events=events,regs=regs}
end
for _,v in ipairs({"red","blue","yellow"})do
 for i,p in ipairs(M.passes)do
  local f=fixture(v,2000);ck(f.enter());for j=2,i do f.key("down")end
  eq(f.game.save.money,2000);f.key("a");f.confirm(true)
  eq(f.game.save.money,2000-p.price);eq(f.game.save.safari.steps,p.steps);eq(f.game.save.safari.balls,30)
  eq(M.total(f.game.save.safari),p.steps);eq(f.ow.warped.id,"north");eq(f.ow.moves[1][1],"up");ck(not f.enter())
  f.game.save.safari.steps=25;eq(M.total(f.game.save.safari),p.steps)
  local fresh={steps=25,balls=17,cpPassSteps=f.game.save.safari.cpPassSteps};eq(M.total(fresh),p.steps)
 end
end
local f=fixture("red",600);ck(f.enter());f.key("down");f.key("a");local box=f.stack:pop();eq(box.msg,"NOT ENOUGH MONEY.");box.done()
eq(f.game.save.money,600);eq(f.game.save.safari,nil);eq(f.ow.moves[1][1],"down")
f=fixture("blue",500);ck(f.enter());f.key("b");eq(f.game.save.money,500);eq(f.ow.moves[1][1],"down")
f=fixture("blue",500);ck(f.enter());f.key("a");f.confirm(false);eq(f.game.save.money,500);eq(f.ow.moves[1][1],"down")
f=fixture("yellow",499);eq(f.enter(),false);eq(f.game.save.money,499)
eq(M.total({steps=200}),500);eq(M.total({steps=999}),1000);eq(M.total({steps=1500}),2000)
print("PASS: "..n.." R36 transport and R37 Safari gate/pass assertions")
