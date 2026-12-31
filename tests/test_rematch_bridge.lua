-- Synthetic integration of actual marker logic and actual Battle exported query.
-- From Exploration root: texlua tests/test_rematch_bridge.lua ../battle-fix1/main.lua
local count=0
local function check(x,msg) count=count+1; assert(x,msg or tostring(count)) end
local function eq(a,b,msg) check(a==b,(msg or "").." expected "..tostring(b).." got "..tostring(a)) end
local battlePath=assert(arg[1],"Provide the Battle hotfix main.lua path")
local opts,events,hooks={},{},{}
local battle={exports={},options={get=function(_,k) return opts[k] end,define=function() end},
  events={on=function(_,n,fn) events[n]=fn end},hooks={wrap=function(_,n,fn) hooks[n]=fn end},
  supports=function() return true end,log={info=function() end},save={get=function(_,_,d) return d end,set=function() error("read-only test") end}}
assert(loadfile(battlePath))()(battle)
local object={index=1,trainerClass="OPP_YOUNGSTER",trainerParty=1}
local npc={id="TEST_obj_1",def=object}
local ow={map={id="TEST"},npcs={npc},runner={isRunning=function() return false end}}
function ow:npcByIndex(i) for _,n in ipairs(self.npcs) do if n.def.index==i then return n end end end
local top=ow
local game={overworld=ow,stack={top=function() return top end},data={trainers={OPP_YOUNGSTER={parties={{}}}}},
  save={defeatedTrainers={},party={{hp=10}},flags={}}}
events["game.ready"]({game=game})
local peer={exports=battle.exports}
local mod={find=function(id) eq(id,"classic_plus_battle"); return peer end}
-- Compile the exact isolated functions used by the real common-marker render path.
local f=assert(io.open("main.lua","rb"));local src=f:read("*a");f:close()
local first=assert(src:find("  local gymSpecs={",1,true))
local last=assert(src:find("  local function warpColor",first,true))
local chunk=assert(load("return function(mod)\n"..src:sub(first,last-1).."\nreturn battleMarker,rematchProvider,trainerMarkerColors end"))
local marker,provider,colors=chunk()(mod)
local function state(wantDone,wantRematch,o,map)
  local _,done,rematch=marker(game,map or "TEST",o or object,provider())
  eq(done,wantDone,"done");eq(rematch,wantRematch,"available")
end
state(false,false)
game.save.defeatedTrainers[npc.id]=true;state(true,true)
top={isMenu=true};state(true,true)
check(not battle.exports.rematchAvailable(ow,npc))
top=ow
opts.preset="custom";opts.custom_rematch="off";state(true,false)
opts.preset="competitive"; state(true,true)
game.save.party[1].hp=0;state(true,false);game.save.party[1].hp=10
ow.npcs={};state(true,false);ow.npcs={npc};state(true,true)
game.save.defeatedTrainers.OTHER_obj_1=true;state(true,false,object,"OTHER")
peer=nil;state(true,false)
game.save.rematchAvailable={[npc.id]=true};state(true,true) -- explicit legacy compatibility alone
peer={exports=battle.exports};opts.preset="custom";state(true,false) -- authoritative false despite legacy flag
opts.preset="competitive";game.save.rematchAvailable=nil
peer={exports={rematchAvailable=battle.exports.rematchAvailable}};state(true,true)
top={isMenu=true};state(true,false);top=ow -- older Battle safe fallback only
peer={exports={rematchMarkerAvailable=function() error("broken provider") end}};state(true,false)
peer={exports={}};state(true,false)
peer={exports=battle.exports}
local oldFind=mod.find;mod.find=nil;state(true,false);mod.find=oldFind
mod.find=function() error("unavailable loader API") end;state(true,false);mod.find=oldFind
local c,border=colors(true);eq(c[1],1);eq(c[2],1);check(c[3]<.2);check(border[1]<.4)
local n,b=colors(false);eq(n[2],.85);eq(b[1],.45)
-- Wiring assertions, rather than claiming a real graphics render.
check(src:find("markerOps.battleMarker(game,pos.mapId,obj,provider)",1,true))
check(src:find("c,outline=markerOps.trainerMarkerColors(rematch)",1,true))
check(src:find("color(outline,a); g.circle",1,true))
check(src:find("Bright yellow R: verified rematch.",1,true))
check(game.save.rematchAvailable==nil and object.rematchAvailable==nil)
print("PASS: "..count.." cross-edition assertions (synthetic, no Android rendering)")
