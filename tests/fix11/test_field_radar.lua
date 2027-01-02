local f=assert(io.open(arg[1] or "main.lua"));local src=f:read("*a");f:close()
local function grab(a,b)local i=assert(src:find(a,1,true));local j=assert(src:find(b,i+#a,true));return src:sub(i,j-1)end
local n=0;local function eq(a,b)n=n+1;assert(a==b,"check "..n..": "..tostring(a).." ~= "..tostring(b))end
local prefix=[[
local function bagHas(g,id)return (g.save.inventory[id] or 0)>0 end
local cpLabel=function(s)return s end
local menuTheme={ink={.12,.18,.13},selected={.75,.85,.65}}
local function menuViewport()return 0,0,320,218,1 end
local drawn={}
local function menuText(g,txt,x,y,w,h,color)drawn[txt]=color end
local function menuChrome()end
local function menuColor()end
local function panelBorder()return 90,90 end
]]
local F,drawn=assert(load(prefix..grab("local Field22={}","local function navigation(mod)").."\nreturn Field22,drawn"))()
local g={save={inventory={HM01=1,HM05=1,OLD_ROD=1,SUPER_ROD=1,TM_DIG=1},pcItems={HM02=1},party={{species="MACHOP",moves={{id="DIG"}}}},lastHeal={}},data={items={TM_DIG={machine={kind="TM",move="DIG"}}},pokemon={MACHOP={tmhm={"DIG"}}}},overworld={map={id="ROCK_TUNNEL",def={tileset="CAVERN"}},player={}},input={pressed={}},stack={}}
function g.overworld:beginTeleportOut()self.warp=(self.warp or 0)+1 end
g.stack.states={g.overworld}
function g.stack:top()return self.states[#self.states]end
function g.stack:push(x)table.insert(self.states,x)end
function g.stack:pop()return table.remove(self.states)end
function g.input:wasPressed(k)return self.pressed[k]end
local native={{id="fish",rods={{id="OLD_ROD"},{id="GOOD_ROD"}}},{id="flash"}}
local fly=false;local calls={}
local mod={world={availableFieldActions=function()return native end,canFly=function()return fly end,useFieldAction=function(_,id,args)calls[#calls+1]={id=id,rod=args and args.rod}end},ui={push=function(_,id,args)calls[#calls+1]={id=id,args=args}end}}
local prefs={field_dig_mode=1,field_teleport_mode=1}
local function pref(_,k)return prefs[k]end
local function rowmap(rows)local m={};for _,r in ipairs(rows)do m[r.id]=r end;return m end
local r=rowmap(F.fieldMoveRows(mod,pref,g))
eq(r.CUT.enabled,false);eq(r.FLASH.enabled,true);eq(r.FLY.enabled,false);eq(r.DIG.enabled,true);eq(r.SURF,nil);eq(r.TELEPORT,nil)
local fish=rowmap(F.fishingRows(mod,pref,g))
eq(fish.OLD_ROD.enabled,true);eq(fish.GOOD_ROD.enabled,false);eq(fish.GOOD_ROD.status,"NOT ACQUIRED");eq(fish.SUPER_ROD.enabled,false)
local function choose(id)
 local top=g.stack:top();for i,r in ipairs(top.rows)do if r.id==id then top.index=i;break end end
 g.input.pressed={a=true};top:update();g.input.pressed={}
end
F.openActionPanel(mod,pref,g,false)
local top=g.stack:top();choose("CUT");eq(g.stack:top(),top);eq(#calls,0)
love={graphics={push=function()end,pop=function()end,translate=function()end,scale=function()end,rectangle=function()end}}
F.drawActionPanel(g,{},pref);eq(drawn.CUT[1],.42);eq(drawn.FLASH[1],.12)
choose("DIG");eq(g.stack:top(),g.overworld);eq(g.overworld.warp,1)
F.openActionPanel(mod,pref,g,false);native={};choose("FLASH");eq(#calls,0);eq(g.stack:top().cpFieldActionPanel,true)
g.input.pressed={b=true};g.stack:top():update();g.input.pressed={}
fly=true;F.openActionPanel(mod,pref,g,false);choose("FLY");eq(calls[1].id,"TownMap");eq(calls[1].args.fly,true)
native={{id="fish",rods={{id="OLD_ROD"},{id="SUPER_ROD"}}}}
F.openActionPanel(mod,pref,g,true);top=g.stack:top();choose("GOOD_ROD");eq(g.stack:top(),top);eq(#calls,1);choose("SUPER_ROD");eq(calls[2].id,"fish");eq(calls[2].rod,"SUPER_ROD");eq(g.stack:top(),g.overworld)
F.openActionPanel(mod,pref,g,true);g.save.inventory.OLD_ROD=nil;choose("OLD_ROD");eq(#calls,2);eq(g.stack:top().cpFieldActionPanel,true)
g.input.pressed={b=true};g.stack:top():update();g.input.pressed={}
g.overworld.map.def.tileset="OVERWORLD";r=rowmap(F.fieldMoveRows(mod,pref,g));eq(r.DIG.enabled,false)
local labels={};for _,r in ipairs(F.registerable(g,true))do labels[r.id]=r.label end
eq(labels["@MENU_HM"],"FIELD MOVES");eq(labels["@MENU_FISHING"],"FISHING")
for _,r in ipairs(F.registerable(g,false))do eq(r.id=="@MENU_FISHING",false);eq(r.id=="@MENU_HM",false)end
local fixed,attach=assert(load(grab("local function safeMargin(","-- Every mod panel").."\nreturn fixedRadarPosition,attachedRadarPosition"))()
for _,bounds in ipairs({{{kind="local",left=20,top=20,right=80,bottom=100}},{{kind="local",left=20,top=20,right=230,bottom=190}},{{kind="local",left=180,top=100,right=300,bottom=230}}}) do
 local x,y,s=attach(bounds,640,360,18,180,120,1)
 eq(s,1);eq(x>=18 and y>=18 and x+180<=622.00001 and y+120<=342.00001,true)
 for _,b in ipairs(bounds)do eq(x>=b.right+18-1e-6 or x+180<=b.left-18+1e-6 or y>=b.bottom+18-1e-6 or y+120<=b.top-18+1e-6,true)end
 local px,py,ps=fixed(bounds,640,360,{x=18,y=18,w=604,h=324},180,120,1,function()return 18,18 end);eq(ps,1);eq(px~=nil and py~=nil,true)
end
print("PASS FIELD MOVES, FISHING, fixed radar: "..n.." assertions")
