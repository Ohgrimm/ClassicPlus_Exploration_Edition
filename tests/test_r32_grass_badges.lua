-- R32: original synthetic cells and graphics recorder; no engine/ROM/assets.
local checks=0
local function check(v,msg) checks=checks+1;assert(v,msg or tostring(checks)) end
local function eq(a,b,msg) check(a==b,(msg or "").." expected "..tostring(b).." got "..tostring(a)) end
local function near(a,b) check(math.abs(a-b)<1e-7) end
local f=assert(io.open("main.lua"));local src=f:read("*a");f:close()
local calls,current,width={},nil,1
local g={}
local function record(kind,...)
 calls[#calls+1]={kind=kind,args={...},color=current,width=width}
end
g.rectangle=function(...) record("rectangle",...) end
g.circle=function(...) record("circle",...) end
g.line=function(...) record("line",...) end
g.setLineWidth=function(n) width=n end
local function color(c,a) current={c[1],c[2],c[3],a} end
local function extract(first,last,ret,prefix)
 local a=assert(src:find(first,1,true)); local b=assert(src:find(last,a+1,true))
 return assert(load("local g,color=...\n"..(prefix or "")..src:sub(a,b-1).."\nreturn "..ret))(g,color)
end
local draw=extract("  function markerOps.drawTallGrass(","  local function localMap(","markerOps.drawTallGrass","local markerOps={}\n")
local badge=extract("  local function pendingBadge(","  local function tradeNpcGlyph(","pendingBadge")
local o={width=5,height=4}
local grass={["1:1"]=true,["3:2"]=true}
local function native(_,x,y) check(x>=0 and x<o.width and y>=0 and y<o.height,"no border-filler classification");return grass[x..":"..y] or false end
local map={isGrassCell=native,isGrass=function()error("native predicate must win")end,isGrassAt=function()error("native predicate must win")end}
local inks={{.19,.63,.23},{.26,.65,.23},{.10,.74,.22}}
local function run(m,scale,ox,oy,rw,rh,w,h,ink)
 calls={};width=1;draw(m,o,ox,oy,rw,rh,w,h,scale,0,0,-ox*scale,-oy*scale,w*scale/o.width,h*scale/o.height,ink,.7);eq(width,1)
 return calls
end
for _,ink in ipairs(inks) do
 for _,detail in ipairs({1,2,4}) do
  local w,h=o.width*detail,o.height*detail
  for _,scale in ipairs({.25,1,4,8}) do
   local a=run(map,scale,0,0,w,h,w,h,ink)
   local rectangles,lines=0,0
   for _,c in ipairs(a) do
    eq(c.color[4],.7)
    if c.kind=="rectangle" then
     rectangles=rectangles+1
     eq(c.color[1],ink[1]);eq(c.color[2],ink[2]);eq(c.color[3],ink[3])
     local x,y=rectangles==1 and 1 or 3,rectangles==1 and 1 or 2
     near(c.args[2],x*detail*scale);near(c.args[3],y*detail*scale)
     near(c.args[4],detail*scale);near(c.args[5],detail*scale)
    elseif c.kind=="line" then
     lines=lines+1;check(c.color[2]>.9);check(c.width>=.7 and c.width<=1.5)
    end
   end
   eq(rectangles,2);eq(lines,scale*detail>=4 and 2 or 0)
  end
 end
end
-- Partial cells/zoom, including a window extending beyond map edges.
local a=run(map,8,1.5,.5,2,2,5,4,inks[1])
eq(#a,4);near(a[1].args[2],0);near(a[1].args[3],4);near(a[1].args[4],4)
near(a[3].args[2],12);near(a[3].args[3],12);near(a[3].args[4],4);near(a[3].args[5],4)
a=run(map,4,-2,-2,9,8,5,4,inks[1]);eq(#a,4)
-- Read current grass every render; a cut patch disappears immediately.
grass["1:1"]=nil;eq(#run(map,4,0,0,5,4,5,4,inks[1]),2)
grass["3:2"]=nil;eq(#run(map,4,0,0,5,4,5,4,inks[1]),0)
-- Fallback only from actual runtime tileset metadata or existing API forms.
local fallback={tileset={grassTile=71},cellTile=function(_,x,y)return x==2 and y==2 and 71 or 70 end}
eq(#run(fallback,4,0,0,5,4,5,4,inks[1]),2)
fallback.tileset.grassTile=nil;eq(#run(fallback,4,0,0,5,4,5,4,inks[1]),0)
fallback.isGrassAt=function(_,x,y)return x==0 and y==0 end;eq(#run(fallback,4,0,0,5,4,5,4,inks[1]),2)
eq(#run({},4,0,0,5,4,5,4,inks[1]),0)
eq(#run(nil,4,0,0,5,4,5,4,inks[1]),0)
-- Both glyphs fill the same badge footprint and have a large separated dot.
for _,r in ipairs({2.5,3,5,10,20}) do
 for _,kind in ipairs({"event","trade"}) do
  calls={};width=1;badge(20,30,r,.8,kind);eq(width,1);eq(#calls,4)
  local back,fill,stem,dot=calls[1],calls[2],calls[3],calls[4]
  eq(back.kind,"rectangle");near(back.args[4],2*r+2);near(fill.args[4],2*r)
  eq(fill.color[1],kind=="event" and 1 or .45)
  eq(dot.kind,"circle");near(dot.args[4],r*.23);near(dot.args[3],30+r*.58)
  check(stem.color[1]<.2 and stem.color[2]<.2 and stem.color[3]<.2)
  if kind=="event" then
   eq(stem.kind,"rectangle");near(stem.args[4],r*.50);check(stem.args[3]+stem.args[5]<dot.args[3]-dot.args[4])
  else
   eq(stem.kind,"line");near(stem.width,r*.37)
   for i=1,#stem.args,2 do check(math.abs(stem.args[i]-20)+stem.width/2<r);check(math.abs(stem.args[i+1]-30)+stem.width/2<r) end
  end
  for _,c in ipairs(calls)do eq(c.color[4],.8)end
 end
end
-- Shared render path retains toggle, grid, fog and hidden-radar priority.
local localMap=assert(src:find("  local function localMap(",1,true))
local early=assert(src:find("    if finder then",localMap,true))
local ground=assert(src:find('    if value("show_tall_grass") then pcall(markerOps.drawTallGrass,',early,true))
local fog=assert(src:find('    if (value("fog") and not complete) or darkArea then',ground,true))
check(early<ground and ground<fog)
check(src:find("show_tall_grass=true",1,true))
check(src:find('"TALL GRASS","show_tall_grass"',1,true))
for _,s in ipairs({"{.19,.63,.23}","{.26,.65,.23}","{.10,.74,.22}"}) do check(src:find(s,ground-4000,true))end
-- R34 geometric R: contrast, stroke containment, graphics state restored.
local rematch=extract("  local function rematchGlyph(","  local function battleGlyph(","rematchGlyph")
for _,r in ipairs({2.5,3,5,10,20})do
 calls={};width=1;rematch(20,30,r,.8);eq(width,1);eq(#calls,4)
 eq(calls[1].kind,"circle");eq(calls[1].args[4],r+1)
 eq(calls[2].kind,"circle");eq(calls[2].args[4],r);eq(calls[2].color[1],1);eq(calls[2].color[2],1)
 for i=3,4 do
  local c=calls[i];eq(c.kind,"line");check(c.color[1]<.2);check(c.width>=.85)
  for j=1,#c.args,2 do check(math.sqrt((c.args[j]-20)^2+(c.args[j+1]-30)^2)+c.width/2<=r)end
 end
end
check(src:find("if rematch then markerOps.rematchGlyph",1,true))
check(src:find("if rematch then return rematchGlyph",1,true))
print("PASS: "..checks.." R32 grass and badge assertions (live predicate, clipping, palette/zoom matrix, glyph geometry)")
