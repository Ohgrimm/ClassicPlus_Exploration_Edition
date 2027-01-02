local path=arg[1] or "cpfix9/Exploration/main.lua";local f=assert(io.open(path));local src=f:read("*a");f:close()
local function grab(a,b)local i=assert(src:find(a,1,true));local j=assert(src:find(b,i+#a,true));return src:sub(i,j-1)end
local prefix=[[
 local function cpLabel(s)return s end
 local function bagHas(g,id)return (g.save.inventory[id] or 0)>0 end
 local function hasTownMap()return true end
 local dexUnlocked={}
]]
local F=assert(load(prefix..grab("local Field22={}","local function navigation(mod)").."\nreturn Field22"))()
local n=0;local function eq(a,b) n=n+1;assert(a==b,"check "..n..": "..tostring(a).." ~= "..tostring(b))end
local prefs={};local function pref(_,k)return prefs[k]end
local a={species="A",moves={{id="TACKLE",pp=10}}};local b={species="B",moves={{id="TELEPORT",pp=4}}};local c={species="C",moves={{id="DIG",pp=3}}}
local ow={map={id="MT_MOON_1F",def={tileset="CAVERN"}},player={},beginTeleportOut=function(self)self.warps=(self.warps or 0)+1 end}
local stack={states={ow}};function stack:top()return self.states[#self.states]end;function stack:pop()table.remove(self.states)end
local g={save={party={a},inventory={},pcItems={},lastHeal={}},data={pokemon={A={tmhm={"DIG",{move="TELEPORT"}}},B={tmhm={}},C={tmhm={}}},items={TM_D={machine={kind="TM",move="DIG"}},TM_T={machine={kind="TM",move="TELEPORT"}},FAKE={machine={kind="HM",move="DIG"}}}},overworld=ow,stack=stack,input={state={}}}
eq(F.escapeUser(g,pref,"DIG"),nil);prefs.field_dig_mode=0;g.save.inventory.TM_D=1;eq(F.escapeUser(g,pref,"DIG"),nil)
prefs.field_dig_mode=1;eq(F.escapeUser(g,pref,"DIG"),a);eq(F.escapeUser(g,pref,"TELEPORT"),nil)
g.save.inventory.TM_D=nil;g.save.pcItems.TM_D=1;eq(F.escapeUser(g,pref,"DIG"),a)
g.save.pcItems.TM_D=nil;g.save.inventory.FAKE=1;eq(F.escapeUser(g,pref,"DIG"),nil)
prefs.field_dig_mode=2;eq(F.escapeUser(g,pref,"DIG"),a);eq(F.escapeUser(g,pref,"TELEPORT"),nil)
prefs.field_teleport_mode=2;eq(F.escapeUser(g,pref,"TELEPORT"),a)
g.save.party={b};eq(F.escapeUser(g,pref,"DIG"),nil);eq(F.escapeUser(g,pref,"TELEPORT"),b);prefs.field_teleport_mode=0;eq(F.escapeUser(g,pref,"TELEPORT"),b)
g.save.party={a,c};prefs.field_dig_mode=0;eq(F.escapeUser(g,pref,"DIG"),c);eq(F.escapeUser(g,pref,"DIG",a),nil)
prefs.field_dig_mode=2;eq(F.escapeUser(g,pref,"DIG",a),a);eq(F.escapeUser(g,pref,"DIG",b),nil)
eq(F.escapeAllowed(g,"DIG"),true);eq(F.escapeAllowed(g,"TELEPORT"),false);eq(F.useEscape(g,pref,"DIG"),true);eq(ow.warps,1);eq(c.moves[1].pp,3)
g.save.lastHeal=nil;eq(F.useEscape(g,pref,"DIG"),false);g.save.lastHeal={}
g.save.safari=true;eq(F.useEscape(g,pref,"DIG"),false);g.save.safari=nil;ow.map.id="AGATHAS_ROOM";eq(F.useEscape(g,pref,"DIG"),false)
ow.map.id="ROUTE_1";ow.map.def.tileset="OVERWORLD";g.save.party={a};prefs.field_teleport_mode=2;eq(F.escapeAllowed(g,"TELEPORT"),true);eq(F.escapeAllowed(g,"DIG"),false)
g.cpEditionBridgeV1={items={fieldEscapeMap=function(_,m,move)return m.id=="SILPH_CO_1F" and move=="TELEPORT"end}}
ow.map.id="SILPH_CO_1F";ow.map.def.tileset="FACILITY";eq(F.escapeAllowed(g,"TELEPORT"),true)
ow.player.moving=true;eq(F.useEscape(g,pref,"TELEPORT"),false);ow.player.moving=false
local party={screenId="PartyMenu",game=g};stack.states={ow,party};eq(F.useEscape(g,pref,"TELEPORT",a,party),true);eq(stack:top(),ow);eq(ow.warps,2)
g.save.inventory.TM_T=1;prefs.field_teleport_mode=1;eq(F.useEscape(g,pref,"TELEPORT"),true);eq(g.save.inventory.TM_T,1);eq(a.moves[1].id,"TACKLE")
local field,battle={},{};for _,r in ipairs(F.registerable(g,true))do field[r.id]=true end;for _,r in ipairs(F.registerable(g,false))do battle[r.id]=true end
eq(field["@FIELD_DIG"],true);eq(field["@FIELD_TELEPORT"],true);eq(battle["@FIELD_DIG"],nil);eq(battle["@FIELD_TELEPORT"],nil)
-- Real raw controller invokes contextual actions and only one warp per press/release.
local mod={log={warn=function(_,_,e)error(e)end},world={availableFieldActions=function()return {}end}}
local raw=F.rawController(mod,pref)
prefs.registered_dungeon_x="@FIELD_TELEPORT";local joy={};local function edge(b,phase)raw(function()end,g,{button=b,phase=phase,joystick=joy})end
local before=ow.warps;edge("x","pressed");eq(ow.warps,before);edge("x","released");eq(ow.warps,before+1)
edge("x","released");eq(ow.warps,before+1)
-- Real party submenu chain and eligibility hook; preserve standard entries.
local hooks,evt={},{}
mod.hooks={wrap=function(_,key,fn)local old=hooks[key];hooks[key]=function(next,...)return fn(old and function(...)return old(next,...)end or next,...)end end}
mod.events={on=function(_,key,fn)evt[key]=fn end}
F.worldFeatures(mod,pref);evt["game.ready"]({game=g})
local ret=hooks["fieldmove.eligibility"](function()return nil end,"TELEPORT",{save=g.save,data=g.data});eq(ret,a)
stack.states={ow,party};local rows={{label="STATS",action="stats"},{label="SWITCH",action="switch"},{label="CANCEL",action="cancel"}}
local new=hooks["ui.party.submenu"](function(_,r)return r end,g,rows,a,{overworld=ow})
local warp;for _,r in ipairs(new)do if r.move=="TELEPORT" then warp=r end end;eq(type(warp.onSelect),"function");warp.onSelect(a,g);eq(stack:top(),ow);eq(g.save.inventory.TM_T,1)
local bad=hooks["ui.party.submenu"](function(_,r)return r end,g,rows,a,{overworld=ow,battle=true});eq(bad,rows)
print("PASS field escapes, contextual actions, Party and native eligibility: "..n.." assertions "..path)
