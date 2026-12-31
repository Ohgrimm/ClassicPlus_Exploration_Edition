-- Original synthetic runtime fixtures. No game data or saves.
local n=0
local function check(x,msg) n=n+1;assert(x,msg or ("check "..n)) end
local function eq(x,y,msg) check(x==y,(msg or "").." expected "..tostring(y).." got "..tostring(x)) end
local f=assert(io.open("main.lua","rb"));local src=f:read("*a");f:close()
local a=assert(src:find("local function levelCatalog",1,true))
local b=assert(src:find("local function speciesMetadata",a,true))
local c=assert(src:find("local function summaryPartyIndex",b,true))
local d=assert(src:find("local function eventInspector",c,true))
local drawn={}
local g={push=function()end,pop=function()end,translate=function()end,scale=function()end,rectangle=function()end}
love={graphics=g}
local removeCalls=0
local removeMode="normal"
package.loaded["src.inventory.Bag"]={remove=function(save,id,count,data)
  removeCalls=removeCalls+1
  local old=save.inventory[id]
  if removeMode=="throw" then error("synthetic error") end
  if removeMode=="nochange" then return end
  save.inventory[id]=old-count>0 and old-count or nil
  if removeMode=="wrong" then save.inventory.UNRELATED=0 end
  if save.bagStacks and save.bagStacks[id] then
    local t=save.bagStacks[id];t[1]=t[1]-count
    if t[1]<=0 then
      table.remove(t,1)
      for j=1,#save.bagOrder do if save.bagOrder[j]==id then table.remove(save.bagOrder,j);break end end
    end
    if #t==0 then save.bagStacks[id]=nil end
  elseif not save.inventory[id] then
    for j=#save.bagOrder,1,-1 do if save.bagOrder[j]==id then table.remove(save.bagOrder,j) end end
  end
end}
local hooks={}
local mod={hooks={wrap=function(_,k,fn)hooks[k]=fn end},log={warn=function(_,_,msg)error(msg)end}}
local prefix=[[
local mod, menuViewport,menuChrome,menuColor,menuText,panelBorder,menuTheme = ...
]]
local text=function(_,t)drawn[#drawn+1]=t end
local relearn=assert(load(prefix..src:sub(a,b-1)..src:sub(c,d-1).."\nreturn relearn21"))(
 mod,function()return 0,0,280,218,1 end,text,function()end,text,function()end,{selected={},secondary={},ink={}})
local open=relearn(mod,function()return 0 end)
local button
local function machine(m,num,kind,effect) return {name="TM"..num,machine={kind=kind or "TM",move=m,number=num},effect=effect} end
local function setup(inv,pc,opts)
  opts=opts or {}
  local mon={species="TEST",level=10,moves={{id="OLD",pp=3}}}
  local game={data={pokemon={TEST={level1Moves={"NATURAL"},learnset={{move="FUTURE",level=99}},tmhm={"HIT","BEAM","NATURAL","FUTURE","FLY","ALREADY","MISSING","OTHER"}},PARENT={evolutions={{species="TEST"}},level1Moves={"PARENTMOVE"},tmhm={"NOT_COMPATIBLE"}}},items={
    TM_HIT=machine("HIT",1),TM_BEAM=machine("BEAM",2),TM_NATURAL=machine("NATURAL",3),TM_FUTURE=machine("FUTURE",4),
    HM_FLY=machine("FLY",5,"HM"),TM_NO=machine("NOT_COMPATIBLE",6),TM_ALREADY=machine("ALREADY",7),TM_MISSING=machine("MISSING",8),TM_OTHER=machine("OTHER",9)
  },moves={NATURAL={pp=20},PARENTMOVE={pp=15},FUTURE={pp=5},HIT={pp=10},BEAM={pp=15},FLY={pp=15},NOT_COMPATIBLE={pp=10},ALREADY={pp=10},OTHER={pp=20}}},
    save={party={mon},inventory=inv or {},pcItems=pc or {},bagOrder=opts.bagOrder or {},pcOrder=opts.pcOrder or {},bagStacks=opts.bagStacks},
    cpEditionBridgeV1=opts.items and {items={}} or nil,input={wasPressed=function(_,k)return k==button end}}
  local stack={states={}}
  game.stack=stack
  function stack:top()return self.states[#self.states] end
  function stack:push(s)self.states[#self.states+1]=s end
  function stack:pop()local s=table.remove(self.states);if s and s.exit then s:exit() end end
  local party={screenId="PartyMenu",game=game,index=1,party={mon}}
  stack:push(party)
  if opts.summary then stack:push({screenId="SummaryMenu",game=game,mon=mon}) end
  if opts.known then mon.moves[#mon.moves+1]={id="ALREADY",pp=10} end
  local function close() while stack:top() and stack:top()~=party do stack:pop() end end
  return game,mon,close
end
local function launch(game)
  open(game,1,game.stack:top());local s=game.stack:top()
  check(s.rows~=nil,"MOVE7 panel exists")
  return s
end
local function tap(s,k)button=k;s:update();button=nil end
local function row(s,id)
  for i,r in ipairs(s.rows) do if r.move==id then return r,i end end
end
local function choose(s,id,slot)
  local r,i=row(s,id);check(r~=nil,id);s.index=i
  tap(s,"a");eq(s.mode,"slot");s.slot=slot or 1;tap(s,"a");eq(s.mode,"confirm")
end
local function render(game)
  drawn={};hooks["render.hud"](function()end,game,{width=280,height=218})
  return table.concat(drawn,"|")
end
-- Catalog: native compatibility, all Bag slots, PC, owned HMs, no unacquired TM,
-- no duplicate level-up, no known move, no invalid move metadata.
local game,mon,close=setup({TM_HIT=1,TM_NATURAL=1,TM_NO=1,TM_ALREADY=1,HM_FLY=1,TM_MISSING=1,TM_OTHER=0},
 {TM_BEAM=1,TM_FUTURE=1,TM_HIT=2},{known=true,summary=true})
local s=launch(game)
eq(#s.rows,6);eq(row(s,"FLY").tm,"HM05");eq(row(s,"FLY").reusable,true);eq(row(s,"HIT").source,"BAG");eq(row(s,"HIT").both,true);eq(row(s,"BEAM").source,"PC")
eq(row(s,"NATURAL").item,nil);eq(row(s,"PARENTMOVE").level,1);eq(row(s,"FUTURE").source,"PC")
for _,id in ipairs({"NOT_COMPATIBLE","ALREADY","MISSING","OTHER"}) do eq(row(s,id),nil,id) end
check(render(game):find("BAG+PC",1,true));check(render(game):find("TM02 | PC",1,true))
choose(s,"HIT");check(render(game):find("USE 1 TM01 FROM BAG",1,true))
tap(s,"b");eq(s.mode,"slot");tap(s,"b");eq(s.mode,"catalog");eq(game.save.inventory.TM_HIT,1);eq(mon.moves[1].id,"OLD");close()
-- Native Bag removal: split stacks, quantity, other inventory and PC untouched.
game,mon,close=setup({TM_HIT=2,UNRELATED=4},{TM_HIT=2},{bagOrder={"UNRELATED","TM_HIT","TM_HIT"},bagStacks={TM_HIT={1,1}}})
s=launch(game);choose(s,"HIT");tap(s,"a");check(s.success,s.message);eq(game.save.inventory.TM_HIT,1);eq(game.save.pcItems.TM_HIT,2)
eq(game.save.inventory.UNRELATED,4);eq(#game.save.bagOrder,2);eq(#game.save.bagStacks.TM_HIT,1);eq(mon.moves[1].id,"HIT");eq(mon.moves[1].pp,3);close()
-- Bag last copy: remove the item and its native order entry.
game,mon,close=setup({TM_HIT=1,UNRELATED=4},{},{bagOrder={"TM_HIT","UNRELATED"}})
s=launch(game);choose(s,"HIT");tap(s,"a");check(s.success,s.message);eq(game.save.inventory.TM_HIT,nil);eq(#game.save.bagOrder,1);eq(game.save.bagOrder[1],"UNRELATED");close()
-- PC-only: first use from a stack and final use remove its order entry only.
game,mon,close=setup({}, {TM_BEAM=2,OTHER=7}, {pcOrder={"OTHER","TM_BEAM"}})
s=launch(game);choose(s,"BEAM",2);tap(s,"a");check(s.success,s.message);eq(mon.moves[2].pp,15);eq(game.save.pcItems.TM_BEAM,1);eq(#game.save.pcOrder,2);close()
mon.moves[2]=nil;s=launch(game);choose(s,"BEAM");tap(s,"a");check(s.success);eq(game.save.pcItems.TM_BEAM,nil);eq(game.save.pcItems.OTHER,7);eq(#game.save.pcOrder,1);eq(game.save.pcOrder[1],"OTHER");close()
-- Items active: no removal from either location and no Bag call.
local calls=removeCalls
game,mon,close=setup({TM_HIT=1},{TM_BEAM=2},{items=true})
s=launch(game);choose(s,"HIT");check(render(game):find("REUSABLE",1,true));tap(s,"a");check(s.success);eq(game.save.inventory.TM_HIT,1);close()
s=launch(game);choose(s,"BEAM",2);tap(s,"a");check(s.success);eq(game.save.pcItems.TM_BEAM,2);eq(removeCalls,calls);close()
-- Live item effect identifies Items even if bridge not yet registered.
game,mon,close=setup({TM_HIT=1},{});game.data.items.TM_HIT.effect="CP_ITEMS_TM"
s=launch(game);choose(s,"HIT");tap(s,"a");check(s.success);eq(game.save.inventory.TM_HIT,1);close()
-- Natural move is always free even when its machine is held.
game,mon,close=setup({TM_NATURAL=1},{});s=launch(game);choose(s,"NATURAL");tap(s,"a");check(s.success);eq(game.save.inventory.TM_NATURAL,1);close()
-- Stale inventory, source or consumption policy cannot cause an unconfirmed charge.
for _,change in ipairs({
 function(g)g.save.inventory.TM_HIT=nil end,
 function(g)g.save.inventory.TM_HIT=nil;g.save.pcItems.TM_HIT=1 end,
 function(g)g.cpEditionBridgeV1={items={}} end,
 function(g)g.data.pokemon.TEST.tmhm={} end
}) do
 game,mon,close=setup({TM_HIT=1},{});s=launch(game);choose(s,"HIT");change(game);tap(s,"a");check(not s.success);eq(mon.moves[1].id,"OLD");close()
end
-- Bag engine exceptions, no-op or incorrect removal cannot change live inventory.
for _,mode in ipairs({"throw","nochange","wrong"}) do
 removeMode=mode;game,mon,close=setup({TM_HIT=1,UNRELATED=5},{},{bagOrder={"TM_HIT","UNRELATED"}})
 s=launch(game);choose(s,"HIT");tap(s,"a");check(not s.success);eq(mon.moves[1].id,"OLD");eq(game.save.inventory.TM_HIT,1);eq(game.save.inventory.UNRELATED,5);eq(#game.save.bagOrder,2);close()
end
removeMode="normal"
-- Last HM with no way to reteach cannot be forgotten; stale identity cannot commit.
game,mon,close=setup({TM_HIT=1},{});mon.moves[1]={id="FLY",pp=10}
s=launch(game);s.index=select(2,row(s,"HIT"));tap(s,"a");tap(s,"a");eq(s.mode,"slot");eq(mon.moves[1].id,"FLY");eq(game.save.inventory.TM_HIT,1);close()
game,mon,close=setup({TM_HIT=1},{});s=launch(game);choose(s,"HIT");game.save.party[1]={species="TEST",moves={{id="OLD",pp=3}}};tap(s,"a");check(game.stack:top()~=s);eq(game.save.inventory.TM_HIT,1);close()
-- HM teaching, compatible owned Bag and PC, never consumes and never refills old slot.
calls=removeCalls
for _,source in ipairs({"BAG","PC"}) do
 game,mon,close=setup(source=="BAG" and {HM_FLY=1} or {},source=="PC" and {HM_FLY=1} or {})
 s=launch(game);eq(row(s,"FLY").source,source);choose(s,"FLY",2);tap(s,"a");check(s.success,s.message)
 eq(mon.moves[2].id,"FLY");eq(mon.moves[2].pp,15);eq(removeCalls,calls)
 eq((source=="BAG" and game.save.inventory or game.save.pcItems).HM_FLY,1);close()
end
local function forget(s,slot)
 s.index=#s.rows+1;tap(s,"a");eq(s.mode,"slot");s.slot=slot;tap(s,"a")
end
-- Delete with confirmation, cancellation preserves every record and PP.
game,mon,close=setup({HM_FLY=1},{});mon.moves[2]={id="FLY",pp=5};mon.moves[3]={id="KEEP",pp=2,ppUps=2}
local kept=mon.moves[3]
s=launch(game);forget(s,2);eq(s.mode,"confirm");check(render(game):find("DELETE MOVE?",1,true));tap(s,"b");eq(#mon.moves,3)
tap(s,"a");eq(s.mode,"confirm");tap(s,"a");check(s.success,s.message);eq(#mon.moves,2);eq(mon.moves[2],kept);eq(kept.ppUps,2);eq(game.save.inventory.HM_FLY,1);close()
s=launch(game);choose(s,"FLY",3);tap(s,"a");check(s.success);eq(mon.moves[3].id,"FLY");close()
-- Replacement of a last recoverable HM permitted; retain replacement PP cap.
game,mon,close=setup({HM_FLY=1,TM_HIT=1},{});mon.moves[1]={id="FLY",pp=4}
s=launch(game);choose(s,"HIT");tap(s,"a");check(s.success);eq(mon.moves[1].id,"HIT");eq(mon.moves[1].pp,4);eq(game.save.inventory.HM_FLY,1);close()
-- Last move can never be deleted.
game,mon,close=setup({},{});s=launch(game);forget(s,1);eq(s.mode,"slot");eq(#mon.moves,1);close()
-- A remaining party member grants recovery even if the machine is missing.
game,mon,close=setup({},{});mon.moves[2]={id="FLY",pp=5};game.save.party[2]={moves={{id="FLY",pp=0}}}
s=launch(game);forget(s,2);eq(s.mode,"confirm");tap(s,"a");check(s.success);eq(#mon.moves,1);close()
-- Loss of HM or compatibility between prompt and confirmation blocks mutation.
for _,change in ipairs({function(g)g.save.inventory.HM_FLY=nil end,function(g)g.data.pokemon.TEST.tmhm={} end}) do
 game,mon,close=setup({HM_FLY=1},{});mon.moves[2]={id="FLY",pp=3};s=launch(game);forget(s,2);eq(s.mode,"confirm")
 change(game);tap(s,"a");check(not s.success);eq(#mon.moves,2);eq(mon.moves[2].id,"FLY");close()
end
-- While the corresponding field action is active, protect the last move.
for _,id in ipairs({"SURF","STRENGTH"}) do
 game,mon,close=setup({HM_TEST=1},{});game.data.items.HM_TEST=machine(id,3,"HM")
 game.data.moves[id]={pp=15};table.insert(game.data.pokemon.TEST.tmhm,id);mon.moves[2]={id=id,pp=10}
 game.overworld={player={surfing=id=="SURF"},strengthActive=id=="STRENGTH"}
 s=launch(game);forget(s,2);eq(s.mode,"slot");eq(#mon.moves,2);close()
 game.overworld.player.surfing=false;game.overworld.strengthActive=false
 s=launch(game);forget(s,2);eq(s.mode,"confirm");tap(s,"a");check(s.success);eq(#mon.moves,1);close()
end
-- Not compatible or not obtained: never show a HM.
game,mon,close=setup({HM_FLY=1},{});game.data.pokemon.TEST.tmhm={};s=launch(game);eq(row(s,"FLY"),nil);close()
game,mon,close=setup({},{});s=launch(game);eq(row(s,"FLY"),nil);close()
print("PASS: "..n.." MOVE7 TM/HM assertions (synthetic native Bag and Party fixtures)")
