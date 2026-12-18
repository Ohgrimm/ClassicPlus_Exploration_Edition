local hudBounds={}
local dexOpen, radarOpen
local dexUnlocked=setmetatable({}, {__mode="k"})
local function hasTownMap(game)
  local flags=game and game.save and game.save.flags
  if type(flags)=="table" and flags.CLASSIC_PLUS_TOWN_MAP_RECEIVED==true then return true end
  local inv=game and game.save and game.save.inventory
  local n=type(inv)=="table" and inv.TOWN_MAP
  return n==true or (type(n)=="number" and n>0) or type(n)=="table"
end
local function normLabel(s) return tostring(s):upper():gsub("é","E"):gsub("É","E") end
local function navigation(mod)
  local mode = 0
  local loadedSave, menuRow, overview, cachedMap, renderError
  local settings, openSettings, custom = nil, nil, {}
  local previewLocal=false
  local explored, trails = {}, {}
  local function loadPreference(game)
    if loadedSave ~= game.save then
      loadedSave = game.save
      explored=mod.save:get("explored94",{}); if type(explored)~="table" then explored={} end; trails={}
      mode = mod.save:get("mapMode", mod.save:get("minimap", true) and 3 or 0)
      if type(mode) ~= "number" or mode < 0 or mode > 3 or mode % 1 ~= 0 then mode = 0 end
      overview, cachedMap = nil, nil
      custom = mod.save:get("navigationSettings", {})
      if type(custom) ~= "table" then custom = {} end
      if next(custom)==nil then custom.circle_map=true; custom.center_player=true end
      if not custom.hotfix0991 then
        custom.world_size=20; custom.world_alpha=80
        custom.fog_alpha=80; custom.fog_radius=4; custom.fog_threshold=80
        if type(custom.profiles)=="table" then
          for _,p in pairs(custom.profiles) do if type(p)=="table" then p.fog_alpha=80; p.fog_radius=4; p.fog_threshold=80 end end
          if type(custom.profiles.dragon)=="table" then custom.profiles.dragon.local_x=5; custom.profiles.dragon.local_y=5 end
        else custom.local_x=5; custom.local_y=5 end
        custom.hotfix0991=true; mod.save:set("navigationSettings",custom)
      end
      if not custom.hotfix0993 then
        custom.world_attach=2; custom.world_lower=false; custom.hotfix0993=true
        mod.save:set("navigationSettings",custom)
      end
      if not custom.radarLeftMigrated then
        if custom.radar_x==nil or custom.radar_x==95 then custom.radar_x=4 end
        custom.radarLeftMigrated=true
      end
    end
  end
  local function label()
    return "TOWN MAP"
  end
  mod.hooks:wrap("ui.start_menu.items", function(next, game, items)
    local playerName = game.save.player.name or "RED"
    loadPreference(game)
    dexUnlocked[game.save]=false
    for _,row in ipairs(items) do
      if normLabel(row.label)=="POKEDEX" and type(row.onSelect)=="function" then dexUnlocked[game.save]=true end
    end
    if not hasTownMap(game) then menuRow=nil; return next(game,items) end
    -- Record acquisition in the campaign save before freeing the bag slot.
    local save=game.save
    local flags=save.flags
    if type(flags)=="table" then
      flags.CLASSIC_PLUS_TOWN_MAP_RECEIVED=true
      if dexUnlocked[save] and not flags.CLASSIC_PLUS_DEXNAV_INITIALIZED then
        custom.dexnav_enabled=true; custom.start_preview=true; custom.radar_hud=true
        mod.save:set("navigationSettings",custom)
        flags.CLASSIC_PLUS_DEXNAV_INITIALIZED=true
      end
      if type(save.inventory)=="table" and save.inventory.TOWN_MAP then
        save.inventory.TOWN_MAP=nil
        if type(save.bagOrder)=="table" then
          for i=#save.bagOrder,1,-1 do
            if save.bagOrder[i]=="TOWN_MAP" then table.remove(save.bagOrder,i) end
          end
        end
      end
    end
    menuRow = {
      label = label(),
      onSelect = function() mod.ui.push(game, "TownMap") end
    }
    local anchor=playerName
    for _,row in ipairs(items) do
      if tostring(row.label):upper()=="SAVE" then anchor=row.label; break end
    end
    if custom.dexnav_enabled and dexOpen then
      for i,row in ipairs(items) do
        if normLabel(row.label)=="POKEDEX" and type(row.onSelect)=="function" then
          local original=row.onSelect
          local replacement={}; for k,v in pairs(row) do replacement[k]=v end
          replacement.label="DEXNAV"
          replacement.onSelect=function(...) local args={...}; dexOpen(game,function() original((table.unpack or unpack)(args)) end) end
          items[i]=replacement
          return next(game,items)
        end
      end
    end
    mod.ui.insertAfter(items, anchor, menuRow)
    return next(game, items)
  end)
  mod.hooks:wrap("save.write", function(next, game)
    mod.save:set("explored94",explored)
    return next(game)
  end)
  mod.hooks:wrap("input.step", function(next, game, dt)
    next(game, dt)
    local previewTop=game.stack:top()
    if previewTop and previewTop.startCloses and previewTop.items then
      loadPreference(game)
      if hasTownMap(game) and dexUnlocked[game.save] and custom.start_preview then
        if game.input:wasPressed("left") then previewLocal=false end
        if game.input:wasPressed("right") then previewLocal=true end
      end
    end
    if not game.input:wasPressed("select") then return end
    local top = game.stack:top()
    local row = top and top.items and top.items[top.index]
    if top and top.startCloses and row and
       (row == menuRow or row.label == label()) then
      loadPreference(game)
      if hasTownMap(game) and openSettings then openSettings(game) end
    end
  end)
  mod.events:on("map.entered", function() overview, cachedMap = nil, nil end)
  local defaults = { zoom_indoor=12, zoom_mode=1, zoom_tiles=24, local_size=40, local_alpha=80, local_x=5, local_y=5,
    world_size=20, world_alpha=80, world_x=95, world_y=5 }
  local toggles = {dexnav_enabled=false,start_preview=false,show_rival=true,show_tall_grass=true,fixed_map_size=true,center_player=true, circle_map=true, world_icons=true, important_doors=true, trail=true, fog=true, exits=true, player_direction=true, exploration_progress=true,show_boulders=true, show_cut=true, show_holes=true, show_stairs=true, show_elevators=true,stack_maps=false, swap=false, markers=true, detail=true, show_npcs=true, show_trainers=true, show_defeated=true, show_items=true, show_player=true, show_world_player=true, show_names=true, auto_palette=true, world_color=true, show_centers=true, show_marts=true, show_gyms=true, show_other_warps=true}
  local schema = {}
  for _, prefix in ipairs({"local", "world"}) do
    for _, spec in ipairs({{"size",15,60,5},{"alpha",20,100,5},{"x",0,100,5},{"y",0,100,5}}) do
      local key = prefix .. "_" .. spec[1]
      schema[#schema+1] = {key=key,type="number",label=prefix:upper().." "..spec[1]:upper(),default=defaults[key],min=spec[2],max=spec[3],step=spec[4]}
    end
  end
  schema[#schema+1] = {key="swap",type="toggle",label="SWAP MAPS",default=false}
  schema[#schema+1] = {key="markers",type="toggle",label="ENTRANCE MARKERS",default=true}
  schema[#schema+1] = {key="detail",type="toggle",label="HIGH DETAIL",default=true}
  for k,v in pairs(toggles) do
    if k~="swap" and k~="markers" and k~="detail" then schema[#schema+1]={key=k,type="toggle",label=k:upper():gsub("_"," "),default=v} end
  end
  schema[#schema+1]={key="zoom_mode",type="number",label="LOCAL ZOOM MODE (0 FIXED, 1 AUTO)",default=1,min=0,max=1,step=1}
  schema[#schema+1]={key="zoom_tiles",type="number",label="OUTDOOR VIEW TILES",default=24,min=8,max=48,step=2}
  schema[#schema+1]={key="zoom_indoor",type="number",label="INDOOR VIEW TILES",default=12,min=8,max=48,step=2}
  local extraPages={}
  local function addNumber(rows,label,key,default,min,max,step)
    defaults[key]=default; schema[#schema+1]={key=key,type="number",label=key,default=default,min=min,max=max,step=step}; rows[#rows+1]={label,key,min,max,step}
  end
  local function addToggle(rows,label,key,default)
    toggles[key]=default; schema[#schema+1]={key=key,type="toggle",label=key,default=default}; rows[#rows+1]={label,key}
  end
  for _,p in ipairs({"local","world"}) do
    local rows={}; extraPages[p.."label"]=rows
    addToggle(rows,"SHOW LABEL",p.."_label_on",true)
    addNumber(rows,"FONT SCALE",p.."_font",100,50,180,10)
    addNumber(rows,"LABEL WIDTH",p.."_label_width",100,40,100,5)
    addNumber(rows,"TEXT OPACITY",p.."_text_alpha",100,0,100,5)
    addNumber(rows,"BACKGROUND",p.."_bg_alpha",85,0,100,5)
    rows[#rows+1]={"BACK","back"}
  end
  table.insert(extraPages.worldlabel,#extraPages.worldlabel,{"ROUNDED LABEL","world_round"})
  toggles.world_round=true; schema[#schema+1]={key="world_round",type="toggle",label="WORLD ROUNDED LABEL",default=true}
  table.insert(extraPages.worldlabel,#extraPages.worldlabel,{"LOWER LABEL","world_lower"})
  toggles.world_lower=false; schema[#schema+1]={key="world_lower",type="toggle",default=false,label="LOWER LABEL"}
  table.insert(extraPages.worldlabel,#extraPages.worldlabel,{"ROUNDED CORNERS","world_corners"})
  toggles.world_corners=true; schema[#schema+1]={key="world_corners",type="toggle",default=true,label="WORLD ROUNDED CORNERS"}
  extraPages.fogpage={}
  addNumber(extraPages.fogpage,"FOG OPACITY","fog_alpha",80,50,100,5)
  addNumber(extraPages.fogpage,"REVEAL RADIUS","fog_radius",4,2,8,1)
  addToggle(extraPages.fogpage,"AUTO COMPLETE","fog_complete",true)
  addNumber(extraPages.fogpage,"COMPLETION %","fog_threshold",80,50,100,5)
  extraPages.fogpage[#extraPages.fogpage+1]={"BACK","back"}
  table.insert(extraPages.locallabel,#extraPages.locallabel,{"HIDDEN ITEM COUNT","hidden_item_count"})
  toggles.hidden_item_count=true; schema[#schema+1]={key="hidden_item_count",type="toggle",label="HIDDEN ITEM COUNT",default=true}
  table.insert(extraPages.locallabel,#extraPages.locallabel,{"ROUNDED LABEL","local_round"})
  toggles.local_round=false; schema[#schema+1]={key="local_round",type="toggle",label="ROUNDED LABEL",default=false}
  table.insert(extraPages.locallabel,#extraPages.locallabel,{"ARC LABEL","local_arc"})
  toggles.local_arc=true; schema[#schema+1]={key="local_arc",type="toggle",label="ARC LABEL",default=true}
  table.insert(extraPages.locallabel,#extraPages.locallabel,{"LOWER LABEL","local_lower"})
  toggles.local_lower=true; schema[#schema+1]={key="local_lower",type="toggle",default=true,label="LOCAL LOWER LABEL"}
  local lr=extraPages.locallabel
  local ringRows={}
  addToggle(ringRows,"EXTERNAL ARC","local_arc_external",true)
  addToggle(ringRows,"FULL RING","local_arc_full",true)
  addToggle(ringRows,"ROUNDED ARC","local_arc_round",false)
  addNumber(ringRows,"ARC LENGTH","local_arc_length",80,40,100,5)
  addNumber(ringRows,"RING GAP","local_arc_gap",0,0,12,1)
  addNumber(ringRows,"RING THICKNESS","local_arc_thickness",100,60,180,10)
  for i,row in ipairs(ringRows) do table.insert(lr,#lr,row) end
  defaults.world_attach=2; schema[#schema+1]={key="world_attach",type="number",label="WORLD ATTACH",default=2,min=0,max=4,step=1}
  addNumber({},"LINK GAP","world_link_gap",0,0,10,1)
  addToggle({},"AUTO SIZE","world_auto_size",true)
  local cats={"rival","npc","trainer","defeated","item","door","important","obstacle","player","world_player","world_forest","world_cave","world_league","world_landmark","connection"}
  extraPages.stylepage={}
  for _,c in ipairs(cats) do
    local key="style_"..c; local rows={}; extraPages[key]=rows
    extraPages.stylepage[#extraPages.stylepage+1]={c:upper():gsub("_"," "),key}
    addNumber(rows,"SIZE",c.."_size",100,25,250,5)
    addNumber(rows,"OPACITY",c.."_alpha",100,0,100,5)
    rows[#rows+1]={"BACK","back"}
  end
  extraPages.stylepage[#extraPages.stylepage+1]={"BACK","back"}
  extraPages.radarpage={}
  addToggle(extraPages.radarpage,"RADAR HUD","radar_hud",false)
  addNumber(extraPages.radarpage,"SIZE","radar_size",40,15,60,5)
  addNumber(extraPages.radarpage,"OPACITY","radar_alpha",80,10,100,5)
  addNumber(extraPages.radarpage,"POSITION X","radar_x",4,0,100,2)
  addNumber(extraPages.radarpage,"POSITION Y","radar_y",95,0,100,2)
  addToggle(extraPages.radarpage,"ROUNDED CORNERS","radar_round",true)
  addToggle(extraPages.radarpage,"HORIZONTAL","radar_horizontal",true)
  addToggle(extraPages.radarpage,"NO SPOILERS","radar_secret",true)
  for _,k in ipairs({"grass","cave","indoor","water","old_rod","good_rod","super_rod"}) do
    addToggle(extraPages.radarpage,k:upper():gsub("_"," "),"radar_show_"..k,true)
  end
  extraPages.radarpage[#extraPages.radarpage+1]={"BACK","back"}
  mod.options:define(schema)
  local profileKeys={}
  for _,entry in ipairs(schema) do
    local k=entry.key
    if k:match("^local_") or k:match("^zoom_") or k=="center_player" or k=="circle_radius" or k=="detail" or k=="auto_palette" or k=="fog" or k:match("^fog_") or k=="trail" then profileKeys[k]=true end
  end
  local function profile()
    if type(custom.profiles)~="table" then
      local old={}; for k in pairs(profileKeys) do if custom[k]~=nil then old[k]=custom[k] end end
      local dragon=custom.circle_map==true
      custom.profiles={classic={center_player=false,zoom_mode=1},dragon={center_player=true,zoom_mode=1,local_arc=true,local_arc_external=true,local_arc_full=true,local_arc_thickness=100}}
      local target=custom.profiles[dragon and "dragon" or "classic"]
      for k,v in pairs(old) do target[k]=v end
      for k in pairs(profileKeys) do custom[k]=nil end
    end
    local key=custom.circle_map and "dragon" or "classic"
    if type(custom.profiles[key])~="table" then custom.profiles[key]={} end
    return custom.profiles[key]
  end
  if not custom.navigation093 then
    profile()
    for _,p in pairs(custom.profiles) do
      if type(p)=="table" then p.circle_radius=nil; p.zoom_tiles=24; if p.fog_alpha==100 then p.fog_alpha=85 end end
    end
    custom.navigation093=true
    mod.save:set("navigationSettings",custom)
  end
  -- Migrate active profile navigation to shared settings, preserving its appearance.
  if not custom.navigation097 then
    local p=profile()
    for _,k in ipairs({"center_player","zoom_mode","zoom_tiles","zoom_indoor"}) do
      if p[k]~=nil then custom[k]=p[k] end
    end
    if custom.zoom_mode==2 then custom.zoom_mode=0; custom.center_player=true end
    custom.fixed_map_size=true
    custom.navigation097=true
    mod.save:set("navigationSettings",custom)
  end
  for _,k in ipairs({"center_player","zoom_mode","zoom_tiles","zoom_indoor"}) do profileKeys[k]=nil end
  local function put(k,v)
    if profileKeys[k] then profile()[k]=v else custom[k]=v end
  end
  local function value(k)
    if profileKeys[k] then
      local v=profile()[k]; if v~=nil then return v end
      if toggles[k]~=nil then return toggles[k] end
      return defaults[k]
    end
    if custom[k] ~= nil then return custom[k] end
    local v=mod.options:get(k)
    if v~=nil then return v end
    if toggles[k]~=nil then return toggles[k] end
    return defaults[k]
  end
  local limits={}; for _,e in ipairs(schema) do if e.type=="number" then limits[e.key]=e end end
  local function opt(k)
    local v=tonumber(value(k)) or defaults[k]; local e=limits[k]
    if e then if v~=v then v=e.default end; v=math.max(e.min,math.min(e.max,v)) end
    return v
  end
  local function clamp(v,a,b) return math.max(a,math.min(b,v)) end
  local function styled(c,r,a) return r*opt(c.."_size")/100,a*opt(c.."_alpha")/100 end
  local localBounds
  local function linkedSpan(W,H,lw,lh)
    local span=math.min(W,H)*opt("world_size")/100
    if value("world_auto_size") then span=math.min(math.min(W,H)*.60,math.max(lw,lh)*.50) end
    return span
  end
  local function linkedLabels()
    local ph=(love.graphics.getFont():getHeight()+4)*opt("world_font")/100+3
    return value("show_names") and value("world_label_on") and ph or 2, value("show_names") and value("world_lower") and ph or 2
  end
  local function layout(vp,prefix,w,h,scaleReference)
    local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
    local span=math.min(W,H)*clamp(opt(prefix.."_size"),15,60)/100
    local u=span/(scaleReference or math.max(w,h))
    u=math.min(u,(W-8)/w,(H-8)/h)
    local p=prefix
    if value("swap") then p=prefix=="local" and "world" or "local" end
    local margin=math.max(2,math.min(W,H)*.008)
    local px=clamp(opt(p.."_x"),0,100)/100
    local py=clamp(opt(p.."_y"),0,100)/100
    local plateH=value("show_names") and (love.graphics.getFont():getHeight()+7) or 0
    local x=clamp(W*px-w*u*clamp((px-.05)/.90,0,1),margin,math.max(margin,W-w*u-margin))
    local y=clamp(H*py+plateH-(h*u+plateH)*clamp((py-.05)/.90,0,1),margin+plateH,math.max(margin+plateH,H-h*u-margin))
    local attach=opt("world_attach")

    if attach>0 and mode==3 and prefix=="world" and localBounds then
      local B=localBounds; local gap=math.min(W,H)*opt("world_link_gap")/100
      local ph,lower=linkedLabels()
      u=linkedSpan(W,H,B.right-B.left,B.bottom-B.top)/math.max(w,h)
      local room=({H-B.bottom-gap-ph-lower-margin,B.top-gap-ph-lower-margin,W-B.right-gap-margin-4,B.left-gap-margin-4})[attach]
      u=math.min(u,math.max(0,room)/(attach<=2 and h or w),(W-2*margin-4)/w,(H-2*margin-ph-lower)/h)
      if u<=0 then return x,y,0,0 end
      if attach==1 then x=(B.left+B.right-w*u)/2; y=B.bottom+gap+ph
      elseif attach==2 then x=(B.left+B.right-w*u)/2; y=B.top-gap-lower-h*u
      elseif attach==3 then x=B.right+gap+2; y=(B.top+B.bottom-h*u+ph-lower)/2
      else x=B.left-gap-w*u-2; y=(B.top+B.bottom-h*u+ph-lower)/2 end
      x=clamp(x,margin,math.max(margin,W-w*u-margin)); y=clamp(y,margin+ph,math.max(margin+ph,H-h*u-lower-margin))
    end
    return x,y,u,clamp(opt(prefix.."_alpha"),20,100)/100
  end
  local g=love.graphics
  local function color(c,a) g.setColor(c[1],c[2],c[3],a) end
  local function dot(x,y,r,a)
    color({1,1,1},a); g.circle("fill",x,y,r+1)
    color({.92,.12,.15},a); g.circle("fill",x,y,r)
  end
  local function frame(x,y,w,h,a)
    color({.12,.18,.14},a); g.rectangle("fill",x-2,y-2,w+4,h+4)
  end
  local shades={{.94,.88,.70},{.63,.77,.40},{.35,.55,.29},{.18,.32,.22}}
  local function palette(pos)
    local id=tostring(pos.mapId):lower():gsub("[^a-z0-9]","")
    if id:find("cave") or id:find("mtmoon") or id:find("rocktunnel") or id:find("victoryroad") or id:find("seafoam") then
      return {{.90,.80,.63},{.69,.55,.40},{.48,.36,.26},{.26,.20,.16}}
    end
    if id:find("forest") then return {{.86,.84,.60},{.51,.68,.34},{.25,.46,.23},{.12,.28,.16}} end
    if id:match("city$") or id:match("town$") or id:match("route%d+$") then return shades end
    return {{.94,.95,.96},{.72,.79,.85},{.43,.54,.65},{.23,.30,.40}}
  end
  local function warpColor(dest)
    local d=tostring(dest or ""):lower():gsub("[^a-z0-9]","")
    if d:find("pokecenter",1,true) or d:find("pokemoncenter",1,true) then return {1,.18,.20},"+" end
    if d:find("mart",1,true) then return {.15,.48,1},"M" end
    if d:find("gym",1,true) then return {.65,.30,.9},"G" end
    if d:find("cave",1,true) or d:find("tunnel",1,true) or d:find("mtmoon",1,true) or d:find("victoryroad",1,true) then return {.28,.24,.22},"C" end
    if d:find("bill") or d:find("oakslab") or d:find("mrfuji") or d:find("pokemonfanclub") or d:find("bikeshop") then return {1,.85,.20},"!" end
    return {1,.68,.18},nil
  end
  local function plate(x,y,w,a,name,p,circular,lower)
    if not lower and not value(p.."_label_on") then return end
    local f=g.getFont(); name=tostring(name):upper()
    local ww=w*opt(p.."_label_width")/100; x=x+(w-ww)/2; w=ww
    local scale=math.min(opt(p.."_font")/100,w/math.max(1,f:getWidth(name)+8))
    if circular and p=="local" and value("local_arc") then
      local cx=x+w/2; local radius=w/(opt(p.."_label_width")/100)/2
      local cy=y+radius
      local external=value("local_arc_external")
      local half=1.35*opt("local_arc_length")/100
      local thick=math.min(radius*.65,(f:getHeight()+5)*opt(p.."_font")/100*opt("local_arc_thickness")/100)
      local gap=math.min(radius*.3,opt("local_arc_gap"))
      local rr=external and (radius+2+gap+thick/2) or math.max(1,radius-thick/2)
      scale=math.min(scale,rr*half*2/math.max(1,f:getWidth(name)+8))
      scale=math.min(scale,thick/math.max(1,f:getHeight()+2))
      local outer=rr+thick/2; local inner=math.max(0,rr-thick/2)
      local sweep=value("local_arc_full") and math.pi or half
      color({.12,.18,.14},opt(p.."_bg_alpha")/100)
      local segments=value("local_arc_full") and 96 or 40
      if not (lower and value("local_arc_full") and value("local_label_on")) then
      for i=0,segments-1 do
        local offset=lower and math.pi or 0; local t=offset-sweep+2*sweep*i/segments; local q=offset-sweep+2*sweep*(i+1)/segments
        g.polygon("fill",cx+math.sin(t)*outer,cy-math.cos(t)*outer,cx+math.sin(q)*outer,cy-math.cos(q)*outer,cx+math.sin(q)*inner,cy-math.cos(q)*inner,cx+math.sin(t)*inner,cy-math.cos(t)*inner)
      end
      if not value("local_arc_full") and value("local_arc_round") then
        for _,t in ipairs({-sweep,sweep}) do g.circle("fill",cx+math.sin(t+(lower and math.pi or 0))*rr,cy-math.cos(t+(lower and math.pi or 0))*rr,thick/2) end
      end
      end
      color({.96,.96,.83},opt(p.."_text_alpha")/100)
      local advance=-f:getWidth(name)*scale/2
      for i=1,#name do local ch=name:sub(i,i); local cw=f:getWidth(ch)*scale; local t=(advance+cw/2)/rr; g.print(ch,cx+math.sin(t)*rr,cy+(lower and 1 or -1)*math.cos(t)*rr,lower and -t or t,scale,scale,f:getWidth(ch)/2,f:getHeight()/2); advance=advance+cw end
      return
    end
    local h=(f:getHeight()+4)*scale; local yy=lower and y+3 or math.max(0,y-h-3)
    color({.12,.18,.14},opt(p.."_bg_alpha")/100); g.rectangle("fill",x,yy,w,h,value(p.."_round") and h/2 or 0)
    color({.96,.96,.83},opt(p.."_text_alpha")/100); g.print(name,x+(w-f:getWidth(name)*scale)/2,yy+2*scale,0,scale,scale)
  end
  local function areaName(game,pos)
    local tm=game.data and game.data.field and game.data.field.townMap
    local e=tm and (tm.locations or tm)[pos.mapId]
    if type(e)=="table" and type(e.name)=="string" then return e.name end
    return tostring(pos.mapId):gsub("(%l)(%u)","%1 %2"):gsub("_"," ")
  end
  local function obstacle(x,y,r,a,kind)
    local colors={boulder={.48,.36,.25},cut={.12,.65,.28},hole={.10,.10,.10},stairs={.85,.78,.55},elevator={.20,.65,.80}}
    color({.12,.12,.12},a); g.rectangle("fill",x-r-1,y-r-1,2*r+2,2*r+2)
    color(colors[kind],a); g.rectangle("fill",x-r,y-r,2*r,2*r)
    color({1,1,1},a)
    if kind=="stairs" then for i=0,2 do g.rectangle("fill",x-r+i*r*.6,y+r-i*r*.6,r*.6,math.max(1,r*.22)) end
    elseif kind=="elevator" then g.line(x-r*.6,y,x,y-r*.6,x+r*.6,y); g.line(x-r*.6,y+r*.2,x,y+r*.8,x+r*.6,y+r*.2)
    elseif kind=="cut" then g.line(x-r*.6,y-r*.6,x+r*.6,y+r*.6); g.line(x+r*.6,y-r*.6,x-r*.6,y+r*.6)
    elseif kind=="boulder" then g.circle("line",x,y,r*.65) end
  end
  local function warpKind(v,dest)
    local d=tostring(dest or ""):upper()
    local k=tostring(v and (v.kind or v.type) or ""):lower()
    if d:find("ELEVATOR",1,true) or k=="elevator" then return "elevator" end
    if k=="hole" or k=="fall" then return "hole" end
    if k=="stairs" or k=="stair" then return "stairs" end
  end
  local liveMarkers, markerTick, markerMap, actorWarned
  local function localMap(game,vp,pos,preview)
    if cachedMap ~= pos.mapId or not overview then overview=mod.world:mapOverview(); cachedMap=pos.mapId end
    local o=overview
    if not o or not o.rows or not o.width or not o.height or o.width<1 or o.height<1 then return end
    local rows,w,h=o.tileRows or o.rows,o.tileWidth or o.width,o.tileHeight or o.height
    if value("detail") and o.tileDetailRows then rows,w,h=o.tileDetailRows,o.tileDetailWidth,o.tileDetailHeight end
    if not w or not h or w<1 or h<1 then return end
    local zm=clamp(opt("zoom_mode"),0,1)
    local tiles=clamp(opt("zoom_tiles"),8,48)
    local aspectX,aspectY=w/o.width,h/o.height
    local id=tostring(pos.mapId):lower():gsub("[^a-z0-9]","")
    local indoor=not (id:match("city$") or id:match("town$") or id:match("route%d+$") or id:find("forest") or id:find("cave") or id:find("mtmoon") or id:find("rocktunnel") or id:find("victoryroad") or id:find("seafoam"))
    local reference=clamp(indoor and opt("zoom_indoor") or tiles,8,48)
    local span=reference
    if zm==1 then
      -- Map dimensions are in the same coordinate units as player position.
      local extent=math.max(o.width,o.height)
      local factor=clamp(math.sqrt(extent/reference),.80,1.25)
      span=clamp(reference*factor,8,48)
    end
    local rw,rh=span*aspectX,span*aspectY
    if value("circle_map") then local side=math.max(rw,rh); rw,rh=side,side end
    if not value("fixed_map_size") then
      rw,rh=math.min(rw,w),math.min(rh,h)
      if value("circle_map") then local side=math.max(rw,rh); rw,rh=side,side end
    end
    local scaleReference=not value("fixed_map_size") and math.max(aspectX,aspectY)*span or nil
    local bx,by,u,a=layout(vp,"local",rw,rh,scaleReference)
    local ox=clamp(math.floor(((tonumber(pos.x) or 0)+.5)*w/o.width-rw/2),math.min(0,(w-rw)/2),math.max(0,w-rw))
    local oy=clamp(math.floor(((tonumber(pos.y) or 0)+.5)*h/o.height-rh/2),math.min(0,(h-rh)/2),math.max(0,h-rh))
    local centered=value("center_player") and type(pos.x)=="number" and type(pos.y)=="number"
    if centered then
      ox=(pos.x+.5)*w/o.width-rw/2
      oy=(pos.y+.5)*h/o.height-rh/2
    end
    local ringPad=0
    if value("circle_map") and value("show_names") and (value("local_label_on") or value("local_lower")) and value("local_arc") and value("local_arc_external") then
      local r=math.min(rw*u,rh*u)/2
      ringPad=2+opt("local_arc_gap")+(g.getFont():getHeight()+5)*opt("local_font")/100*opt("local_arc_thickness")/100
      local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
      local cx0,cy0=bx+rw*u/2,by+rh*u/2
      local maxPad=math.max(0,math.min(W,H)/2-r-3)
      if ringPad>maxPad then
        local factor=math.max(.05,(math.min(W,H)/2-3)/(r+ringPad))
        local oldU=u; u=u*factor; bx=bx+rw*(oldU-u)/2; by=by+rh*(oldU-u)/2
        r=r*factor; ringPad=math.min(ringPad,math.max(0,math.min(W,H)/2-r-3))
        cx0,cy0=bx+rw*u/2,by+rh*u/2
      end
      local extent=r+ringPad+2
      bx=bx+clamp(cx0,math.min(extent,W/2),math.max(W-extent,W/2))-cx0
      by=by+clamp(cy0,math.min(extent,H/2),math.max(H-extent,H/2))-cy0
    end
    do
      local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
      local pad=value("circle_map") and math.max(2,ringPad) or 2
      local topPad=pad
      if not (value("circle_map") and value("local_arc")) and value("show_names") and value("local_label_on") then topPad=math.max(pad,g.getFont():getHeight()+7) end
      local p=value("swap") and "world" or "local"
      local margin=math.min(W,H)*.05
      local bottomPad=pad
      if not (value("circle_map") and value("local_arc")) and value("show_names") and value("local_lower") then bottomPad=math.max(pad,g.getFont():getHeight()+7) end
      local outerW,outerH=rw*u+2*pad,rh*u+topPad+bottomPad
      local left,top=margin+(W-outerW-2*margin)*clamp((opt(p.."_x")-5)/90,0,1),margin+(H-outerH-2*margin)*clamp((opt(p.."_y")-5)/90,0,1)
      local attach=mode==3 and opt("world_attach") or 0
      local ws=linkedSpan(W,H,outerW,outerH)
      local ph,lower=linkedLabels()
      local labels=ph+lower
      local gap=math.min(W,H)*opt("world_link_gap")/100
      if attach==1 then top=math.min(top,H-margin-outerH-gap-ws*.9-labels)
      elseif attach==2 then top=math.max(top,margin+gap+ws*.9+labels)
      elseif attach==3 then left=math.min(left,W-margin-outerW-gap-ws-4)
      elseif attach==4 then left=math.max(left,margin+gap+ws+4) end
      bx=clamp(left,margin,math.max(margin,W-outerW-margin))+pad
      by=clamp(top,margin,math.max(margin,H-outerH-margin))+topPad
    end
    if preview then
      rw,rh=w,h; ox,oy=0,0
      u=math.min(preview.w/w,preview.h/h)
      bx=preview.x+(preview.w-w*u)/2; by=preview.y+(preview.h-h*u)/2
      a=1; ringPad=0
    end
    local x,y=bx-ox*u,by-oy*u
    local function inside(px,py,r)
      return (px-r>=bx and py-r>=by and px+r<=bx+rw*u and py+r<=by+rh*u)
    end
    local circular=not preview and value("circle_map")
    local cx,cy=bx+rw*u/2,by+rh*u/2
    local radius=math.min(rw*u,rh*u)/2
    if circular then
      color({.12,.18,.14},a); g.circle("fill",cx,cy,radius+2)
      local ok=pcall(function() g.stencil(function() g.circle("fill",cx,cy,radius) end,"replace",1); g.setStencilTest("equal",1) end)
      if not ok then circular=false; frame(bx,by,rw*u,rh*u,a) end
    else frame(bx,by,rw*u,rh*u,a) end
    localBounds={left=circular and cx-radius or bx,right=circular and cx+radius or bx+rw*u,top=circular and cy-radius or by,bottom=circular and cy+radius or by+rh*u}
    if not circular and value("show_names") and value("local_label_on") then localBounds.top=localBounds.top-g.getFont():getHeight()-7 end
    if not (circular and value("local_arc")) and value("show_names") and value("local_lower") then localBounds.bottom=localBounds.bottom+g.getFont():getHeight()+7 end
    if circular and ringPad>0 then
      localBounds.left=localBounds.left-ringPad; localBounds.right=localBounds.right+ringPad
      localBounds.top=localBounds.top-ringPad; localBounds.bottom=localBounds.bottom+ringPad
    end
    hudBounds[#hudBounds+1]=localBounds
    do
      color({.32,.34,.32},a)
      g.rectangle("fill",bx,by,rw*u,rh*u)
    end
    local id=pos.mapId
    explored[id]=explored[id] or {}; trails[id]=trails[id] or {}
    local visited,trail=explored[id],trails[id]
    if type(pos.x)=="number" and type(pos.y)=="number" then
      local rr=opt("fog_radius")
      for dy=-rr,rr do for dx=-rr,rr do
        local xx,yy=pos.x+dx,pos.y+dy
        if dx*dx+dy*dy<=rr*rr and xx>=0 and yy>=0 and xx<o.width and yy<o.height then visited[xx..":"..yy]=true end
      end end
      local last=trail[#trail]
      if not last or last.x~=pos.x or last.y~=pos.y then
        trail[#trail+1]={x=pos.x,y=pos.y}; if #trail>40 then table.remove(trail,1) end
      end
    end
    local pal=value("auto_palette") and palette(pos) or shades
    for j=math.max(1,math.floor(oy)+1),math.min(h,math.ceil(oy+rh)) do
      local line=rows[j] or ""
      local cy=math.floor((j-1)*o.height/h)+1
      local terrain=o.rows[cy] or ""
      local i=math.max(1,math.floor(ox)+1)
      local limit=math.min(#line,math.ceil(ox+rw))
      while i<=limit do
        local function shade(k)
          local t=terrain:sub(math.floor((k-1)*o.width/w)+1,math.floor((k-1)*o.width/w)+1)
          if t=="~" then return 5 end
          return (tonumber(line:sub(k,k)) or (t==" " and 3 or 0))+1
        end
        local c=shade(i); local last=i+1
        while last<=limit and shade(last)==c do last=last+1 end
        color(pal[c] or {.25,.55,.85},a)
        local l,t=math.max(bx,x+(i-1)*u),math.max(by,y+(j-1)*u)
        local r,b=math.min(bx+rw*u,x+(last-1)*u),math.min(by+rh*u,y+j*u)
        if r>l and b>t then g.rectangle("fill",l,t,r-l,b-t) end
        i=last
      end
    end
    local sx,sy=w*u/o.width,h*u/o.height
    if value("show_tall_grass") then pcall(function()
      local map=game.overworld.map
      for yy=math.max(0,math.floor(oy*o.height/h)),math.min(o.height-1,math.ceil((oy+rh)*o.height/h)-1) do
        for xx=math.max(0,math.floor(ox*o.width/w)),math.min(o.width-1,math.ceil((ox+rw)*o.width/w)-1) do
          local grass=false
          if type(map.isGrass)=="function" then grass=map:isGrass(xx,yy)==true
          elseif type(map.isGrassAt)=="function" then grass=map:isGrassAt(xx,yy)==true end
          if grass then
            local l,t=math.max(bx,x+xx*sx),math.max(by,y+yy*sy)
            local rr,bb=math.min(bx+rw*u,x+(xx+1)*sx),math.min(by+rh*u,y+(yy+1)*sy)
            if rr>l and bb>t then
              color({.32,.49,.23},a); g.rectangle("fill",l,t,rr-l,bb-t)
              local px,py=(l+rr)/2,(t+bb)/2; local d=math.min(rr-l,bb-t)*.24
              color({.72,.84,.47},a); g.line(px-d,py-d,px,py+d,px,py-d,px,py+d,px+d,py-d)
            end
          end
        end
      end
    end) end
    if value("trail") then
      color({1,.95,.65},a*.8)
      for _,p in ipairs(trail) do local px,py=x+(p.x+.5)*sx,y+(p.y+.5)*sy; if inside(px,py,1) then g.circle("fill",px,py,math.max(.7,math.min(sx,sy)*.112)) end end
    end
    if value("markers") then
      local def=game.overworld.map and game.overworld.map.def
      local warps=def and def.warps or {}
      for _,m in ipairs(o.markers or {}) do
        if m.kind=="warp" and type(m.x)=="number" and type(m.y)=="number" then
          local dest, warp
          for _,v in ipairs(warps) do if v.x==m.x and v.y==m.y then warp=v; dest=v.destMap or v.map or v.targetMap or v.destination or v.toMap; break end end
          local c,tag=warpColor(dest)
          local visible=(tag=="!" and value("important_doors")) or (tag=="+" and value("show_centers")) or (tag=="M" and value("show_marts")) or (tag=="G" and value("show_gyms")) or ((tag==nil or tag=="C") and value("show_other_warps"))
          local kind=warpKind(warp,dest)
          if kind then visible=value("show_"..(kind=="hole" and "holes" or kind=="elevator" and "elevators" or "stairs")) end
          if visible then
          local px,py=x+(m.x+.5)*sx,y+(m.y+.5)*sy
          local r,a=styled(kind and "obstacle" or tag=="!" and "important" or "door",math.max(2,math.min(sx,sy)*.55),a)
          if inside(px,py,r+1) then
          if kind then obstacle(px,py,r,a,kind) else
          color({.12,.12,.12},a); g.rectangle("fill",px-r-1,py-r-1,2*r+2,2*r+2)
          color(c,a); g.rectangle("fill",px-r,py-r,2*r,2*r)
          if tag=="!" then color({.2,.15,.05},a); g.rectangle("fill",px-r*.15,py-r*.65,r*.3,r*.8); g.circle("fill",px,py+r*.55,r*.15) end
          if tag=="+" then color({1,1,1},a); g.rectangle("fill",px-r*.7,py-r*.18,r*1.4,r*.36); g.rectangle("fill",px-r*.18,py-r*.7,r*.36,r*1.4) end
          end
          end
          end
        end
      end
    end
    -- Read live cells, so cut trees disappear after cutting.
    if value("show_cut") then pcall(function()
      local map=game.overworld.map
      local ts=map.def.tileset
      if ts=="OVERWORLD" or ts=="GYM" then
        for cy=math.max(0,math.floor(oy*o.height/h)),math.min(o.height-1,math.ceil((oy+rh)*o.height/h)-1) do
          for cx=math.max(0,math.floor(ox*o.width/w)),math.min(o.width-1,math.ceil((ox+rw)*o.width/w)-1) do
            local tile=map:cellTile(cx,cy)
            if (ts=="OVERWORLD" and tile==0x3d) or (ts=="GYM" and tile==0x50) then
              local xx,yy=x+(cx+.5)*sx,y+(cy+.5)*sy
              local r,a=styled("obstacle",math.max(2,math.min(sx,sy)*.48),a)
              if inside(xx,yy,r+1) then obstacle(xx,yy,r,a,"cut") end
            end
          end
        end
      end
    end) end
    -- Refresh visible item markers independently of cached terrain.
    markerTick=(markerTick or 0)+1
    if markerMap~=pos.mapId or not liveMarkers or markerTick>=30 then
      liveMarkers=mod.world:mapOverview(); markerMap=pos.mapId; markerTick=0
    end
    local live=liveMarkers
    local hiddenSuffix=""
    if value("hidden_item_count") and live and type(live.markers)=="table" then
      local remaining=0
      for _,marker in ipairs(live.markers) do
        if marker.kind=="hidden" then remaining=remaining+1 end
      end
      if remaining>0 then hiddenSuffix=string.format(" (?=%d)",remaining) end
    end
    for _,m in ipairs(live and live.markers or {}) do
      if value("show_items") and m.kind=="item" and type(m.x)=="number" and type(m.y)=="number" then
        local px,py=x+(m.x+.5)*sx,y+(m.y+.5)*sy
        local r,a=styled("item",math.max(2,math.min(sx,sy)*.48),a)
        if inside(px,py,r+1) then
        color({.12,.12,.12},a); g.circle("fill",px,py,r+1)
        color({1,1,1},a); g.circle("fill",px,py,r)
        color({.9,.15,.15},a); g.arc("fill",px,py,r,math.pi,2*math.pi)
        color({.12,.12,.12},a); g.rectangle("fill",px-r,py-.5,2*r,1)
        end
      end
    end
    -- Only live mapped actors; no hidden or absent objects.
    local okActors, actorError=pcall(function()
      local def=game.overworld.map and game.overworld.map.def
      for _,obj in ipairs(def and def.objects or {}) do
        if obj.index and not obj.item and not obj.itemId and obj.sprite~="SPRITE_POKE_BALL" and obj.sprite~="SPRITE_POKEBALL" then
          local handle=mod.world:npc(pos.mapId,obj.index)
          if handle then
            local px,py=handle:position()
            if type(px)=="table" then px,py=px.x,px.y end
            if type(px)=="number" and type(py)=="number" and px>=0 and py>=0 and px<o.width and py<o.height then
              local id=pos.mapId.."_obj_"..obj.index
              local beaten=game.save.defeatedTrainers or {}
              local c={1,1,1}
              local flags=game.save.flags or {}
              local rivalFlag
              if pos.mapId=="ROUTE_22" then
                if obj.index==1 then rivalFlag="EVENT_BEAT_ROUTE22_RIVAL_1ST_BATTLE" elseif obj.index==2 then rivalFlag="EVENT_BEAT_ROUTE22_RIVAL_2ND_BATTLE" end
              elseif pos.mapId=="CERULEAN_CITY" and obj.index==1 then rivalFlag="EVENT_BEAT_CERULEAN_RIVAL"
              elseif pos.mapId=="SS_ANNE_2F" and obj.index==2 then rivalFlag="EVENT_BEAT_SS_ANNE_RIVAL"
              elseif pos.mapId=="SILPH_CO_7F" and obj.index==9 then rivalFlag="EVENT_BEAT_SILPH_CO_RIVAL" end
              local rival=tostring(obj.sprite or ""):upper():find("RIVAL",1,true)~=nil or tostring(obj.trainerClass or ""):upper():find("RIVAL",1,true)~=nil or tostring(obj.name or ""):upper()=="RIVAL"
              local battleActor=obj.trainerClass or rivalFlag
              local trainer=battleActor and not beaten[id] and not (rivalFlag and flags[rivalFlag])
              local visible=(trainer and value("show_trainers")) or (battleActor and not trainer and value("show_defeated")) or (not battleActor and value("show_npcs"))
              if trainer then c={.06,.06,.06} end
              local boulder=obj.pushable==true or (obj.pushable==nil and obj.sprite=="SPRITE_BOULDER")
              if boulder then
                local xx,yy=x+(px+.5)*sx,y+(py+.5)*sy
                local r,a=styled("obstacle",math.max(2,math.min(sx,sy)*.48),a)
                if value("show_boulders") and inside(xx,yy,r+1) then obstacle(xx,yy,r,a,"boulder") end
              elseif rival and value("show_rival") then
                local xx,yy=x+(px+.5)*sx,y+(py+.5)*sy
                local r,aa=styled("rival",math.max(3,math.min(sx,sy)*.55),a)
                if inside(xx,yy,r+1) and (not value("fog") or visited[px..":"..py]) then
                  color({1,1,1},aa); g.polygon("fill",xx,yy-r-1,xx+r+1,yy,xx,yy+r+1,xx-r-1,yy)
                  color({.22,.43,.9},aa); g.polygon("fill",xx,yy-r,xx+r,yy,xx,yy+r,xx-r,yy)
                end
              elseif visible then
              local r,a=styled(trainer and "trainer" or battleActor and "defeated" or "npc",math.max(2,math.min(sx,sy)*.38),a)
              local xx,yy=x+(px+.5)*sx,y+(py+.5)*sy
              if inside(xx,yy,r+1) then
              color({.45,.45,.45},a); g.circle("fill",xx,yy,r+1)
              color(c,a); g.circle("fill",xx,yy,r)
              end
              end
            end
          end
        end
      end
    end)
    if not okActors and not actorWarned then actorWarned=true; mod.log:warn("CP03 actors: %s",tostring(actorError)) end
    local complete=false
    if value("fog") and value("fog_complete") then
      local count=0
      for yy=0,o.height-1 do for xx=0,o.width-1 do if visited[xx..":"..yy] then count=count+1 end end end
      complete=count*100>=o.width*o.height*opt("fog_threshold")
    end
    if value("fog") and not complete then
      color({.46,.48,.45},opt("fog_alpha")/100)
      for yy=math.floor(oy*o.height/h),math.ceil((oy+rh)*o.height/h)-1 do
        for xx=math.floor(ox*o.width/w),math.ceil((ox+rw)*o.width/w)-1 do
          if not visited[xx..":"..yy] then
            local l,t=math.max(bx,x+xx*sx),math.max(by,y+yy*sy)
            local r,b=math.min(bx+rw*u,x+(xx+1)*sx),math.min(by+rh*u,y+(yy+1)*sy)
            if r>l and b>t then g.rectangle("fill",l,t,r-l,b-t) end
          end
        end
      end
    end
    -- Directional indicators for declared map connections, not exact exit coordinates unless supplied.
    if value("exits") then pcall(function()
      local def=game.overworld.map.def
      local connections=def.connections or o.connections or {}
      for key,c in pairs(connections) do
        local d=tostring(type(c)=="table" and (c.direction or c.dir or key) or key):lower()
        local dx,dy=0,0
        if d=="north" or d=="up" then dy=-1 elseif d=="south" or d=="down" then dy=1 elseif d=="west" or d=="left" then dx=-1 elseif d=="east" or d=="right" then dx=1 end
        if (dx~=0 or dy~=0) and c~=false then
          local r,aa=styled("connection",math.max(3,math.min(sx,sy)*.55),a)
          local px,py=bx+rw*u/2,by+rh*u/2
          local reachX,reachY=math.max(0,rw*u/2-r*1.6),math.max(0,rh*u/2-r*1.6)
          if circular then reachX=math.max(0,radius-r*1.6); reachY=reachX end
          px,py=px+dx*reachX,py+dy*reachY
          color({.15,.22,.15},aa); g.circle("fill",px,py,r*1.25)
          color({1,.93,.52},aa); g.polygon("fill",px+dx*r,py+dy*r,px-dx*r-dy*r*.7,py-dy*r+dx*r*.7,px-dx*r+dy*r*.7,py-dy*r-dx*r*.7)
        end
      end
    end) end
    if value("show_player") and type(pos.x)=="number" and type(pos.y)=="number" then
      local px,py=x+(pos.x+.5)*sx,y+(pos.y+.5)*sy
      local r,aa=styled("player",math.max(2,math.min(sx,sy)*.45),a)
      local d=tostring(pos.direction or pos.facing or ""):lower()
      local dx,dy=0,0
      if d=="up" or d=="north" then dy=-1 elseif d=="down" or d=="south" then dy=1 elseif d=="left" or d=="west" then dx=-1 elseif d=="right" or d=="east" then dx=1 end
      if value("player_direction") and (dx~=0 or dy~=0) then color({1,.25,.22},aa); g.polygon("fill",px+dx*r,py+dy*r,px-dx*r-dy*r,py-dy*r+dx*r,px-dx*r+dy*r,py-dy*r-dx*r) else dot(px,py,r,aa) end
    end
    if circular then g.setStencilTest() end
    if value("show_names") then
      local lx,ly,lw=circular and cx-radius or bx,circular and cy-radius or by,circular and radius*2 or rw*u
      plate(lx,ly,lw,a,areaName(game,pos),"local",circular)
      local parts={}
      if value("exploration_progress") then
        local n=0; for yy=0,o.height-1 do for xx=0,o.width-1 do if visited[xx..":"..yy] then n=n+1 end end end
        parts[#parts+1]=string.format("(MAP=%d%%)",complete and 100 or math.floor(100*n/(o.width*o.height)))
      end
      if hiddenSuffix~="" then parts[#parts+1]=hiddenSuffix:gsub("^%s+","") end
      if value("local_lower") and #parts>0 then plate(lx,circular and value("local_arc") and ly or ly+(circular and radius*2 or rh*u),lw,a,table.concat(parts," | "),"local",circular,true) end
    end
  end
  local function coords(e)
    if type(e)~="table" then return end
    local c=e.coords or e
    return tonumber(c.x or c.col),tonumber(c.y or c.row)
  end
  local art, artSource, artFailed
  local shader, shaderTried
  local function worldShader()
    if not shaderTried then
      shaderTried=true
      local ok,result=pcall(g.newShader, [[
        vec4 effect(vec4 tint, Image tex, vec2 uv, vec2 screen) {
          vec4 p=Texel(tex,uv);
          float v=dot(p.rgb,vec3(0.299,0.587,0.114));
          vec3 c;
          if(v<0.25) c=vec3(0.20,0.33,0.24);
          else if(v<0.52) c=vec3(0.45,0.66,0.35);
          else if(v<0.78) c=vec3(0.43,0.68,0.83);
          else c=vec3(0.97,0.91,0.72);
          return vec4(c,p.a)*tint;
        }
      ]])
      if ok then shader=result end
    end
    return shader
  end
  local function nativeArt(tm)
    local bg = tm.background
    if not bg or not bg.tiles or not bg.map then return nil end
    if artSource == bg then return art end
    artSource, art, artFailed = bg, nil, false
    local ok, result = pcall(function()
      local img = g.newImage(bg.tiles.path)
      local iw, ih = img:getDimensions()
      local cols = math.floor(iw/8)
      if cols < 1 then return nil end
      local quads = {}
      for i=0,cols*math.floor(ih/8)-1 do
        quads[i]=g.newQuad((i%cols)*8,math.floor(i/cols)*8,8,8,iw,ih)
      end
      return {img=img,quads=quads,map=bg.map}
    end)
    if ok then art=result end
    return art
  end
  local function worldIcons(locations,x,y,u,a)
    if not value("world_icons") then return end
    local icons={}
    local specs={{"indigoplateau",3},{"viridianforest",1},{"route2",2,.9,-.5},{"route11",2,.7,-.5},{"mtmoon",2},{"rocktunnel",2},{"ceruleancave",2},{"victoryroad",2},{"seafoam",4},{"powerplant",5},{"pokemontower",6},{"safarizone",7},{"pokemonmansion",8},{"bills",8},{"ssanne",9}}
    for id,e in pairs(locations) do
      local cx,cy=coords(e)
      if cx and cy then
        local n=(tostring(id).." "..tostring(e.name or "")):lower():gsub("[^a-z0-9]","")
        for i,spec in ipairs(specs) do if (spec[1]=="route2" or spec[1]=="route11") and tostring(id):lower():gsub("[^a-z0-9]","")==spec[1] or (spec[1]~="route2" and spec[1]~="route11" and n:find(spec[1],1,true)) then
          if not icons[i] then icons[i]={x=cx+(spec[3] or 0),y=cy+(spec[4] or 0),kind=spec[2]} end; break
        end end
      end
    end
    for i=1,#specs do local p=icons[i]; if p then
      local xx,yy=x+(p.x+2.5)*u,y+(p.y+1.5)*u
      local r,aa=styled(({"world_forest","world_cave","world_league"})[p.kind] or "world_landmark",u*.43,a)
      color({.12,.20,.14},aa); g.rectangle("fill",xx-r,yy-r,2*r,2*r)
      local k=p.kind
      if k==1 then color({.35,.85,.35},aa); g.polygon("fill",xx,yy-r,xx-r,yy+r*.55,xx+r,yy+r*.55)
      elseif k==2 then color({.72,.69,.62},aa); g.polygon("fill",xx-r,yy+r,xx-r*.6,yy-r,xx+r*.6,yy-r,xx+r,yy+r); color({.12,.12,.12},aa); g.rectangle("fill",xx-r*.35,yy,r*.7,r)
      elseif k==3 then color({1,.82,.24},aa); g.polygon("fill",xx-r,yy-r,xx+r,yy-r,xx+r*.5,yy,xx-r*.5,yy); g.rectangle("fill",xx-r*.15,yy,r*.3,r*.65); g.rectangle("fill",xx-r*.6,yy+r*.65,r*1.2,r*.25)
      elseif k==4 then color({.75,.94,1},aa); for j=0,2 do local t=j*math.pi/3; g.line(xx-math.cos(t)*r,yy-math.sin(t)*r,xx+math.cos(t)*r,yy+math.sin(t)*r) end
      elseif k==5 then color({1,.9,.2},aa); g.polygon("fill",xx,yy-r,xx-r*.65,yy,xx,yy,xx-r*.2,yy+r,xx+r*.7,yy-r*.2,xx+r*.1,yy-r*.2)
      elseif k==6 then color({.9,.86,.7},aa); g.circle("fill",xx,yy-r*.25,r*.65); g.rectangle("fill",xx-r*.65,yy-r*.25,r*1.3,r); color({.12,.20,.14},aa); g.circle("fill",xx-r*.25,yy-r*.2,r*.13); g.circle("fill",xx+r*.25,yy-r*.2,r*.13)
      elseif k==7 then color({.9,.86,.7},aa); g.circle("fill",xx,yy+r*.35,r*.43); for j=0,2 do g.circle("fill",xx+(j-1)*r*.55,yy-r*.35,r*.23) end
      elseif k==8 then color({.9,.86,.7},aa); g.polygon("fill",xx-r,yy,xx,yy-r,xx+r,yy); g.rectangle("fill",xx-r*.7,yy,r*1.4,r*.8); color({.12,.20,.14},aa); g.rectangle("fill",xx-r*.2,yy+r*.25,r*.4,r*.55)
      elseif k==9 then color({.9,.86,.7},aa); g.polygon("fill",xx-r,yy,xx+r,yy,xx+r*.5,yy+r*.7,xx-r*.5,yy+r*.7); g.rectangle("fill",xx-r*.45,yy-r*.65,r*.9,r*.65) end
    end end
  end
  local function worldMap(game,vp,pos,preview)
    local tm=game.data and game.data.field and game.data.field.townMap
    if type(tm)~="table" then return end
    local locations=tm.locations or tm
    local x,y,u,a=layout(vp,"world",20,18)
    if preview then x,y,u,a=preview.x,preview.y,preview.u,1 end
    if u<=0 then return end
    local H=vp.height or vp.gameHeight
    if opt("world_attach")==0 and value("show_names") and value("world_lower") then y=math.min(y,H-18*u-g.getFont():getHeight()-8) end
    local ph,lo=linkedLabels(); hudBounds[#hudBounds+1]={left=x-2,right=x+20*u+2,top=y-ph,bottom=y+18*u+lo}
    local rounded=value("world_corners")
    if rounded then color({.12,.18,.14},a); g.rectangle("fill",x-2,y-2,20*u+4,18*u+4,u+2) else frame(x,y,20*u,18*u,a) end
    if value("show_names") then
      plate(x,y,20*u,a,"KANTO","world")
      if value("world_lower") then plate(x,y+18*u,20*u,a,areaName(game,pos),"world",false,true) end
    end
    if rounded then g.stencil(function() g.rectangle("fill",x,y,20*u,18*u,u) end,"replace",1); g.setStencilTest("equal",1) end
    color({.27,.55,.76},a); g.rectangle("fill",x,y,20*u,18*u)
    local native = nativeArt(tm)
    if native and not artFailed then
      local ok = pcall(function()
        g.setColor(1,1,1,a)
        local sh=value("world_color") and worldShader(); if sh then g.setShader(sh) end
        for i,t in ipairs(native.map) do
          if i<=360 and native.quads[t] then
            g.draw(native.img,native.quads[t],x+((i-1)%20)*u,y+math.floor((i-1)/20)*u,0,u/8,u/8)
          end
        end
      end)
      g.setShader()
      if ok then
        worldIcons(locations,x,y,u,a)
        local cx,cy=coords(locations[pos.mapId])
        if value("show_world_player") and cx and cy then dot(x+(cx+2)*u,y+(cy+1)*u,styled("world_player",math.max(2,u*.38),a)) end
        if rounded then g.setStencilTest() end
        return
      end
      artFailed=true
    end
    local seen={}
    for id,e in pairs(locations) do
      local cx,cy=coords(e)
      if cx and cy and cx>=0 and cx<16 and cy>=0 and cy<16 then
        local key=cx..":"..cy
        local route=tostring(e.name or id):upper():find("ROUTE",1,true)
        if not seen[key] or not route then seen[key]=route and 1 or 2 end
      end
    end
    color({.47,.68,.36},a)
    for key in pairs(seen) do
      local cx,cy=key:match("([^:]+):([^:]+)"); cx,cy=tonumber(cx),tonumber(cy)
      g.rectangle("fill",x+(cx+1.75)*u,y+(cy+.75)*u,1.5*u,1.5*u)
    end
    for key,kind in pairs(seen) do
      local cx,cy=key:match("([^:]+):([^:]+)"); cx,cy=tonumber(cx),tonumber(cy)
      color(kind==1 and {.94,.83,.49} or {.95,.65,.18},a)
      g.rectangle("fill",x+(cx+2)*u,y+(cy+1)*u,u,u)
    end
    worldIcons(locations,x,y,u,a)
    local cx,cy=coords(locations[pos.mapId])
    if value("show_world_player") and cx and cy then dot(x+(cx+2.5)*u,y+(cy+1.5)*u,styled("world_player",math.max(2,u*.38),a)) end
    if rounded then g.setStencilTest() end
  end
  local function previewMap(game,vp,pos)
    local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
    if W/H<1.5 then return end
    local u=math.min(W*.43/20,H*.78/18)
    local x,y=H*.04,H*.12
    if previewLocal then
      localMap(game,vp,pos,{x=x,y=y,w=20*u,h=18*u})
      g.setColor(1,1,.9,1); g.print("< WORLD MAP   LOCAL MAP >",x,H*.94)
      return
    end
    worldMap(game,vp,pos,{x=x,y=y,u=u})
    g.setColor(1,1,.9,1); g.print("< WORLD MAP   LOCAL MAP >",x,H*.94)
    local tm=game.data and game.data.field and game.data.field.townMap
    if not tm then return end
    local labels,unique={},{}
    for id,e in pairs(tm.locations or tm) do
      local cx,cy=coords(e)
      if cx and cy then
        local name=tostring(e.name or id):gsub("_"," ")
        local route=name:upper():match("ROUTE%s*(%d+)")
        name=route and ("R"..route) or name:gsub("<PK><MN>","POKEMON")
        local key=name:upper()
        if not unique[key] then
          unique[key]=true
          labels[#labels+1]={x=x+(cx+2.5)*u,y=y+(cy+1.5)*u,name=name,route=route~=nil}
        end
      end
    end
    table.sort(labels,function(a,b) if a.route~=b.route then return not a.route end return a.name<b.name end)
    local used={}; local f=g.getFont(); local scale=math.min(.70,u/21)
    for _,p in ipairs(labels) do
      local w,h=f:getWidth(p.name)*scale+4,f:getHeight()*scale+2
      for _,dy in ipairs({-h,2,-2*h,h+2,-3*h,2*h+2}) do
        local xx,yy=clamp(p.x-w/2,x,x+20*u-w),p.y+dy; local ok=xx>=x and xx+w<=x+20*u and yy>=y and yy+h<=y+18*u
        for _,b in ipairs(used) do if xx<b.x+b.w and xx+w>b.x and yy<b.y+b.h and yy+h>b.y then ok=false end end
        if ok then
          g.setColor(.12,.22,.15,.88); g.rectangle("fill",xx,yy,w,h,2)
          g.setColor(1,1,.9,1); g.print(p.name,xx+2,yy+1,0,scale,scale)
          used[#used+1]={x=xx,y=yy,w=w,h=h}; break
        end
      end
    end
  end
  local modes={"OFF","LOCAL","WORLD","BOTH"}
  local pages={
    main={{"DEXNAV","dexnav_enabled"},{"START MENU MAP","start_preview"},{"DISPLAY MODE","mode"},{"MAP STYLE","circle_map"},{"LOCAL MAP","local"},{"WORLD MAP","world"},{"CENTER PLAYER","center_player"},{"FIXED MAP SIZE","fixed_map_size"},{"ZOOM MODE","zoom_mode",0,1,1},{"OUTDOOR TILES","zoom_tiles",8,48,2},{"INDOOR TILES","zoom_indoor",8,48,2},{"SWAP POSITIONS","swap"},{"MAP MARKERS","markerpage"},{"MARKER STYLES","stylepage"},{"POKE RADAR HUD","radar_hud"},{"RADAR SETTINGS","radarpage"},{"RESET PROFILE","reset"},{"EXIT","exit"}},
    localmap={{"SIZE","local_size",15,60,5},{"OPACITY","local_alpha",20,100,5},{"POSITION X","local_x",0,100,2},{"POSITION Y","local_y",0,100,2},{"AUTO PALETTE","auto_palette"},{"HIGH DETAIL","detail"},{"TRAIL","trail"},{"FOG OF WAR","fog"},{"BACK","back"}},
    worldmap={{"SIZE","world_size",15,60,5},{"OPACITY","world_alpha",20,100,5},{"POSITION X","world_x",0,100,2},{"POSITION Y","world_y",0,100,2},{"WORLD COLOR","world_color"},{"WORLD ICONS","world_icons"},{"ATTACH TO LOCAL","world_attach",0,4,1},{"LINK GAP","world_link_gap",0,10,1},{"AUTO SIZE","world_auto_size"},{"BACK","back"}},
    markerpage={{"NPCS","show_npcs"},{"RIVAL","show_rival"},{"TALL GRASS","show_tall_grass"},{"TRAINERS","show_trainers"},{"DEFEATED TRAINERS","show_defeated"},{"VISIBLE ITEMS","show_items"},{"LOCAL PLAYER","show_player"},{"WORLD PLAYER","show_world_player"},{"AREA NAMES","show_names"},{"ENTRANCES","markers"},{"MAP CONNECTIONS","exits"},{"PLAYER DIRECTION","player_direction"},{"EXPLORATION %","exploration_progress"},{"BUILDINGS","buildingpage"},{"OBSTACLES","obstaclepage"},{"BACK","back"}},
    obstaclepage={{"STRENGTH BOULDERS","show_boulders"},{"CUT TREES","show_cut"},{"HOLES","show_holes"},{"STAIRS","show_stairs"},{"ELEVATORS","show_elevators"},{"BACK","back"}},
    buildingpage={{"POKEMON CENTERS","show_centers"},{"POKE MARTS","show_marts"},{"GYMS","show_gyms"},{"IMPORTANT NPCS","important_doors"},{"OTHER ENTRANCES","show_other_warps"},{"BACK","back"}}
  }
  for k,v in pairs(extraPages) do pages[k]=v end
  table.insert(pages.localmap,#pages.localmap,{"FOG SETTINGS","fogpage"})
  table.insert(pages.localmap,#pages.localmap,{"LABEL SETTINGS","locallabel"})
  table.insert(pages.worldmap,#pages.worldmap,{"LABEL SETTINGS","worldlabel"})

  local function visibleRows(page)
    local rows={}
    for _,r in ipairs(pages[page]) do
      local k=r[2]
      local dragon=value("circle_map")
      local show=true
      if page=="main" and (k=="radar_hud" or k=="radarpage") and not (settings and settings.fromDexNav and value("dexnav_enabled")) then show=false end
      if page=="radarpage" and k=="radar_hud" and settings and settings.fromDexNav then show=false end
      if page=="worldmap" then
        local linked=opt("world_attach")>0
        if (k=="world_link_gap" or k=="world_auto_size") and not linked then show=false end
        if linked and (k=="world_x" or k=="world_y" or (k=="world_size" and value("world_auto_size"))) then show=false end
      end
      if not dragon and (k=="circle_radius" or k:match("^local_arc")) then show=false end
      if dragon and value("local_arc") and (k=="local_round" or k=="local_label_width") then show=false end
      if k:match("^local_arc_") and not value("local_arc") then show=false end
      if (k=="local_arc_round" or k=="local_arc_length") and value("local_arc_full") then show=false end
      if k=="local_arc_gap" and not value("local_arc_external") then show=false end
      if k=="fogpage" and not value("fog") then show=false end
      if k=="fog_threshold" and not value("fog_complete") then show=false end
      if page=="worldlabel" and k~="world_label_on" and k~="back" and k~="world_lower" and k~="world_corners" and not value("world_label_on") and not value("world_lower") then show=false end
      if page=="locallabel" and k~="local_label_on" and k~="local_lower" and k~="back" and not value("local_label_on") and not value("local_lower") then show=false end
      if show then rows[#rows+1]=r end
    end
    return rows
  end
  local function persist()
    mod.save:set("navigationSettings",custom)
    mod.save:set("mapMode",mode)
    mod.save:set("minimap",mode~=0)
  end
  openSettings=function(game,page,fromDexNav)
    loadPreference(game)
    if settings then return end
    local state={isMenu=true,isOpaque=false,page=page or "main",index=1,root=page or "main",fromDexNav=fromDexNav==true}
    function state:draw() end
    function state:exit() if settings==self then settings=nil end end
    function state:update(dt)
      local input=game.input
      local rows=visibleRows(self.page); self.index=math.min(self.index,#rows)
      local function back()
        if self.page=="radarpage" and self.root=="radarpage" then persist(); settings=nil; game.stack:pop()
        elseif self.page:match("^style_") then self.page="stylepage"; self.index=1
        elseif self.page=="fogpage" or self.page=="locallabel" then self.page="localmap"; self.index=1
        elseif self.page=="worldlabel" then self.page="worldmap"; self.index=1
        elseif self.page=="obstaclepage" then self.page="markerpage"; self.index=10
        elseif self.page=="buildingpage" then self.page="markerpage"; self.index=9
        elseif self.page~="main" then self.page="main"; self.index=1
        else persist(); settings=nil; game.stack:pop() end
      end
      if input:wasPressed("b") then back(); return end
      if input:wasPressed("up") then self.index=(self.index-2)%#rows+1 end
      if input:wasPressed("down") then self.index=self.index%#rows+1 end
      local r=rows[self.index]; local k=r[2]
      local d=input:wasPressed("left") and -1 or (input:wasPressed("right") and 1 or 0)
      local a=input:wasPressed("a")
      if d==0 and not a then return end
      if k=="mode" then mode=(mode+(d~=0 and d or 1))%4
      elseif r[3] then put(k,clamp(opt(k)+(d~=0 and d or 1)*r[5],r[3],r[4]))
      elseif toggles[k]~=nil then
        if (k=="dexnav_enabled" or k=="start_preview") and not (hasTownMap(game) and dexUnlocked[game.save]) then return end
        profile(); put(k,not value(k))
      elseif a and pages[k] then self.page=k; self.index=1
      elseif a and k=="local" then self.page="localmap"; self.index=1
      elseif a and k=="world" then self.page="worldmap"; self.index=1
      elseif a and k=="reset" then
        profile()
        local dragon=value("circle_map")
        custom.profiles[dragon and "dragon" or "classic"]=dragon and {center_player=true,zoom_mode=1,local_arc=true,local_arc_external=true,local_arc_full=true} or {center_player=false,zoom_mode=1}
      elseif a and (k=="exit" or k=="back") then back(); return end
      persist()
    end
    game.stack:push(state)
    settings=state
  end
  local function drawSettings(vp)
    local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
    local rows=visibleRows(settings.page)
    local f=g.getFont(); local scale=math.min(W/380,H/(#rows*20+70))
    local w,h=290*scale,(#rows*20+58)*scale
    local x,y=(W-w)/2,(H-h)/2
    g.setColor(.10,.16,.12,.98); g.rectangle("fill",x-3,y-3,w+6,h+6)
    g.setColor(.96,.97,.88,1); g.rectangle("fill",x,y,w,h)
    g.push(); g.translate(x,y); g.scale(scale,scale)
    g.setColor(.12,.18,.13,1)
    local title=settings.page=="main" and "MAP SETTINGS" or (settings.page=="localmap" and "LOCAL MAP SETTINGS" or (settings.page=="worldmap" and "WORLD MAP SETTINGS" or (settings.page=="markerpage" and "MAP MARKERS" or (settings.page=="obstaclepage" and "OBSTACLE MARKERS" or "BUILDING MARKERS"))))
    if extraPages[settings.page] then title=settings.page:upper():gsub("_"," ") end
    g.print(title,10,8)
    for i,r in ipairs(rows) do
      local yy=28+(i-1)*20; local k=r[2]; local v=""
      if k=="circle_map" then v=value(k) and "DRAGON" or "CLASSIC"
      elseif k=="mode" then v=modes[mode+1]
      elseif k=="zoom_mode" then v=({"FIXED","AUTO"})[opt(k)+1] or "AUTO"
      elseif k=="world_attach" then v=({"FREE","BELOW","ABOVE","RIGHT","LEFT"})[opt(k)+1]
      elseif k=="fog_radius" then v=tostring(opt(k)).." tiles"
      elseif k=="zoom_tiles" or k=="zoom_indoor" then v=tostring(opt(k))
      elseif r[3] then v=tostring(opt(k)).."%"
      elseif toggles[k]~=nil then v=value(k) and "ON" or "OFF" end
      if i==settings.index then g.setColor(.75,.85,.65,1); g.rectangle("fill",4,yy-2,282,19) end
      g.setColor(.12,.18,.13,1); g.print((i==settings.index and "> " or "  ")..r[1],8,yy)
      g.print(v,280-f:getWidth(v),yy)
    end
    g.print("D-PAD: ADJUST   A: SELECT   B: BACK",8,28+#rows*20+5)
    g.pop()
  end
  mod.hooks:wrap("render.hud",function(next,game,vp)
    next(game,vp)
    if not game.overworld then return end
    if settings and game.stack:top()==settings then
      g.push("all"); local ok,err=pcall(drawSettings,vp); g.pop()
      if not ok then settings=nil; game.stack:pop(); mod.log:warn("CP03 settings: %s",tostring(err)) end
      return
    end
    hudBounds={}
    if game.stack:top()~=game.overworld then
      local top=game.stack:top(); loadPreference(game)
      if hasTownMap(game) and dexUnlocked[game.save] and value("start_preview") and top and top.startCloses and top.items then
        local pos=mod.world:current()
        if pos then g.push("all"); local ok,err=pcall(previewMap,game,vp,pos); g.pop(); if not ok and not renderError then renderError=true; mod.log:warn("START preview: %s",tostring(err)) end end
      end
      return
    end
    loadPreference(game)
    if not hasTownMap(game) or mode==0 then return end
    local pos=mod.world:current()
    if not pos then return end
    g.push("all")
    local ok,err=pcall(function()
      localBounds=nil; hudBounds={}
      if mode==1 or mode==3 then localMap(game,vp,pos) end
      if mode==2 or mode==3 then worldMap(game,vp,pos) end
    end)
    g.pop()
    if not ok then
      if not renderError then mod.log:warn("CP03 HUD: %s",tostring(err)) end
      renderError=true
    end
  end)
  return function(game,k) loadPreference(game); return value(k) end, openSettings, function(game,k,v) loadPreference(game); put(k,v); persist() end
end

local function radar(mod,pref,openSettings,setPref)
  local g=love.graphics
  local panel
  local colors={grass={.24,.43,.24},cave={.40,.30,.22},indoor={.30,.34,.43},water={.16,.34,.53},old_rod={.22,.42,.40},good_rod={.22,.38,.47},super_rod={.27,.32,.49}}
  local function tint(group,a) local c=colors[group.key] or colors.indoor; g.setColor(c[1],c[2],c[3],a) end
  local function reveal(game,row,j)
    local dex=game.save and game.save.pokedex
    local id=row.id or row.name
    local owned=dex and dex.owned and dex.owned[id]==true
    local seen=owned or (dex and dex.seen and dex.seen[id]==true)
    local secret=pref(game,'radar_secret') and not seen
    return secret,secret and ('??? '..j) or (row.name..(owned and ' [C]' or ''))
  end
  local function groupTitle(game,group)
    local seen,caught=0,0; local dex=game.save and game.save.pokedex or {}
    for _,row in ipairs(group.rows) do local id=row.id or row.name; local own=dex.owned and dex.owned[id]==true; if own then caught=caught+1 end; if own or (dex.seen and dex.seen[id]==true) then seen=seen+1 end end
    return string.format("%s %d/%d",group.name,seen,#group.rows)
  end
  local function capturePercent(game,groups)
    local unique,total,caught={},0,0
    local dex=game.save and game.save.pokedex or {}
    for _,group in ipairs(groups or {}) do for _,row in ipairs(group.rows) do
      local id=row.id or row.name
      if not unique[id] then unique[id]=true; total=total+1; if dex.owned and dex.owned[id]==true then caught=caught+1 end end
    end end
    return total>0 and string.format("%d%%",math.floor(100*caught/total+.5)) or "--"
  end
  local function read(game)
    local pos=mod.world:current()
    local groups={}
    if not pos then return 'UNKNOWN',groups end
    for _,terrain in ipairs({'grass','indoor','water','old_rod','good_rod','super_rod'}) do
      local ok,info=pcall(function() return mod.world:effectiveEncounters(pos.mapId,terrain) end)
      if terrain:find("_rod",1,true) then
        ok,info=pcall(function()
          local field=game.data and game.data.field or {}; local rod=terrain:upper()
          local def=field.fishing and field.fishing[rod]
          if not def then return nil end
          local pool=def.always and {def.always} or def.pool or (def.perMap and field[def.perMap] and field[def.perMap][pos.mapId])
          if type(pool)~="table" then return nil end
          pool=pool.pool or pool.slots or pool
          local dist={}; for _,v in pairs(pool) do if type(v)=="table" and v.species then local id=v.species; dist[id]=(dist[id] or 0)+(tonumber(v.weight) or 1) end end
          return {dist=dist,conditional=true}
        end)
      end
      local rows,total={},0
      if ok and type(info)=='table' and type(info.dist)=='table' and info.chance~=0 then
        for species,w in pairs(info.dist) do
          if type(w)=='number' and w>0 then total=total+w; rows[#rows+1]={id=species,name=tostring(species),weight=w} end
        end
      end
      table.sort(rows,function(a,b) if a.weight==b.weight then return a.name<b.name end return a.weight>b.weight end)
      groups[#groups+1]={key=terrain,name=terrain:upper():gsub('_',' '),rows=rows,total=total,available=ok and type(info)=='table' and type(info.dist)=='table'}
    end
    local grass,indoor=groups[1],groups[2]
    if #grass.rows>0 and #grass.rows==#indoor.rows then
      local same=true; for i,r in ipairs(grass.rows) do local q=indoor.rows[i]; if r.name~=q.name or r.weight~=q.weight then same=false end end
      if same then indoor.rows={}; indoor.total=0; indoor.available=false end
    end
    -- Fishing requires verified map eligibility; no global rod pools on dry routes.
    for i=4,6 do groups[i].rows={}; groups[i].total=0; groups[i].available=false end
    local map=tostring(pos.mapId):lower():gsub("[^a-z0-9]","")
    local cave=map:find("cave") or map:find("mtmoon") or map:find("rocktunnel") or map:find("victoryroad") or map:find("seafoam")
    if cave then for _,group in ipairs(groups) do if (group.key=="grass" or group.key=="indoor") and #group.rows>0 then group.key="cave"; group.name="CAVE" end end end
    return tostring(pos.mapId),groups
  end
  local function open(game,direct)
    if panel then return end
    local name,groups=read(game)
    local state={isMenu=true,isOpaque=false,index=1,offset=0,view=false}
    function state:draw() end
    function state:exit() if panel==self then panel=nil end end
    function state:update(dt)
      local i=game.input
      if i:wasPressed('b') then
        if self.view and not direct then self.view=false; self.offset=0 else panel=nil; game.stack:pop() end; return
      end
      if self.view then
        if i:wasPressed('down') then self.offset=math.min(math.max(0,#self.lines-7),self.offset+1) end
        if i:wasPressed('up') then self.offset=math.max(0,self.offset-1) end
        return
      end
      if i:wasPressed('up') then self.index=(self.index-2)%3+1 end
      if i:wasPressed('down') then self.index=self.index%3+1 end
      if i:wasPressed('a') then
        if self.index==1 then setPref(game,'radar_hud',not pref(game,'radar_hud'))
        elseif self.index==2 then openSettings(game,'radarpage')
        else self.view=true; self.offset=0; self.lines={}
          for _,group in ipairs(groups) do
            if #group.rows>0 then self.lines[#self.lines+1]={heading=group.name,group=group} end
            for j,r in ipairs(group.rows) do self.lines[#self.lines+1]={row=r,group=group,j=j} end
          end
        end
      end
    end
    if direct then
      state.view=true; state.lines={}
      for _,group in ipairs(groups) do
        if #group.rows>0 then state.lines[#state.lines+1]={heading=group.name,group=group} end
        for j,r in ipairs(group.rows) do state.lines[#state.lines+1]={row=r,group=group,j=j} end
      end
    end
    state.name=name; state.groups=groups
    game.stack:push(state); panel=state
  end
  radarOpen=open
  mod.hooks:wrap('input.step',function(next,game,dt)
    next(game,dt)
    if panel or not game.input:wasPressed('select') then return end
    local top=game.stack:top()
    local row=top and top.items and top.items[top.index]
    if not (top and top.startCloses and row) then return end
    local label=tostring(row.label):upper():gsub('é','E'):gsub('É','E')
    if label=='POKEDEX' then dexUnlocked[game.save]=true; open(game) end
  end)
  local cacheId,cacheGroups,cacheName,tick,hudWarned
  local function radarPosition(W,H,w,h,scale,px,py)
    local rw,rh=w*scale,h*scale
    local x,y=(W-rw)*px/100,(H-rh)*py/100
    local gap=H*.04
    local function fits(xx,yy)
      if xx<0 or yy<0 or xx+rw>W or yy+rh>H then return false end
      for _,b in ipairs(hudBounds) do if xx<b.right+gap and xx+rw>b.left-gap and yy<b.bottom+gap and yy+rh>b.top-gap then return false end end
      return true
    end
    if fits(x,y) then return x,y end
    local bestX,bestY,dist
    local xs,ys={x,0,W-rw},{y,0,H-rh}
    for _,b in ipairs(hudBounds) do xs[#xs+1]=b.right+gap; xs[#xs+1]=b.left-gap-rw; ys[#ys+1]=b.bottom+gap; ys[#ys+1]=b.top-gap-rh end
    for _,xx in ipairs(xs) do for _,yy in ipairs(ys) do if fits(xx,yy) then local d=(xx-x)^2+(yy-y)^2; if not dist or d<dist then bestX,bestY,dist=xx,yy,d end end end end
    return bestX or x,bestY or y
  end
  local function hud(game,vp)
    if not game.overworld or game.stack:top()~=game.overworld or not dexUnlocked[game.save] or not pref(game,"radar_hud") then return end
    local pos=mod.world:current(); if not pos then return end
    tick=(tick or 0)+1
    if cacheId~=pos.mapId or tick>=120 then cacheName,cacheGroups=read(game); cacheId=pos.mapId; tick=0 end
    local lines={}
    for _,group in ipairs(cacheGroups or {}) do
      if #group.rows>0 and pref(game,'radar_show_'..group.key) then
        lines[#lines+1]={heading=group.name,group=group}
        for j,r in ipairs(group.rows) do lines[#lines+1]={row=r,group=group,j=j} end
      end
    end
    if #lines==0 then return end
    local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
    if pref(game,'radar_horizontal') then
      local cols={}; local maxRows=0
      for _,group in ipairs(cacheGroups or {}) do
        if #group.rows>0 and pref(game,'radar_show_'..group.key) then cols[#cols+1]=group; maxRows=math.max(maxRows,#group.rows) end
      end
      local cw=180; local w,h=cw*#cols,38+maxRows*16
      local scale=math.min(math.min(W,H)*pref(game,'radar_size')/100/180,W/w,H/h)
      local a=pref(game,'radar_alpha')/100
      local rx,ry=radarPosition(W,H,w,h,scale,pref(game,'radar_x'),pref(game,'radar_y')); g.translate(rx,ry); g.scale(scale,scale)
      if pref(game,"radar_round") then g.stencil(function() g.rectangle("fill",0,0,w,h,8) end,"replace",1); g.setStencilTest("equal",1) end
      g.setColor(.12,.22,.15,a); g.rectangle('fill',0,0,w,h)
      g.setColor(.95,.97,.88,a); g.print('POKE RADAR',5,3); local pct=capturePercent(game,cacheGroups); g.print(pct,w-5-g.getFont():getWidth(pct),3)
      for k,group in ipairs(cols) do
        local x=(k-1)*cw; tint(group,a); g.rectangle("fill",x,18,cw,h-18); g.setColor(.95,.97,.88,a); g.print(groupTitle(game,group),x+5,19)
        for j,row in ipairs(group.rows) do
          local secret,name=reveal(game,row,j)
          local pct=secret and '' or string.format('%.1f%%',100*row.weight/group.total)
          g.print(name,x+5,35+(j-1)*16); g.print(pct,x+cw-5-g.getFont():getWidth(pct),35+(j-1)*16)
        end
      end
      g.setStencilTest()
      return
    end
    local w,h=180,22+#lines*16
    local s=math.min(math.min(W,H)*pref(game,"radar_size")/100/180,W/w,H/h)
    local a=pref(game,"radar_alpha")/100
    local rx,ry=radarPosition(W,H,w,h,s,pref(game,"radar_x"),pref(game,"radar_y")); g.translate(rx,ry); g.scale(s,s)
    if pref(game,"radar_round") then g.stencil(function() g.rectangle("fill",0,0,w,h,8) end,"replace",1); g.setStencilTest("equal",1) end
    g.setColor(.12,.22,.15,a); g.rectangle("fill",0,0,w,h)
    g.setColor(.95,.97,.88,a); g.print("POKE RADAR",5,3); local pct=capturePercent(game,cacheGroups); g.print(pct,w-5-g.getFont():getWidth(pct),3)
    for j,line in ipairs(lines) do
      local y=19+(j-1)*16
      if line.heading then tint(line.group,a); g.rectangle("fill",0,y,w,16); g.setColor(.95,.97,.88,a); g.print(groupTitle(game,line.group),5,y)
      else
        local secret,name=reveal(game,line.row,line.j)
        tint(line.group,a); g.rectangle('fill',0,y,w,16); g.setColor(.95,.97,.88,a)
        local pct=secret and '' or string.format('%.1f%%',100*line.row.weight/line.group.total)
        g.print(name,10,y); g.print(pct,w-5-g.getFont():getWidth(pct),y)
      end
    end
    g.setStencilTest()
  end
  mod.hooks:wrap('render.hud',function(next,game,vp)
    next(game,vp)
    if not panel or game.stack:top()~=panel then
      g.push("all"); local ok,err=pcall(hud,game,vp); g.pop(); if not ok and not hudWarned then hudWarned=true; mod.log:warn("Radar widget: %s",tostring(err)) end; return
    end
    g.push('all')
    local ok,err=pcall(function()
      local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
      local s=math.min(W/350,H/240)
      g.translate((W-320*s)/2,(H-218*s)/2); g.scale(s,s)
      g.setColor(.12,.22,.15,1); g.rectangle('fill',0,0,320,218)
      g.setColor(.95,.97,.88,1); g.rectangle('fill',3,3,314,212)
      g.setColor(.12,.22,.15,1); g.print('POKE RADAR',10,9); g.print(panel.name:gsub('_',' '),10,28)
      if not panel.view then
        local entries={'RADAR HUD: '..(pref(game,'radar_hud') and 'ON' or 'OFF'),'HUD SETTINGS','VIEW AREA'}
        for j,label in ipairs(entries) do
          local y=52+(j-1)*30
          if panel.index==j then g.setColor(.72,.84,.61,1); g.rectangle('fill',8,y-3,304,26) end
          g.setColor(.12,.22,.15,1); g.print(label,12,y)
        end
        g.print('UP/DOWN: SELECT   A: OPEN   B: BACK',10,196)
      else
        for j=1,7 do
          local line=panel.lines[panel.offset+j]; local y=50+(j-1)*20
          if line then
            if line.heading then tint(line.group,1); g.rectangle('fill',8,y-2,304,19); g.setColor(1,1,1,1); g.print(groupTitle(game,line.group),12,y); g.setColor(.12,.22,.15,1)
            elseif line.empty then g.print(line.empty,16,y)
            else
              local secret,name=reveal(game,line.row,line.j)
              tint(line.group,.18); g.rectangle('fill',8,y-2,304,19); g.setColor(.12,.22,.15,1); g.print(name,16,y)
              if not secret then local pct=string.format('%.1f%%',100*line.row.weight/line.group.total); g.print(pct,308-g.getFont():getWidth(pct),y) end
            end
          end
        end
        g.print('UP/DOWN: SCROLL   B: BACK',10,196)
      end
    end)
    g.pop()
    if not ok then mod.log:warn('CP04 HUD: %s',tostring(err)); panel=nil; game.stack:pop() end
  end)
end

return function(mod)
 local pref,settings,setPref=navigation(mod)
 radar(mod,pref,settings,setPref)
 local panel
 dexOpen=function(game,original)
   if panel then return end
   local state={isMenu=true,isOpaque=false,index=1}
   local entries={"POKEDEX","POKE RADAR","TOWN MAP","SETTINGS"}
   function state:draw() end
   function state:exit() if panel==self then panel=nil end end
   function state:update(dt)
     local i=game.input
     if i:wasPressed("b") then game.stack:pop(); return end
     if i:wasPressed("up") then self.index=(self.index-2)%#entries+1 end
     if i:wasPressed("down") then self.index=self.index%#entries+1 end
     if i:wasPressed("a") then
       local n=self.index
       if n==1 then game.stack:pop(); original()
       elseif n==2 then radarOpen(game,true)
       elseif n==3 then mod.ui.push(game,"TownMap")
       elseif n==4 then settings(game,nil,true) end
     end
   end
   panel=state; game.stack:push(state)
   state.entries=entries
 end
 mod.hooks:wrap("render.hud",function(next,game,vp)
   next(game,vp)
   if not panel or game.stack:top()~=panel then return end
   local g=love.graphics; g.push("all")
   local ok,err=pcall(function()
     local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
     local s=math.min(W/350,H/240); g.translate((W-280*s)/2,(H-190*s)/2); g.scale(s,s)
     g.setColor(.12,.22,.15,1); g.rectangle("fill",0,0,280,190)
     g.setColor(.95,.97,.88,1); g.rectangle("fill",3,3,274,184)
     g.setColor(.12,.22,.15,1); g.print("DEXNAV",10,10)
     for j,label in ipairs(panel.entries) do local y=35+(j-1)*25; if j==panel.index then g.setColor(.72,.84,.61,1); g.rectangle("fill",8,y-2,264,23) end; g.setColor(.12,.22,.15,1); g.print(label,12,y) end
     g.print("A: OPEN   B: BACK",10,165)
   end); g.pop(); if not ok then mod.log:warn("DexNav: %s",tostring(err)); game.stack:pop() end
 end)
end
