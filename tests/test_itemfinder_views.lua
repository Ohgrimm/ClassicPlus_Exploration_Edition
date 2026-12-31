-- Original fixtures: exercise the exact R29 renderer functions, no game data.
local checks=0
local function check(v,msg)checks=checks+1;assert(v,msg or ("check "..checks))end
local function eq(a,b,msg)check(a==b,(msg or "").." expected "..tostring(b).." got "..tostring(a))end
local f=assert(io.open("main.lua"));local src=f:read("*a");f:close()
local a=assert(src:find("local function mapItemfinderView",1,true))
local b=assert(src:find("-- R19: reserve",a,true))
local view=assert(load(src:sub(a,b-1).."\nreturn mapItemfinderView"))()
for _,active in ipairs({true,false}) do
 for _,dr in ipairs({true,false}) do
  for choice=0,2 do
   local want=not active and "off" or choice==1 and "ground" or choice==2 and "hidden" or dr and "hidden" or "ground"
   eq(view(active,dr,choice),want)
  end
 end
end
-- Hidden positions use native field data, skip collected items, do not
-- expose ground pickups or create imaginary targets.
a=assert(src:find("    local function hiddenItems(",1,true))
b=assert(src:find("    -- Refresh visible item markers",a,true))
local makeHidden=assert(load("return function(game,pos)\n"..src:sub(a,b-1).."\nreturn hiddenItems end"))()
local game={data={field={hiddenItems={TEST={{x=1,y=2,item="A"},{x=2,y=2,item="B"},{x=9,y=9,item="C"},{x="bad",y=0}}},hiddenCoins={TEST={{x=0,y=0},{x=3,y=4}}}}},save={hiddenTaken={TEST_2_2=true}}}
local hiddenItems=makeHidden(game,{mapId="TEST"})
local t,i,c=hiddenItems(true);eq(#t,4);eq(i,2);eq(c,2)
eq(t[1].x,1);eq(t[2].x,9);eq(t[3].coin,true)
local only,ni,nc=hiddenItems(false);eq(#only,2);eq(ni,2);eq(nc,0)
game.save.hiddenTaken.TEST_1_2=true
local collected=hiddenItems(false);eq(#collected,1);game.save.hiddenTaken.TEST_1_2=nil
-- Test actual drawing: square pulses are exact-coordinate, with radius
-- clipped at edges; far targets never get a false projected position.
a=assert(src:find("    local function drawHiddenTargets(",1,true))
b=assert(src:find("    if finder then",a,true))
local make=assert(load("return function(hiddenItems,love,x,y,sx,sy,cx,cy,radius,bx,by,rw,rh,u,inside,color,a,g)\n"..src:sub(a,b-1).."\nreturn drawHiddenTargets end"))()
local hits={};local alphas={}
local g={circle=function(mode,x,y,r)hits[#hits+1]={mode=mode,x=x,y=y,r=r}end,setLineWidth=function()end}
local time=0
local function draw(mode)
 hits={};alphas={}
 local draw=make(hiddenItems,{timer={getTime=function()return time end}},0,0,10,10,25,25,25,0,0,5,5,10,
 function(x,y,r)return x-r>=0 and y-r>=0 and x+r<=50 and y+r<=50 end,
 function(_,alpha)alphas[#alphas+1]=alpha end,1,g)
 local i,c=draw(mode);eq(i,2);eq(c,2)
end
draw(false)
eq(#hits,11) -- 3 layers for item, 4 each for two coins; far item omitted
eq(hits[1].x,15);eq(hits[1].y,25)
eq(hits[4].x,5);eq(hits[4].y,5);eq(hits[8].x,35);eq(hits[8].y,45)
for _,hit in ipairs(hits) do
 check(hit.x+hit.r<=50 and hit.y+hit.r<=50 and hit.x-hit.r>=0 and hit.y-hit.r>=0,"exact clipped bounds")
end
local firstAlpha=alphas[3];time=math.pi/14;draw(false);check(alphas[3]>firstAlpha,"pulse changes with time")
draw(true);eq(#hits,14) -- Dragon still indicates distant targets
local rim=hits[4];check(rim.x<50 and rim.y<50 and rim.x~=95,"Dragon directional rim")
-- Counter code is independent of activation and drawing, including data
-- fallback when mapOverview cannot expose marker metadata.
a=assert(src:find('    local hiddenSuffix=""',1,true))
b=assert(src:find("    local function drawGroundItems",a,true))
local counts=assert(load("return function(value,game,pos,live,hiddenItems,areaCounts)\n"..src:sub(a,b-1).."\nreturn appendAreaCounts end"))()
local live={markers={{kind="hidden"},{kind="item"},{kind="item"}}}
local function areaCounts()return 2,3,4 end
local function label(on,source,markers)
 local append=counts(function()return on end,source,{mapId="TEST"},markers,makeHidden(source,{mapId="TEST"}),areaCounts)
 local parts={};append(parts);return table.concat(parts," ")
end
eq(label(true,game,live),"C=2 T=3 E=4 ?=2")
eq(label(false,game,live),"C=2 T=3 E=4")
eq(label(true,{data={},save={}},live),"C=2 T=3 E=4 ?=1")
eq(label(true,game,nil),"C=2 T=3 E=4 ?=2")
-- Both actual map paths call the shared counter builder. Hidden terrain
-- overlay comes after fog, with no old automatic START labels.
check(src:find('addNumber(nav,"ITEMFINDER VIEW",p.."_itemfinder_view",0,0,2,1)',1,true))
check(src:find('elseif k:match("_itemfinder_view$") then v=({"AUTO","GROUND","HIDDEN"})[opt(k)+1]',1,true))
check(src:find('local finder=dragon and hiddenMode',1,true))
check(src:find('if finderView~="ground" or not value("show_items") then return end',1,true))
check(src:find('drawHiddenTargets(false)',1,true))
check(src:find('drawHiddenTargets(true)',1,true))
eq(select(2,src:gsub("appendAreaCounts%(parts%)","")),3)
check(not src:find("if preview and not dragon and itemfinderActive then",1,true))
print("PASS: "..checks.." Itemfinder view assertions (synthetic geometry, markers, mode selection, counters)")
