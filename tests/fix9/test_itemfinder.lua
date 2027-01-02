local path=arg[1] or "cpfix9/Exploration/main.lua";local f=assert(io.open(path));local s=f:read("*a");f:close()
local function grab(a,b)local i=assert(s:find(a,1,true));local j=assert(s:find(b,i+#a,true));return s:sub(i,j-1)end
local prefix=[[
local mod,op,sp,custom,persist=...
local function bagHas(g,id)return (g.save.inventory[id] or 0)>0 end
local function bagPassiveHas()return true end
local function loadPreference()end
local function profile()return op end
local function startProfile()return sp end
local mode,previewLocal=0,false
]]
local hooks={}
local op={local_itemfinder_first=true};local sp={start_local_itemfinder_first=true};local custom={circle_map=false,start_circle_map=true};local n,persisted=0,0
local mod={hooks={wrap=function(_,k,f)hooks[k]=f end}}
local fn=assert(load(prefix..grab("local function mapItemfinderActive(","-- R19: reserve")..grab('  mod.hooks:wrap("item.use",function(next,game,battle,id,target,...)\n    if not battle and id=="ITEMFINDER"','  Field22.mapZoom=function').."\nreturn mapItemfinderActive,mapItemfinderView,nextItemfinderView"))
local active,view,nextView=fn(mod,op,sp,custom,function()persisted=persisted+1 end)
local function eq(a,b)n=n+1;assert(a==b,"check "..n..": "..tostring(a).." ~= "..tostring(b))end
local g={save={inventory={ITEMFINDER=1}}}
local a,auto=active(g,false,true);eq(a,false);eq(auto,false);eq(view(a,true,2),"off");eq(nextView("hidden",true),"off")
local native=0;local function use(battle,id) return hooks["item.use"](function()native=native+1;return "native"end,g,battle,id or "ITEMFINDER",nil)end
eq(use(false),"native");eq(op.local_itemfinder,true);eq(sp.start_local_itemfinder,true);eq(op.local_itemfinder_view,1);eq(sp.start_local_itemfinder_view,1);eq(custom.start_preview_mode,1)
eq(active(g,true,true),true);eq(use(false),"native");eq(op.local_itemfinder_view,2);eq(sp.start_local_itemfinder_view,2)
eq(use(false),"native");eq(op.local_itemfinder,false);eq(sp.start_local_itemfinder,false)
eq(active(g,false,true),false);eq(persisted,3);eq(use(true),"native");eq(persisted,3)
g.save.inventory.ITEMFINDER=nil;eq(use(false),"native");eq(persisted,3);eq(active(g,true,true),false);eq(native,5)
print("PASS Itemfinder manual-use-only and Ground/Hidden/Off: "..n.." assertions ["..path.."]")
