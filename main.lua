local hudBounds={}
local startRadarSlot=nil
local radarMarginDefault=3
local dexOpen, radarOpen
-- R6: shared menu chrome, matching the existing map label/frame palette.
local menuTheme={
  band={.12,.22,.15}, text={.96,.97,.88}, border={.10,.16,.12},
  body={.96,.97,.88}, ink={.12,.18,.13}, selected={.75,.85,.65}, secondary={.83,.88,.78}
}
local function menuColor(g,c,a) g.setColor(c[1],c[2],c[3],a or 1) end
local function menuText(g,txt,x,y,w,h,c,maxScale)
  local f=g.getFont()
  local sc=math.min(maxScale or 1,w/math.max(1,f:getWidth(txt)),h/math.max(1,f:getHeight()))
  menuColor(g,c or menuTheme.text)
  g.print(txt,x,y+(h-f:getHeight()*sc)/2,0,sc,sc)
end
local function menuBand(g,x,y,w,h,txt)
  menuColor(g,menuTheme.band); g.rectangle("fill",x,y,w,h)
  menuText(g,txt,x+7,y+2,w-14,h-4)
end
local function menuChrome(g,w,h,title,footer)
  menuColor(g,menuTheme.border); g.rectangle("fill",0,0,w,h)
  menuColor(g,menuTheme.body); g.rectangle("fill",3,3,w-6,h-6)
  menuBand(g,3,3,w-6,23,title)
  menuBand(g,3,h-26,w-6,23,footer)
end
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
  local migrateProfiles
  local explored, trails, waypoints = {}, {}, {}
  local lastTrailMap, lastDiscovery, fieldActions, fieldTick
  local function loadPreference(game)
    if loadedSave ~= game.save then
      loadedSave = game.save
      explored=mod.save:get("explored94",{}); if type(explored)~="table" then explored={} end; trails={}; lastTrailMap=nil; lastDiscovery=nil; fieldActions={}; fieldTick=0
      waypoints=mod.save:get("waypointsR5",{}); if type(waypoints)~="table" then waypoints={} end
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
      if custom.start_preview_mode==nil then
        if custom.start_preview==false then custom.start_preview_mode=0
        elseif custom.start_map_first==true then custom.start_preview_mode=1
        else custom.start_preview_mode=2 end
      end
      custom.start_preview=(custom.start_preview_mode~=0)
      custom.start_map_first=(custom.start_preview_mode==1)
      if not custom.radarLeftMigrated then
        if custom.radar_x==nil or custom.radar_x==95 then custom.radar_x=4 end
        custom.radarLeftMigrated=true
      end
      if migrateProfiles then migrateProfiles() end
    end
  end
  local function label()
    return "TOWN MAP"
  end
  mod.hooks:wrap("ui.start_menu.items", function(next, game, items)
    local playerName = game.save.player.name or "RED"
    loadPreference(game)
    local flags=game.save and game.save.flags
    dexUnlocked[game.save]=type(flags)=="table" and (flags.CLASSIC_PLUS_POKEDEX_RECEIVED==true or flags.CLASSIC_PLUS_DEXNAV_INITIALIZED==true) or false
    for _,row in ipairs(items) do
      if normLabel(row.label)=="POKEDEX" and type(row.onSelect)=="function" then
        dexUnlocked[game.save]=true
        if type(flags)=="table" then flags.CLASSIC_PLUS_POKEDEX_RECEIVED=true end
      end
    end
    if not hasTownMap(game) then menuRow=nil; return next(game,items) end
    -- Record acquisition in the campaign save before freeing the bag slot.
    local save=game.save
    local flags=save.flags
    if type(flags)=="table" then
      flags.CLASSIC_PLUS_TOWN_MAP_RECEIVED=true
      if dexUnlocked[save] and not flags.CLASSIC_PLUS_DEXNAV_INITIALIZED then
        custom.dexnav_enabled=true
        if custom.start_preview_mode==nil or custom.start_preview_mode==0 then custom.start_preview_mode=1 end
        custom.start_preview=true; custom.start_map_first=custom.start_preview_mode==1
        if custom.radar_hud==nil then custom.radar_hud=true end
        if custom.start_radar_hud==nil then custom.start_radar_hud=true end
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
    mod.save:set("waypointsR5",waypoints)
    return next(game)
  end)
  mod.hooks:wrap("input.step", function(next, game, dt)
    next(game, dt)
    local previewTop=game.stack:top()
    if previewTop and previewTop.startCloses and previewTop.items then
      loadPreference(game)
      if hasTownMap(game) and dexUnlocked[game.save] and custom.start_preview then
        if game.input:wasPressed("left") or game.input:wasPressed("right") then
          previewLocal=not previewLocal
        end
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
  local toggles = {start_map_first=false,dexnav_enabled=false,start_preview=false,show_rival=true,show_tall_grass=true,fixed_map_size=true,center_player=true, circle_map=true, world_icons=true, important_doors=true, trail=true, fog=true, exits=true, player_direction=true, exploration_progress=true,show_boulders=true, show_cut=true, show_holes=true, show_stairs=true, show_elevators=true,stack_maps=false, swap=false, markers=true, detail=true, show_npcs=true, show_trainers=true, show_defeated=true, show_items=true, show_player=true, show_world_player=true, show_names=true, auto_palette=true, world_color=true, show_centers=true, show_marts=true, show_gyms=true, show_other_warps=true}
  local schema = {}
  for _, prefix in ipairs({"local", "world"}) do
    for _, spec in ipairs({{"size",15,60,5},{"alpha",20,100,5},{"x",0,100,5},{"y",0,100,5}}) do
      local key = prefix .. "_" .. spec[1]
      schema[#schema+1] = {key=key,type="number",label=prefix:upper().." "..spec[1]:upper(),default=defaults[key],min=spec[2],max=spec[3],step=spec[4]}
    end
  end
  for _,prefix in ipairs({"local","world"}) do
    defaults[prefix.."_corner"]=0
    schema[#schema+1]={key=prefix.."_corner",type="number",label=prefix:upper().." CORNER",default=0,min=0,max=4,step=1}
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
  for _,spec in ipairs({{"start_local_scale",100,35,100},{"start_world_scale",100,35,100}}) do
    defaults[spec[1]]=spec[2]
    schema[#schema+1]={key=spec[1],type="number",label=spec[1],default=spec[2],min=spec[3],max=spec[4],step=5}
  end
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
  toggles.world_lower=true; schema[#schema+1]={key="world_lower",type="toggle",default=true,label="LOWER LABEL"}
  table.insert(extraPages.worldlabel,#extraPages.worldlabel,{"ROUNDED CORNERS","world_corners"})
  toggles.world_corners=true; schema[#schema+1]={key="world_corners",type="toggle",default=true,label="WORLD ROUNDED CORNERS"}
  addNumber(extraPages.worldlabel,"CORNER RADIUS","world_corner_radius",5,0,50,5)
  addToggle(extraPages.worldlabel,"MATCH LABEL CORNERS","world_match_label_corners",false)
  -- Full Square: a continuous frame around the world map, outside by default.
  for _,prefix in ipairs({"world","start_world"}) do
    local rows=prefix=="world" and extraPages.worldlabel or nil
    local function reg(label,suffix,typ,default,lo,hi,step)
      local key=prefix.."_square_"..suffix
      defaults[key]=default
      if typ=="toggle" then toggles[key]=default; schema[#schema+1]={key=key,type="toggle",label=label,default=default}
      else schema[#schema+1]={key=key,type="number",label=label,default=default,min=lo,max=hi,step=step} end
      if rows then rows[#rows+1]={label,key,lo,hi,step} end
    end
    reg("FULL SQUARE","on","toggle",true)
    reg("EXTERNAL FRAME","external","toggle",true)
    reg("FRAME THICKNESS","thickness","number",100,50,250,10)
    reg("FRAME GAP","gap","number",2,0,20,1)
    reg("CORNER RADIUS","radius","number",15,0,50,5)
    reg("FRAME OPACITY","alpha","number",85,0,100,5)
  end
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
  addToggle(extraPages.locallabel,"ROUNDED MAP CORNERS","local_corners",false)
  addNumber(extraPages.locallabel,"CORNER RADIUS","local_corner_radius",25,0,50,5)
  addToggle(extraPages.locallabel,"MATCH LABEL CORNERS","local_match_label_corners",false)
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
  addNumber(ringRows,"RING THICKNESS","local_arc_thickness",100,10,180,10)
  for i,row in ipairs(ringRows) do table.insert(lr,#lr,row) end
  defaults.world_attach=0; schema[#schema+1]={key="world_attach",type="number",label="WORLD ATTACH",default=0,min=0,max=4,step=1}
  addNumber({},"LINK GAP","world_link_gap",0,0,10,1)
  addToggle({},"AUTO SIZE","world_auto_size",false)
   addToggle({},"FIXED WORLD SIZE","world_fixed_size",false)
  local cats={"rival","npc","trainer","defeated","item","door","important","obstacle","player","world_player","world_forest","world_cave","world_league","world_landmark","connection"}
  extraPages.stylepage={}
  for _,c in ipairs(cats) do
    local key="style_"..c; local rows={}; extraPages[key]=rows
    extraPages.stylepage[#extraPages.stylepage+1]={c:upper():gsub("_"," "),key}
    addNumber(rows,"SIZE",c.."_size",100,25,250,5)
    addNumber(rows,"OPACITY",c.."_alpha",80,0,100,5)
    rows[#rows+1]={"BACK","back"}
  end
  extraPages.stylepage[#extraPages.stylepage+1]={"BACK","back"}
  extraPages.radarpage={}
  addToggle(extraPages.radarpage,"RADAR HUD","radar_hud",false)
  addNumber(extraPages.radarpage,"SIZE","radar_size",40,15,60,5)
  addNumber(extraPages.radarpage,"OPACITY","radar_alpha",80,10,100,5)
  addNumber(extraPages.radarpage,"POSITION X","radar_x",4,0,100,1)
  addNumber(extraPages.radarpage,"POSITION Y","radar_y",100,0,100,1)
  addNumber(extraPages.radarpage,"PRESET POSITION","radar_corner",3,0,4,1)
  addToggle(extraPages.radarpage,"ROUNDED CORNERS","radar_round",true)
  addToggle(extraPages.radarpage,"LAYOUT","radar_horizontal",true)
  addToggle(extraPages.radarpage,"NO SPOILERS","radar_secret",true)
  for _,k in ipairs({"grass","cave","indoor","water","old_rod","good_rod","super_rod"}) do
    addToggle(extraPages.radarpage,k=="water" and "SURF" or k:upper():gsub("_"," "),"radar_show_"..k,true)
  end
  extraPages.radarpage[#extraPages.radarpage+1]={"CATEGORY ORDER","radarorder"}
  extraPages.radarorder={}
  for _,k in ipairs({"grass","cave","indoor","water","old_rod","good_rod","super_rod"}) do
    extraPages.radarorder[#extraPages.radarorder+1]={k=="water" and "SURF" or k:upper():gsub("_"," "),"radar_rank_"..k,1,7,1}
    defaults["radar_rank_"..k]=#extraPages.radarorder
    schema[#schema+1]={key="radar_rank_"..k,type="number",label="RADAR ORDER "..k,default=#extraPages.radarorder,min=1,max=7,step=1}
  end
  extraPages.radarpage[#extraPages.radarpage+1]={"BACK","back"}
  extraPages.startradarconfig={}
  for _,row in ipairs(extraPages.radarpage) do
    local key=row[2]
    if key~="back" and key~="radarorder" then
      local newKey="start_"..key
      local newRow={row[1],newKey,row[3],row[4],row[5]}
      if key=="radar_x" then newRow[3]=0; newRow[4]=15; newRow[5]=1 end
      if key=="radar_corner" then newRow[1]="PRESET POSITION"; newRow[3]=0; newRow[4]=2; newRow[5]=1 end
      extraPages.startradarconfig[#extraPages.startradarconfig+1]=newRow
      if toggles[key]~=nil then
        toggles[newKey]=toggles[key]
        schema[#schema+1]={key=newKey,type="toggle",label="START "..row[1],default=toggles[key]}
      elseif defaults[key]~=nil then
        defaults[newKey]=defaults[key]
        schema[#schema+1]={key=newKey,type="number",label="START "..row[1],default=defaults[key],min=newRow[3],max=newRow[4],step=newRow[5]}
      end
    end
  end
  addToggle(extraPages.radarpage,"AUTO SIZE","radar_auto_size",false)
  addToggle(extraPages.startradarconfig,"AUTO SIZE","start_radar_auto_size",false)
  extraPages.startradarconfig[#extraPages.startradarconfig+1]={"CATEGORY ORDER","startradarorder"}
  extraPages.startradarorder={}
  for _,row in ipairs(extraPages.radarorder) do
    local k="start_"..row[2]
    defaults[k]=defaults[row[2]]
    schema[#schema+1]={key=k,type="number",label="START "..row[1],default=defaults[k],min=1,max=7,step=1}
    extraPages.startradarorder[#extraPages.startradarorder+1]={row[1],k,1,7,1}
  end
  -- SURF uses the existing water encounter pool; never duplicate its toggle.
  addToggle({ },"AUTO SIZE LOCAL","local_auto_size",false)
  addToggle({ },"AUTO SIZE START LOCAL","start_local_auto_size",false)
  addToggle({ },"AUTO SIZE START WORLD","start_world_auto_size",false)
  addNumber({ },"START LOCAL OPACITY","start_local_alpha",80,20,100,5)
  addNumber({ },"START WORLD OPACITY","start_world_alpha",80,20,100,5)
  addToggle({ },"START LOCAL LABEL","start_local_label_on",true)
  addToggle({ },"START WORLD LABEL","start_world_label_on",true)
  for _,p in ipairs({"start_local","start_world"}) do
    addNumber({ },"FONT SCALE",p.."_font",100,50,180,10)
    addNumber({ },"LABEL WIDTH",p.."_label_width",100,40,100,5)
    addNumber({ },"TEXT OPACITY",p.."_text_alpha",100,0,100,5)
    addNumber({ },"BACKGROUND",p.."_bg_alpha",85,0,100,5)
    addToggle({ },"ROUNDED LABEL",p.."_label_round",true)
    addToggle({ },"LOWER LABEL",p.."_lower_label",true)
  end
  for _,p in ipairs({"start_local","start_world"}) do
    addNumber({},"TOP HEIGHT",p.."_top_height",100,70,160,5)
    addNumber({},"TOP GAP",p.."_top_gap",2,0,15,1)
    addNumber({},"TOP OFFSET X",p.."_top_offset_x",0,-20,20,1)
    addNumber({},"BOTTOM FONT",p.."_bottom_font",100,50,180,10)
    addNumber({},"BOTTOM WIDTH",p.."_bottom_width",100,40,100,5)
    addNumber({},"BOTTOM TEXT OPACITY",p.."_bottom_text_alpha",100,0,100,5)
    addNumber({},"BOTTOM BACKGROUND",p.."_bottom_bg_alpha",85,0,100,5)
    addNumber({},"BOTTOM HEIGHT",p.."_bottom_height",100,70,160,5)
    addNumber({},"BOTTOM GAP",p.."_bottom_gap",2,0,15,1)
    addToggle({},"BOTTOM ROUNDED",p.."_bottom_round",true)
    addToggle({},"FIXED MAP SIZE",p.."_fixed_size",false)
  end
  addToggle({ },"START WORLD COLOR","start_world_color",true)
  addToggle({ },"START WORLD ICONS","start_world_icons",true)

  -- Preview settings are independent: never mutate Overworld preferences to render Start Menu.
  local independentKeys={
    world={"world_corners","world_corner_radius","world_round","world_lower","world_match_label_corners","world_font","world_label_width","world_text_alpha","world_bg_alpha","world_label_on","world_color","world_icons","show_world_player","show_names"},
    localmap={"local_corners","local_corner_radius","local_round","local_match_label_corners","local_arc","local_arc_external","local_arc_full","local_arc_round","local_arc_length","local_arc_gap","local_arc_thickness","local_font","local_label_width","local_text_alpha","local_bg_alpha","local_label_on","local_lower","hidden_item_count","auto_palette","detail","trail","fog","fog_alpha","fog_radius","fog_complete","fog_threshold","show_npcs","show_rival","show_tall_grass","show_trainers","show_defeated","show_items","show_player","show_names","markers","exits","player_direction","exploration_progress","show_boulders","show_cut","show_holes","show_stairs","show_elevators","show_centers","show_marts","show_gyms","important_doors","show_other_warps"}
  }
  for _,keys in pairs(independentKeys) do
    for _,key in ipairs(keys) do
      local newKey="start_"..key
      if defaults[newKey]==nil and toggles[newKey]==nil then
        local isToggle=toggles[key]~=nil
        local initial=defaults[key]; if isToggle then initial=toggles[key] end
        if initial~=nil then
          if isToggle then toggles[newKey]=initial; schema[#schema+1]={key=newKey,type="toggle",label=newKey,default=initial}
          else
            local spec; for _,e in ipairs(schema) do if e.key==key then spec=e; break end end
            defaults[newKey]=initial
            schema[#schema+1]={key=newKey,type="number",label=newKey,default=initial,min=spec and spec.min or 0,max=spec and spec.max or 100,step=spec and spec.step or 5}
          end
        end
      end
    end
  end
  -- Local preview style and zoom, distinct from the active Overworld profile.
  addToggle({ },"START DRAGON MAP","start_circle_map",false)
  addToggle({ },"START CENTER PLAYER","start_center_player",true)
  addNumber({ },"START ZOOM MODE","start_zoom_mode",1,0,1,1)
  addNumber({ },"START OUTDOOR TILES","start_zoom_tiles",24,8,48,2)
  addNumber({ },"START INDOOR TILES","start_zoom_indoor",12,8,48,2)
  -- Explicit aliases for the Start World Map drawing path.
  addNumber({ },"START ARROW SIZE","start_arrow_scale",100,50,200,10)
  addNumber({ },"START ARROW OPACITY","start_arrow_alpha",95,0,100,5)
  addToggle({},"WORLD LOCATION NAMES","world_map_names",false)
  addToggle({},"START WORLD LOCATION NAMES","start_world_map_names",true)
  -- Unified label/frame controls; legacy keys remain available for saved preferences.
  for _,p in ipairs({"local","world","start_local","start_world"}) do
    local function num(suffix,d,lo,hi,step) if defaults[p..suffix]==nil then addNumber({},suffix,p..suffix,d,lo,hi,step) end end
    local function tog(suffix,d) if toggles[p..suffix]==nil then addToggle({},suffix,p..suffix,d) end end
    tog("_square_on",p:find("world")~=nil); tog("_square_external",true)
    num("_square_thickness",100,10,250,10); num("_square_gap",2,0,20,1)
    num("_square_radius",15,0,50,5); num("_square_alpha",85,0,100,5)
    tog("_square_follow",true); tog("_square_rounded",true); tog("_square_arc",false)
    num("_square_arc_length",80,40,100,5)
    num("_top_height",100,70,160,5); num("_top_gap",2,0,15,1); num("_top_offset_x",0,-20,20,1)
    num("_top_radius",25,0,50,5); num("_bottom_radius",25,0,50,5)
    num("_bottom_font",100,50,180,10); num("_bottom_width",100,40,100,5)
    num("_bottom_text_alpha",100,0,100,5); num("_bottom_bg_alpha",85,0,100,5)
    num("_bottom_height",100,70,160,5); num("_bottom_gap",2,0,15,1); num("_bottom_offset_x",0,-20,20,1)
    tog("_bottom_round",true)
  end
  addNumber({},"RING OPACITY","local_arc_alpha",85,0,100,5)
  addNumber({},"RING OPACITY","start_local_arc_alpha",85,0,100,5)
  addToggle({},"LOCAL AREA LABELS","start_local_show_names",true)
  -- Marker styles have their own Start profile.
  for _,c in ipairs(cats) do
    addNumber({},"SIZE","start_"..c.."_size",100,25,250,5)
    addNumber({},"OPACITY","start_"..c.."_alpha",80,0,100,5)
  end
  addNumber(extraPages.radarpage,"CORNER RADIUS","radar_radius",5,0,50,5)
  addNumber(extraPages.startradarconfig,"CORNER RADIUS","start_radar_radius",5,0,50,5)
  -- R3: optional advanced detail and compact Start sidebar, separate environments.
  for _,p in ipairs({"world","start_world"}) do
    addNumber({},"NAME DETAIL",p.."_name_detail",0,0,2,1)
    -- Keep the original style indices (0 CLEAN, 1 BOXED) for existing saves.
    addNumber({},"NAME STYLE",p.."_name_style",0,0,2,1)
    addNumber({},"NAME SCALE",p.."_name_scale",100,50,150,10)
    addNumber({},"NAME OPACITY",p.."_name_alpha",90,0,100,5)
    addToggle({},"CITY / TOWN NAMES",p.."_name_cities",true)
    addToggle({},"ROUTE NAMES",p.."_name_routes",false)
    addToggle({},"SPECIAL PLACE NAMES",p.."_name_places",true)
    addToggle({},"CURRENT LOCATION ONLY",p.."_name_current",false)
    addToggle({},"SHORT ROUTES",p.."_name_short_routes",true)
    addToggle({},"SHORT CITY / TOWN NAMES",p.."_name_short_places",false)
    addNumber({},"NAME CONTRAST",p.."_name_contrast",100,0,100,5)
    addNumber({},"BOX OPACITY",p.."_name_box_alpha",78,0,100,5)
    addToggle({},"BOX CONNECTOR",p.."_name_connector",true)
    for _,kind in ipairs({"forest","cave","league","landmark"}) do
      addToggle({},"WORLD "..kind:upper().." ICONS",p.."_icons_"..kind,true)
    end
  end
  addNumber(extraPages.startradarconfig,"COLUMN WIDTH","start_radar_column_width",21,12,28,1)
  addNumber(extraPages.startradarconfig,"ROW SPACING","start_radar_row_spacing",25,0,100,5)
  addToggle(extraPages.startradarconfig,"DISTRIBUTE ROWS","start_radar_fill_rows",false)
  addNumber(extraPages.startradarconfig,"CONTENT ALIGNMENT","start_radar_content_align",0,0,2,1)
  addNumber({},"MAP SAFE MARGIN","start_map_margin",1,0,8,1)
  -- R4: independent fit controls and encounter-group colors.
  for _,p in ipairs({"local","world","start_local","start_world"}) do
    for _,side in ipairs({"top","bottom"}) do
      addToggle({},"FIT TO TEXT",p.."_"..side.."_fit",true)
      addNumber({},"TEXT PADDING",p.."_"..side.."_padding",30,10,100,5)
    end
  end
  for _,p in ipairs({"radar","start_radar"}) do
    local rows=p=="radar" and extraPages.radarpage or extraPages.startradarconfig
    addToggle(rows,"FIT TO CONTENT",p.."_fit",true)
    addNumber(rows,"TEXT PADDING",p.."_padding",40,10,100,5)
    addNumber(rows,"COLOR INTENSITY",p.."_terrain_color",80,0,100,5)
    if p=="radar" then addNumber(rows,"ROW SPACING",p.."_row_spacing",25,0,100,5) end
  end
  for _,p in ipairs({"local","start_local"}) do
    addNumber({},"TERRAIN COLORS",p.."_terrain_mode",0,0,2,1)
  end
  -- R5 navigation options: local_ names route through both independent style profiles.
  for _,p in ipairs({"local","start_local"}) do
    local nav={}; extraPages[p.."navigation"]=nav
    addNumber(nav,"DARK NAVIGATION",p.."_dark_mode",2,0,2,1)
    addNumber(nav,"DARK RADIUS",p.."_dark_radius",2,1,6,1)
    addNumber(nav,"FLASH RADIUS",p.."_flash_radius",8,2,16,1)
    addNumber(nav,"FLASH STATE",p.."_flash_state",0,0,2,1)
    addToggle(nav,"DIM DISCOVERED",p.."_dark_memory",true)
    addNumber(nav,"TRAIL LENGTH",p.."_trail_length",60,10,120,10)
    addNumber(nav,"TRAIL SIZE",p.."_trail_size",130,50,300,10)
    addNumber(nav,"TRAIL OPACITY",p.."_trail_alpha",95,0,100,5)
    addToggle(nav,"TRAIL CONNECT",p.."_trail_connect",true)
    addToggle(nav,"DISCOVERED EXITS ONLY",p.."_known_exits",false)
    addToggle(nav,"WAYPOINTS",p.."_waypoints",true)
    addToggle(nav,"HM STATUS",p.."_hm_status",false)
    addToggle(nav,"ESCAPE ROPE COUNT",p.."_rope_count",false)
    nav[#nav+1]={"PRESET: CLASSIC","r5_preset_classic"}
    nav[#nav+1]={"PRESET: EXPLORER","r5_preset_explorer"}
    nav[#nav+1]={"PRESET: NAVIGATOR","r5_preset_navigator"}
    nav[#nav+1]={"MARK / UNMARK HERE","r5_waypoint"}
    nav[#nav+1]={"CLEAR AREA WAYPOINTS","r5_clear_waypoints"}
  end
  for _,p in ipairs({"radar","start_radar"}) do
    local rows=p=="radar" and extraPages.radarpage or extraPages.startradarconfig
    addNumber(rows,"SCREEN MARGIN",p.."_margin",radarMarginDefault,0,10,1)
    addNumber(rows,"BIOME GAP",p.."_group_gap",25,0,100,5)
  end
  -- A schema key is registered only once. Boolean defaults must not live in numeric defaults.
  local unique,clean={},{}
  for i=#schema,1,-1 do local e=schema[i]; if not unique[e.key] then unique[e.key]=true; table.insert(clean,1,e) end end
  schema=clean
  for k in pairs(toggles) do defaults[k]=nil end
  mod.options:define(schema)
  local profileKeys={}
  for _,entry in ipairs(schema) do
    local k=entry.key
    if k:match("^local_") or k:match("^zoom_") or k=="center_player" or k=="circle_radius" or k=="detail" or k=="auto_palette" or k=="fog" or k:match("^fog_") or k=="trail" then profileKeys[k]=true end
  end
  local function profile()
    if type(custom.profiles)~="table" then
      local old={}; for k in pairs(profileKeys) do if custom[k]~=nil then old[k]=custom[k] end end
      local dragon=custom.circle_map~=false
      custom.profiles={classic={center_player=false,zoom_mode=1},dragon={center_player=true,zoom_mode=1,local_arc=true,local_arc_external=true,local_arc_full=true,local_arc_thickness=100}}
      local target=custom.profiles[dragon and "dragon" or "classic"]
      for k,v in pairs(old) do target[k]=v end
      for k in pairs(profileKeys) do custom[k]=nil end
    end
    local key=custom.circle_map~=false and "dragon" or "classic"
    if type(custom.profiles[key])~="table" then custom.profiles[key]={} end
    return custom.profiles[key]
  end
  -- Preserve legacy shared local preferences in both style profiles on first load.
  local localShared={center_player=true,zoom_mode=true,zoom_tiles=true,zoom_indoor=true,fixed_map_size=true,hidden_item_count=true,exploration_progress=true,markers=true,exits=true,player_direction=true,important_doors=true}
  for _,entry in ipairs(schema) do
    local k=entry.key
    if (k:match("^show_") and k~="show_world_player" and k~="show_names") or k:match("^rival_") or k:match("^npc_") or k:match("^trainer_") or k:match("^defeated_") or k:match("^item_") or k:match("^door_") or k:match("^important_") or k:match("^obstacle_") or k:match("^player_") or k:match("^connection_") then localShared[k]=true end
  end
  for k in pairs(localShared) do profileKeys[k]=true end
  migrateProfiles=function()
    local active=profile()
    if not custom.previewFix2Profiles then
      for k in pairs(localShared) do
        if custom[k]~=nil then
          for _,p in pairs(custom.profiles) do if type(p)=="table" then p[k]=custom[k] end end
          custom[k]=nil
        elseif active[k]~=nil then
          for _,p in pairs(custom.profiles) do if type(p)=="table" and p[k]==nil then p[k]=active[k] end end
        end
      end
      -- Preserve old bottom style where it was previously inherited from the top.
      for _,p in pairs(custom.profiles) do if type(p)=="table" then
        for _,pair in ipairs({{"local_bottom_font","local_font"},{"local_bottom_width","local_label_width"},{"local_bottom_text_alpha","local_text_alpha"},{"local_bottom_bg_alpha","local_bg_alpha"},{"local_bottom_round","local_round"},{"local_square_follow","local_match_label_corners"},{"local_arc_alpha","local_bg_alpha"}}) do if p[pair[1]]==nil then p[pair[1]]=p[pair[2]] end end
        if custom.show_names==false then p.local_label_on=false; p.local_lower=false end
      end end
      for _,pair in ipairs({{"world_bottom_font","world_font"},{"world_bottom_width","world_label_width"},{"world_bottom_text_alpha","world_text_alpha"},{"world_bottom_bg_alpha","world_bg_alpha"},{"world_bottom_round","world_round"}}) do if custom[pair[1]]==nil then custom[pair[1]]=custom[pair[2]] end end
      if custom.show_names==false then custom.world_label_on=false; custom.world_lower=false end
      custom.previewFix2Profiles=true; mod.save:set("navigationSettings",custom)
    end
  end
  local startStyleKeys={}
  for _,e in ipairs(schema) do
    local k=e.key; local bare=k:match("^start_(.+)$")
    if bare and k~="start_circle_map" and (localShared[bare] or bare:match("^local_") or bare:match("^zoom_") or bare:match("^fog_") or bare=="fog" or bare=="center_player" or bare=="detail" or bare=="auto_palette" or bare=="trail" or bare=="hidden_item_count" or bare=="exploration_progress" or bare=="markers" or bare=="exits" or bare=="player_direction" or (bare:match("^show_") and bare~="show_world_player" and bare~="show_names") or bare=="important_doors") then startStyleKeys[k]=true end
  end
  local function startProfile()
    if type(custom.startStyleProfiles)~="table" then
      custom.startStyleProfiles={classic={},dragon={}}
      for k in pairs(startStyleKeys) do
        if custom[k]~=nil then for _,p in pairs(custom.startStyleProfiles) do p[k]=custom[k] end end
      end
    end
    local k=custom.start_circle_map==true and "dragon" or "classic"
    if type(custom.startStyleProfiles[k])~="table" then custom.startStyleProfiles[k]={} end
    return custom.startStyleProfiles[k]
  end
  local function put(k,v)
    if startStyleKeys[k] then startProfile()[k]=v
    elseif profileKeys[k] then profile()[k]=v else custom[k]=v end
  end
  local previewScope,previewHeight=nil,nil
  local function resolvedKey(k)
    if previewScope and not k:match("^start_") then
      if k=="fixed_map_size" then return "start_local_fixed_size" end
      if k=="show_names" and previewScope=="local" then return "start_local_show_names" end
      local mapped="start_"..k
      if defaults[mapped]~=nil or toggles[mapped]~=nil then return mapped end
      -- Geometry/terrain options missing a Start alias must never read the active Overworld profile.
      return k,true
    end
    return k,false
  end
  local function value(k)
    local unmapped; k,unmapped=resolvedKey(k)
    if not unmapped then
      local v
      if startStyleKeys[k] then v=startProfile()[k]
      elseif profileKeys[k] then v=profile()[k]
      else v=custom[k] end
      if v~=nil then return v end
      -- Runtime option defaults may be user-configured but are not a live profile fallback.
      if not startStyleKeys[k] and not profileKeys[k] then
        v=mod.options:get(k); if v~=nil then return v end
      end
    end
    if toggles[k]~=nil then return toggles[k] end
    return defaults[k]
  end
  local limits={}; for _,e in ipairs(schema) do if e.type=="number" then limits[e.key]=e end end
  local function opt(k)
    local key=resolvedKey(k)
    local e=limits[key] or limits[k]
    local v=tonumber(value(k)) or defaults[key] or defaults[k]
    if e then if not v or v~=v then v=e.default end; v=math.max(e.min,math.min(e.max,v)) end
    return v
  end
  -- Migrate after both profile accessors exist, preserve explicit OFF and existing settings.
  local oldMigrate=migrateProfiles
  migrateProfiles=function()
    oldMigrate()
    if not custom.previewFix2R3 then
      if custom.start_radar_content_align==nil and custom.start_radar_corner==2 then custom.start_radar_content_align=2 end
      custom.previewFix2R3=true; mod.save:set("navigationSettings",custom)
    end
    if not custom.previewFix2R5 then
      -- Requested new layout defaults; retain manual alternative via Advanced.
      custom.radar_corner=3; custom.radar_horizontal=true
      custom.start_radar_content_align=0; custom.start_radar_fill_rows=false
      custom.previewFix2R5=true; mod.save:set("navigationSettings",custom)
    end
    if not custom.previewFix2R7 then
      -- Translate the three legacy detail modes into the new explicit filters.
      -- Never overwrite a previously saved new option.
      for _,p in ipairs({"world","start_world"}) do
        local detail=tonumber(custom[p.."_name_detail"])
        if detail==nil then detail=tonumber((mod.options:get(p.."_name_detail"))) or 0 end
        if custom[p.."_name_routes"]==nil then custom[p.."_name_routes"]=detail~=0 end
        if custom[p.."_name_current"]==nil then custom[p.."_name_current"]=detail==2 end
      end
      custom.previewFix2R7=true; mod.save:set("navigationSettings",custom)
    end
    if custom.previewFix2Render2 then return end
    startProfile()
    for _,pr in pairs(custom.startStyleProfiles) do if type(pr)=="table" then
      if pr.start_local_lower_label==nil then pr.start_local_lower_label=pr.start_local_lower end
      if pr.start_local_label_round==nil then pr.start_local_label_round=pr.start_local_round end
      if pr.start_local_square_follow==nil then pr.start_local_square_follow=pr.start_local_match_label_corners end
    end end
    if custom.start_world_lower_label==nil then custom.start_world_lower_label=custom.start_world_lower end
    if custom.start_world_label_round==nil then custom.start_world_label_round=custom.start_world_round end
    if custom.start_world_map_names==nil then custom.start_world_map_names=custom.start_show_names end
    -- Leave existing frame mode, opacity and visibility untouched.
    if custom.start_radar_hud==nil then custom.start_radar_hud=custom.radar_hud end
    custom.previewFix2Render2=true
    mod.save:set("navigationSettings",custom)
  end
  local function clamp(v,a,b) return math.max(a,math.min(b,v)) end
  local function styled(c,r,a) return r*opt(c.."_size")/100,a*opt(c.."_alpha")/100 end
  local localBounds
  local function linkedSpan(W,H,lw,lh)
    local span=math.min(W,H)*opt("world_size")/100
    if value("world_auto_size") and not value("world_fixed_size") then span=math.min(math.min(W,H)*.60,math.max(lw,lh)*.50) end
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
    if value("swap") and prefix=="local" then p="world" end
    local margin=math.max(2,math.min(W,H)*.008)
    local preset=opt(p.."_corner")
    local px=clamp(opt(p.."_x"),0,100)/100
    local py=clamp(opt(p.."_y"),0,100)/100
    if preset>0 then
      px=(preset==1 or preset==3) and .04 or .96
      py=(preset==1 or preset==2) and .04 or .96
    end
    local plateH=value("show_names") and (love.graphics.getFont():getHeight()+7) or 0
    local x=clamp(W*px-w*u*clamp((px-.05)/.90,0,1),margin,math.max(margin,W-w*u-margin))
    local y=clamp(H*py+plateH-(h*u+plateH)*clamp((py-.05)/.90,0,1),margin+plateH,math.max(margin+plateH,H-h*u-margin))
    local attach=opt("world_attach")
    -- Attach remains relative to Local Map, including after Swap.

    if attach>0 and mode==3 and prefix=="world" and localBounds then
      local B=localBounds; local gap=math.min(W,H)*opt("world_link_gap")/100
      local ph,lower=linkedLabels()
      u=linkedSpan(W,H,B.right-B.left,B.bottom-B.top)/math.max(w,h)
      local room=({H-B.bottom-gap-ph-lower-margin,B.top-gap-ph-lower-margin,W-B.right-gap-margin-4,B.left-gap-margin-4})[attach]
      -- Keep the user-selected size when attached; avoid silent crushing.
      -- If it cannot fit, clamp to the available screen, not to a negative gap.
      local maxU=math.min((W-2*margin-4)/w,(H-2*margin-ph-lower)/h)
      if room>0 then maxU=math.min(maxU,room/(attach<=2 and h or w)) end
      u=math.min(u,maxU)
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
  local function labelBase(w,h)
    -- Scale with actual viewport/map geometry so labels are readable at both
    -- logical Game Boy coordinates and high-resolution/widescreen viewports.
    return math.max(3,previewHeight and previewHeight*.037 or math.min(w,h)*.085)
  end
  local function labelScale(p,w,h,lower)
    return labelBase(w,h)/math.max(1,g.getFont():getHeight())*opt(lower and p.."_bottom_font" or p.."_font")/100
  end
  local function decorationGap(k,w,h) return math.min(w,h)*opt(k)/100 end
  local function frameThickness(p,w,h,circular)
    local f=g.getFont(); local unit=math.min(w,h)
    local key=p..(circular and "_arc_" or "_square_")
    -- Relative to actual map, not the unscaled UI font alone. The user controls thickness.
    local thick=math.max(1,math.min(unit*.28,math.max(unit*.075,labelBase(w,h)*1.65)*opt(key.."thickness")/100))
    local lowerKey=previewScope and p.."_lower_label" or p.."_lower"
    if value(p.."_label_on") or value(lowerKey) then
      thick=math.max(thick,math.max(3,math.min(unit*.28,labelBase(w,h)*1.15)))
    end
    return thick
  end
  local function labelHeight(p,w,h,lower)
    local f=g.getFont(); local k=p..(lower and "_bottom_" or "_top_")
    local sc=labelScale(p,w,h,lower)
    local padding=math.max(2,labelBase(w,h)*.35)
    local base=f:getHeight()*sc+padding
    if lower and p=="local" and w*opt(p.."_bottom_width")/100<f:getWidth("MAP=100% | C=99 | T=99 | ?=99")*sc+4 then base=2*f:getHeight()*sc+padding end
    return math.max(base,(labelBase(w,h)*1.45)*opt(k.."height")/100)
  end
  local function decoration(x,y,w,h,p,top,bottom,circular,rad)
    local f=g.getFont(); local unit=math.min(w,h); local pi=math.pi
    local topOn=value(p.."_label_on")
    local lowerKey=previewScope and p.."_lower_label" or p.."_lower"
    local bottomOn=value(lowerKey)
    local topRound=previewScope and p.."_label_round" or p.."_round"
    local ring=circular and value(p.."_arc")
    local square=not circular and value(p.."_square_on")
    local arc=not circular and not square and value(p.."_square_arc")
    local function props(lower)
      local k=p..(lower and "_bottom_" or "_")
      return labelScale(p,w,h,lower),opt(lower and k.."width" or p.."_label_width")/100,opt(k.."text_alpha")/100,opt(k.."bg_alpha")/100
    end
    local function caption(txt,cx,cy,ww,hh,lower)
      if not txt or txt=="" or ww<=2 or hh<=2 then return end
      txt=tostring(txt):upper()
      local sc,_,alpha=props(lower)
      if alpha<=0 then return end
      local lines={txt}
      if lower and txt:find(" | ",1,true) and f:getWidth(txt)*sc>ww-4 then
        local parts={}; for part in txt:gmatch("[^|]+") do parts[#parts+1]=part:match("^%s*(.-)%s*$") end
        -- Split at a separator, selecting the split with the smallest maximum width.
        local best=math.huge
        for n=1,#parts-1 do
          local a,b=table.concat(parts," | ",1,n),table.concat(parts," | ",n+1)
          local width=math.max(f:getWidth(a),f:getWidth(b))
          if width<best then best=width; lines={a,b} end
        end
        local one=math.min(sc,(ww-4)/math.max(1,f:getWidth(txt)),(hh-2)/f:getHeight())
        local two=math.min(sc,(ww-4)/math.max(1,best),(hh-2)/(2*f:getHeight()))
        if two<=one then lines={txt} end
      end
      local longest=1; for _,line in ipairs(lines) do longest=math.max(longest,f:getWidth(line)) end
      sc=math.min(sc,(ww-4)/longest,(hh-2)/(#lines*f:getHeight()))
      if sc<=0 then return end
      color(menuTheme.text,alpha)
      for i,line in ipairs(lines) do g.print(line,cx-f:getWidth(line)*sc/2,cy+(i-1-#lines/2)*f:getHeight()*sc,0,sc,sc) end
    end
    if ring or square or arc then
      local key=p..(ring and "_arc_" or "_square_")
      local external=value(key.."external")
      local gap=decorationGap(key.."gap",w,h)
      local thick=frameThickness(p,w,h,ring)
      local alpha=opt(key.."alpha")/100
      local full=square or (ring and value(key.."full"))
      local length=opt(ring and key.."length" or p.."_square_arc_length")/100
      local d=external and gap+thick/2+2 or -(gap+thick/2)
      d=math.max(-unit*.35,d)
      local cx,cy=x+w/2,y+h/2
      if ring then
        local rr=math.max(thick/2+1,unit/2+d)
        local function band(mid,sweep)
          color(menuTheme.band,alpha)
          for i=0,95 do
            local t=mid-sweep+2*sweep*i/96; local q=mid-sweep+2*sweep*(i+1)/96
            local outer,inner=rr+thick/2,rr-thick/2
            g.polygon("fill",cx+math.sin(t)*outer,cy-math.cos(t)*outer,cx+math.sin(q)*outer,cy-math.cos(q)*outer,cx+math.sin(q)*inner,cy-math.cos(q)*inner,cx+math.sin(t)*inner,cy-math.cos(t)*inner)
          end
          if not full and value(key.."round") then for _,t in ipairs({mid-sweep,mid+sweep}) do g.circle("fill",cx+math.sin(t)*rr,cy-math.cos(t)*rr,thick/2) end end
        end
        if full then band(0,pi) else band(0,1.35*length); band(pi,1.35*length) end
        local function curved(txt,lower)
          local sc,width,aa=props(lower); txt=tostring(txt or ""):upper(); if txt=="" or aa<=0 then return end
          sc=math.min(sc,rr*2*1.35*(full and 1 or length)*width/math.max(1,f:getWidth(txt)+4),(thick-2)/f:getHeight())
          if sc<=0 then return end
          color(menuTheme.text,aa); local advance=-f:getWidth(txt)*sc/2
          for i=1,#txt do local ch=txt:sub(i,i); local cw=f:getWidth(ch)*sc; local t=(advance+cw/2)/rr; g.print(ch,cx+math.sin(t)*rr,cy+(lower and 1 or -1)*math.cos(t)*rr,lower and -t or t,sc,sc,f:getWidth(ch)/2,f:getHeight()/2); advance=advance+cw end
        end
        if topOn then curved(top,false) end; if bottomOn then curved(bottom,true) end
      else
        local fw,fh=math.max(thick+2,w+2*d),math.max(thick+2,h+2*d)
        local r=value(key.."follow") and (rad>0 and math.max(0,rad+d) or 0) or (value(key.."rounded") and math.min(fw,fh)*opt(key.."radius")/100 or 0)
        r=math.min(r,fw/2,fh/2)
        -- A single non-overlapping mesh strip, including rounded corners.
        local function contour(offset)
          local hw,hh=math.max(.5,fw/2+offset),math.max(.5,fh/2+offset)
          local cr=math.max(0,math.min(r+offset,hw,hh)); if r==0 then cr=0 end
          local pts={}
          for _,c in ipairs({{hw-cr,-hh+cr,-pi/2},{hw-cr,hh-cr,0},{-hw+cr,hh-cr,pi/2},{-hw+cr,-hh+cr,pi}}) do
            for j=0,12 do local t=c[3]+j*pi/24; pts[#pts+1]={cx+c[1]+math.cos(t)*cr,cy+c[2]+math.sin(t)*cr} end
          end
          return pts
        end
        local outer,inner=contour(thick/2),contour(-thick/2)
        color(menuTheme.band,alpha)
        -- Walk the rounded perimeter by distance. Partial arcs are centered on
        -- the top and bottom edges, with the same geometry as Full Square.
        local function segment(i,j,t0,t1)
          local function lerp(a,b,t) return a+(b-a)*t end
          local a,b,c,e=outer[i],outer[j],inner[j],inner[i]
          g.polygon("fill",lerp(a[1],b[1],t0),lerp(a[2],b[2],t0),lerp(a[1],b[1],t1),lerp(a[2],b[2],t1),lerp(e[1],c[1],t1),lerp(e[2],c[2],t1),lerp(e[1],c[1],t0),lerp(e[2],c[2],t0))
        end
        local mid=contour(0); local distances={}; local perimeter=0
        for i=1,#mid do local j=i%#mid+1; distances[i]=perimeter; local dx,dy=mid[j][1]-mid[i][1],mid[j][2]-mid[i][2]; perimeter=perimeter+math.sqrt(dx*dx+dy*dy) end
        local topCenter=(distances[#mid]+perimeter)/2
        local bottomCenter=(distances[26]+distances[27])/2
        -- Each arc spans at most half the perimeter, so they never overlap.
        local half=perimeter*.245*length
        for i=1,#outer do
          local j=i%#outer+1; local from,to=distances[i],i==#outer and perimeter or distances[j]
          if full and to>from then segment(i,j,0,1)
          elseif not full and to>from then
            for _,center in ipairs({topCenter,bottomCenter}) do
              for _,shift in ipairs({-perimeter,0,perimeter}) do
                local lo=math.max(from,center+shift-half); local hi=math.min(to,center+shift+half)
                if hi>lo then segment(i,j,(lo-from)/(to-from),(hi-from)/(to-from)) end
              end
            end
          end
        end
        local ww=math.max(2,math.min(fw-2*r,full and fw or fw*length)-4)
        local function integrated(txt,lower)
          local _,width=props(lower); local requested=ww*width
          local shift=clamp(w*opt(p..(lower and "_bottom_offset_x" or "_top_offset_x"))/100,-(ww-requested)/2,(ww-requested)/2)
          caption(txt,cx+shift,cy+(lower and fh/2 or -fh/2),requested,thick,lower)
        end
        if topOn then integrated(top,false) end
        if bottomOn then integrated(bottom,true) end
      end
      return
    end
    local function simple(txt,lower)
      local sc,width,_,aa=props(lower); local k=p..(lower and "_bottom_" or "_top_")
      local ww=w*width; local hh=labelHeight(p,w,h,lower)
      if txt and value(k.."fit") then
        local padding=math.max(2,labelBase(w,h)*opt(k.."padding")/100)
        ww=math.min(ww,math.max(2,f:getWidth(tostring(txt):upper())*sc+2*padding))
      end
      if not txt or txt=="" or (aa<=0 and select(3,props(lower))<=0) then return end
      local gap=decorationGap(k.."gap",w,h); local xx=x+(w-ww)/2+w*opt(k.."offset_x")/100
      local yy=lower and y+h+gap+2 or y-hh-gap-2
      local rounded=value(lower and p.."_bottom_round" or topRound)
      local radius=rounded and math.min(ww,hh)*opt(k.."radius")/100 or 0
      if not circular and value(p.."_match_label_corners") then
        radius=value(p.."_corners") and math.min(ww,hh)*opt(p.."_corner_radius")/100 or 0
      end
      color(menuTheme.band,aa); g.rectangle("fill",xx,yy,ww,hh,radius)
      caption(txt,xx+ww/2,yy+hh/2,ww,hh,lower)
    end
    if topOn then simple(top,false) end; if bottomOn then simple(bottom,true) end
  end
  local function decorationExtents(p,w,h,circular)
    local ring=circular and value(p.."_arc")
    local square=not circular and (value(p.."_square_on") or value(p.."_square_arc"))
    if ring or square then
      local k=p..(ring and "_arc_" or "_square_")
      local pad=value(k.."external") and (decorationGap(k.."gap",w,h)+frameThickness(p,w,h,ring)+2) or 2
      return pad,pad,pad,pad
    end
    local left,right,top,bottom=2,2,2,2
    for _,lower in ipairs({false,true}) do
      local key=lower and (previewScope and p.."_lower_label" or p.."_lower") or p.."_label_on"; local on=value(key)
      if on then
        local k=p..(lower and "_bottom_" or "_top_")
        local ww=w*opt(lower and p.."_bottom_width" or p.."_label_width")/100
        local xx=(w-ww)/2+w*opt(k.."offset_x")/100
        left=math.max(left,-xx); right=math.max(right,xx+ww-w)
        local pad=labelHeight(p,w,h,lower)+decorationGap(k.."gap",w,h)+2
        if lower then bottom=pad else top=pad end
      end
    end
    return left,right,top,bottom
  end
  local function decorationPad(p,w,h,circular)
    return math.max(decorationExtents(p,w,h,circular))
  end
  -- Fit actual content plus active decorations. Monotonic conservative shrink;
  -- center the entire visible composition rather than the raw map rectangle.
  local function fitPreview(p,ratioW,ratioH,box,circular)
    local u=math.min(box.w/ratioW,box.h/ratioH)
    for i=1,8 do
      local w,h=ratioW*u,ratioH*u
      local l,r,t,b=decorationExtents(p,w,h,circular)
      local target=math.min(math.max(1,box.w-l-r)/ratioW,math.max(1,box.h-t-b)/ratioH)
      if target>=u then break end
      u=target
    end
    local w,h=ratioW*u,ratioH*u
    local l,r,t,b=decorationExtents(p,w,h,circular)
    return box.x+(box.w-w-l-r)/2+l,box.y+(box.h-h-t-b)/2+t,u,{l=l,r=r,t=t,b=b}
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
  -- Count only objects with reliable live state. Unsupported quest metadata is omitted.
  local function areaCounts(game,pos,live)
    local collected,trainers,events=0,0,0
    local hasEvent=false
    for _,m in ipairs(live and live.markers or {}) do
      if m.kind=="item" then collected=collected+1 end
      if m.kind=="quest" or m.kind=="event" then events=events+1; hasEvent=true end
    end
    local ok=pcall(function()
      local def=game.overworld.map and game.overworld.map.def
      local beaten=game.save.defeatedTrainers or {}
      local flags=game.save.flags or {}
      for _,obj in ipairs(def and def.objects or {}) do
        if obj.index and obj.trainerClass and not beaten[tostring(pos.mapId).."_obj_"..tostring(obj.index)] then
          local active=true
          if type(obj.hideFlag)=="string" and flags[obj.hideFlag] then active=false end
          if active then
            local npc=mod.world:npc(pos.mapId,obj.index)
            if npc then
              local px,py=npc:position()
              if type(px)=="table" then px,py=px.x,px.y end
              if type(px)=="number" and type(py)=="number" and px>=0 and py>=0 then trainers=trainers+1 end
            end
          end
        end
      end
    end)
    return collected,ok and trainers or nil,hasEvent and events or nil
  end
  -- Actual native lighting data is independent of presentation overrides.
  local function nativeDarkState(game,pos)
    local id=tostring(pos.mapId):upper():gsub("[^A-Z0-9]","")
    local map=game.overworld and game.overworld.map
    local def=map and map.def
    local darkArea=id:find("ROCKTUNNEL",1,true)~=nil or (def and def.dark==true)
    if not darkArea then return false,nil end
    local ow=game.overworld or {}
    if type(ow.mapPalOffset)=="number" then return true,ow.mapPalOffset==0 end
    if type(ow.wMapPalOffset)=="number" then return true,ow.wMapPalOffset==0 end
    if type(ow.flashActive)=="boolean" then return true,ow.flashActive end
    -- Unknown engine field: conservative dark, with explicit manual override.
    return true,nil
  end
  local function darkState(game,pos)
    local area,lit=nativeDarkState(game,pos)
    if not area then return false,nil end
    local override=opt("local_flash_state")
    if override==1 then return true,false elseif override==2 then return true,true end
    return area,lit
  end
  local function exploredPercent(visited,w,h)
    local n=0
    for yy=0,h-1 do for xx=0,w-1 do if visited[xx..":"..yy] then n=n+1 end end end
    return w*h>0 and math.min(100,math.floor(100*n/(w*h))) or 0,n
  end
  local function discoveryRadius(game,pos)
    local area,lit=darkState(game,pos)
    if area and opt("local_dark_mode")>0 then
      if opt("local_dark_mode")==2 and lit==true then return opt("local_flash_radius"),area,lit end
      return opt("local_dark_radius"),area,lit
    end
    return opt("fog_radius"),false,lit
  end
  local function trackMovement(game,pos)
    if type(pos.x)~="number" or type(pos.y)~="number" then return end
    if cachedMap~=pos.mapId or not overview then overview=mod.world:mapOverview(); cachedMap=pos.mapId end
    local o=overview; if not o or not o.width or not o.height then return end
    local px,py=math.floor(pos.x),math.floor(pos.y)
    if px<0 or py<0 or px>=o.width or py>=o.height then return end
    local id=pos.mapId
    if lastTrailMap~=id then trails={}; lastTrailMap=id end
    explored[id]=explored[id] or {}; trails[id]=trails[id] or {}
    local visited,trail=explored[id],trails[id]
    local rr=discoveryRadius(game,pos)
    fieldTick=(fieldTick or 0)+1
    if fieldTick>=15 or not lastDiscovery or lastDiscovery.id~=id or lastDiscovery.x~=px or lastDiscovery.y~=py then
      fieldTick=0; fieldActions={}
      local ok,actions=pcall(function() return mod.world:availableFieldActions() end)
      if ok and type(actions)=="table" then for _,action in ipairs(actions) do if type(action)=="table" and type(action.id)=="string" then fieldActions[action.id:lower()]=true end end end
    end
    if lastDiscovery and lastDiscovery.id==id and lastDiscovery.x==px and lastDiscovery.y==py and lastDiscovery.r==rr then return end
    lastDiscovery={id=id,x=px,y=py,r=rr}
    for dy=-rr,rr do for dx=-rr,rr do
      local xx,yy=px+dx,py+dy
      if dx*dx+dy*dy<=rr*rr and xx>=0 and yy>=0 and xx<o.width and yy<o.height then visited[xx..":"..yy]=true end
    end end
    local last=trail[#trail]
    if not last or last.x~=px or last.y~=py then
      trail[#trail+1]={x=px,y=py}; if #trail>120 then table.remove(trail,1) end
    end
  end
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
    local scaleReference=not value("fixed_map_size") and not value("local_auto_size") and math.max(aspectX,aspectY)*span or nil
    local bx,by,u,a
    if not preview then bx,by,u,a=layout(vp,"local",rw,rh,scaleReference) end
    local ox=clamp(math.floor(((tonumber(pos.x) or 0)+.5)*w/o.width-rw/2),math.min(0,(w-rw)/2),math.max(0,w-rw))
    local oy=clamp(math.floor(((tonumber(pos.y) or 0)+.5)*h/o.height-rh/2),math.min(0,(h-rh)/2),math.max(0,h-rh))
    local centered=value("center_player") and type(pos.x)=="number" and type(pos.y)=="number"
    if centered then
      ox=(pos.x+.5)*w/o.width-rw/2
      oy=(pos.y+.5)*h/o.height-rh/2
    end
    local ringPad=0
    if not preview then
      local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
      local p=value("swap") and "world" or "local"
      local margin=math.min(W,H)*.03
      ringPad=decorationPad("local",rw*u,rh*u,value("circle_map"))
      u=math.min(u,math.max(1,W-2*(margin+ringPad))/rw,math.max(1,H-2*(margin+ringPad))/rh)
      local outerW,outerH=rw*u+2*ringPad,rh*u+2*ringPad
      local left=margin+(W-outerW-2*margin)*clamp((opt(p.."_x")-5)/90,0,1)
      local top=margin+(H-outerH-2*margin)*clamp((opt(p.."_y")-5)/90,0,1)
      local attach=mode==3 and opt("world_attach") or 0
      local ws=linkedSpan(W,H,outerW,outerH); local ph,lower=linkedLabels()
      local gap=math.min(W,H)*opt("world_link_gap")/100
      if attach==1 then top=math.min(top,H-margin-outerH-gap-ws*.9-ph-lower)
      elseif attach==2 then top=math.max(top,margin+gap+ws*.9+ph+lower)
      elseif attach==3 then left=math.min(left,W-margin-outerW-gap-ws-4)
      elseif attach==4 then left=math.max(left,margin+gap+ws+4) end
      bx=clamp(left,margin,math.max(margin,W-outerW-margin))+ringPad
      by=clamp(top,margin,math.max(margin,H-outerH-margin))+ringPad
    end
    if preview then
      if not value("fixed_map_size") then
        rw,rh=w,h
        if value("circle_map") then rw,rh=math.max(w,h),math.max(w,h) end
        ox,oy=(w-rw)/2,(h-rh)/2
      end
      bx,by,u=fitPreview("local",rw,rh,preview,value("circle_map"))
      a=opt("local_alpha")/100; ringPad=0
    end
    local x,y=bx-ox*u,by-oy*u
    local function inside(px,py,r)
      return (px-r>=bx and py-r>=by and px+r<=bx+rw*u and py+r<=by+rh*u)
    end
    local circular=value("circle_map")
    local roundedLocal=not circular and value("local_corners")
    local localCornerRadius=math.min(rw*u,rh*u)*opt("local_corner_radius")/100
    local cx,cy=bx+rw*u/2,by+rh*u/2
    local radius=math.min(rw*u,rh*u)/2
    if circular then
      color({.12,.18,.14},a); g.circle("fill",cx,cy,radius+2)
      local ok=pcall(function() g.stencil(function() g.circle("fill",cx,cy,radius) end,"replace",1); g.setStencilTest("equal",1) end)
      if not ok then circular=false; frame(bx,by,rw*u,rh*u,a) end
    elseif roundedLocal then
      color({.12,.18,.14},a)
      g.rectangle("fill",bx-2,by-2,rw*u+4,rh*u+4,localCornerRadius+2)
      local ok=pcall(function()
        g.stencil(function() g.rectangle("fill",bx,by,rw*u,rh*u,localCornerRadius) end,"replace",1)
        g.setStencilTest("equal",1)
      end)
      if not ok then roundedLocal=false; frame(bx,by,rw*u,rh*u,a) end
    else frame(bx,by,rw*u,rh*u,a) end
    localBounds={left=circular and cx-radius or bx,right=circular and cx+radius or bx+rw*u,top=circular and cy-radius or by,bottom=circular and cy+radius or by+rh*u}
    if ringPad>0 then
      localBounds.left=localBounds.left-ringPad; localBounds.right=localBounds.right+ringPad
      localBounds.top=localBounds.top-ringPad; localBounds.bottom=localBounds.bottom+ringPad
    end
    if preview then preview.actual={x=circular and cx-radius or bx,y=circular and cy-radius or by,w=circular and radius*2 or rw*u,h=circular and radius*2 or rh*u} end
    hudBounds[#hudBounds+1]=localBounds
    do
      color({.32,.34,.32},a)
      g.rectangle("fill",bx,by,rw*u,rh*u)
    end
    local id=pos.mapId
    explored[id]=explored[id] or {}; trails[id]=trails[id] or {}
    local visited,trail=explored[id],trails[id]
    local rr,darkArea,flashLit=discoveryRadius(game,pos)
    local function nowVisible(xx,yy)
      if type(pos.x)~="number" or type(pos.y)~="number" then return false end
      return (xx-math.floor(pos.x))^2+(yy-math.floor(pos.y))^2<=rr^2
    end
    local pal=value("auto_palette") and palette(pos) or shades
    local terrainMode=opt("local_terrain_mode") or 0
    local waterColor={.25,.55,.85}; local grassColor={.32,.49,.23}
    if terrainMode>0 then
      local amount=terrainMode==2 and .60 or .28
      local vivid=palette(pos); local mixed={}
      for i,c in ipairs(pal) do
        local target=vivid[i] or c
        if terrainMode==2 then
          local mean=(target[1]+target[2]+target[3])/3
          target={clamp(mean+(target[1]-mean)*1.35,0,1),clamp(mean+(target[2]-mean)*1.35,0,1),clamp(mean+(target[3]-mean)*1.35,0,1)}
        end
        mixed[i]={c[1]*(1-amount)+target[1]*amount,c[2]*(1-amount)+target[2]*amount,c[3]*(1-amount)+target[3]*amount}
      end
      pal=mixed
      waterColor=terrainMode==2 and {.12,.49,.92} or {.22,.52,.82}
      grassColor=terrainMode==2 and {.20,.58,.18} or {.30,.53,.25}
    end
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
        color(pal[c] or waterColor,a)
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
              color(grassColor,a); g.rectangle("fill",l,t,rr-l,bb-t)
              local px,py=(l+rr)/2,(t+bb)/2; local d=math.min(rr-l,bb-t)*.24
              color({.72,.84,.47},a); g.line(px-d,py-d,px,py+d,px,py-d,px,py+d,px+d,py-d)
            end
          end
        end
      end
    end) end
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
          if visible and (not value("local_known_exits") and not darkArea or visited[m.x..":"..m.y]) then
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
              if inside(xx,yy,r+1) and (not darkArea or visited[cx..":"..cy] or nowVisible(cx,cy)) then obstacle(xx,yy,r,a,"cut") end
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
      hiddenSuffix=string.format("?=%d",remaining)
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
                if value("show_boulders") and inside(xx,yy,r+1) and (not darkArea or visited[px..":"..py] or nowVisible(px,py)) then obstacle(xx,yy,r,a,"boulder") end
              elseif rival then
                local xx,yy=x+(px+.5)*sx,y+(py+.5)*sy
                local r,aa=styled("rival",math.max(3,math.min(sx,sy)*.55),a)
                if value("show_rival") and inside(xx,yy,r+1) and (not value("fog") or visited[px..":"..py]) then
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
    local progress,count=exploredPercent(visited,o.width,o.height)
    local complete=value("fog") and value("fog_complete") and not darkArea and count*100>=o.width*o.height*opt("fog_threshold")
    if (value("fog") and not complete) or darkArea then
      for yy=math.floor(oy*o.height/h),math.ceil((oy+rh)*o.height/h)-1 do
        for xx=math.floor(ox*o.width/w),math.ceil((ox+rw)*o.width/w)-1 do
          local known=visited[xx..":"..yy]
          local current=nowVisible(xx,yy)
          if (not known and not (darkArea and current)) or (darkArea and known and not current and value("local_dark_memory")) then
            if darkArea then color({.035,.045,.04},a*(known and .48 or 1)) else color({.46,.48,.45},a*opt("fog_alpha")/100) end
            local l,t=math.max(bx,x+xx*sx),math.max(by,y+yy*sy)
            local r,b=math.min(bx+rw*u,x+(xx+1)*sx),math.min(by+rh*u,y+(yy+1)*sy)
            if r>l and b>t then g.rectangle("fill",l,t,r-l,b-t) end
          end
        end
      end
    end
    -- Trail is drawn above fog with contrasting outline; never join discontinuous warps.
    if value("trail") then
      local r=math.max(1,math.min(sx,sy)*.20*opt("local_trail_size")/100)
      local first=math.max(1,#trail-opt("local_trail_length")+1)
      local prev=nil
      for i=first,#trail do
        local q=trail[i]; local px,py=x+(q.x+.5)*sx,y+(q.y+.5)*sy
        local alpha=a*opt("local_trail_alpha")/100*(.4+.6*(i-first+1)/math.max(1,#trail-first+1))
        if inside(px,py,r+1) and (not darkArea or visited[q.x..":"..q.y]) then
          if prev and value("local_trail_connect") and math.abs(q.x-prev.q.x)+math.abs(q.y-prev.q.y)==1 then
            color({.15,.10,.04},alpha); g.setLineWidth(r*2.5); g.line(prev.x,prev.y,px,py)
            color({1,.82,.28},alpha); g.setLineWidth(r*1.2); g.line(prev.x,prev.y,px,py); g.setLineWidth(1)
          end
          color({.15,.10,.04},alpha); g.circle("fill",px,py,r+1)
          color({1,.88,.35},alpha); g.circle("fill",px,py,r)
          prev={x=px,y=py,q=q}
        else prev=nil end
      end
    end
    if value("local_waypoints") then
      for _,q in pairs(waypoints[id] or {}) do
        local px,py=x+(q.x+.5)*sx,y+(q.y+.5)*sy; local r=math.max(3,math.min(sx,sy)*.45)
        if inside(px,py,r+1) then color({.08,.10,.15},a); g.polygon("fill",px,py-r-1,px+r+1,py,px,py+r+1,px-r-1,py)
          color({.9,.35,.85},a); g.polygon("fill",px,py-r,px+r,py,px,py+r,px-r,py) end
      end
    end
    -- Directional indicators for declared map connections, not exact exit coordinates unless supplied.
    if value("exits") and not darkArea and not value("local_known_exits") then pcall(function()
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
    if circular or roundedLocal then g.setStencilTest() end
    do
      local lx,ly,lw=circular and cx-radius or bx,circular and cy-radius or by,circular and radius*2 or rw*u
      local parts={}
      if value("exploration_progress") then
        parts[#parts+1]=string.format("MAP=%d%%",progress)
        local nativeDark,nativeLit=nativeDarkState(game,pos)
        if nativeDark and nativeLit~=nil then parts[#parts+1]=nativeLit and "FLASH" or "DARK" end
      end
      do
        local c,t,e=areaCounts(game,pos,live)
        parts[#parts+1]=string.format("C=%d",c)
        if t~=nil then parts[#parts+1]=string.format("T=%d",t) end
        if e~=nil then parts[#parts+1]=string.format("E/Q=%d",e) end
      end
      if hiddenSuffix~="" then parts[#parts+1]=hiddenSuffix end
      if value("local_hm_status") then
        local ready={}; for _,hm in ipairs({"cut","strength","surf","flash"}) do if fieldActions and fieldActions[hm] then ready[#ready+1]=hm:upper() end end
        if #ready>0 then parts[#parts+1]="READY: "..table.concat(ready,"/") end
      end
      if value("local_rope_count") then
        local inv=game.save and game.save.inventory
        local n=type(inv)=="table" and inv.ESCAPE_ROPE
        if type(n)=="number" then parts[#parts+1]="ROPE="..n elseif n==true then parts[#parts+1]="ROPE=1" elseif type(inv)=="table" and n==nil then parts[#parts+1]="ROPE=0" end
      end
      decoration(lx,ly,lw,circular and radius*2 or rh*u,"local",areaName(game,pos),table.concat(parts," | "),circular,roundedLocal and localCornerRadius or 0)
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
    for i=1,#specs do local p=icons[i]
      local kind=p and ({"forest","cave","league"})[p.kind] or "landmark"
      if p and value("world_icons_"..kind) then
      local xx,yy=x+(p.x+2.5)*u,y+(p.y+1.5)*u
      local r,aa=styled("world_"..kind,u*.43,a)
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
  local function worldNameEntry(id,e,currentId,currentX,currentY)
    local cx,cy=coords(e); if not cx or not cy then return end
    local raw=tostring(e.name or id):gsub("_"," "):gsub("<PK><MN>","POKEMON")
    local normalized=raw:upper()
    local route=normalized:match("ROUTE%s*(%d+)")
    local place=normalized:match(" CITY$") or normalized:match(" TOWN$")
    local category=route and "routes" or (place and "cities" or "places")
    if not value("world_name_"..category) then return end
    local current=id==currentId
    if value("world_name_current") and not (current or (cx==currentX and cy==currentY)) then return end
    local name=raw
    if route then name=value("world_name_short_routes") and ("R"..route) or ("ROUTE "..route)
    elseif place and value("world_name_short_places") then name=normalized:gsub(" CITY$",""):gsub(" TOWN$","") end
    return {cx=cx,cy=cy,name=name,key=normalized,route=route~=nil,current=current,id=tostring(id)}
  end
  local function worldNames(locations,x,y,u,a,currentId)
    if not value("world_map_names") then return end
    local labels,unique={},{}
    local style=opt("world_name_style")
    local nameAlpha=a*opt("world_name_alpha")/100
    if nameAlpha<=0 then return end
    local contrast=opt("world_name_contrast")/100
    local currentX,currentY=coords(locations[currentId])
    for id,e in pairs(locations) do
      local entry=worldNameEntry(id,e,currentId,currentX,currentY)
      if entry then labels[#labels+1]=entry end
    end
    table.sort(labels,function(a,b)
      if a.current~=b.current then return a.current end
      if a.route~=b.route then return not a.route end
      if a.key==b.key then return a.id<b.id end
      return a.key<b.key
    end)
    local used={}; local f=g.getFont()
    local baseScale=math.min(.70,u/21)*opt("world_name_scale")/100
    if baseScale<=0 then return end
    for _,p in ipairs(labels) do if not unique[p.key] then
      unique[p.key]=true
      local px,py=x+(p.cx+2.5)*u,y+(p.cy+1.5)*u
      local scale=math.min(baseScale,math.max(0,20*u-6)/math.max(1,f:getWidth(p.name)))
      if scale>0 then
        local w,h=f:getWidth(p.name)*scale+4,f:getHeight()*scale+2
        for _,dy in ipairs({-h,2,-2*h,h+2,-3*h,2*h+2,-4*h,3*h+2}) do
          local xx,yy=clamp(px-w/2,x,x+20*u-w),py+dy
          local ok=xx>=x and xx+w<=x+20*u and yy>=y and yy+h<=y+18*u
          for _,b in ipairs(used) do if xx<b.x+b.w and xx+w>b.x and yy<b.y+b.h and yy+h>b.y then ok=false end end
          if ok then
            if style==1 then
              if value("world_name_connector") then
                menuColor(g,menuTheme.text,.65*nameAlpha*contrast); g.setLineWidth(1)
                g.line(px,py,clamp(px,xx+2,xx+w-2),clamp(py,yy+1,yy+h-1))
              end
              local bgAlpha=nameAlpha*opt("world_name_box_alpha")/100
              menuColor(g,menuTheme.band,bgAlpha); g.rectangle("fill",xx,yy,w,h,2)
              if contrast>0 and bgAlpha>0 then
                menuColor(g,menuTheme.border,bgAlpha*contrast*.65); g.rectangle("line",xx+.5,yy+.5,w-1,h-1,2)
              end
            elseif contrast>0 then
              menuColor(g,menuTheme.border,nameAlpha*contrast)
              local d=math.max(.5,scale*f:getHeight()*.075)
              if style==2 then
                for _,offset in ipairs({{-d,0},{d,0},{0,-d},{0,d},{-d,-d},{-d,d},{d,-d},{d,d}}) do
                  g.print(p.name,xx+2+offset[1],yy+1+offset[2],0,scale,scale)
                end
              else
                g.print(p.name,xx+2+d,yy+1+d,0,scale,scale)
              end
            end
            menuColor(g,menuTheme.text,nameAlpha); g.print(p.name,xx+2,yy+1,0,scale,scale)
            used[#used+1]={x=xx,y=yy,w=w,h=h}; break
          end
        end
      end
    end end
  end
  local function worldMap(game,vp,pos,preview)
    local tm=game.data and game.data.field and game.data.field.townMap
    if type(tm)~="table" then return end
    local locations=tm.locations or tm
    local x,y,u,a
    if preview then x,y,u,a=preview.x,preview.y,preview.u,opt("world_alpha")/100
    else x,y,u,a=layout(vp,"world",20,18) end
    if u<=0 then return end
    local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
    local pad=decorationPad("world",20*u,18*u,false)
    if not preview then
      u=math.min(u,math.max(1,W-2*pad-4)/20,math.max(1,H-2*pad-4)/18)
      x=clamp(x,pad+2,math.max(pad+2,W-pad-2-20*u)); y=clamp(y,pad+2,math.max(pad+2,H-pad-2-18*u))
    end
    hudBounds[#hudBounds+1]={left=x-pad,right=x+20*u+pad,top=y-pad,bottom=y+18*u+pad}
    local rounded=value("world_corners")
    local worldRadius=math.min(20*u,18*u)*opt("world_corner_radius")/100
    if rounded then color({.12,.18,.14},a); g.rectangle("fill",x-2,y-2,20*u+4,18*u+4,worldRadius+2) else frame(x,y,20*u,18*u,a) end
    if rounded then g.stencil(function() g.rectangle("fill",x,y,20*u,18*u,worldRadius) end,"replace",1); g.setStencilTest("equal",1) end
    color(value("world_color") and {.27,.55,.76} or {.7,.7,.7},a); g.rectangle("fill",x,y,20*u,18*u)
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
        worldNames(locations,x,y,u,a,pos.mapId)
        if rounded then g.setStencilTest() end
        decoration(x,y,20*u,18*u,"world","KANTO",areaName(game,pos),false,rounded and worldRadius or 0)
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
    color(value("world_color") and {.47,.68,.36} or {.45,.45,.45},a)
    for key in pairs(seen) do
      local cx,cy=key:match("([^:]+):([^:]+)"); cx,cy=tonumber(cx),tonumber(cy)
      g.rectangle("fill",x+(cx+1.75)*u,y+(cy+.75)*u,1.5*u,1.5*u)
    end
    for key,kind in pairs(seen) do
      local cx,cy=key:match("([^:]+):([^:]+)"); cx,cy=tonumber(cx),tonumber(cy)
      color(value("world_color") and (kind==1 and {.94,.83,.49} or {.95,.65,.18}) or (kind==1 and {.85,.85,.85} or {.3,.3,.3}),a)
      g.rectangle("fill",x+(cx+2)*u,y+(cy+1)*u,u,u)
    end
    worldIcons(locations,x,y,u,a)
    local cx,cy=coords(locations[pos.mapId])
    if value("show_world_player") and cx and cy then dot(x+(cx+2.5)*u,y+(cy+1.5)*u,styled("world_player",math.max(2,u*.38),a)) end
    worldNames(locations,x,y,u,a,pos.mapId)
    if rounded then g.setStencilTest() end
    decoration(x,y,20*u,18*u,"world","KANTO",areaName(game,pos),false,rounded and worldRadius or 0)
  end
  local function previewMap(game,vp,pos)
    local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
    if W/H<1.5 then return end
    local radarVisible=value("start_radar_hud") and dexUnlocked[game.save]
    local sidebar=radarVisible and W*opt("start_radar_column_width")/100 or 0
    local safe=H*opt("start_map_margin")/100
    local mapLeft=sidebar+safe; local mapRight=W*.765-safe
    local available=math.max(1,mapRight-mapLeft)
    local localFirst=(custom.start_preview_mode==1)
    local showLocal=(previewLocal ~= localFirst)
    local p=showLocal and "local" or "world"
    previewScope=p; previewHeight=H
    local scale=opt(p=="local" and "start_local_scale" or "start_world_scale")/100
    local auto=value(p.."_auto_size") and (showLocal or not value("world_fixed_size"))
    local arrowAlpha=opt("start_arrow_alpha")/100
    local arrowSize=math.max(3,H*.024)*opt("start_arrow_scale")/100
    local arrowReserve=arrowAlpha>0 and arrowSize*1.72+H*.008 or 0
    local maxW=math.max(8,available-2*arrowReserve)
    local maxH=math.max(8,H-2*safe)
    local factor=auto and 1 or math.min(1,scale)
    local pw,ph=maxW*factor,maxH*factor
    local box={x=mapLeft+(available-pw)/2,y=(H-ph)/2,w=pw,h=ph}
    startRadarSlot=nil
    if radarVisible then local m=H*opt("start_radar_margin")/100; startRadarSlot={x=m,y=m,w=math.max(1,sidebar-2*m),h=math.max(1,H-2*m)} end
    local bounds
    if showLocal then localMap(game,vp,pos,box); bounds=box.actual
    else
      local x,y,u=fitPreview("world",20,18,box,false)
      worldMap(game,vp,pos,{x=x,y=y,u=u}); bounds={x=x,y=y,w=20*u,h=18*u}
    end
    if bounds and arrowAlpha>0 then
      local l,r=decorationExtents(p,bounds.w,bounds.h,showLocal and value("circle_map"))
      local cy=bounds.y+bounds.h/2; local z=arrowSize
      local left=math.max(mapLeft+z,bounds.x-l-z-H*.004)
      local right=math.min(mapRight-z,bounds.x+bounds.w+r+z+H*.004)
      -- A contrast outline plus filled arrow, never gated by either caption.
      for _,a in ipairs({{left,-1},{right,1}}) do
        local x,d=a[1],a[2]
        g.setColor(.10,.16,.12,arrowAlpha); g.polygon("fill",x+d*z,cy,x-d*z*.70,cy-z,x-d*z*.70,cy+z)
        g.setColor(.96,.97,.88,arrowAlpha); g.polygon("fill",x+d*z*.68,cy,x-d*z*.42,cy-z*.67,x-d*z*.42,cy+z*.67)
      end
    end
    previewScope=nil; previewHeight=nil
  end
  local modes={"OFF","LOCAL","WORLD","BOTH"}
  local pages={
    main={{"OVERWORLD MINI MAPS","overworldpage"},{"START MENU MAP","startmenupage"},{"DEXNAV","dexnav_enabled"},{"CUSTOMIZE MENU","customize_menu"},{"RESTORE DEFAULTS","reset"}},
    overworldpage={{"DISPLAY MODE","mode"},{"MAP STYLE","circle_map"},{"LOCAL MAP","local"},{"WORLD MAP","world"},{"SWAP POSITION","swap"},{"CENTER PLAYER","center_player"},{"ZOOM MODE","zoom_mode",0,1,1},{"OUTDOOR TILES","zoom_tiles",8,48,2},{"INDOOR TILES","zoom_indoor",8,48,2},{"MAP MARKERS","markerpage"},{"RADAR CONFIG","radarpage"}},
    startmenupage={{"ARROW SIZE","start_arrow_scale",50,200,10},{"ARROW OPACITY","start_arrow_alpha",0,100,5},{"START MENU MAP","start_preview_mode"},{"LOCAL MAP","startlocalpage"},{"WORLD MAP","startworldpage"},{"RADAR CONFIG","startradarconfig"}},
    startlocalpage={{"MAP SCALE","start_local_scale",35,100,5},{"AUTO SIZE","start_local_auto_size"},{"FIXED SIZE","start_local_fixed_size"},{"OPACITY","start_local_alpha",20,100,5},{"MAP STYLE","start_circle_map"},{"CENTER PLAYER","start_center_player"},{"ZOOM MODE","start_zoom_mode",0,1,1},{"OUTDOOR TILES","start_zoom_tiles",8,48,2},{"INDOOR TILES","start_zoom_indoor",8,48,2},{"AUTO PALETTE","start_auto_palette"},{"HIGH DETAIL","start_detail"},{"TRAIL","start_trail"},{"FOG OF WAR","start_fog"},{"FOG SETTINGS","startfogpage"},{"LABELS","startlocallabelpage"},{"LOCAL OBJECTS","startmarkerpage"}},
    startworldpage={{"MAP SCALE","start_world_scale",35,100,5},{"AUTO SIZE","start_world_auto_size"},{"FIXED SIZE","start_world_fixed_size"},{"OPACITY","start_world_alpha",20,100,5},{"WORLD COLOR","start_world_color"},{"WORLD ICONS","start_world_icons"},{"WORLD PLAYER","start_show_world_player"},{"AREA NAMES","start_show_names"},{"ROUNDED CORNERS","start_world_corners"},{"CORNER RADIUS","start_world_corner_radius",5,50,5},{"LABELS","startworldlabelpage"}},
    startlocallabelpage={{"TOP LABEL","startlocaltoplabel"},{"BOTTOM LABEL","startlocalbottomlabel"}},
    startworldlabelpage={{"FULL SQUARE","start_world_square_on"},{"EXTERNAL FRAME","start_world_square_external"},{"FRAME THICKNESS","start_world_square_thickness",50,250,10},{"FRAME GAP","start_world_square_gap",0,20,1},{"CORNER RADIUS","start_world_square_radius",0,50,5},{"FRAME OPACITY","start_world_square_alpha",0,100,5},{"TOP LABEL","startworldtoplabel"},{"BOTTOM LABEL","startworldbottomlabel"}},
    startlocaltoplabel={{"SHOW LABEL","start_local_label_on"},{"FONT SCALE","start_local_font",50,180,10},{"LABEL WIDTH","start_local_label_width",40,100,5},{"TEXT OPACITY","start_local_text_alpha",0,100,5},{"BACKGROUND","start_local_bg_alpha",0,100,5},{"BAR HEIGHT","start_local_top_height",70,160,5},{"BAR GAP","start_local_top_gap",0,15,1},{"OFFSET X","start_local_top_offset_x",-20,20,1},{"ROUNDED LABEL","start_local_label_round"}},
    startworldtoplabel={{"SHOW LABEL","start_world_label_on"},{"FONT SCALE","start_world_font",50,180,10},{"LABEL WIDTH","start_world_label_width",40,100,5},{"TEXT OPACITY","start_world_text_alpha",0,100,5},{"BACKGROUND","start_world_bg_alpha",0,100,5},{"BAR HEIGHT","start_world_top_height",70,160,5},{"BAR GAP","start_world_top_gap",0,15,1},{"OFFSET X","start_world_top_offset_x",-20,20,1},{"ROUNDED LABEL","start_world_label_round"}},
    startlocalbottomlabel={{"SHOW LABEL","start_local_lower_label"},{"FONT SCALE","start_local_bottom_font",50,180,10},{"LABEL WIDTH","start_local_bottom_width",40,100,5},{"TEXT OPACITY","start_local_bottom_text_alpha",0,100,5},{"BACKGROUND","start_local_bottom_bg_alpha",0,100,5},{"BAR HEIGHT","start_local_bottom_height",70,160,5},{"BAR GAP","start_local_bottom_gap",0,15,1},{"ROUNDED LABEL","start_local_bottom_round"}},
    startworldbottomlabel={{"SHOW LABEL","start_world_lower_label"},{"FONT SCALE","start_world_bottom_font",50,180,10},{"LABEL WIDTH","start_world_bottom_width",40,100,5},{"TEXT OPACITY","start_world_bottom_text_alpha",0,100,5},{"BACKGROUND","start_world_bottom_bg_alpha",0,100,5},{"BAR HEIGHT","start_world_bottom_height",70,160,5},{"BAR GAP","start_world_bottom_gap",0,15,1},{"ROUNDED LABEL","start_world_bottom_round"}},
    
    localmap={{"SIZE","local_size",15,60,5},{"OPACITY","local_alpha",20,100,5},{"POSITION PRESET","local_corner",0,4,1},{"POSITION X","local_x",0,100,1},{"POSITION Y","local_y",0,100,1},{"AUTO PALETTE","auto_palette"},{"HIGH DETAIL","detail"},{"FIXED MAP SIZE","fixed_map_size"},{"AUTO SIZE","local_auto_size"},{"TRAIL","trail"},{"FOG OF WAR","fog"},{"BACK","back"}},
    worldmap={{"SIZE","world_size",15,60,5},{"OPACITY","world_alpha",20,100,5},{"ATTACH TO LOCAL","world_attach",0,4,1},{"POSITION PRESET","world_corner",0,4,1},{"POSITION X","world_x",0,100,1},{"POSITION Y","world_y",0,100,1},{"WORLD COLOR","world_color"},{"WORLD ICONS","world_icons"},{"WORLD PLAYER","show_world_player"},{"LINK GAP","world_link_gap",0,10,1},{"AUTO SIZE","world_auto_size"},{"FIXED SIZE","world_fixed_size"},{"BACK","back"}},
    markerpage={{"NPCS","show_npcs"},{"RIVAL","show_rival"},{"TALL GRASS","show_tall_grass"},{"TRAINERS","show_trainers"},{"DEFEATED TRAINERS","show_defeated"},{"VISIBLE ITEMS","show_items"},{"LOCAL PLAYER","show_player"},{"AREA NAMES","show_names"},{"ENTRANCES","markers"},{"MAP CONNECTIONS","exits"},{"PLAYER DIRECTION","player_direction"},{"EXPLORATION %","exploration_progress"},{"BUILDINGS","buildingpage"},{"OBSTACLES","obstaclepage"},{"MARKER STYLES","stylepage"},{"BACK","back"}},
    obstaclepage={{"STRENGTH BOULDERS","show_boulders"},{"CUT TREES","show_cut"},{"HOLES","show_holes"},{"STAIRS","show_stairs"},{"ELEVATORS","show_elevators"},{"BACK","back"}},
    buildingpage={{"POKEMON CENTERS","show_centers"},{"POKE MARTS","show_marts"},{"GYMS","show_gyms"},{"IMPORTANT NPCS","important_doors"},{"OTHER ENTRANCES","show_other_warps"},{"BACK","back"}},
    legendpage={{"MAP% = EXPLORED AREA","legend_map"},{"C = COLLECTABLE ITEMS","legend_c"},{"T = AVAILABLE TRAINERS","legend_t"},{"E/Q = EVENTS OR QUESTS","legend_eq"},{"? = HIDDEN ITEMS","legend_hidden"},{"COUNTS: CURRENT AREA","legend_scope"},{"B: RETURN TO SETTINGS","back"}}
  }
  -- Optional quick menu: keeps the complete settings menu always accessible.
  local quickCatalog={
    {"START MENU MAP","start_preview_mode"},{"DISPLAY MODE","mode"},{"MAP STYLE","circle_map"},
    {"LOCAL MAP","local"},{"WORLD MAP","world"},{"SWAP POSITION","swap"},
    {"CENTER PLAYER","center_player"},{"FIXED MAP SIZE","fixed_map_size"},
    {"ZOOM MODE","zoom_mode"},{"OUTDOOR TILES","zoom_tiles"},{"INDOOR TILES","zoom_indoor"},
    {"MAP MARKERS","markerpage"},{"RADAR SETTINGS","radarpage"},{"DEXNAV","dexnav_enabled"}
  }
  local function quickConfig()
    local q=custom.quickMenu
    if type(q)~="table" then q={} end
    if type(q.order)~="table" then q.order={"local","world","radarpage","markerpage"} end
    if type(q.enabled)~="table" then q.enabled={} end
    if q.active==nil then q.active=true end
    custom.quickMenu=q
    return q
  end
  local function quickEntry(key)
    for _,r in ipairs(quickCatalog) do if r[2]==key then return {r[1],r[2]} end end
  end
  local function quickRows()
    local q=quickConfig(); local rows={}
    for _,key in ipairs(q.order) do
      if q.enabled[key]~=false then
        local r=quickEntry(key); if r then rows[#rows+1]=r end
      end
    end
    rows[#rows+1]={"ALL SETTINGS","allsettings"}
    rows[#rows+1]={"CUSTOMIZE MENU","customize_menu"}
    rows[#rows+1]={"BACK","back"}
    return rows
  end
  local function customizeRows()
    local q=quickConfig(); local rows={}
    local target=settings and settings.customTarget or "main"
    local catalog=pages[target] or {}
    local order=(custom.menuOrder and custom.menuOrder[target]) or {}
    local seen={}
    for _,key in ipairs(order) do
      local r
      for _,candidate in ipairs(catalog) do if candidate[2]==key then r=candidate; break end end
      if r and not seen[key] and r[2]~="customize_menu" and r[2]~="reset_page" and r[2]~="reset" and r[2]~="back" then rows[#rows+1]={r[1],"quickitem:"..key}; seen[key]=true end
    end
    for _,r in ipairs(catalog) do
      if r[2]~="customize_menu" and r[2]~="reset" and r[2]~="reset_page" and r[2]~="back" and not seen[r[2]] then rows[#rows+1]={r[1],"quickitem:"..r[2]} end
    end
    rows[#rows+1]={"RESTORE MENU ORDER","quickrestore"}
    rows[#rows+1]={"BACK","back"}
    return rows
  end
  for k,v in pairs(extraPages) do pages[k]=v end
  table.insert(pages.localmap,{"FOG SETTINGS","fogpage"})
  table.insert(pages.localmap,{"LABEL SETTINGS","locallabel"})
  table.insert(pages.worldmap,{"LABEL SETTINGS","worldlabel"})
  -- Full independent label/marker configuration in Start Menu Map.
  for _,item in ipairs(extraPages.worldlabel) do
    local key=item[2]
    if key~="back" and not key:match("_square_") then
      local newKey=key=="show_names" and "start_show_names" or "start_"..key
      if toggles[newKey]~=nil or defaults[newKey]~=nil then
        pages.startworldlabelpage[#pages.startworldlabelpage+1]={item[1],newKey,item[3],item[4],item[5]}
      end
    end
  end
  for _,item in ipairs(extraPages.locallabel) do
    local key=item[2]
    if key~="back" then
      local newKey="start_"..key
      if toggles[newKey]~=nil or defaults[newKey]~=nil then
        pages.startlocallabelpage[#pages.startlocallabelpage+1]={item[1],newKey,item[3],item[4],item[5]}
      end
    end
  end
  pages.startmarkerpage={}
  for _,item in ipairs(pages.markerpage) do
    local key=item[2]; local newKey="start_"..key
    if toggles[newKey]~=nil or defaults[newKey]~=nil then pages.startmarkerpage[#pages.startmarkerpage+1]={item[1],newKey,item[3],item[4],item[5]} end
  end
  pages.startfogpage={}
  for _,item in ipairs(extraPages.fogpage) do
    local key="start_"..item[2]
    if toggles[key]~=nil or defaults[key]~=nil then pages.startfogpage[#pages.startfogpage+1]={item[1],key,item[3],item[4],item[5]} end
  end
  -- Rebuild label pages: exactly two caption pages and one geometry page.
  for _,env in ipairs({"","start_"}) do
    for _,kind in ipairs({"local","world"}) do
      local p=env..kind; local tag=env=="" and kind or "start"..kind
      local parent=env=="" and kind.."map" or tag.."page"
      local labelPage=env=="" and kind.."label" or tag.."labelpage"
      local topPage=tag.."toplabel"; local botPage=tag.."bottomlabel"; local framePage=tag.."framepage"
      local function n(title,k) local e=limits[k]; return {title,k,e.min,e.max,e.step} end
      local lower=env=="" and p.."_lower" or p.."_lower_label"
      local topRound=env=="" and p.."_round" or p.."_label_round"
      pages[labelPage]={{"TOP LABEL",topPage},{"BOTTOM LABEL",botPage},{"FRAME STYLE",framePage},{"MATCH LABEL CORNERS",p.."_match_label_corners"}}
      pages[topPage]={{"SHOW LABEL",p.."_label_on"},n("FONT SCALE",p.."_font"),n("LABEL WIDTH",p.."_label_width"),n("TEXT OPACITY",p.."_text_alpha"),n("BACKGROUND",p.."_bg_alpha"),n("BAR HEIGHT",p.."_top_height"),n("BAR GAP",p.."_top_gap"),n("OFFSET X",p.."_top_offset_x"),{"ROUNDED LABEL",topRound},n("LABEL RADIUS",p.."_top_radius")}
      pages[botPage]={{"SHOW LABEL",lower},n("FONT SCALE",p.."_bottom_font"),n("LABEL WIDTH",p.."_bottom_width"),n("TEXT OPACITY",p.."_bottom_text_alpha"),n("BACKGROUND",p.."_bottom_bg_alpha"),n("BAR HEIGHT",p.."_bottom_height"),n("BAR GAP",p.."_bottom_gap"),n("OFFSET X",p.."_bottom_offset_x"),{"ROUNDED LABEL",p.."_bottom_round"},n("LABEL RADIUS",p.."_bottom_radius")}
      for _,side in ipairs({{topPage,"top"},{botPage,"bottom"}}) do
        local rows=pages[side[1]]; local k=p.."_"..side[2].."_"
        rows[#rows+1]={"FIT TO TEXT",k.."fit"}; rows[#rows+1]=n("TEXT PADDING",k.."padding")
      end
      if kind=="local" then pages[botPage][#pages[botPage]+1]={"HIDDEN ITEM COUNT",env.."hidden_item_count"}; pages[parent][#pages[parent]+1]=n("TERRAIN COLORS",p.."_terrain_mode") end
      pages[framePage]={{"FRAME MODE","frame_mode:"..p},{"EXTERNAL FRAME",p.."_square_external"},n("FRAME THICKNESS",p.."_square_thickness"),n("FRAME GAP",p.."_square_gap"),n("FRAME OPACITY",p.."_square_alpha"),{"FOLLOW MAP CONTOUR",p.."_square_follow"},{"ROUNDED FRAME",p.."_square_rounded"},n("FRAME RADIUS",p.."_square_radius"),n("ARC LENGTH",p.."_square_arc_length")}
      if kind=="local" then
        local r=pages[framePage]; r[#r+1]={"EXTERNAL ARC",p.."_arc_external"}; r[#r+1]=n("RING THICKNESS",p.."_arc_thickness"); r[#r+1]=n("RING GAP",p.."_arc_gap"); r[#r+1]=n("RING OPACITY",p.."_arc_alpha"); r[#r+1]={"ROUNDED ARC",p.."_arc_round"}; r[#r+1]=n("ARC LENGTH",p.."_arc_length")
      end
      if kind=="world" then pages[labelPage][#pages[labelPage]+1]={"MAP LOCATION NAMES",p.."_map_names"} end
      local r=pages[parent]
      for i=#r,1,-1 do if r[i][2]=="start_show_names" then table.remove(r,i) end end
      for i=#r,1,-1 do if r[i][2]==p.."_corners" or r[i][2]==p.."_corner_radius" then table.remove(r,i) end end
      r[#r+1]={"ROUNDED MAP CORNERS",p.."_corners"}; r[#r+1]=n("MAP CORNER RADIUS",p.."_corner_radius")
    end
  end
  for _,name in ipairs({"buildingpage","obstaclepage","stylepage"}) do
    local target="start"..name; pages[target]={}
    for _,row in ipairs(pages[name]) do
      local k=row[2]; if k~="back" then
        if name=="stylepage" then
          local dest="start"..k; pages[dest]={}
          for _,r in ipairs(pages[k]) do if r[2]~="back" then pages[dest][#pages[dest]+1]={r[1],"start_"..r[2],r[3],r[4],r[5]} end end
          pages[target][#pages[target]+1]={row[1],dest}
        else pages[target][#pages[target]+1]={row[1],"start_"..k,row[3],row[4],row[5]} end
      end
    end
    pages.startmarkerpage[#pages.startmarkerpage+1]={name=="buildingpage" and "BUILDINGS" or name=="obstaclepage" and "OBSTACLES" or "MARKER STYLES",target}
  end
  for i=#pages.startmarkerpage,1,-1 do if pages.startmarkerpage[i][2]=="start_show_names" then table.remove(pages.startmarkerpage,i) end end
  for i=#pages.markerpage,1,-1 do if pages.markerpage[i][2]=="show_names" then table.remove(pages.markerpage,i) end end
  for i=#pages.startstylepage,1,-1 do if pages.startstylepage[i][2]:match("^startstyle_world_") then table.remove(pages.startstylepage,i) end end
  pages.worldmap[#pages.worldmap+1]={"MARKER STYLES","worldstyles"}
  pages.worldstyles={}
  for _,c in ipairs({"world_player","world_forest","world_cave","world_league","world_landmark"}) do pages.worldstyles[#pages.worldstyles+1]={c:upper():gsub("_"," "),"style_"..c} end
  for i=#pages.stylepage,1,-1 do if pages.stylepage[i][2]:match("^style_world_") then table.remove(pages.stylepage,i) end end
  pages.startworldpage[#pages.startworldpage+1]={"MARKER STYLES","startworldstyles"}
  pages.startworldstyles={}
  for _,c in ipairs({"world_player","world_forest","world_cave","world_league","world_landmark"}) do pages.startworldstyles[#pages.startworldstyles+1]={c:upper():gsub("_"," "),"startstyle_"..c} end
  for i=#pages.startradarconfig,1,-1 do local k=pages.startradarconfig[i][2]; if k=="start_radar_horizontal" or k=="start_radar_x" or k=="start_radar_y" or k=="start_radar_corner" then table.remove(pages.startradarconfig,i) end end
  -- R3: split menus without dropping controls. Keep all original page keys.
  for _,env in ipairs({"","start_"}) do
    local p=env.."world"; local tag=env=="" and "world" or "startworld"
    local labelPage=env=="" and "worldlabel" or "startworldlabelpage"
    local namePage=tag.."namepage"
    local appearance=tag.."nameappearance"
    pages[namePage]={{"CITY / TOWN NAMES",p.."_name_cities"},{"ROUTE NAMES",p.."_name_routes"},{"SPECIAL PLACE NAMES",p.."_name_places"},{"CURRENT LOCATION ONLY",p.."_name_current"},{"SHORT ROUTES",p.."_name_short_routes"},{"SHORT CITY / TOWN NAMES",p.."_name_short_places"},{"APPEARANCE",appearance}}
    pages[appearance]={{"NAME STYLE",p.."_name_style",0,2,1},{"FONT SCALE",p.."_name_scale",50,150,10},{"TEXT OPACITY",p.."_name_alpha",0,100,5},{"CONTRAST",p.."_name_contrast",0,100,5},{"BOX OPACITY",p.."_name_box_alpha",0,100,5},{"BOX CONNECTOR",p.."_name_connector"}}
    pages[labelPage][#pages[labelPage]+1]={"LOCATION NAME SETTINGS",namePage}
    local parent=env=="" and "worldmap" or "startworldpage"
    local markerPage=tag.."markers"
    local playerKey=env=="" and "show_world_player" or "start_show_world_player"
    local stylePage=env=="" and "worldstyles" or "startworldstyles"
    -- Existing switches and style page move to the single marker menu.
    for i=#pages[parent],1,-1 do
      local k=pages[parent][i][2]
      if k==p.."_icons" or k==playerKey or k==stylePage then table.remove(pages[parent],i) end
    end
    pages[markerPage]={{"LANDMARK ICONS",p.."_icons"},{"PLAYER POSITION",playerKey},{"FORESTS",p.."_icons_forest"},{"CAVES",p.."_icons_cave"},{"LEAGUE",p.."_icons_league"},{"OTHER LANDMARKS",p.."_icons_landmark"},{"MARKER STYLES",stylePage}}
    pages[parent][#pages[parent]+1]={"MARKERS",markerPage}
  end
  -- The Overworld Local Map owns its zoom and style; quick menu shortcuts still work.
  for i=#pages.overworldpage,1,-1 do
    local r=pages.overworldpage[i]; local k=r[2]
    if k=="circle_map" or k=="center_player" or k=="zoom_mode" or k=="zoom_tiles" or k=="zoom_indoor" or k=="markerpage" then
      table.insert(pages.localmap,1,r); table.remove(pages.overworldpage,i)
    end
  end
  local advancedParents={localadvanced="localmap",worldadvanced="worldmap",startlocaladvanced="startlocalpage",startworldadvanced="startworldpage",radaradvanced="radarpage",startradaradvanced="startradarconfig",startmenuadvanced="startmenupage"}
  for adv,parent in pairs(advancedParents) do
    local basic,advanced={},{}
    for _,r in ipairs(pages[parent]) do
      local k=r[2]
      if k=="back" or k=="reset" or k=="reset_page" or k=="customize_menu" then
      elseif r[1]=="SIZE" or r[1]=="MAP SCALE" or r[1]=="OPACITY" or r[1]=="MAP STYLE" or r[1]=="DISPLAY MODE" or r[1]=="RADAR HUD" or r[1]=="LAYOUT" or r[1]=="LABELS" or r[1]=="LABEL SETTINGS" or r[1]=="LOCAL MAP" or r[1]=="WORLD MAP" or r[1]=="RADAR CONFIG" or r[1]=="START MENU MAP" or r[1]=="FOG OF WAR" or r[1]=="MARKERS" then basic[#basic+1]=r
      else advanced[#advanced+1]=r end
    end
    if parent=="startmenupage" then advanced[#advanced+1]={"SAFE MARGIN","start_map_margin",0,8,1} end
    basic[#basic+1]={"ADVANCED SETTINGS",adv}
    pages[parent],pages[adv]=basic,advanced
  end
  for _,p in ipairs({"local","start_local"}) do
    pages[p.."navigation"]=extraPages[p.."navigation"]
    local parent=p=="local" and "localadvanced" or "startlocaladvanced"
    pages[parent][#pages[parent]+1]={"NAVIGATION ASSISTANCE",p.."navigation"}
  end
  -- R6: root always has recovery actions. Short submenus expose all their
  -- actual controls and can be hidden as one entry from a customizable parent.
  -- Count the full catalog, not the current visibility, to avoid losing recovery
  -- when a larger menu's rows are hidden by a toggle or by customization.
  local compactPages={}
  for page,rows in pairs(pages) do
    if page~="legendpage" then
      for i=#rows,1,-1 do
        local key=rows[i][2]
        if key=="back" or key=="exit" or key=="customize_menu" or key=="reset" or key=="reset_page" then table.remove(rows,i) end
      end
      if page~="main" and #rows<=3 then
        compactPages[page]=true
      else
        rows[#rows+1]={"CUSTOMIZE MENU","customize_menu"}
        rows[#rows+1]={"RESTORE DEFAULTS",page=="main" and "reset" or "reset_page"}
      end
    end
  end

  local function frameMode(p)
    local dragon=p:find("local",1,true) and value(p:match("^start_") and "start_circle_map" or "circle_map")
    if dragon then return value(p.."_arc") and (value(p.."_arc_full") and 1 or 2) or 0,true end
    return value(p.."_square_on") and 1 or (value(p.."_square_arc") and 2 or 0),false
  end
  local function setFrameMode(p,n,dragon)
    if dragon then put(p.."_arc",n~=0); put(p.."_arc_full",n==1)
    else put(p.."_square_on",n==1); put(p.."_square_arc",n==2) end
  end
  local function visibleRows(page)
    local rows={}
    local basePage=advancedParents[page] or page
    local source=page=="quickpage" and quickRows() or (page=="customize_menu" and customizeRows() or pages[page=="fullmain" and "main" or page]) or {}
    if page~="customize_menu" and page~="quickpage" and page~="legendpage" then
      local q=quickConfig()
      local order=not compactPages[page] and custom.menuOrder and custom.menuOrder[page]
      if order and #order>0 then
        local sorted,used={},{}
        for _,id in ipairs(order) do for _,r in ipairs(source) do if r[2]==id and not used[id] then sorted[#sorted+1]=r; used[id]=true end end end
        for _,r in ipairs(source) do if not used[r[2]] then sorted[#sorted+1]=r end end
        source=sorted
      end
      local core,tail={},{}
      for _,r in ipairs(source) do
        if r[2]=="customize_menu" or r[2]=="reset_page" or r[2]=="reset" then tail[#tail+1]=r else core[#core+1]=r end
      end
      for _,r in ipairs(tail) do core[#core+1]=r end
      source=core
    end
    for _,r in ipairs(source) do
      local k=r[2]
      local dragon=value(page:match("^start") and "start_circle_map" or "circle_map")
      local show=true
      -- Customize controls the main menu itself; never hide the recovery entry.
      if not compactPages[page] and page~="customize_menu" and page~="quickpage" and k~="customize_menu" and k~="reset" and k~="reset_page" and custom.menuHidden and custom.menuHidden[page=="fullmain" and "main" or page] and custom.menuHidden[page=="fullmain" and "main" or page][k] then show=false end
      if (k=="local_corner_radius" and not value("local_corners")) or
         (k=="world_corner_radius" and not value("world_corners")) or
         (k=="start_local_corner_radius" and not value("start_local_corners")) or
         (k=="start_world_corner_radius" and not value("start_world_corners")) then show=false end
      if basePage=="localmap" and opt("local_corner")~=0 and (k=="local_x" or k=="local_y") then show=false end
      if basePage=="localmap" and value("circle_map") and (k=="local_corners" or k=="local_corner_radius" or k=="local_match_label_corners") then show=false end
      if basePage=="worldmap" then
        local linked=opt("world_attach")>0
        if (k=="world_link_gap" or k=="world_auto_size") and not linked then show=false end
        if (linked or opt("world_corner")~=0) and (k=="world_x" or k=="world_y") then show=false end
        if linked and k=="world_size" and value("world_auto_size") then show=false end
      end
      local base=k:gsub("^start_","")
      if page:match("framepage$") and not k:match("^frame_mode:") and k~="customize_menu" and k~="reset_page" then
        local p=(page:match("^start") and "start_" or "")..(page:find("world",1,true) and "world" or "local")
        local circular=p:find("local",1,true) and dragon
        local active=circular and value(p.."_arc") or (not circular and (value(p.."_square_on") or value(p.."_square_arc")))
        if not active then show=false end
        if circular and k:match("_arc_length$") and value(p.."_arc_full") then show=false end
        if circular and k:match("_arc_round$") and value(p.."_arc_full") then show=false end
      end
      if base:match("^local_arc") and not dragon then show=false end
      if base:match("^local_square") and dragon then show=false end
      if dragon and (base=="local_corners" or base=="local_corner_radius") then show=false end
      if base=="circle_radius" and not dragon then show=false end
      if base=="local_match_label_corners" and dragon then show=false end
      if k:match("_square_radius$") or k:match("_square_rounded$") then
        if value(k:gsub("_square_.+$","_square_follow")) then show=false end
      end
      if k:match("_square_arc_length$") and not value(k:gsub("_length$","")) then show=false end
      if basePage=="startlocalpage" and (k=="start_center_player" or k=="start_zoom_mode" or k=="start_zoom_tiles" or k=="start_zoom_indoor") and not value("start_local_fixed_size") then show=false end
      if page:match("toplabel$") or page:match("bottomlabel$") then
        local prefix=(page:match("^start") and "start_" or "")..(page:find("world",1,true) and "world" or "local")
        local framed=(prefix:find("local",1,true) and dragon and value(prefix.."_arc")) or ((not prefix:find("local",1,true) or not dragon) and (value(prefix.."_square_on") or value(prefix.."_square_arc")))
        if framed and (r[1]=="BACKGROUND" or r[1]=="BAR HEIGHT" or r[1]=="BAR GAP" or (r[1]=="OFFSET X" and prefix:find("local",1,true) and dragon) or r[1]=="ROUNDED LABEL" or r[1]=="LABEL RADIUS" or r[1]=="FIT TO TEXT" or r[1]=="TEXT PADDING") then show=false end
      end
      if (k:match("_name_box_alpha$") or k:match("_name_connector$")) and opt(k:gsub("_name_.+$","_name_style"))~=1 then show=false end
      if (k=="radar_radius" and not value("radar_round")) or (k=="start_radar_radius" and not value("start_radar_round")) then show=false end
      if (k=="fogpage" and not value("fog")) or (k=="startfogpage" and not value("start_fog")) then show=false end
      if (k=="fog_threshold" and not value("fog_complete")) or (k=="start_fog_threshold" and not value("start_fog_complete")) then show=false end
      if show then rows[#rows+1]=r end
    end
    return rows
  end
  -- Contextual help lives in the settings state, never in the game START menu.
  local function helpFor(row)
    local key=row[2]:gsub("^start_","")
    local exact={
      mode="Choose which minimaps are displayed in the Overworld.",
      world_color="Use colored world-map artwork rather than grayscale.",
      world_icons="Show landmarks such as forests, caves and the Pokemon League.",
      swap="Swap the positions of the two Overworld maps.",
      trail="Show the recent player movement trail on the local map.",
      local_dark_mode="OFF: normal fog. CLASSIC: short radius. DYNAMIC: expand the radius when FLASH is detected.",
      local_flash_state="AUTO: inspect native runtime if exposed; otherwise assume dark. DARK or LIT: manual override for older engines.",
      local_dark_radius="Reveal this many cells around the player in dark caves.",
      local_flash_radius="Reveal this many cells after FLASH in dynamic mode.",
      local_dark_memory="Dim explored cells outside the current light radius.",
      local_trail_connect="Join adjacent trail points; never connect teleports.",
      local_known_exits="Display only visited warp markers; suppress generic directional arrows.",
      local_hm_status="Show the field action availability reported by the engine, when accessible.",
      local_rope_count="Display Escape Rope inventory count, not permission to escape.",
      r5_preset_classic="Apply a minimal navigation preset to this profile. Existing map and HUD styling is retained.",
      r5_preset_explorer="Enable trail, dynamic cave lighting, discovered exits and waypoints for this profile.",
      r5_preset_navigator="Enable Explorer features plus available field actions and Escape Rope count.",
      r5_waypoint="Toggle a marker at the player's current tile. Shared map data, independent visibility.",
      r5_clear_waypoints="Remove all manual waypoints in the current area.",
      radar_margin="Minimum screen margin for the radar. Does not affect other HUDs.",
      radar_group_gap="Spacing between encounter biome blocks.",
      markers="Show entrance and other map markers.",
      exits="Show directional connections to neighboring maps.",
      important_doors="Highlight entrances associated with important NPCs or events.",
      radar_hud="Show or hide the encounter radar HUD in this display environment.",
      radar_padding="Adjust the internal margins around radar text and percentages.",
      radar_round="Round the corners of the radar background.",
      start_preview_mode="Choose the initial map in the START preview, or turn the preview off. LEFT / RIGHT switches maps.",
      circle_map="CLASSIC uses a rectangular local map. DRAGON uses a circular map. Each style keeps its own settings.",
      fixed_map_size="Keep a fixed local viewport instead of cropping to the map extent.",
      local_fixed_size="Keep a fixed local viewport; unlocks the preview zoom and centering controls.",
      world_fixed_size="Use a fixed world-map footprint instead of auto sizing.",
      center_player="Center the local map viewport on the player.",
      zoom_mode="FIXED uses the chosen tile span. AUTO adapts to the current area.",
      zoom_tiles="Reference number of outdoor tiles displayed.", zoom_indoor="Reference number of indoor tiles displayed.",
      fog="Shade areas that have not been explored. This is independent of the other display profile.",
      fog_alpha="Set the darkness of unexplored map areas.", fog_radius="Number of tiles revealed around the player.",
      fog_complete="Allow the map to become fully revealed after reaching the completion threshold.",
      fog_threshold="Exploration percentage needed for automatic full reveal.",
      radar_fit="ON: shrink the panel to fit its text. OFF: keep the manual width and full START column where applicable.",
      radar_horizontal="Choose horizontal encounter groups or a vertical list in the Overworld.",
      radar_fill_rows="Spread rows across the full START column. Overrides fit-to-content height while enabled.",
      radar_content_align="Align the radar content at the top, center or bottom of the reserved column.",
      radar_column_width="Maximum width of the left column; the map uses the remaining central area.",
      radar_terrain_color="Intensity of the distinct colors for grass, caves, indoor encounters, surf and fishing rods. 0 uses a neutral background.",
      radar_secret="Hide species not yet seen in the Pokedex.",
      radar_auto_size="Automatically scale radar text within the available area. FIT TO CONTENT controls the panel dimensions separately.",
      radar_row_spacing="Extra vertical spacing between radar lines.",
      local_terrain_mode="LEGACY keeps the previous palette. SOFT and VIVID enhance verified water and grass colors and area shading.",
      auto_palette="Choose an area-specific palette automatically instead of the standard palette.",
      detail="Use detailed terrain artwork when available from the engine.",
      customize_menu="Hide or reorder menu entries without deleting their settings.",
      reset_page="Restore defaults for settings on this page only.", reset="Restore the active local map style profile.",
      arrow_scale="Change navigation arrow size independently of the map labels.", arrow_alpha="Change arrow opacity; 0 hides arrows.",
      map_margin="Safety margin around the START preview. Smaller values leave more space for maps.",
      world_attach="Attach the Overworld world map to a side of the local map.",
      world_link_gap="Distance between attached Overworld maps.",
      hidden_item_count="Show the count of remaining hidden items when provided by the engine.",
      exploration_progress="Show the explored percentage in the local bottom caption.",
      player_direction="Draw an arrow indicating the player facing direction.",
      dexnav_enabled="Replace the native Pokedex menu entry with DexNav after the required items are acquired.",
      quick_mode="Enable a compact quick settings menu.",
      back="Return to the preceding settings page.", exit="Close settings.",
    }
    if exact[row[2]] then return exact[row[2]] end
    if exact[key] then return exact[key] end
    if key:match("^frame_mode:") then return "NONE uses independent caption bars. FULL SQUARE / FULL RING integrates captions into a continuous frame. ARC uses partial bands. Caption switches still apply." end
    local patterns={
      {"_fit$","Fit a standalone caption background to its text, up to the configured width. Does not change an integrated frame."},
      {"_padding$","Adjust space between text and the edge of its panel. Active in fit-to-content mode for caption bars."},
      {"_label_on$","Show or hide the top caption and its standalone background."},
      {"_lower_label$","Show or hide the bottom caption and its standalone background."},
      {"_lower$","Show or hide the bottom caption and its standalone background."},
      {"_square_follow$","Match the frame curvature to the map. Turn OFF to adjust frame rounding manually."},
      {"_match_label_corners$","Match standalone caption rounding to the map corners."},
      {"_external$","ON draws the frame outside the map. OFF draws it inside."},
      {"_thickness$","Adjust the width of the frame band. Thicker bands leave more room for integrated text."},
      {"_arc_length$","Adjust the length of the partial frame bands; does not affect a full frame."},
      {"_gap$","Adjust the distance between the selected elements."},
      {"_offset_x$","Shift the caption horizontally relative to its map."},
      {"_font$","Scale the selected caption text; long text may shrink to fit."},
      {"_width$","Adjust maximum width of this element relative to its available space."},
      {"_height$","Adjust minimum height of the standalone caption bar."},
      {"_radius$","Adjust corner curvature or radius for the selected element."},
      {"_round$","Enable rounded corners or rounded arc ends for this element."},
      {"_rounded$","Enable rounded corners for the frame."},
      {"_corners$","Enable rounded corners on the rectangular map."},
      {"_alpha$","Adjust opacity of this element. 0 is transparent when permitted."},
      {"_auto_size$","Automatically fit the element to its available space; manual scale may be overridden."},
      {"_scale$","Adjust the size relative to the available display area."},
      {"_size$","Change the size of the selected map, HUD or marker."},
      {"_corner$","Select a preset anchor instead of manual coordinates."},
      {"_[xy]$","Adjust the position along the selected axis."},
      {"_name_detail$","PLACES shows locations, ALL includes routes, CURRENT shows only the current location."},
      {"_name_style$","CLEAN uses a small shadow, BOXED uses a label background, OUTLINED draws a stronger text outline."},
      {"_name_contrast$","Control shadow or outline intensity, or the box border and connector strength."},
      {"_name_box_alpha$","Adjust the background opacity of BOXED names independently from text."},
      {"_name_connector$","Draw a line from each box to its fixed location."},
      {"_name_current$","Restrict displayed names to the current world-map location, subject to enabled categories."},
      {"_name_short_routes$","Use R1 rather than ROUTE 1."},
      {"_name_short_places$","Remove CITY or TOWN from place names."},
      {"_map_names$","Show names on the world map itself, independently of its top and bottom captions."},
      {"^radar_rank_","Choose the order of this encounter category in the radar."},
      {"^radar_show_","Show or hide this encounter category in the radar."},
      {"^show_","Show or hide the selected map feature or marker."},
      {"^quickitem:","A toggles visibility; LEFT / RIGHT changes menu order."},
    }
    for _,item in ipairs(patterns) do if key:match(item[1]) then return item[2] end end
    if pages[row[2]] or row[2]=="local" or row[2]=="world" then return "Open "..row[1].." to view its settings. B returns to this menu." end
    if toggles[row[2]]~=nil then return "Enable or disable "..row[1].." for the current component. Other profiles keep their own values." end
    if row[3] then return "Adjust "..row[1].." from "..row[3].." to "..row[4].." using LEFT / RIGHT." end
    return row[1]..". A selects this entry; B returns to the previous menu."
  end
  local function persist()
    mod.save:set("navigationSettings",custom)
    mod.save:set("mapMode",mode)
    mod.save:set("minimap",mode~=0)
  end
  openSettings=function(game,page,fromDexNav)
    loadPreference(game)
    if settings then return end
    local state={isMenu=true,isOpaque=false,page=page or "main",index=1,root=page or "main",fromDexNav=fromDexNav==true,history={}}
    function state:draw() end
    function state:exit() if settings==self then settings=nil end end
    function state:update(dt)
      local input=game.input
      local rows=visibleRows(self.page); self.index=math.max(1,math.min(self.index,#rows))
      if self.help then
        if input:wasPressed("select") or input:wasPressed("a") or input:wasPressed("b") then self.help=nil end
        return
      end
      if input:wasPressed("select") and rows[self.index] then
        self.help={title=rows[self.index][1],text=helpFor(rows[self.index])}; return
      end
      local function enter(nextPage)
        local current=visibleRows(self.page)[self.index]
        self.history[#self.history+1]={page=self.page,index=self.index,key=current and current[2]}
        self.page=nextPage; self.index=1
      end
      local function back()
        if #self.history>0 then
          local prev=table.remove(self.history)
          self.page=prev.page
          local priorRows=visibleRows(prev.page)
          self.index=math.max(1,math.min(prev.index,#priorRows))
          for i,row in ipairs(priorRows) do if row[2]==prev.key then self.index=i; break end end
        else
          persist(); settings=nil; game.stack:pop()
        end
      end
      if input:wasPressed("b") then back(); return end
      if #rows==0 then return end
      if input:wasPressed("up") then self.index=(self.index-2)%#rows+1 end
      if input:wasPressed("down") then self.index=self.index%#rows+1 end
      local r=rows[self.index]; local k=r[2]
      local d=input:wasPressed("left") and -1 or (input:wasPressed("right") and 1 or 0)
      local a=input:wasPressed("a")
      if d==0 and not a then return end
      if k:match("^quickitem:") and self.page=="customize_menu" then
        local key=k:sub(11); local target=self.customTarget or "main"; local q=quickConfig()
        local order,hidden
        custom.menuOrder=custom.menuOrder or {}; custom.menuHidden=custom.menuHidden or {}
        custom.menuOrder[target]=custom.menuOrder[target] or {}
        custom.menuHidden[target]=custom.menuHidden[target] or {}
        order=custom.menuOrder[target]; hidden=custom.menuHidden[target]
        local index=nil
        for i,id in ipairs(order) do if id==key then index=i; break end end
        if a then
          hidden[key]=not (hidden[key]==true)
        elseif d~=0 then
          if not index then order[#order+1]=key; index=#order end
          local j=index+d
          if j>=1 and j<=#order then order[index],order[j]=order[j],order[index]; self.index=math.max(1,self.index+d) end
        end
      elseif k=="quickrestore" and a then
        local target=self.customTarget or "main"
        if custom.menuOrder then custom.menuOrder[target]=nil end
        if custom.menuHidden then custom.menuHidden[target]=nil end
      elseif k=="allsettings" and a then
        enter("fullmain")
      elseif k:match("^r5_preset_") and a then
        local start=self.page:match("^start_") and "start_" or ""
        local preset=k:match("^r5_preset_(.+)$")
        local classic=preset=="classic"; local navigator=preset=="navigator"
        put(start.."local_dark_mode",classic and 0 or 2)
        put(start.."trail",not classic)
        put(start.."local_waypoints",not classic)
        put(start.."local_known_exits",not classic)
        put(start.."local_hm_status",navigator)
        put(start.."local_rope_count",navigator)
        put(start.."local_dark_memory",not classic)
      elseif (k=="r5_waypoint" or k=="r5_clear_waypoints") and a then
        local pos=mod.world:current()
        if pos and type(pos.x)=="number" and type(pos.y)=="number" then
          local id=pos.mapId; waypoints[id]=waypoints[id] or {}
          if k=="r5_clear_waypoints" then waypoints[id]={} else
            local x,y=math.floor(pos.x),math.floor(pos.y); local key=x..":"..y
            if waypoints[id][key] then waypoints[id][key]=nil else waypoints[id][key]={x=x,y=y} end
          end
          mod.save:set("waypointsR5",waypoints)
        end
      elseif k=="start_preview_mode" then
        if not (hasTownMap(game) and dexUnlocked[game.save]) then return end
        custom.start_preview_mode=(custom.start_preview_mode+(d~=0 and d or 1))%3
        custom.start_preview=custom.start_preview_mode~=0
        custom.start_map_first=custom.start_preview_mode==1
        previewLocal=false
      elseif k:match("^frame_mode:") then
        local p=k:sub(12); local n,dragon=frameMode(p); setFrameMode(p,(n+(d~=0 and d or 1))%3,dragon)
      elseif k=="zoom_mode" or k=="start_zoom_mode" then
        put(k,(opt(k)+1)%2)
      elseif k=="mode" then mode=(mode+(d~=0 and d or 1))%4
      elseif r[3] then
        local nextValue=clamp(opt(k)+(d~=0 and d or 1)*r[5],r[3],r[4])
        put(k,nextValue)
        local prefix=k:match("^(local)_corner$") or k:match("^(world)_corner$") or k:match("^(radar)_corner$")
        if prefix and nextValue>0 then
          put(prefix.."_x",(nextValue==1 or nextValue==3) and 4 or 96)
          put(prefix.."_y",(nextValue==1 or nextValue==2) and 4 or 96)
        end
        local axis=k:match("^(local)_[xy]$") or k:match("^(world)_[xy]$") or k:match("^(radar)_[xy]$")
        if axis then put(axis.."_corner",0) end
      elseif toggles[k]~=nil then
        if k=="dexnav_enabled" and not (hasTownMap(game) and dexUnlocked[game.save]) then return end
        profile(); local v=not value(k); put(k,v)
        if v and k:match("_square_on$") then put(k:gsub("_on$","_arc"),false) end
        if v and k:match("_square_arc$") then put(k:gsub("_arc$","_on"),false) end
        if v and k=="start_world_auto_size" then put("start_world_fixed_size",false) end
        if v and k=="start_world_fixed_size" then put("start_world_auto_size",false) end
      elseif a and (k=="customize_menu" or k=="quickpage") then
        if k=="customize_menu" then self.customTarget=self.page=="fullmain" and "main" or self.page end
        enter(k)
      elseif a and pages[k] then enter(k)
      elseif a and k=="local" then enter("localmap")
      elseif a and k=="world" then enter("worldmap")
      elseif a and k=="reset_page" then
        if custom.menuHidden then custom.menuHidden[self.page]=nil end
        if custom.menuOrder then custom.menuOrder[self.page]=nil end
        local rows=pages[self.page] or {}
        for _,item in ipairs(rows) do
          local key=item[2]
          if key:match("^frame_mode:") then local p=key:sub(12); local _,dragon=frameMode(p); setFrameMode(p,(dragon or p:find("world",1,true)) and 1 or 0,dragon)
          elseif defaults[key]~=nil then put(key,defaults[key]) elseif toggles[key]~=nil then put(key,toggles[key]) end
        end
      elseif a and k=="reset" then
        -- Reset the active map-style profile only; never touch campaign progress.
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
    local hUnits=#rows*20+58
    local w,h=290*scale,hUnits*scale
    local x,y=(W-w)/2,(H-h)/2
    g.push(); g.translate(x,y); g.scale(scale,scale)
    local title=settings.page=="legendpage" and "MAP SYMBOLS GUIDE" or (settings.page=="main" and "MAP SETTINGS" or (settings.page=="localmap" and "LOCAL MAP SETTINGS" or (settings.page=="worldmap" and "WORLD MAP SETTINGS" or (settings.page=="markerpage" and "MAP MARKERS" or (settings.page=="obstaclepage" and "OBSTACLE MARKERS" or "BUILDING MARKERS")))))
    if settings.page=="quickpage" then title="QUICK SETTINGS" end
    if settings.page=="customize_menu" then title="CUSTOMIZE: A TOGGLE, LEFT/RIGHT MOVE" end
    if settings.page=="fullmain" then title="ALL MAP SETTINGS" end
    local pageTitles={overworldpage="OVERWORLD MINI MAPS",startmenupage="START MENU MAP",startlocalpage="START MENU > LOCAL",startworldpage="START MENU > WORLD",startradarpage="START MENU > RADAR",startlocallabelpage="START > LOCAL > LABELS",startworldlabelpage="START > WORLD > LABELS",radarpage="OVERWORLD > RADAR CONFIG",startradarconfig="START MENU > RADAR CONFIG",startradarorder="START > RADAR > ORDER",startlocaltoplabel="START > LOCAL > TOP LABEL",startlocalbottomlabel="START > LOCAL > BOTTOM LABEL",startworldtoplabel="START > WORLD > TOP LABEL",startworldbottomlabel="START > WORLD > BOTTOM LABEL",localmap="OVERWORLD > LOCAL MAP",worldmap="OVERWORLD > WORLD MAP",markerpage="OVERWORLD > MAP MARKERS",stylepage="OVERWORLD > MARKER STYLES"}
    if pageTitles[settings.page] then title=pageTitles[settings.page] end
    if extraPages[settings.page] then title=pageTitles[settings.page] or settings.page:upper():gsub("_"," ") end
    if settings.page:match("framepage$") or settings.page:match("toplabel$") or settings.page:match("bottomlabel$") then
      local prefix=settings.page:match("^start") and "START" or "OVERWORLD"; local kind=settings.page:find("world",1,true) and "WORLD" or "LOCAL"
      title=prefix.." > "..kind.." > "..(settings.page:match("framepage$") and "FRAME" or settings.page:match("toplabel$") and "TOP LABEL" or "BOTTOM LABEL")
    end
    if settings.page=="customize_menu" then title="CUSTOMIZE > "..tostring(settings.customTarget or "MAIN"):upper() end
    if settings.page=="main" or settings.page=="fullmain" then title="MAP SETTINGS - FIX 2 R7" end
    if advancedParents[settings.page] then
      local env=settings.page:match("^start") and "START" or "OVERWORLD"
      local kind=settings.page:find("radar",1,true) and "RADAR" or (settings.page:find("world",1,true) and "WORLD" or (settings.page:find("local",1,true) and "LOCAL" or "MENU"))
      title=env.." > "..kind.." > ADVANCED"
    elseif settings.page:match("namepage$") then title=(settings.page:match("^start") and "START" or "OVERWORLD").." > WORLD > NAMES"
    elseif settings.page:match("nameappearance$") then title=(settings.page:match("^start") and "START" or "OVERWORLD").." > WORLD > NAME APPEARANCE"
    elseif settings.page:match("worldmarkers$") then title=(settings.page:match("^start") and "START" or "OVERWORLD").." > WORLD > MARKERS" end
    if settings.page=="worldstyles" then title="OVERWORLD > WORLD > MARKERS" elseif settings.page=="startworldstyles" then title="START > WORLD > MARKERS" end
    menuChrome(g,290,hUnits,title,"D-PAD: ADJUST  A: OPEN  B: BACK  SELECT: HELP")
    for i,r in ipairs(rows) do
      local yy=28+(i-1)*20; local k=r[2]; local v=""
      if k=="start_preview_mode" then v=({"OFF","LOCAL","WORLD"})[(custom.start_preview_mode or 0)+1]
      elseif k=="quick_mode" then v=quickConfig().active and "ON" or "OFF"
      elseif k:match("^quickitem:") then
        local key=k:sub(11); local target=settings.customTarget or "main"
        v=custom.menuHidden and custom.menuHidden[target] and custom.menuHidden[target][key] and "OFF" or "ON"
      elseif k:match("^frame_mode:") then local n,dragon=frameMode(k:sub(12)); v=({"NONE",dragon and "FULL RING" or "FULL SQUARE","ARC"})[n+1]
      elseif k=="circle_map" or k=="start_circle_map" then v=value(k) and "DRAGON" or "CLASSIC"
      elseif k=="mode" then v=modes[mode+1]
      elseif k=="zoom_mode" or k=="start_zoom_mode" then v=({"FIXED","AUTO"})[opt(k)+1] or "AUTO"
      elseif k:match("_terrain_mode$") then v=({"LEGACY","SOFT","VIVID"})[opt(k)+1]
      elseif k:match("_name_detail$") then v=({"PLACES","ALL","CURRENT"})[opt(k)+1]
      elseif k:match("_name_style$") then v=({"CLEAN","BOXED","OUTLINED"})[opt(k)+1]
      elseif k:match("_dark_mode$") then v=({"OFF","CLASSIC","DYNAMIC"})[opt(k)+1]
      elseif k:match("_flash_state$") then v=({"AUTO","DARK","LIT"})[opt(k)+1]
      elseif k=="radar_horizontal" then v=value(k) and "HORIZONTAL" or "VERTICAL"
      elseif k=="start_radar_content_align" then v=({"TOP","CENTER","BOTTOM"})[opt(k)+1]
      elseif k=="start_radar_corner" then v=({"OFF","TOP LEFT","BOTTOM LEFT"})[opt(k)+1] or "OFF"
      elseif k=="local_corner" or k=="world_corner" or k=="radar_corner" then v=({"OFF","TOP LEFT","TOP RIGHT","BOTTOM LEFT","BOTTOM RIGHT"})[opt(k)+1]
      elseif k=="world_attach" then v=({"OFF","BELOW","ABOVE","RIGHT","LEFT"})[opt(k)+1]
      elseif k=="fog_radius" then v=tostring(opt(k)).." tiles"
      elseif k=="zoom_tiles" or k=="zoom_indoor" then v=tostring(opt(k))
      elseif r[3] then v=tostring(opt(k)).."%"
      elseif toggles[k]~=nil then v=value(k) and "ON" or "OFF" end
      if i==settings.index then menuColor(g,menuTheme.selected); g.rectangle("fill",4,yy-2,282,19) end
      local vs=math.min(1,110/math.max(1,f:getWidth(v)),16/math.max(1,f:getHeight()))
      local vw=f:getWidth(v)*vs
      menuText(g,(i==settings.index and "> " or "  ")..r[1],8,yy,math.max(1,264-vw),16,menuTheme.ink)
      menuText(g,v,280-vw,yy,math.max(1,vw),16,menuTheme.ink,vs)
    end
    g.pop()
    if settings.help then
      local text=settings.help.text; local lines={}; local line=""
      for word in text:gmatch("%S+") do
        local candidate=line=="" and word or line.." "..word
        if f:getWidth(candidate)>270 and line~="" then lines[#lines+1]=line; line=word else line=candidate end
      end
      if line~="" then lines[#lines+1]=line end
      local lh=f:getHeight()+4; local hh=68+#lines*lh
      local ss=math.min(W*.87/300,H*.80/hh)
      g.setColor(0,0,0,.5); g.rectangle("fill",0,0,W,H)
      g.push(); g.translate((W-300*ss)/2,(H-hh*ss)/2); g.scale(ss,ss)
      menuChrome(g,300,hh,settings.help.title,"A / B / SELECT: CLOSE")
      menuColor(g,menuTheme.ink); for i,l in ipairs(lines) do g.print(l,12,36+(i-1)*lh) end
      g.pop()
    end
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
    startRadarSlot=nil
    if game.stack:top()~=game.overworld then
      local top=game.stack:top(); loadPreference(game)
      if hasTownMap(game) and dexUnlocked[game.save] and value("start_preview") and top and top.startCloses and top.items then
        local pos=mod.world:current()
        if pos then g.push("all"); local ok,err=pcall(previewMap,game,vp,pos); previewScope=nil; previewHeight=nil; g.pop(); if not ok and not renderError then renderError=true; mod.log:warn("START preview: %s",tostring(err)) end end
      end
      return
    end
    loadPreference(game)
    if not hasTownMap(game) then return end
    local pos=mod.world:current()
    if not pos then return end
    local tracked,err=pcall(trackMovement,game,pos)
    if not tracked and not renderError then renderError=true; mod.log:warn("R5 trail: %s",tostring(err)) end
    if mode==0 then return end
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
  local function tint(group,a,strength)
    local c=colors[group.key] or colors.indoor; local t=(strength or 100)/100
    g.setColor(.12+(c[1]-.12)*t,.22+(c[2]-.22)*t,.15+(c[3]-.15)*t,a)
  end
  local function reveal(game,row,j,secretOverride)
    local dex=game.save and game.save.pokedex
    local id=row.id or row.name
    local owned=dex and dex.owned and dex.owned[id]==true
    local seen=owned or (dex and dex.seen and dex.seen[id]==true)
    local hide=secretOverride; if hide==nil then hide=pref(game,'radar_secret') end
    local secret=hide and not seen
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
      local rows,total={},0
      if ok and type(info)=='table' and type(info.dist)=='table' and info.chance~=0 then
        for species,w in pairs(info.dist) do
          if type(w)=='number' and w>0 then total=total+w; rows[#rows+1]={id=species,name=tostring(species),weight=w} end
        end
      end
      table.sort(rows,function(a,b) if a.weight==b.weight then return a.name<b.name end return a.weight>b.weight end)
      groups[#groups+1]={key=terrain,name=(terrain=='water' and 'SURF' or terrain:upper():gsub('_',' ')),rows=rows,total=total,available=ok and type(info)=='table' and type(info.dist)=='table'}
    end
    local grass,indoor=groups[1],groups[2]
    if #grass.rows>0 and #grass.rows==#indoor.rows then
      local same=true; for i,r in ipairs(grass.rows) do local q=indoor.rows[i]; if r.name~=q.name or r.weight~=q.weight then same=false end end
      if same then indoor.rows={}; indoor.total=0; indoor.available=false end
    end
    -- Fishing pools are returned only by the map-specific encounter API.
    local map=tostring(pos.mapId):lower():gsub("[^a-z0-9]","")
    local cave=map:find("cave") or map:find("mtmoon") or map:find("rocktunnel") or map:find("victoryroad") or map:find("seafoam")
    if cave then for _,group in ipairs(groups) do if (group.key=="grass" or group.key=="indoor") and #group.rows>0 then group.key="cave"; group.name="CAVE" end end end
    table.sort(groups,function(a,b)
      local av=pref(game,"radar_rank_"..a.key) or 7
      local bv=pref(game,"radar_rank_"..b.key) or 7
      if av==bv then return a.name<b.name end
      return av<bv
    end)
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
            if #group.rows>0 and pref(game,'radar_show_'..group.key) then
              self.lines[#self.lines+1]={heading=group.name,group=group}
              for j,r in ipairs(group.rows) do self.lines[#self.lines+1]={row=r,group=group,j=j} end
            end
          end
        end
      end
    end
    if direct then
      state.view=true; state.lines={}
      for _,group in ipairs(groups) do
        if #group.rows>0 and pref(game,'radar_show_'..group.key) then
          state.lines[#state.lines+1]={heading=group.name,group=group}
          for j,r in ipairs(group.rows) do state.lines[#state.lines+1]={row=r,group=group,j=j} end
        end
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
  local cacheId,cacheGroups,cacheName,tick,hudWarned,cacheSave
  local function radarPosition(W,H,w,h,scale,px,py,margin)
    local rw,rh=w*scale,h*scale
    local x,y=margin+(W-rw-2*margin)*px/100,margin+(H-rh-2*margin)*py/100
    local gap=H*.04
    local function fits(xx,yy)
      if xx<margin or yy<margin or xx+rw>W-margin+1e-6 or yy+rh>H-margin+1e-6 then return false end
      for _,b in ipairs(hudBounds) do if xx<b.right+gap and xx+rw>b.left-gap and yy<b.bottom+gap and yy+rh>b.top-gap then return false end end
      return true
    end
    if fits(x,y) then return x,y end
    local bestX,bestY,dist
    local xs,ys={x,margin,W-rw-margin},{y,margin,H-rh-margin}
    for _,b in ipairs(hudBounds) do xs[#xs+1]=b.right+gap; xs[#xs+1]=b.left-gap-rw; ys[#ys+1]=b.bottom+gap; ys[#ys+1]=b.top-gap-rh end
    for _,xx in ipairs(xs) do for _,yy in ipairs(ys) do if fits(xx,yy) then local d=(xx-x)^2+(yy-y)^2; if not dist or d<dist then bestX,bestY,dist=xx,yy,d end end end end
    return bestX or x,bestY or y
  end
  local function hud(game,vp)
    if not game.overworld then return end
    local top=game.stack:top()
    local startPreview=top~=game.overworld and top and top.startCloses and top.items and pref(game,"start_preview") and startRadarSlot~=nil
    if top~=game.overworld and not startPreview then return end
    -- Restore the unlocked state before the START menu is opened after a reload.
    local flags=game.save and game.save.flags
    if not dexUnlocked[game.save] and type(flags)=="table" and
       (flags.CLASSIC_PLUS_POKEDEX_RECEIVED==true or flags.CLASSIC_PLUS_DEXNAV_INITIALIZED==true) then
      dexUnlocked[game.save]=true
    end
    local function hudPref(k)
      if startPreview then return pref(game,"start_"..k) end
      return pref(game,k)
    end
    if not dexUnlocked[game.save] or not hudPref("radar_hud") then return end
    local pos=mod.world:current(); if not pos then return end
    tick=(tick or 0)+1
    if cacheSave~=game.save or cacheId~=pos.mapId or tick>=120 then cacheName,cacheGroups=read(game); cacheId=pos.mapId; cacheSave=game.save; tick=0 end
    local groups={}; for _,group in ipairs(cacheGroups or {}) do groups[#groups+1]=group end
    table.sort(groups,function(a,b) local aa,bb=hudPref("radar_rank_"..a.key) or 7,hudPref("radar_rank_"..b.key) or 7; if aa==bb then return a.name<b.name end; return aa<bb end)
    local lines={}
    for _,group in ipairs(groups) do
      if #group.rows>0 and hudPref('radar_show_'..group.key) then
        lines[#lines+1]={heading=group.name,group=group}
        for j,r in ipairs(group.rows) do lines[#lines+1]={row=r,group=group,j=j} end
      end
    end
    if #lines==0 then
      if not startPreview then return end
      lines[1]={empty=true}
    end
    local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
    local margin=H*hudPref("radar_margin")/100
    if not startPreview and hudPref('radar_horizontal') then
      local cols={}; local maxRows=0
      for _,group in ipairs(groups) do
        if #group.rows>0 and hudPref('radar_show_'..group.key) then cols[#cols+1]=group; maxRows=math.max(maxRows,#group.rows) end
      end
      local f=g.getFont(); local pad=math.max(2,f:getHeight()*hudPref("radar_padding")/100)
      local rowH=f:getHeight()*(1+hudPref("radar_row_spacing")/100)+2
      local widths={}; local w=0; local head=f:getHeight()+2*pad
      for j,group in ipairs(cols) do
        local cw=180
        if hudPref("radar_fit") then
          cw=f:getWidth(groupTitle(game,group))+2*pad
          for n,row in ipairs(group.rows) do
            local secret,name=reveal(game,row,n,hudPref("radar_secret"))
            cw=math.max(cw,f:getWidth(name)+(secret and 0 or f:getWidth("100.0%")+pad)+2*pad)
          end
        end
        widths[j]=cw; w=w+cw
      end
      local groupGap=f:getHeight()*hudPref("radar_group_gap")/100
      w=w+math.max(0,#cols-1)*groupGap
      local minW=f:getWidth("POKE RADAR")+f:getWidth("100%")+3*pad
      if #widths>0 and w<minW then widths[#widths]=widths[#widths]+minW-w; w=minW end
      local h=head+rowH*(1+maxRows)+pad
      local scale=math.min(math.min(W,H)*hudPref('radar_size')/100/180,W/w,H/h)
      if hudPref('radar_auto_size') then scale=math.min(W*.48/w,H*.55/h) end
      scale=math.min(scale,(W-2*margin)/w,(H-2*margin)/h)
      local a=hudPref('radar_alpha')/100
      local rx,ry
      if startPreview then
        if hudPref("radar_auto_size") then scale=math.min(startRadarSlot.w/w,startRadarSlot.h/h) end
        scale=math.min(scale,startRadarSlot.w/w,startRadarSlot.h/h)
        if scale<=0 then return end
        rx,ry=startRadarSlot.x,startRadarSlot.y
        if hudPref("radar_corner")==2 then ry=math.max(startRadarSlot.y,startRadarSlot.y+startRadarSlot.h-h*scale) end
      else
        local corner=hudPref('radar_corner') or 0
        local px,py=hudPref('radar_x'),hudPref('radar_y')
        if corner>0 then px=(corner==1 or corner==3) and 0 or 100; py=(corner==1 or corner==2) and 0 or 100 end
        rx,ry=radarPosition(W,H,w,h,scale,px,py,margin)
      end
      g.translate(rx,ry); g.scale(scale,scale)
      if hudPref("radar_round") then g.stencil(function() g.rectangle("fill",0,0,w,h,math.min(w,h)*(hudPref("radar_radius") or 5)/100) end,"replace",1); g.setStencilTest("equal",1) end
      g.setColor(.12,.22,.15,a); g.rectangle('fill',0,0,w,head)
      g.setColor(.95,.97,.88,a); g.print('POKE RADAR',pad,pad); local pct=capturePercent(game,cacheGroups); g.print(pct,w-pad-f:getWidth(pct),pad)
      local x=0
      for k,group in ipairs(cols) do
        local cw=widths[k]; local gh=rowH*(1+#group.rows)
        tint(group,a,hudPref("radar_terrain_color")); g.rectangle("fill",x,h-gh,cw,gh, hudPref("radar_round") and math.min(cw,gh)*hudPref("radar_radius")/100 or 0)
        local gy=h-gh
        g.setColor(.95,.97,.88,a); g.print(groupTitle(game,group),x+pad,gy+(rowH-f:getHeight())/2)
        for j,row in ipairs(group.rows) do
          local secret,name=reveal(game,row,j,hudPref("radar_secret"))
          local pct=secret and '' or string.format('%.1f%%',100*row.weight/group.total)
          local y=gy+j*rowH+(rowH-f:getHeight())/2
          local textScale=math.min(1,(cw-3*pad-f:getWidth(pct))/math.max(1,f:getWidth(name)))
          if textScale>0 then g.print(name,x+pad,y,0,textScale,textScale) end
          g.print(pct,x+cw-pad-f:getWidth(pct),y)
        end
        x=x+cw+groupGap
      end
      g.setStencilTest()
      return
    end
    local f=g.getFont()
    local pad=math.max(2,f:getHeight()*hudPref("radar_padding")/100)
    local fit=hudPref("radar_fit")
    local minW=f:getWidth("POKE RADAR")+f:getWidth("100%")+3*pad
    for _,line in ipairs(lines) do
      local name=line.empty and "NO KNOWN ENCOUNTERS" or (line.heading and groupTitle(game,line.group) or select(2,reveal(game,line.row,line.j,hudPref("radar_secret"))))
      local width=f:getWidth(name)+2*pad+(line.row and f:getWidth("100.0%")+3*pad or 0)
      minW=math.max(minW,width)
    end
    local w=fit and minW or math.max(180,minW)
    local rowUnit=f:getHeight()*(1+hudPref("radar_row_spacing")/100)+2
    local headUnit=f:getHeight()+2*pad
    local groupGap=f:getHeight()*hudPref("radar_group_gap")/100
    local gapCount=0; for j,line in ipairs(lines) do if j>1 and line.heading then gapCount=gapCount+1 end end
    local h=headUnit+#lines*rowUnit+pad+gapCount*groupGap
    local s=math.min(math.min(W,H)*hudPref("radar_size")/100/180,W/w,H/h)
    if not startPreview and hudPref("radar_auto_size") then s=math.min(W*.35/w,H*.75/h) end
    s=math.min(s,(W-2*margin)/w,(H-2*margin)/h)
    local a=hudPref("radar_alpha")/100
    local rx,ry
    if startPreview then
      local target=H*.032/f:getHeight()*hudPref("radar_size")/40
      if hudPref("radar_auto_size") then target=H*.043/f:getHeight() end
      s=math.min(startRadarSlot.w/w,startRadarSlot.h/h,target)
      if s<=0 then return end
      rx,ry=startRadarSlot.x,startRadarSlot.y
      if not fit or hudPref("radar_fill_rows") then
        w=startRadarSlot.w/s; h=startRadarSlot.h/s
      else
        ry=ry+math.max(0,startRadarSlot.h-h*s)*(hudPref("radar_content_align")/2)
      end
    else
      local corner=hudPref("radar_corner") or 0; local px,py=hudPref("radar_x"),hudPref("radar_y")
      if corner>0 then px=(corner==1 or corner==3) and 0 or 100; py=(corner==1 or corner==2) and 0 or 100 end
      rx,ry=radarPosition(W,H,w,h,s,px,py,margin)
    end
    g.translate(rx,ry); g.scale(s,s)
    if hudPref("radar_round") then g.stencil(function() g.rectangle("fill",0,0,w,h,math.min(w,h)*(hudPref("radar_radius") or 5)/100) end,"replace",1); g.setStencilTest("equal",1) end
    if not fit or (startPreview and hudPref("radar_fill_rows")) then g.setColor(.12,.22,.15,a); g.rectangle("fill",0,0,w,h) end
    local pct=capturePercent(game,cacheGroups)
    g.setColor(.08,.15,.10,a); g.rectangle("fill",0,0,w,headUnit)
    g.setColor(.95,.97,.88,a); g.print("POKE RADAR",pad,pad); g.print(pct,w-pad-f:getWidth(pct),pad)
    local rowH=rowUnit
    if startPreview and hudPref("radar_fill_rows") then rowH=math.max(rowUnit,(h-headUnit-pad-gapCount*groupGap)/#lines) end
    local rowOffset=0
    if startPreview and not hudPref("radar_fill_rows") and not fit then
      rowOffset=math.max(0,h-headUnit-pad-#lines*rowH-gapCount*groupGap)*(hudPref("radar_content_align")/2)
    end
    local gaps=0
    for j,line in ipairs(lines) do
      if j>1 and line.heading then gaps=gaps+groupGap end
      local y=headUnit+rowOffset+(j-1)*rowH+gaps
      local textY=y+(rowH-f:getHeight())/2
      if line.empty then g.setColor(.95,.97,.88,a); g.print("NO KNOWN ENCOUNTERS",pad,textY)
      elseif line.heading then
        tint(line.group,a,hudPref("radar_terrain_color")); g.rectangle("fill",0,y,w,rowH)
        g.setColor(.95,.97,.88,a); g.print(groupTitle(game,line.group),pad,textY)
      else
        local secret,name=reveal(game,line.row,line.j,hudPref("radar_secret"))
        tint(line.group,a,hudPref("radar_terrain_color")*.68); g.rectangle('fill',0,y,w,rowH)
        g.setColor(.95,.97,.88,a)
        local pct=secret and '' or string.format('%.1f%%',100*line.row.weight/line.group.total)
        g.print(name,2*pad,textY); g.print(pct,w-pad-f:getWidth(pct),textY)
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
      menuChrome(g,320,218,"POKE RADAR",panel.view and "UP/DOWN: SCROLL   B: BACK" or "UP/DOWN: SELECT   A: OPEN   B: BACK")
      menuColor(g,menuTheme.secondary); g.rectangle('fill',5,27,310,19)
      menuText(g,panel.name:gsub('_',' '),10,28,300,17,menuTheme.ink)
      if not panel.view then
        local entries={'RADAR HUD: '..(pref(game,'radar_hud') and 'ON' or 'OFF'),'HUD SETTINGS','VIEW AREA'}
        for j,label in ipairs(entries) do
          local y=52+(j-1)*30
          if panel.index==j then menuColor(g,menuTheme.selected); g.rectangle('fill',8,y-3,304,26) end
          menuText(g,label,12,y,296,20,menuTheme.ink)
        end
      else
        menuColor(g,menuTheme.ink)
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
 local pendingDexReturn
 mod.hooks:wrap("input.step",function(next,game,dt)
   next(game,dt)
   local p=pendingDexReturn
   if not p or p.game~=game then return end
   p.ticks=p.ticks+1
   local top=game.stack:top()
   if top and not (top.startCloses and top.items) then p.seenNative=true end
   if p.seenNative and top and top.startCloses and top.items and p.ticks>1 then
     pendingDexReturn=nil
     if not panel and dexOpen then dexOpen(game,p.original) end
   elseif p.ticks>12000 then pendingDexReturn=nil end
 end)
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
       if n==1 then
         game.stack:pop()
         -- Native Pokédex exits to START. Reopen DexNav only after it closes.
         pendingDexReturn={game=game,original=original,seenNative=false,ticks=0}
         local ok,err=pcall(original)
         if not ok then pendingDexReturn=nil; mod.log:warn("DexNav native Pokedex: %s",tostring(err)) end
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
     local s=math.min(W/350,H/240); g.translate((W-280*s)/2,(H-210*s)/2); g.scale(s,s)
     menuChrome(g,280,210,"DEXNAV","A: OPEN   B: BACK")
     for j,label in ipairs(panel.entries) do
       local y=38+(j-1)*23
       if j==panel.index then menuColor(g,menuTheme.selected); g.rectangle("fill",8,y-2,264,21) end
       menuText(g,label,12,y,256,18,menuTheme.ink)
     end
     menuBand(g,5,144,270,16,"MAP LEGEND")
     local cells={{"MAP %",10},{"C ITEMS",57},{"T TRAINERS",105},{"? HIDDEN",170},{"E/Q EVENTS",226}}
     for i,c in ipairs(cells) do
       local right=cells[i+1] and cells[i+1][2]-6 or 271
       menuText(g,c[1],c[2],164,right-c[2],14,menuTheme.ink,.70)
       if i>1 then g.setColor(.56,.65,.52,.85); g.rectangle("fill",c[2]-4,166,1,10) end
     end
   end); g.pop(); if not ok then mod.log:warn("DexNav: %s",tostring(err)); game.stack:pop() end
 end)
end
