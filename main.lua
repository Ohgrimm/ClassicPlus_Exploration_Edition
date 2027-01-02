-- Profile switch is launcher/restart-only. Preference namespaces are separate;
-- reward flags, native items, records, league counters and other progression are shared.
local function cpProfileAttach(raw,edition,defaults,preferenceKeys)
 local row={key="edition_profile",label="PROFILE (RESTART)",type="choice",default="ohgrimm",choices={{"ORIGINAL","original"},{"OHGRIMM","ohgrimm"},{"VIOLA","viola"}}}
 local native=raw.options or {}
 if type(native.define)=="function" then pcall(function()native:define({row})end) end
 local ok,selected=pcall(function()return native:get(row.key)end)
 if not ok or (selected~="original" and selected~="viola" and selected~="ohgrimm") then selected="ohgrimm" end
 local function clone(t) local a={} for k,v in pairs(t or {})do a[k]=v end return a end
 local prefix=selected=="viola" and "viola_" or ""
 local actualDefaults={}
 local opts={}
 function opts:define(rows)
  local out={row}
  for _,r in ipairs(rows or {}) do
   local x=clone(r);x.key=prefix..r.key
   if selected=="viola" and defaults[r.key]~=nil then x.default=defaults[r.key] end
   if r.visible_if and r.visible_if.key then x.visible_if=clone(r.visible_if);x.visible_if.key=prefix..r.visible_if.key end
   actualDefaults[r.key]=x.default
   out[#out+1]=x
  end
  if type(native.define)=="function" then return native:define(out) end
 end
 function opts:get(k)
  if k==row.key then return selected end
  local v
  if type(native.get)=="function" then v=native:get(prefix..k) end
  if v==nil and selected=="viola" then return actualDefaults[k] end
  return v
 end
 if type(native.set)=="function" then function opts:set(k,v)if k==row.key then return native:set(k,v) end return native:set(prefix..k,v)end end
 local save=raw.save
 if selected=="viola" and save then
  local original=save
  save={
   get=function(_,k,d)return original:get(preferenceKeys[k] and "viola."..k or k,d)end,
   set=function(_,k,v)return original:set(preferenceKeys[k] and "viola."..k or k,v)end,
  }
 end
 local mod=setmetatable({options=opts,save=save,cpEditionProfile=selected},{__index=raw})
 if raw.exports then raw.exports.editionProfile=function()return selected end end
 if selected=="original" then
  -- Original suppresses the module entirely. Keep custom IDs available as inert
  -- placeholders so a preexisting campaign can retain them.
  opts:define({})
  if edition=="items" and raw.content and raw.content.items and raw.content.item_effects then
   local registry=raw.content.items
   local effect="CP_ORIGINAL_RESERVED"
   raw.content.item_effects:register(effect,{field=true,battle=false,needsTarget=false,use=function()return "failed",{"CP item: switch profile to use."}end})
   for _,r in ipairs({{"LINK_CORD","LINK CORD"},{"BOTTLE_CAP","BOTTLE CAP"},{"GOLD_BOTTLE_CAP","GOLD B.CAP"}}) do
    if not registry:get(r[1]) then registry:register(r[1],{id=r[1],name=r[2],price=0,effect=effect,needsTarget=false,tossable=false}) end
   end
  end
  -- Explicit, irreversible conversion via launcher, only when requested.
  if edition=="items" then
   opts:define({{key="original_convert",label="CONVERT CP ITEMS (PERMANENT)",type="choice",default="off",choices={{"KEEP","off"},{"CONVERT","on"}}}})
   local seen=setmetatable({},{__mode="k"})
   local conversion={LINK_CORD={"RARE_CANDY",2},BOTTLE_CAP={"PP_UP",1},GOLD_BOTTLE_CAP={"RARE_CANDY",5}}
   local function convert(g)
    local s=g and g.save;if not s or seen[s] or opts:get("original_convert")~="on" then return end
    seen[s]=true
    local ok,Bag=pcall(require,"src.inventory.Bag");if not ok or not Bag then return end
    -- One source unit per operation; never remove it before receiving compensation.
    -- If native storage is full, keep the source untouched and retry on later reload.
    for _,spec in ipairs({{s.inventory,Bag.add,Bag.remove},{s.pcItems,Bag.pcAdd,Bag.pcRemove}}) do
     local inventory,add,remove=spec[1],spec[2],spec[3]
     if type(inventory)=="table" and type(add)=="function" and type(remove)=="function" then
      for _,src in ipairs({"LINK_CORD","BOTTLE_CAP","GOLD_BOTTLE_CAP"}) do
       local r=conversion[src];local n=math.min(9999,math.floor(tonumber(inventory[src]) or 0))
       if g.data and g.data.items and g.data.items[r[1]] then
        for _=1,n do
         local before=tonumber(inventory[src]) or 0;local dst=tonumber(inventory[r[1]]) or 0
         local added,res=pcall(add,s,r[1],r[2],g.data)
         if not added or (tonumber(inventory[r[1]]) or 0)~=dst+r[2] then break end
         local removed=pcall(remove,s,src,1,g.data)
         if not removed or (tonumber(inventory[src]) or 0)~=before-1 then
          pcall(remove,s,r[1],r[2],g.data);break
         end
        end
       end
      end
     end
    end
   end
   if raw.events and raw.events.on then raw.events:on("game.ready",function(ev)convert(ev and ev.game)end) end
   if raw.hooks and raw.hooks.wrap then raw.hooks:wrap("input.step",function(next,g,dt)convert(g);return next(g,dt)end)end
  end
 end
 return mod,selected
end

local cpViola=false
local hudBounds={}
local startRadarSlot=nil
local radarMarginDefault=5
-- R8: the same safe edge inset for every HUD; existing larger margins survive.
local function safeMargin(W,H,percent)
  return math.min(W,H)*math.max(5,math.min(10,tonumber(percent) or 5))/100
end
-- R20: Swap is an exchange of BOTH slots, not a move of just the Local Map.
-- Linked layouts have one configured anchor: reverse their relative direction
-- instead of jumping to an otherwise-unused World anchor.
local function mapSlot(prefix,displayMode,swap,attach)
  if displayMode~=3 then return prefix,0 end
  if not swap then return prefix,attach end
  if attach>0 then return prefix,({2,1,4,3})[attach] or 0 end
  return prefix=="local" and "world" or "local",0
end
-- Use the decorated, actually rendered map bounds (including labels/rings),
-- never the map's identity or stale configured coordinates, to dock the radar.
local function radarDockAnchor(bounds,W,H)
  local anchor,score
  for _,b in ipairs(bounds) do
    if b.kind=="local" or (b.kind=="world" and b.both) then
      local distance=b.left/W+b.top/H
      local closer=not score or distance<score-1e-6 or (math.abs(distance-score)<=1e-6 and b.kind=="local")
      if anchor then
        -- In a vertical stack, select the upper map; in a horizontal row,
        -- select the left map, even if their different sizes shift centers.
        local overlapX=b.left<anchor.right and b.right>anchor.left
        local overlapY=b.top<anchor.bottom and b.bottom>anchor.top
        if overlapX and not overlapY then closer=b.bottom<=anchor.top
        elseif overlapY and not overlapX then closer=b.right<=anchor.left end
      end
      if closer then anchor,score=b,distance end
    end
  end
  return anchor
end
local function fixedRadarPosition(bounds,W,H,box,w,h,scale,target)
  if w<=0 or h<=0 or scale<=0 or box.w<=0 or box.h<=0 then return nil,nil,0 end
  local L,T,R,B=box.x,box.y,box.x+box.w,box.y+box.h
  local gap=safeMargin(W,H,5)
  local cap=math.min(scale,box.w/w,box.h/h)
  local function bestAt(sc)
    local rw,rh=w*sc,h*sc
    local tx,ty=target(sc)
    local xs={math.max(L,math.min(R-rw,tx)),L,R-rw}
    local ys={math.max(T,math.min(B-rh,ty)),T,B-rh}
    for _,b in ipairs(bounds) do
      xs[#xs+1]=b.left-gap-rw;xs[#xs+1]=b.right+gap
      ys[#ys+1]=b.top-gap-rh;ys[#ys+1]=b.bottom+gap
    end
    local bx,by,score
    for _,x in ipairs(xs) do for _,y in ipairs(ys) do
      local ok=x>=L-1e-6 and y>=T-1e-6 and x+rw<=R+1e-6 and y+rh<=B+1e-6
      if ok then for _,b in ipairs(bounds) do
        if x<b.right+gap-1e-6 and x+rw>b.left-gap+1e-6 and y<b.bottom+gap-1e-6 and y+rh>b.top-gap+1e-6 then ok=false;break end
      end end
      if ok then local d=(x-tx)^2+(y-ty)^2;if not score or d<score then bx,by,score=x,y,d end end
    end end
    return bx,by
  end
  local x,y=bestAt(cap)
  if x then return x,y,cap end
  -- Only reduce the scale if no non-overlapping position physically fits.
  local lo,hi=0,cap
  for i=1,22 do local mid=(lo+hi)/2;if bestAt(mid) then lo=mid else hi=mid end end
  if lo>.001 then x,y=bestAt(lo);if x then return x,y,lo end end
  return nil,nil,0
end
local function attachedRadarPosition(bounds,W,H,margin,w,h,scale)
  local loc=radarDockAnchor(bounds,W,H)
  if not loc then return end
  local gap=safeMargin(W,H,5)
  return fixedRadarPosition(bounds,W,H,{x=margin,y=margin,w=W-2*margin,h=H-2*margin},w,h,scale,function()return loc.right+gap,loc.top end)
end
-- Every mod panel uses the physical viewport, independent of native game zoom.
local function menuViewport(vp,mode,rows,compact)
  local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
  local w,h=W,H
  if mode==1 then
    h=H*math.max(.56,math.min(.94,.30+(rows or 8)*.075))
    w=math.min(W*.94,h*1.75)
  elseif mode==2 then
    h=H*.86;w=math.min(W*.86,h*1.65)
  end
  local units=mode==1 and compact and math.min(218,60+20*math.max(1,rows or 8)) or 218
  if mode==1 and compact then
    h=math.min(H*.94,H/218*units)
    w=math.min(W*.94,math.max(h*1.4,H*1.14))
  end
  local sc=math.max(.01,h/units)
  return (W-w)/2,(H-h)/2,w/sc,units,sc
end
-- Shared decorative borders are independent of trail outlines and map terrain.
local function borderControl(k)
  k=k:gsub("^start_","")
  if k:match("^local_") or k:match("^world_") then
    if k:match("_square_alpha$") or k:match("_arc_alpha$") or k:match("_bg_alpha$") or k:match("_name_box_alpha$") then return "border_alpha" end
    if k:match("_square_thickness$") or k:match("_arc_thickness$") or k:match("_top_height$") or k:match("_bottom_height$") then return "border_size" end
  end
end
local function bagHas(game,id)
  local inv=game and game.save and game.save.inventory
  local n=type(inv)=="table" and inv[id]
  return n==true or (type(n)=="number" and n>0)
end
-- R23: shared physical bag slot rule (1-6). Work only on copies.
local function passiveBagSlots(game)
  local b=game and game.cpEditionBridgeV1 and game.cpEditionBridgeV1.items
  if b and b.activeSlots then local ok,r=pcall(b.activeSlots,game);if ok and type(r)=="table" then return r end end
  local save=game and game.save
  if not save then return {} end
  local order,stacks,out,inventory={},{},{},{}
  for id,n in pairs(save.inventory or {}) do inventory[id]=n end
  for i,id in ipairs(save.bagOrder or {}) do order[i]=id end
  for id,counts in pairs(save.bagStacks or {}) do
    if type(counts)=="table" then
      local copy={};for i,n in ipairs(counts) do copy[i]=n end;stacks[id]=copy
    end
  end
  -- Mirror native bag rows, including split stacks. Neither inventory,
  -- presentation order nor stack counts in the real save are changed.
  local ok,Bag=pcall(require,"src.inventory.Bag")
  if ok and type(Bag.normalize)=="function" then
    pcall(Bag.normalize,inventory,order,game.data,stacks)
  end
  for _,id in ipairs(order) do
    local d=game.data and game.data.items and game.data.items[id]
    if type(id)=="string" and bagHas(game,id) and not id:find("BADGE",1,true)
      and not (d and (d.badge or d.kind=="badge")) then
      out[#out+1]=id;if #out==6 then break end
    end
  end
  return out
end
local function bagPassiveHas(game,id)
  if not bagHas(game,id) then return false end
  for _,entry in ipairs(passiveBagSlots(game)) do if entry==id then return true end end
  return false
end
-- Fix 9: Itemfinder is activated by native item use only.
-- Legacy automatic settings and Bag position must never enable tracking.
local function mapItemfinderActive(game,manual,automatic)
  return bagHas(game,"ITEMFINDER") and manual==true,false
end
-- R29: AUTO respects the existing style defaults. Ground and Hidden
-- are mutually exclusive and neither exposes positions while inactive.
local function mapItemfinderView(active,dragon,choice)
  if not active then return "off" end
  if choice==1 then return "ground" end
  if choice==2 then return "hidden" end
  return dragon and "hidden" or "ground"
end
-- Native Bag action cycles ground -> hidden -> off.
local function nextItemfinderView(current,automatic)
  if current=="ground" then return "hidden" end
  if current=="hidden" then return "off" end
  return "ground"
end
-- R19: reserve the actual native D-pad rectangle when its geometry is exposed.
local function fitWithoutDpad(game,box,W,H,margin,px,py)
  local tc=game and game.touchControls
  if not tc or type(tc.visible)~="function" or type(tc.layout)~="function" then return box end
  local ok,d=pcall(function()
    if not tc:visible() then return end
    if type(tc.skin)=="function" and tc:skin() then return end
    local layout=tc:layout()
    return layout and layout.dpad
  end)
  if not ok or type(d)~="table" then return box end
  local cx,cy,dw,dh=tonumber(d.cx),tonumber(d.cy),tonumber(d.w),tonumber(d.h or d.w)
  if not cx or not cy or not dw or not dh or dw<=0 or dh<=0 or cx<0 or cy<0 or cx>W or cy>H then return box end
  local left,right,top,bottom=cx-dw/2-margin,cx+dw/2+margin,cy-dh/2-margin,cy+dh/2+margin
  local x,y,r,b=box.x,box.y,box.x+box.w,box.y+box.h
  if x>=right or r<=left or y>=bottom or b<=top then return box end
  local candidates={
    {x=x,y=y,w=box.w,h=math.min(b,top)-y},
    {x=x,y=math.max(y,bottom),w=box.w,h=b-math.max(y,bottom)},
    {x=x,y=y,w=math.min(r,left)-x,h=box.h},
    {x=math.max(x,right),y=y,w=r-math.max(x,right),h=box.h}
  }
  local best,score
  for _,c in ipairs(candidates) do
    if c.w>0 and c.h>0 then
      local dist=math.abs(c.x+c.w*px-(x+box.w*px))+math.abs(c.y+c.h*py-(y+box.h*py))
      local v=math.min(c.w,c.h)-dist*.10
      if not score or v>score then best,score=c,v end
    end
  end
  return best or {x=x,y=y,w=0,h=0}
end
local function isYellowGame(game)
  local version=game.save and game.save.version or game.data and game.data.version
  if type(version)=="string" then
    local v=version:lower();if v:find("yellow",1,true) then return true end
    if v:find("red",1,true) or v:find("blue",1,true) then return false end
  end
  local lab=game.data and game.data.maps and game.data.maps.OAKS_LAB
  for _,obj in pairs(lab and lab.objects or {}) do
    if type(obj)=="table" and obj.text=="TEXT_OAKSLAB_EEVEE_POKE_BALL" then return true end
  end
  return false
end
local dexOpen, radarOpen, townMapViewer
local function openTownMap(game,mod)
  mod.ui.push(game,"TownMap")
  townMapViewer=game.stack:top()
end
-- R6: shared menu chrome, matching the existing map label/frame palette.
local menuTheme={
  band={.12,.22,.15}, text={.96,.97,.88}, border={.10,.16,.12},
  body={.96,.97,.88}, ink={.12,.18,.13}, selected={.75,.85,.65}, secondary={.83,.88,.78}
}
local function menuColor(g,c,a) g.setColor(c[1],c[2],c[3],a or 1) end
-- PT-BR presentation only; keep native IDs, names, settings keys and values.
-- No translation of native ROM dialogue or externally supplied item/species names.
local CPPT={}
do
 local entries=[=[
MOD SETTINGS=CONFIG. DO MOD
EXPLORATION EDITION=EDICAO EXPLORACAO
ITEMS EDITION=EDICAO ITENS
BATTLE EDITION=EDICAO BATALHA
PLAYER PROFILE=PERFIL DO JOGADOR
PLAYER AVATAR=PERSONAGEM
PLAYER ART=GRAFICOS DO JOGADOR
SUGGESTED NAME=NOME SUGERIDO
APPLY NAME=APLICAR NOME
KEEP NAME=MANTER NOME
KEEP=MANTER
MALE=MASCULINO
FEMALE=FEMININO
NATIVE=NATIVO
NEED PACK=PRECISA DE PACOTE
PARTIAL=PARCIAL
FULL=COMPLETO
NEW GAME PLUS=NOVO JOGO +
NEW GAME=NOVO JOGO
NEW GAME AVATAR=PERSONAGEM DO NOVO JOGO
NEW GAME NAME SUGGESTION=NOME DO NOVO JOGO
NG+ ACCESS=ACESSO AO NJ+
STANDARD=PADRAO
DEVELOPER=DESENVOLVEDOR
LOCKED=BLOQUEADO
UNLOCKED=DESBLOQUEADO
READY=PRONTO
ARMED=PREPARADO
MONEY=DINHEIRO
COINS=MOEDAS
MAX=MAXIMO
KEEP PARTY=MANTER EQUIPE
KEEP PC POKEMON=MANTER POKEMON DO PC
FREE ONE POKEMON SLOT=LIBERE UM SLOT DE POKEMON
KEEP BAG ITEMS=MANTER ITENS DA MOCHILA
KEEP KEY ITEMS=MANTER ITENS CHAVE
KEEP PC ITEMS=MANTER ITENS DO PC
KEEP BADGES=MANTER INSIGNIAS
KEEP POKEDEX=MANTER POKEDEX
KEEP TRAINER ID=MANTER ID DO TREINADOR
KEEP MONEY=MANTER DINHEIRO
KEEP COINS=MANTER MOEDAS
KEEP MAP SETTINGS=MANTER CONFIG. DO MAPA
KEEP PLAYER PROFILE=MANTER PERFIL DO JOGADOR
PREPARE NEW GAME=PREPARAR NOVO JOGO
CANCEL PREPARATION=CANCELAR PREPARACAO
POKE RADAR=POKE RADAR
TOWN MAP=MAPA MUNDI
POKEMON STORAGE=DEPOSITO DE POKEMON
ITEM STORAGE=DEPOSITO DE ITENS
ITEM CHECKLIST=LISTA DE ITENS
MAP LEGEND=LEGENDA DO MAPA
MAP %=MAPA %
C ITEMS=C ITENS
T TRAINERS=T TREINADORES
? HIDDEN=? OCULTOS
E EVENTS=E EVENTOS
AREA BANNER=FAIXA DA AREA
ON=LIGADO
OFF=DESLIGADO
on=LIGADO
off=DESLIGADO
true=SIM
false=NAO
YES=SIM
NO=NAO
NONE=NENHUM
INHERIT=HERDAR
ENGLISH=INGLES
LANGUAGE=IDIOMA
BAG ORGANIZATION=ORGANIZAR MOCHILA
CONTEXT PROFILES=PERFIS POR CONTEXTO
CONTEXTUAL PASSIVES=PASSIVOS CONTEXTUAIS
ACTIVE CONTEXT=CONTEXTO ATIVO
EDIT PROFILE=EDITAR PERFIL
INHERIT OVERWORLD=HERDAR MAPA EXTERNO
PROFILE PASSIVES=PASSIVOS DO PERFIL
OVERWORLD=MAPA EXTERNO
OVERWORLD (DEFAULT)=MAPA EXTERNO (PADRAO)
CAVE=CAVERNA
WATER=AGUA
FOREST=FLORESTA
DUNGEON=MASMORRA
TRAINER BATTLE=BATALHA DE TREINADOR
WILD BATTLE=BATALHA SELVAGEM
TRAINER=TREINADOR
WILD=SELVAGEM
POCKET=BOLSO
ALL POCKETS=TODOS OS BOLSOS
SORT POCKET=ESCOLHER BOLSO
SORT BY=ORDENAR POR
SORT DIRECTION=ORDEM
APPLY SORT=APLICAR ORDEM
APPLY SORT?=APLICAR ORDEM?
VIRTUAL BAG ORDER ONLY=APENAS ORDEM VIRTUAL DA MOCHILA
ITEM QUANTITIES NEVER CHANGE=QUANTIDADES NAO SAO ALTERADAS
PROTECT FIRST 6=PROTEGER 6 PRIMEIROS
PASSIVE SLOT=SLOT PASSIVO
MANUAL=MANUAL
BATTLE=BATALHA
CAPTURE=CAPTURA
EXPLORATION=EXPLORACAO
PRICE=PRECO
EFFICIENCY=EFICIENCIA
MOST USED=MAIS USADOS
ALPHABETICAL=ALFABETICA
QUANTITY=QUANTIDADE
ASCENDING=CRESCENTE
DESCENDING=DECRESCENTE
MISC=OUTROS
MEDICINE=MEDICINA
POKE BALLS=POKE BOLAS
KEY ITEMS=ITENS CHAVE
PASSIVES=PASSIVOS
MAP SETTINGS=CONFIG. DO MAPA
ALL MAP SETTINGS=TODAS CONFIG. DO MAPA
LOCAL MAP=MAPA LOCAL
WORLD MAP=MAPA MUNDI
OVERWORLD MINI MAPS=MINIMAPAS EXTERNOS
START MENU MAP=MAPA DO MENU START
START MENU=MENU START
LOCAL MAP SETTINGS=CONFIG. MAPA LOCAL
WORLD MAP SETTINGS=CONFIG. MAPA MUNDI
MAP SYMBOLS GUIDE=GUIA DE SIMBOLOS
MAP MARKERS=MARCADORES DO MAPA
OBSTACLE MARKERS=MARCADORES DE OBSTACULOS
BUILDING MARKERS=MARCADORES DE PREDIOS
QUICK SETTINGS=CONFIG. RAPIDAS
CUSTOMIZE MENU=PERSONALIZAR MENU
CUSTOMIZE=PERSONALIZAR
RESTORE DEFAULTS=RESTAURAR PADRAO
RESTORE MENU ORDER=RESTAURAR ORDEM DO MENU
ADVANCED SETTINGS=CONFIG. AVANCADAS
ADVANCED / SPOILER HELP=AJUDA AVANCADA / SPOILERS
ADVANCED=AVANCADO
NO SPOILERS=SEM SPOILERS
BUILDINGS=PREDIOS
OBSTACLES=OBSTACULOS
MARKER STYLES=ESTILOS DOS MARCADORES
LOCAL OBJECTS=OBJETOS LOCAIS
AREA NAMES=NOMES DE AREAS
NAME APPEARANCE=APARENCIA DOS NOMES
FIELD SHORTCUTS=ATALHOS DE CAMPO
REGISTERED ITEMS=ITENS REGISTRADOS
REGISTERED SHORTCUTS=ATALHOS REGISTRADOS
PARTY=EQUIPE
BAG=MOCHILA
FIELD MOVES=FIELD MOVES
FISHING=FISHING
NO FIELD MOVES UNLOCKED=SEM GOLPES DESBLOQUEADOS
NOT ACQUIRED=NAO OBTIDA
UNAVAILABLE=INDISPONIVEL
AVAILABLE=DISPONIVEL
A: USE   B: BACK=A: USAR   B: VOLTAR
RADAR CONFIG=CONFIG. DO RADAR
RADAR SETTINGS=CONFIG. DO RADAR
CATEGORY ORDER=ORDEM DE CATEGORIAS
DISPLAY MODE=MODO DE EXIBICAO
MAP STYLE=ESTILO DO MAPA
ZOOM OUT=AFASTAR ZOOM
ZOOM IN=APROXIMAR ZOOM
SWAP POSITION=TROCAR POSICAO
SWAP MAPS=TROCAR MAPAS
CENTER PLAYER=CENTRALIZAR JOGADOR
ZOOM MODE=MODO DE ZOOM
OUTDOOR TILES=TILES EXTERNOS
INDOOR TILES=TILES INTERNOS
OUTDOOR VIEW TILES=TILES EXTERNOS VISIVEIS
INDOOR VIEW TILES=TILES INTERNOS VISIVEIS
MAP SCALE=ESCALA DO MAPA
MAP SIZE=TAMANHO DO MAPA
MAP ZOOM=ZOOM DO MAPA
MAP ARTWORK=ARTE DO MAPA
AUTO SIZE=TAMANHO AUTOMATICO
FIXED SIZE=TAMANHO FIXO
FIXED MAP SIZE=TAMANHO FIXO DO MAPA
AUTO PALETTE=PALETA AUTOMATICA
HIGH DETAIL=ALTO DETALHE
FOG OF WAR=NEVOA DE EXPLORACAO
FOG SETTINGS=CONFIG. DA NEVOA
TRAIL=TRILHA
LABELS=LEGENDAS
LABEL SETTINGS=CONFIG. DAS LEGENDAS
SHOW LABEL=MOSTRAR LEGENDA
TOP LABEL=LEGENDA SUPERIOR
BOTTOM LABEL=LEGENDA INFERIOR
LOWER LABEL=LEGENDA INFERIOR
FONT SCALE=ESCALA DA FONTE
LABEL WIDTH=LARGURA DA LEGENDA
TEXT OPACITY=OPACIDADE DO TEXTO
BACKGROUND=FUNDO
WORLD COLOR=COR DO MAPA MUNDI
WORLD ICONS=ICONES DO MAPA MUNDI
WORLD PLAYER=JOGADOR NO MAPA MUNDI
LOCAL PLAYER=JOGADOR NO MAPA LOCAL
ROUNDED CORNERS=CANTOS ARREDONDADOS
ROUNDED LABEL=LEGENDA ARREDONDADA
CORNER RADIUS=RAIO DO CANTO
FRAME MODE=MODO DA MOLDURA
FULL RING=ANEL COMPLETO
FULL SQUARE=QUADRADO COMPLETO
EXTERNAL FRAME=MOLDURA EXTERNA
FRAME GAP=ESPACO DA MOLDURA
FRAME THICKNESS=ESPESSURA DA MOLDURA
FRAME OPACITY=OPACIDADE DA MOLDURA
ARC LABEL=LEGENDA DO ARCO
ARC=ARCO
FRAME=MOLDURA
SAFE MARGIN=MARGEM SEGURA
MENU SIZE=TAMANHO DO MENU
GLOBAL BORDERS=BORDAS GERAIS
LINK ALL BORDERS=VINCULAR TODAS BORDAS
LINK GAP=VINCULAR ESPACAMENTO
POSITION PRESET=POSICAO PREDEFINIDA
POSITION X=POSICAO X
POSITION Y=POSICAO Y
OFFSET X=DESLOCAMENTO X
ARROW OPACITY=OPACIDADE DA SETA
ARROW SIZE=TAMANHO DA SETA
BAR GAP=ESPACO ENTRE BARRAS
BAR HEIGHT=ALTURA DA BARRA
THICKNESS / SIZE=ESPESSURA / TAMANHO
ATTACH TO LOCAL=ANEXAR AO MAPA LOCAL
WORLD ATTACH=ANEXAR MAPA MUNDI
GROUND ITEMS=ITENS VISIVEIS
HIDDEN ITEM COUNT=CONTAGEM DE ITENS OCULTOS
TALL GRASS=GRAMA ALTA
ENTRANCES=ENTRADAS
OTHER ENTRANCES=OUTRAS ENTRADAS
PENDING EVENT DOORS=PORTAS DE EVENTOS PENDENTES
ELEVATORS=ELEVADORES
CUT TREES=ARVORES DE CUT
STRENGTH BOULDERS=PEDRAS DE STRENGTH
HOLES=BURACOS
STAIRS=ESCADAS
TRAINERS=TREINADORES
DEFEATED TRAINERS=TREINADORES DERROTADOS
GIFT NPCS=NPCS DE PRESENTES
EVENT NPCS=NPCS DE EVENTOS
TRADE MARKERS=MARCADORES DE TROCAS
HEALING SERVICES=SERVICOS DE CURA
SHOPS / DEVICES=LOJAS / DISPOSITIVOS
GYMS=GINASIOS
RIVAL=RIVAL
MAP CONNECTIONS=CONEXOES DO MAPA
PLAYER DIRECTION=DIRECAO DO JOGADOR
EXPLORATION %=EXPLORACAO %
COUNTS: CURRENT AREA=CONTAGEM: AREA ATUAL
CLEAR AREA WAYPOINTS=LIMPAR MARCADORES DA AREA
MARK / UNMARK HERE=MARCAR / DESMARCAR AQUI
ALL SETTINGS=TODAS CONFIGURACOES
PRESET: CLASSIC=PREDEFINIDO: CLASSIC
PRESET: EXPLORER=PREDEFINIDO: EXPLORADOR
PRESET: NAVIGATOR=PREDEFINIDO: NAVEGADOR
L2 / R2 MAP ZOOM=ZOOM DO MAPA L2 / R2
BACK=VOLTAR
B: RETURN TO SETTINGS=B: VOLTAR AS CONFIG.
EXIT=SAIR
CANCEL=CANCELAR
CONFIRM=CONFIRMAR
ADAPTIVE=ADAPTATIVO
AUTO=AUTOMATICO
FIXED=FIXO
FULL SCREEN=TELA CHEIA
HORIZONTAL=HORIZONTAL
VERTICAL=VERTICAL
TOP LEFT=SUPERIOR ESQUERDO
TOP RIGHT=SUPERIOR DIREITO
BOTTOM LEFT=INFERIOR ESQUERDO
BOTTOM RIGHT=INFERIOR DIREITO
TOP=SUPERIOR
BOTTOM=INFERIOR
CENTER=CENTRO
LEFT=ESQUERDA
RIGHT=DIREITA
UP=CIMA
DOWN=BAIXO
ABOVE=ACIMA
BELOW=ABAIXO
OPACITY=OPACIDADE
SIZE=TAMANHO
DOTS=PONTOS
FOOTSTEPS=PEGADAS
YELLOW=AMARELO
RED=VERMELHO
GREEN=VERDE
BLUE=AZUL
WHITE=BRANCO
PURPLE=ROXO
GROUND=VISIVEIS
HIDDEN=OCULTOS
ORIGINAL=ORIGINAL
LEGACY=LEGADO
SOFT=SUAVE
VIVID=VIVO
PLACES=LOCAIS
ALL=TODOS
CURRENT=ATUAL
CLEAN=LIMPO
BOXED=EM CAIXA
OUTLINED=CONTORNO
DYNAMIC=DINAMICO
DARK=ESCURO
LIT=ILUMINADO
MAP GAMEPAD=ATALHOS DO MAPA
BAG ENCOUNTER EFFECTS=EFEITOS DE ENCONTRO DA MOCHILA
BALL FACTOR BONUS=BONUS DE POKE BOLAS
BICYCLE SPEED=VELOCIDADE DA BICICLETA
COIN CASE PAYOUT=PAGAMENTO COIN CASE
CUSTOM ITEMS / GIFTS (RESTART)=ITENS / PRESENTES CP (REINICIAR)
CUSTOM MARTS (RESTART)=LOJAS CP (REINICIAR)
CUSTOM PRICES (RESTART)=PRECOS CP (REINICIAR)
DARK CAVES (RESTART)=CAVERNAS ESCURAS (REINICIAR)
HIDDEN GAME CORNER COINS (RESTART)=MOEDAS OCULTAS DO CASINO (REINICIAR)
EXP.ALL FULL SHARE=EXP.ALL COMPARTILHAR XP
PARTY 4-6 CHANSEY HEAL=EQUIPE 4-6 CHANSEY CURA
PARTY 4-6 ESCAPE BLOCK=EQUIPE 4-6 BLOQUEAR FUGA
PARTY 4-6 GHOST REPEL=EQUIPE 4-6 REPELIR FANTASMAS
PARTY 4-6 WILD SLEEP=EQUIPE 4-6 SONO SELVAGEM
POKE DOLL CATCH BOOST=POKE DOLL BONUS DE CAPTURA
POKE FLUTE AUTO WAKE=POKE FLUTE DESPERTAR AUTOMATICO
PROFILE (RESTART)=PERFIL (REINICIAR)
REPEL AUTO REUSE=REPELENTE REUSO AUTOMATICO
ROD BITE BONUS=BONUS DE PESCA
ROPE ESCAPE BLOCK=CORDA BLOQUEIA FUGA
RUNNING SHOES=TENIS DE CORRIDA
RUNNING SHOES MODE=MODO DO TENIS DE CORRIDA
SURF SPEED=VELOCIDADE DO SURF
TRAINER WIN HEAL=CURA APOS VENCER TREINADOR
BATTLE XP BAR=BARRA DE XP EM BATALHA
CAP LEVEL=LIMITE DE NIVEL
CAUGHT MARKER=MARCADOR DE CAPTURA
CURRENT AREA=AREA ATUAL
CUSTOM AI=IA PERSONALIZADA
CUSTOM BADGES=INSIGNIAS PERSONALIZADAS
CUSTOM FOE PP=PP DO OPONENTE CP
CUSTOM ITEMS=ITENS PERSONALIZADOS
CUSTOM REMATCH=REVANCHE PERSONALIZADA
CUSTOM STYLE=ESTILO PERSONALIZADO
CUSTOM TRAINING=TREINO PERSONALIZADO
DIAGNOSTICS=DIAGNOSTICOS
FULL HEAL ON CAPTURE=CURA TOTAL AO CAPTURAR
MEMORIAL=MEMORIAL
NUZLOCKE (NEW GAME)=NUZLOCKE (NOVO JOGO)
NUZLOCKE MODE=MODO NUZLOCKE
REMATCH COOLDOWN=INTERVALO DE REVANCHE
RULESET=REGRAS
RUN STATUS=STATUS DO DESAFIO
VIOLATIONS=VIOLACOES
XP ON CAPTURE=XP AO CAPTURAR
BALANCED=EQUILIBRADO
COMPETITIVE=COMPETITIVO
NO BADGE BOOST=SEM BONUS DE INSIGNIAS
CONTROLS / SHORTCUTS=AJUDA E ATALHOS
BACKUP MADE?=BACKUP FEITO?
A: I HAVE BACKUP   B: CANCEL=A: TENHO BACKUP   B: CANCELAR
PREPARES NEXT NATIVE NEW GAME=PREPARA O PROXIMO NOVO JOGO
CURRENT SAVE MAY BE OVERWRITTEN=O SAVE ATUAL PODE SER SOBRESCRITO
BACK UP OUTSIDE THE APP FIRST=FACA BACKUP FORA DO APP PRIMEIRO
APPLY PLAYER NAME?=APLICAR NOME DO JOGADOR?
A/B/SELECT: CLOSE=A/B/SELECT: FECHAR
A / B / SELECT: CLOSE=A / B / SELECT: FECHAR
A: OPEN  B: BACK  SELECT: INFO=A: ABRIR  B: VOLTAR  SELECT: INFO
LEFT/RIGHT/A: CHANGE  SELECT: HELP  B: BACK=ESQ/DIR/A: ALTERAR  SELECT: AJUDA  B: VOLTAR
D-PAD: ADJUST  A: OPEN  B: BACK  SELECT: HELP=D-PAD: AJUSTAR  A: ABRIR  B: VOLTAR  SELECT: AJUDA
CURRENT MOVES | UP / DOWN: DETAILS=GOLPES ATUAIS | CIMA / BAIXO: DETALHES
LEFT/RIGHT: MOVE7  A: LEARN  SEL: NAME  B: BACK=ESQ/DIR: MOVE7  A: APRENDER  SEL: NOME  B: VOLTAR
LEFT/RIGHT: MOVESET  A: OPEN  B: BACK=ESQ/DIR: MOVESET  A: ABRIR  B: VOLTAR
UP/DOWN: SELECT   A: OPEN   B: BACK=CIMA/BAIXO: ESCOLHER   A: ABRIR   B: VOLTAR
FORGET A MOVE=ESQUECER GOLPE
SELECT A KNOWN MOVE TO INSPECT=ESCOLHA UM GOLPE PARA VER
MOVE DATA UNAVAILABLE=DADOS DO GOLPE INDISPONIVEIS
SELECT A MOVE=SELECIONE GOLPE
EMPTY SLOT=SLOT VAZIO
NICKNAME | 10 CHARACTERS=APELIDO | 10 CARACTERES
FORGET - CHOOSE MOVE=ESQUECER - ESCOLHA GOLPE
OTHER MOVES AND PP ARE UNCHANGED=OUTROS GOLPES E PP SEM MUDANCAS
A: CONFIRM   B: CANCEL=A: CONFIRMAR   B: CANCELAR
A / B: BACK=A / B: VOLTAR
A: KEY   START: SAVE   B: CANCEL=A: TECLA   START: SALVAR   B: CANCELAR
HMs WITHOUT TEACHING=HMs SEM ENSINAR
DIG MODE=MODO DIG
TELEPORT MODE=MODO TELEPORT
TM REQUIRED=EXIGE TM
FREE=LIVRE
ADVANCED / SPOILERS=AVANCADO / SPOILERS
PERMANENT CUT TREES=ARVORES CUT PERMANENTES
A: FIELD HMs=A: HMs DE CAMPO
MAP SETTINGS - FIX 8=CONFIG. DO MAPA - FIX 8
SELECT: PASSIVES=SELECT: PASSIVOS
SELECT: POKE RADAR=SELECT: POKE RADAR
NO KNOWN ENCOUNTER SPOTS=SEM LOCAIS DE ENCONTRO CONHECIDOS
NO WILD SURF ENCOUNTERS=SEM ENCONTROS SELVAGENS NO SURF
SURF AVAILABLE - NO WILD ENCOUNTERS HERE=SURF DISPONIVEL - SEM ENCONTROS AQUI
CHECK FISHING SPOTS IN THE AREA SUMMARY.=VEJA OS LOCAIS DE PESCA NO RESUMO DA AREA.
LOCKED=BLOQUEADO
BASE > EFFECTIVE=BASE > EFETIVA
BLOCKED=BLOQUEADO
STAT=ATRIBUTO
BASE=BASE
STAT EXP YIELD=RENDIMENTO DE STAT EXP
GEN I: YIELD BEFORE EXP SPLIT / MODIFIERS=GEN I: RENDIMENTO ANTES DOS MODIFICADORES
DEFEAT THIS SPECIES TO REVEAL ITS STAT EXP YIELD=DERROTE A ESPECIE PARA REVELAR O STAT EXP
READ ONLY | [SPECIES] = INHERITED=SOMENTE LEITURA | [ESPECIE] = HERDADO
NO DATA PROVIDED BY THE GAME=SEM DADOS FORNECIDOS PELO JOGO
ITEM USE REQUIRES NATIVE BAG CONFIRMATION.=O USO DO ITEM EXIGE CONFIRMACAO NA MOCHILA.
BASE STATS / DVs (GEN I: 0-15)=ATRIBUTOS BASE / DVs (GEN I: 0-15)
POKE BALLS IN BAG=POKE BOLAS NA MOCHILA
DVs NOT EXPOSED BY THIS PORT API=DVs NAO DISPONIVEIS POR ESTA API
SELECT: SPECIES DATA=SELECT: DADOS DA ESPECIE
KEEP AT LEAST ONE MOVE=MANTENHA AO MENOS UM GOLPE
REPLACEMENT WILL NOT RESTORE PP=TROCA NAO RESTAURA PP
DELETE MOVE?=APAGAR GOLPE?
USE EMPTY SLOT?=USAR SLOT VAZIO?
CHANGE SAVED=ALTERACAO SALVA
MOVE NOT COMPLETED=GOLPE NAO ALTERADO
SAVE IN GAME TO KEEP YOUR PROGRESS=SALVE NO JOGO PARA MANTER O PROGRESSO
RETURN TO TITLE?=VOLTAR AO TITULO?
ALL UNSAVED PROGRESS WILL BE LOST.=TODO PROGRESSO NAO SALVO SERA PERDIDO.
YOUR LAST SAVE IS NOT DELETED.=SEU ULTIMO SAVE NAO SERA APAGADO.
SAVE BEFORE THE ENCOUNTER.=SALVE ANTES DO ENCONTRO.
REAL DVs=DVs REAIS
DVs NOT AVAILABLE=DVs INDISPONIVEIS
DVs NOT ROLLED YET=DVs AINDA NAO SORTEADOS
CURRENT: MAX HP / ACTUAL STATS   |   STAT EXP: 0-65535=ATUAL: HP MAX / ATRIBUTOS REAIS | STAT EXP: 0-65535
ATTACK=ATAQUE
DEFENSE=DEFESA
SPEED=VELOCIDADE
SPECIAL=ESPECIAL
CURRENT=ATUAL
NATIVE PARTY DATA=DADOS NATIVOS DA EQUIPE
NATIVE GIFT / CAPTURE DATA=DADOS NATIVOS DE PRESENTE / CAPTURA
ACCEPT TO ROLL REAL DVs=ACEITE PARA SORTEAR DVs REAIS
+ DONE / - LEFT=+ FEITO / - FALTA
A: CONFIRM RESET   B: CANCEL=A: CONFIRMAR RESET   B: CANCELAR
A: MOVE7   SELECT: NICKNAME   B: BACK=A: MOVE7   SELECT: APELIDO   B: VOLTAR
START: RESET   B: BACK=START: RESET   B: VOLTAR
B: BACK   RESET UNAVAILABLE=B: VOLTAR   RESET INDISPONIVEL
]=]
 for line in entries:gmatch("[^\n]+") do local a,b=line:match("^(.-)=(.*)$");if a then CPPT[a]=b end end
end
local cpPortuguese=true
local function cpExact(s) return cpPortuguese and CPPT[s] or s end
local function cpLabel(s)
 if not cpPortuguese or type(s)~="string" then return s end
 if CPPT[s] then return CPPT[s] end
 -- Composed settings titles/labels; longest whole-phrase matches first.
 local map={MAP="MAPA",MENU="MENU",LOCAL="LOCAL",WORLD="MUNDI",PLAYER="JOGADOR",NAME="NOME",NAMES="NOMES",LABEL="LEGENDA",LABELS="LEGENDAS",MARKER="MARCADOR",MARKERS="MARCADORES",POSITION="POSICAO",SIZE="TAMANHO",STYLE="ESTILO",COLOR="COR",ORDER="ORDEM",OPACITY="OPACIDADE",SHOW="MOSTRAR",HIDE="OCULTAR",BORDER="BORDA",BORDERS="BORDAS",GAP="ESPACO",RADIUS="RAIO",SCALE="ESCALA",WIDTH="LARGURA",HEIGHT="ALTURA",THICKNESS="ESPESSURA",ARROW="SETA",DIRECTION="DIRECAO",TRAIL="TRILHA",LENGTH="COMPRIMENTO",FRAME="MOLDURA",AUTO="AUTOMATICO",MODE="MODO",SETTINGS="CONFIG.",ADVANCED="AVANCADO",FOG="NEVOA",DARK="ESCURO",FLASH="FLASH",ITEM="ITEM",ITEMS="ITENS",HIDDEN="OCULTO",GROUND="VISIVEL",POCKET="BOLSO",SLOT="SLOT",PASSIVE="PASSIVO",AREA="AREA",BANNER="FAIXA",BATTLE="BATALHA",TRAINER="TREINADOR",WILD="SELVAGEM",LEVEL="NIVEL",RULE="REGRA",FIRST="PRIMEIRO",ENCOUNTER="ENCONTRO",DUPES="DUPLICADOS",CLAUSE="CLAUSULA",FAINT="DESMAIO",PERMADEATH="MORTE PERMANENTE",RESTART="REINICIAR",RESET="RESTAURAR",ITEMFINDER="ITEMFINDER",CAPTURE="CAPTURA",USE="USAR",HEAL="CURAR",RESET="RESETAR",SAVE="SALVAR",APPLY="APLICAR",KEEP="MANTER",CANCEL="CANCELAR",OPEN="ABRIR",HELP="AJUDA",BACK="VOLTAR",SELECT="SELECT",CONTEXT="CONTEXTO",PROFILE="PERFIL",CONVERT="CONVERTER",PERMANENT="PERMANENTE",TILES="TILES",tiles="tiles"}
 if s:find(" > ",1,true) then local a={};for part in s:gmatch("[^>]+") do part=part:match("^%s*(.-)%s*$");a[#a+1]=CPPT[part] or (part:gsub("[%a_]+",map)) end;return table.concat(a," > ")end
 return (s:gsub("[%a_]+",map))
end

local function menuText(g,txt,x,y,w,h,c,maxScale)
  local f=g.getFont()
  local sc=math.min(maxScale or 1,w/math.max(1,f:getWidth(txt)),h/math.max(1,f:getHeight()))
  menuColor(g,c or menuTheme.text)
  g.print(txt,x,y+(h-f:getHeight()*sc)/2,0,sc,sc)
end
local function menuBand(g,x,y,w,h,txt)
  menuColor(g,menuTheme.band); g.rectangle("fill",x,y,w,h)
  menuText(g,cpLabel(txt),x+7,y+2,w-14,h-4)
end
local function menuChrome(g,w,h,title,footer,alpha,size)
  local a=math.max(0,math.min(1,(tonumber(alpha) or 90)/100))
  local b=math.max(1,math.min(5,3*(tonumber(size) or 90)/100))
  menuColor(g,menuTheme.border,a); g.rectangle("fill",0,0,w,h)
  menuColor(g,menuTheme.body); g.rectangle("fill",b,b,w-2*b,h-2*b)
  menuBand(g,b,b,w-2*b,23,title)
  menuBand(g,b,h-b-23,w-2*b,23,footer)
end
local function panelBorder(game,pref)
  if pref(game,"link_borders") then return pref(game,"border_alpha"),pref(game,"border_size") end
  return 90,90
end
local dexUnlocked=setmetatable({}, {__mode="k"})
local function hasTownMap(game)
  local flags=game and game.save and game.save.flags
  if type(flags)=="table" and (flags.CLASSIC_PLUS_TOWN_MAP_RECEIVED==true or flags.EVENT_GOT_TOWN_MAP==true) then return true end
  local pc=game and game.save and game.save.pcItems;if pc and (tonumber(pc.TOWN_MAP) or 0)>0 then return true end
  local inv=game and game.save and game.save.inventory
  local n=type(inv)=="table" and inv.TOWN_MAP
  return n==true or (type(n)=="number" and n>0) or type(n)=="table"
end
local function normLabel(s) return tostring(s):upper():gsub("é","E"):gsub("É","E") end
  local giftSpecs={
    TEXT_OAKSLAB_CHARMANDER_POKE_BALL={"OAKS_LAB","CHARMANDER",5,"STARTER","EVENT_GOT_STARTER"},
    TEXT_OAKSLAB_SQUIRTLE_POKE_BALL={"OAKS_LAB","SQUIRTLE",5,"STARTER","EVENT_GOT_STARTER"},
    TEXT_OAKSLAB_BULBASAUR_POKE_BALL={"OAKS_LAB","BULBASAUR",5,"STARTER","EVENT_GOT_STARTER"},
    TEXT_OAKSLAB_EEVEE_POKE_BALL={"OAKS_LAB","PIKACHU",5,"YELLOW PLAYER GIFT","EVENT_GOT_STARTER"},
    TEXT_FIGHTINGDOJO_HITMONLEE_POKE_BALL={"FIGHTING_DOJO","HITMONLEE",30,"GIFT"},
    TEXT_FIGHTINGDOJO_HITMONCHAN_POKE_BALL={"FIGHTING_DOJO","HITMONCHAN",30,"GIFT"},
    TEXT_MTMOONPOKECENTER_MAGIKARP_SALESMAN={"MT_MOON_POKECENTER","MAGIKARP",5,"GIFT","EVENT_BOUGHT_MAGIKARP"},
    TEXT_SILPHCO7F_SILPH_WORKER_M1={"SILPH_CO_7F","LAPRAS",15,"GIFT","EVENT_GOT_LAPRAS"},
    TEXT_CELADONMANSION_ROOF_HOUSE_EEVEE_POKEBALL={"CELADON_MANSION_ROOF_HOUSE","EEVEE",25,"GIFT","EVENT_GOT_EEVEE"},
    TEXT_CERULEANMELANIESHOUSE_MELANIE={"CERULEAN_MELANIES_HOUSE","BULBASAUR",10,"GIFT","EVENT_GOT_BULBASAUR_IN_CERULEAN",true},
    TEXT_ROUTE24_COOLTRAINER_M4={"ROUTE_24","CHARMANDER",10,"GIFT","EVENT_54F",true},
    TEXT_VERMILIONCITY_OFFICER_JENNY={"VERMILION_CITY","SQUIRTLE",10,"GIFT","EVENT_GOT_SQUIRTLE_FROM_OFFICER_JENNY",true}
  }
  local staticSpecs={
    TEXT_SEAFOAMISLANDSB4F_ARTICUNO={"SEAFOAM_ISLANDS_B4F","ARTICUNO",50,"STATIC","EVENT_BEAT_ARTICUNO"},
    TEXT_POWERPLANT_ZAPDOS={"POWER_PLANT","ZAPDOS",50,"STATIC","EVENT_BEAT_ZAPDOS"},
    TEXT_VICTORYROAD2F_MOLTRES={"VICTORY_ROAD_2F","MOLTRES",50,"STATIC","EVENT_BEAT_MOLTRES"},
    TEXT_CERULEANCAVEB1F_MEWTWO={"CERULEAN_CAVE_B1F","MEWTWO",70,"STATIC","EVENT_BEAT_MEWTWO"},
    TEXT_ROUTE12_SNORLAX={"ROUTE_12","SNORLAX",30,"STATIC","EVENT_BEAT_ROUTE12_SNORLAX"},
    TEXT_ROUTE16_SNORLAX={"ROUTE_16","SNORLAX",30,"STATIC","EVENT_BEAT_ROUTE16_SNORLAX"}
  }
  for i,name in ipairs({"VOLTORB1","VOLTORB2","VOLTORB3","ELECTRODE1","VOLTORB4","VOLTORB5","ELECTRODE2","VOLTORB6"}) do
    local electrode=i==4 or i==7
    staticSpecs["TEXT_POWERPLANT_"..name]={"POWER_PLANT",electrode and "ELECTRODE" or "VOLTORB",electrode and 43 or 40,"STATIC","EVENT_BEAT_POWER_PLANT_VOLTORB_"..(i-1)}
  end
  local tradeSpecs={
    TEXT_ROUTE11GATE2F_YOUNGSTER={"ROUTE_11_GATE_2F",1,"EVENT_TRADED_NIDORINO_FOR_NIDORINA"},
    TEXT_ROUTE2TRADEHOUSE_GAMEBOY_KID={"ROUTE_2_TRADE_HOUSE",2,"EVENT_TRADED_ABRA_FOR_MR_MIME"},
    TEXT_CINNABARLABFOSSILROOM_SCIENTIST2={"CINNABAR_LAB_FOSSIL_ROOM",4,"EVENT_TRADED_PONYTA_FOR_SEEL"},
    TEXT_VERMILIONTRADEHOUSE_LITTLE_GIRL={"VERMILION_TRADE_HOUSE",5,"EVENT_TRADED_SPEAROW_FOR_FARFETCHD"},
    TEXT_ROUTE18GATE2F_YOUNGSTER={"ROUTE_18_GATE_2F",6,"EVENT_TRADED_SLOWBRO_FOR_LICKITUNG"},
    TEXT_ROUTE18GATE2F_COOK={"ROUTE_18_GATE_2F",6,"EVENT_TRADED_SLOWBRO_FOR_LICKITUNG"},
    TEXT_CERULEANTRADEHOUSE_GAMBLER={"CERULEAN_TRADE_HOUSE",7,"EVENT_TRADED_POLIWHIRL_FOR_JYNX"},
    TEXT_CINNABARLABTRADEROOM_GRAMPS={"CINNABAR_LAB_TRADE_ROOM",8,"EVENT_TRADED_RAICHU_FOR_ELECTRODE"},
    TEXT_CINNABARLABTRADEROOM_BEAUTY={"CINNABAR_LAB_TRADE_ROOM",9,"EVENT_TRADED_VENONAT_FOR_TANGELA"},
    TEXT_UNDERGROUNDPATHROUTE5_LITTLE_GIRL={"UNDERGROUND_PATH_ROUTE_5",10,"EVENT_TRADED_NIDORAN_M_FOR_NIDORAN_F"}
  }
-- R13: map glyphs consume native encounter/NPC records, never species
-- ownership or a visit as evidence of an event's completion.
local questSpecs={
  TEXT_VIRIDIANMART_CLERK={"VIRIDIAN_MART",{"EVENT_OAK_GOT_PARCEL","EVENT_GOT_POKEDEX","EVENT_GOT_OAKS_PARCEL"}},
  TEXT_OAKSLAB_OAK={"OAKS_LAB",{"EVENT_GOT_POKEDEX","CLASSIC_PLUS_POKEDEX_RECEIVED"}},
  TEXT_BLUESHOUSE_DAISY_SITTING={"BLUES_HOUSE",{"EVENT_GOT_TOWN_MAP","CLASSIC_PLUS_TOWN_MAP_RECEIVED"}},
  TEXT_BILLSHOUSE_BILL_POKEMON={"BILLS_HOUSE",{"EVENT_GOT_SS_TICKET"}},
  TEXT_BILLSHOUSE_BILL_SS_TICKET={"BILLS_HOUSE",{"EVENT_GOT_SS_TICKET"}},
  TEXT_POKEMONFANCLUB_CHAIRMAN={"POKEMON_FAN_CLUB",{"EVENT_RECEIVED_BIKE_VOUCHER","EVENT_GOT_BIKE_VOUCHER","EVENT_GOT_BICYCLE"},"BIKE_VOUCHER"},
  TEXT_BIKESHOP_CLERK={"BIKE_SHOP",{"EVENT_GOT_BICYCLE"},"BICYCLE"},
  TEXT_SSANNECAPTAINSROOM_CAPTAIN={"SS_ANNE_CAPTAINS_ROOM",{"EVENT_GOT_HM01"},"HM_CUT"},
  TEXT_POKEMONTOWER7F_MR_FUJI={"POKEMON_TOWER_7F",{"EVENT_RESCUED_MR_FUJI","EVENT_RESCUED_MR_FUJI_2"}},
  TEXT_MRFUJISHOUSE_MR_FUJI={"MR_FUJIS_HOUSE",{"EVENT_GOT_POKE_FLUTE"},"POKE_FLUTE"},
  TEXT_SAFARIZONESECRETHOUSE_FISHING_GURU={"SAFARI_ZONE_SECRET_HOUSE",{"EVENT_GOT_HM03"},"HM_SURF"},
  TEXT_WARDENSHOUSE_WARDEN={"WARDENS_HOUSE",{"EVENT_GOT_HM04"},"HM_STRENGTH"},
  TEXT_SILPHCO11F_SILPH_PRESIDENT={"SILPH_CO_11F",{"EVENT_GOT_MASTER_BALL"}},
  TEXT_MUSEUM1F_SCIENTIST2={"MUSEUM_1F",{"EVENT_GOT_OLD_AMBER"},"OLD_AMBER"},
  TEXT_VERMILIONOLDRODHOUSE_FISHING_GURU={"VERMILION_OLD_ROD_HOUSE",{"EVENT_GOT_GOOD_ROD"},"GOOD_ROD"},
  CP_EXP_ROUTE22_OLD_ROD={"ROUTE_22",{"EVENT_GOT_OLD_ROD"},"OLD_ROD"},
  
  TEXT_ROUTE12SUPERRODHOUSE_FISHING_GURU={"ROUTE_12_SUPER_ROD_HOUSE",{"CLASSIC_PLUS_ROUTE12_GOLD_CAP"},"GOLD_BOTTLE_CAP"},
  CP_EXP_MTMOON_FLASH_AIDE={"MT_MOON_POKECENTER",{"EVENT_GOT_HM05","EVENT_GOT_HM_FLASH"},"HM_FLASH"},
  TEXT_ROUTE11GATE2F_OAKS_AIDE={"ROUTE_11_GATE_2F",{"EVENT_GOT_ITEMFINDER"},"ITEMFINDER"},
  TEXT_ROUTE15GATE2F_OAKS_AIDE={"ROUTE_15_GATE_2F",{"EVENT_GOT_EXP_ALL"},"EXP_ALL"},
  TEXT_COPYCATSHOUSE2F_COPYCAT={"COPYCATS_HOUSE_2F",{"EVENT_GOT_TM31"}},
  TEXT_MRPSYCHICSHOUSE_MR_PSYCHIC={"MR_PSYCHICS_HOUSE",{"EVENT_GOT_TM29"}},
  TEXT_ROUTE16FLYHOUSE_BRUNETTE_GIRL={"ROUTE_16_FLY_HOUSE",{"EVENT_GOT_HM02"},"HM_FLY"},
  TEXT_ROUTE24_COOLTRAINER_M1={"ROUTE_24",{"EVENT_GOT_NUGGET"}},
  TEXT_CELADONDINER_GYM_GUIDE={"CELADON_DINER",{"EVENT_GOT_COIN_CASE"},"COIN_CASE"},
  TEXT_CELADONMART3F_CLERK={"CELADON_MART_3F",{"EVENT_GOT_TM18"}},
  TEXT_ROUTE12GATE2F_BRUNETTE_GIRL={"ROUTE_12_GATE_2F",{"EVENT_GOT_TM39"}},
  TEXT_CELADONCITY_GRAMPS3={"CELADON_CITY",{"EVENT_GOT_TM41"}},
  TEXT_CINNABARLABMETRONOMEROOM_SCIENTIST1={"CINNABAR_LAB_METRONOME_ROOM",{"EVENT_GOT_TM35"}},
  TEXT_VIRIDIANCITY_FISHER={"VIRIDIAN_CITY",{"EVENT_GOT_TM42"}},
  TEXT_SILPHCO2F_SILPH_WORKER_F={"SILPH_CO_2F",{"EVENT_GOT_TM36"}},
  TEXT_ROUTE1_YOUNGSTER1={"ROUTE_1",{"EVENT_GOT_POTION_SAMPLE"}},
  TEXT_CERULEANCITY_ROCKET={"CERULEAN_CITY",{"EVENT_GOT_TM28"}},
}
local function nativeItemOwned(save,id)
  if not id then return false end
  for _,box in ipairs({save.inventory or {},save.pcItems or {}}) do
    local n=box[id];if n==true or (type(n)=="number" and n>0) then return true end
  end
  return false
end
-- R35: original Classic Plus content. Native runtime supplies all species,
-- item definitions, effects, trade animation, Pokémon grants and map tiles.
-- R36: movement samples retain the transport of the actual completed step.
local R36={}
function R36.mode(game)
  local player=game.overworld and game.overworld.player
  if player and player.surfing then return "surf" end
  if game.save and game.save.onBike then return "bike" end
  return "walk"
end
function R36.sample(trail,x,y,mode)
  local last=trail[#trail]
  if last and last.x==x and last.y==y then return end
  if last and math.abs(x-last.x)+math.abs(y-last.y)~=1 then
    -- Same-map warps and skipped cells are not paths.
    for i=#trail,1,-1 do trail[i]=nil end
    last=nil
  end
  trail[#trail+1]={x=x,y=y,mode=mode,dx=last and x-last.x or 0,dy=last and y-last.y or 1}
  if #trail>120 then table.remove(trail,1) end
end
function R36.glyph(g,q,px,py,r,ink,alpha,contrast,fade,outline,outlineAlpha,gap)
  local dx,dy=q.dx or 0,q.dy or 1
  local lines={}
  local spread=unpack or table.unpack
  if q.mode=="bike" then
    for _,side in ipairs({-1,1}) do
      local ox,oy=-dy*r*.77*side,dx*r*.77*side
      lines[#lines+1]={px+ox-dx*r*1.25,py+oy-dy*r*1.25,px+ox+dx*r*1.25,py+oy+dy*r*1.25}
    end
  else
    -- Two small wave crests oriented transversely to travel.
    for _,offset in ipairs({-.65,.65}) do
      local xx,yy=px+dx*r*offset,py+dy*r*offset
      lines[#lines+1]={xx+dy*r*1.35,yy-dx*r*1.35,xx-dx*r*.36+dy*r*.65,yy-dy*r*.36-dx*r*.65,xx,yy,xx-dx*r*.36-dy*r*.65,yy-dy*r*.36+dx*r*.65,xx-dy*r*1.35,yy+dx*r*1.35}
    end
  end
  local width=math.max(.35,r*.43)
  if outline>0 and outlineAlpha>0 then
    g.setColor(contrast[1],contrast[2],contrast[3],fade*outlineAlpha)
    g.setLineWidth(width+r*outline*.9+gap*2)
    for _,l in ipairs(lines) do g.line(spread(l)) end
  end
  g.setColor(ink[1],ink[2],ink[3],alpha);g.setLineWidth(width)
  for _,l in ipairs(lines) do g.line(spread(l)) end
  g.setLineWidth(1)
end
local R35=(function()
  local M={}
  local nativePairs={
    red={[1]={"EKANS","SANDSHREW"},[2]={"ABRA","MR_MIME"},[4]={"GROWLITHE","VULPIX"},[5]={"FEAROW","FARFETCHD"},[6]={"SLOWBRO","LICKITUNG"},[7]={"POLIWHIRL","JYNX"},[8]={"ELECTABUZZ","MAGMAR"},[9]={"SCYTHER","PINSIR"},[10]={"MANKEY","MEOWTH"}},
    blue={[1]={"SANDSHREW","EKANS"},[2]={"ABRA","MR_MIME"},[4]={"VULPIX","GROWLITHE"},[5]={"FEAROW","FARFETCHD"},[6]={"SLOWBRO","LICKITUNG"},[7]={"POLIWHIRL","JYNX"},[8]={"MAGMAR","ELECTABUZZ"},[9]={"PINSIR","SCYTHER"},[10]={"MEOWTH","MANKEY"}},
    yellow={[1]={"SANDSHREW","EKANS"},[2]={"CLEFAIRY","MR_MIME"},[4]={"MUK","KANGASKHAN"},[6]={"MANKEY","MEOWTH"},[8]={"ELECTRODE","ELECTABUZZ"},[9]={"GROWLITHE","MAGMAR"},[10]={"CATERPIE","WEEDLE"}}
  }
  local addedPairs={red={[11]={"ODDISH","BELLSPROUT"}},blue={[11]={"BELLSPROUT","ODDISH"}},yellow={[11]={"TANGELA","KOFFING"},[12]={"DROWZEE","JYNX"},[13]={"ELECTRODE","RAICHU"}}}
  local addedNPCs={
    ROUTE_24={key="CP_R35_TRADE_ROUTE24",index=11,flag="mod:cp_r35_trade_route24",sprite="SPRITE_YOUNGSTER"},
    ROUTE_8={key="CP_R35_TRADE_ROUTE8",index=12,flag="mod:cp_r35_trade_route8",sprite="SPRITE_GAMBLER",yellow=true},
    ROCK_TUNNEL_POKECENTER={key="CP_R35_TRADE_ROCK_TUNNEL",index=13,flag="mod:cp_r35_trade_rock_tunnel",sprite="SPRITE_HIKER",yellow=true},
    CELADON_MART_2F={key="CP_R35_TM_VENDOR_2",sprite="SPRITE_CLERK"}
  }
  M.addedNPCs=addedNPCs
  local first={ {"EEVEE",2500,25},{"SNORLAX",5000,30},{"LAPRAS",5000,15} }
  local second={{"CHANSEY",5000,20},{"KANGASKHAN",5000,25},{"TAUROS",7500,25},{"DRATINI",7500,20},{"PORYGON",9999,26}}
  local championShared={{"HITMONLEE",5000,30},{"HITMONCHAN",5000,30},{"BULBASAUR",3500,5},{"CHARMANDER",3500,5},{"SQUIRTLE",3500,5},
    {"EXEGGCUTE",2500,20},{"RHYHORN",2500,20},{"SCYTHER",5500,25},{"PINSIR",5500,25},
    {"MR_MIME",3500,20},{"JYNX",5000,20},{"FARFETCHD",2500,20},{"LICKITUNG",2500,25}}
  local championVersion={
    red={{"SANDSHREW",1000,15},{"VULPIX",1000,15},{"MEOWTH",1000,15},{"BELLSPROUT",1000,15},{"MAGMAR",5000,25}},
    blue={{"EKANS",1000,15},{"ODDISH",1000,15},{"MANKEY",1000,15},{"GROWLITHE",1000,15},{"ELECTABUZZ",5000,25}},
    yellow={{"WEEDLE",500,5},{"EKANS",1000,15},{"MEOWTH",1000,15},{"KOFFING",1000,15},{"RAICHU",3000,25},{"ELECTABUZZ",5000,25},{"MAGMAR",5000,25}}
  }
  local items={{"MOON_STONE",50},{"LINK_CORD",100},{"SAFARI_BALL",150},{"BOTTLE_CAP",200},{"RARE_CANDY",1000},{"HELIX_FOSSIL",2500},{"DOME_FOSSIL",2500},{"OLD_AMBER",5000},{"GOLD_BOTTLE_CAP",5000}}
  local tms={
    {{"TM_MEGA_PUNCH",6000,"TM01 MEGA PUNCH"},{"TM_RAZOR_WIND",3000,"TM02 RAZOR WIND"},{"TM_SWORDS_DANCE",20000,"TM03 SWORDS DANCE"},{"TM_WHIRLWIND",2000,"TM04 WHIRLWIND"},{"TM_MEGA_KICK",10000,"TM05 MEGA KICK"},{"TM_TAKE_DOWN",6000,"TM09 TAKE DOWN"},{"TM_DOUBLE_EDGE",12000,"TM10 DOUBLE-EDGE"},{"TM_SUBMISSION",10000,"TM17 SUBMISSION"},{"TM_REFLECT",15000,"TM33 REFLECT"}},
    {{"TM_DRAGON_RAGE",15000,"TM23 DRAGON RAGE"},{"TM_HYPER_BEAM",40000,"TM15 HYPER BEAM"},{"TM_SUBSTITUTE",25000,"TM50 SUBSTITUTE"}}
  }
  function M.version(game)
    local s=game.save and game.save.version or game.data and game.data.version
    if type(s)=="string" then s=s:lower();for _,v in ipairs({"yellow","blue","red"})do if s:find(v,1,true) then return v end end end
    local ok,V=pcall(require,"src.core.GameVersion")
    if ok and V then if V.isYellow and V.isYellow() then return "yellow" elseif V.isBlue and V.isBlue() then return "blue" end end
    return isYellowGame(game) and "yellow" or "red"
  end
  function M.champion(game)
    local s=game.save or {}; return (s.flags and s.flags.EVENT_BEAT_CHAMPION_RIVAL==true) or (type(s.hallOfFame)=="table" and #s.hallOfFame>0)
  end
  function M.prizeFlag(species)return "mod:cp_r35_prize_"..species end
  local function addMons(out,list,game,locked)
    for _,r in ipairs(list)do if game.data.pokemon and game.data.pokemon[r[1]] then
      out[#out+1]={kind="mon",species=r[1],cost=cpViola and math.min(9999,math.ceil(r[2]*1.20/100)*100) or r[2],level=r[3],champion=locked==true}
    end end
  end
  function M.catalog(game,window)
    local out={};local v=M.version(game)
    if window==1 then
      addMons(out,first,game);if v=="yellow" then addMons(out,{{"ABRA",500,15}},game) end
      if M.champion(game) then addMons(out,championVersion[v],game,true) end
    elseif window==2 then
      addMons(out,second,game);if M.champion(game) then addMons(out,championShared,game,true) end
    elseif window==3 then
      for _,r in ipairs(items) do if game.data.items and game.data.items[r[1]] then out[#out+1]={kind="item",item=r[1],cost=cpViola and ({MOON_STONE=500,LINK_CORD=750,SAFARI_BALL=300,BOTTLE_CAP=1500,RARE_CANDY=2500,HELIX_FOSSIL=4000,DOME_FOSSIL=4000,OLD_AMBER=6000,GOLD_BOTTLE_CAP=9000})[r[1]] or r[2]} end end
    end
    return out
  end
  function M.tmCatalog(game,window)
    local out={};for _,r in ipairs(tms[window]) do if game.data.items and game.data.items[r[1]] then out[#out+1]={kind="tm",item=r[1],cost=r[2],label=r[3]} end end
    return out
  end
  local dataPatched=setmetatable({},{__mode="k"})
  function M.patchTrades(game)
    local d=game and game.data; local ts=d and d.field and d.field.trades
    if type(ts)~="table" or type(d.pokemon)~="table" then return end
    local v=M.version(game)
    if dataPatched[d]==v then return end
    local function patch(index,pair,isNew)
      if not d.pokemon[pair[1]] or not d.pokemon[pair[2]] then return end
      local base=ts[index];if not base and not isNew then return end
      if base and base.give==pair[1] and base.get==pair[2] then return end
      local r={};for k,x in pairs(base or {}) do r[k]=x end
      r.give,r.get=pair[1],pair[2];r.nickname=d.pokemon[r.get].name or r.get:gsub("_"," ")
      r.dialogset=1;r.texts=nil -- neutral native dialogue, no old nickname/evolution claim
      ts[index]=r
    end
    for i,p in pairs(nativePairs[v]) do patch(i,p,false) end
    for i,p in pairs(addedPairs[v]) do patch(i,p,true) end
    dataPatched[d]=v
  end
  -- NPC placement uses only the current user-owned live map. Never consume a
  -- warp/sign/counter tile, grass, connection edge, or articulation point.
  local dirs={{1,0},{-1,0},{0,1},{0,-1}}
  function M.safeCell(ow,predicate)
    local map=ow and ow.map;local d=map and map.def
    local w,h=map and map.widthCells,map and map.heightCells
    if not (d and w and h and map.isWalkableCell) or w*h>100000 then return end
    local function key(x,y)return y*w+x end
    local blocked,protected={},{}
    local function mark(o,target) if type(o.x)=="number" and type(o.y)=="number" then target[key(o.x,o.y)]=true end end
    for _,o in ipairs(d.objects or {}) do mark(o,blocked) end
    for _,o in ipairs(d.warps or {}) do mark(o,protected) end
    for _,o in ipairs(d.signs or {}) do mark(o,protected) end
    local p=ow.player or {};local player=p.cellX and p.cellY and key(p.cellX,p.cellY)
    local function valid(x,y)
      return x>=0 and y>=0 and x<w and y<h and not blocked[key(x,y)] and map:isWalkableCell(x,y)
    end
    local function nearProtected(x,y)
      for dx=-1,1 do for dy=-1,1 do if x+dx>=0 and y+dy>=0 and x+dx<w and y+dy<h and protected[key(x+dx,y+dy)] then return true end end end
    end
    local function openAround(x,y)
      local cells={}; for _,delta in ipairs(dirs) do if valid(x+delta[1],y+delta[2]) then cells[#cells+1]={x+delta[1],y+delta[2]} end end;return cells
    end
    -- Preserve the only approach tile to existing NPCs and require an
    -- approach from the current player's walkable connected component.
    local adjacentOnly={}
    for _,o in ipairs(d.objects or {}) do if type(o.x)=="number" and type(o.y)=="number" then
      local a=openAround(o.x,o.y);if #a==1 then adjacentOnly[key(a[1][1],a[1][2])]=true end
    end end
    local reachable
    if p.cellX and p.cellY and valid(p.cellX,p.cellY) then
      local q={{p.cellX,p.cellY}};reachable={[player]=true};local i=1
      while i<=#q do local c=q[i];i=i+1;for _,z in ipairs(openAround(c[1],c[2]))do local k=key(z[1],z[2]);if not reachable[k] then reachable[k]=true;q[#q+1]=z end end end
    end
    local candidates={}
    for y=1,h-2 do for x=1,w-2 do
      local k=key(x,y)
      if valid(x,y) and (not predicate or predicate(map,x,y)) and k~=player and not adjacentOnly[k] and (not reachable or reachable[k]) and not (p.targetX==x and p.targetY==y) and not nearProtected(x,y)
        and not (map.isGrassCell and map:isGrassCell(x,y)) and not (map.isWaterCell and map:isWaterCell(x,y))
        and not (map.isCounterCell and map:isCounterCell(x,y)) and not (ow.npcAtCell and ow:npcAtCell(x,y)) then
        local cells=openAround(x,y);local n=#cells
        if n>0 and n<4 then candidates[#candidates+1]={x=x,y=y,cells=cells,score=n*1000+math.abs(x-w/2)+math.abs(y-h/2)} end
      end
    end end
    table.sort(candidates,function(a,b) if a.score==b.score then return key(a.x,a.y)<key(b.x,b.y) end;return a.score<b.score end)
    for _,c in ipairs(candidates) do
      local target=key(c.x,c.y);local q={c.cells[1]};local seen={[key(q[1][1],q[1][2])]=true};local i=1
      while i<=#q do local cur=q[i];i=i+1;for _,z in ipairs(openAround(cur[1],cur[2])) do local k=key(z[1],z[2]);if not seen[k] and k~=target then seen[k]=true;q[#q+1]=z end end end
      local connected=true;for _,z in ipairs(c.cells)do if not seen[key(z[1],z[2])] then connected=false end end
      if connected then return c.x,c.y end
    end
  end
  local spawnRetry=setmetatable({},{__mode="k"})
  local function spawn(mod,game)
    local ow=game and game.overworld;local map=ow and ow.map;local spec=map and addedNPCs[map.id]
    if not spec or (spec.yellow and M.version(game)~="yellow") or not (game.data.sprites and mod.world and mod.world.spawnNpc) then return end
    if spec.index and not (game.data.field and game.data.field.trades and game.data.field.trades[spec.index]) then return end
    for _,o in ipairs(map.def.objects or {}) do if o.text==spec.key then
      -- Reassert after an NPC pool rebuild; only the owned runtime object.
      if o.runtime and mod.world.npc then local handle=mod.world:npc(map.id,map.id.."_obj_"..o.index);if handle and handle.setPassable then handle:setPassable(false) end end
      return
    end end
    if (ow.player and ow.player.moving) or (ow.runner and ow.runner.isRunning and ow.runner:isRunning()) then return end
    local sprite=game.data.sprites[spec.sprite] and spec.sprite
    if not sprite then for _,s in ipairs({"SPRITE_YOUNGSTER","SPRITE_HIKER","SPRITE_GAMBLER","SPRITE_CLERK"})do if game.data.sprites[s] then sprite=s;break end end end
    if not sprite then return end
    local attempts=spawnRetry[map] or 0;if attempts>0 then spawnRetry[map]=attempts-1;return end
    local x,y=M.safeCell(ow);if not x then spawnRetry[map]=60;return end
    local npc=mod.world:spawnNpc(map.id,{x=x,y=y,sprite=sprite,movement="STAY",range="DOWN",text=spec.key,passable=false})
    if npc and mod.world.npc then local handle=mod.world:npc(map.id,npc);if handle and handle.setPassable then handle:setPassable(false) end end
  end
  local function owned(save,id)return nativeItemOwned(save,id) end
  local function rowName(game,p)
    local d=p.kind=="mon" and game.data.pokemon[p.species] or game.data.items[p.item]
    return p.label or (d and d.name) or (p.species or p.item):gsub("_"," ")
  end
  -- Each purchase is revalidated at the actual confirmation, never debit
  -- before Bag.add succeeds. Native give_pokemon handles party/PC capacity.
  function M.buyItem(game,p,money,bag)
    local s=game.save;local key=money and "money" or "coins"
    if not s or type(p)~="table" or not game.data.items or not game.data.items[p.item] or type(p.cost)~="number" or p.cost<=0 then return false,"ITEM UNAVAILABLE." end
    if money and owned(s,p.item) then return false,"YOU ALREADY OWN THIS TM." end
    if (s[key] or 0)<p.cost then return false,money and "NOT ENOUGH MONEY." or "NOT ENOUGH COINS." end
    if not bag.add(s,p.item,1,game.data) then return false,"MAKE ROOM IN YOUR BAG." end
    s[key]=s[key]-p.cost;return true,"THANK YOU!"
  end
  local function show(game,msg,done,opts)
    local Box=require("src.render.TextBox");game.stack:push(Box.new(game,msg,done,opts))
  end
  function M.install(mod,pref)
    local active
    local function refresh(game)
      if not game or not game.save then return end
      M.patchTrades(game)
      if game.overworld and game.stack and game.stack:top()==game.overworld then spawn(mod,game) end
    end
    mod.events:on("game.ready",function(ev) if ev then local ok,err=pcall(refresh,ev.game);if not ok and mod.log and mod.log.warn then mod.log:warn("CP35 ready: %s",tostring(err)) end end end)
    mod.hooks:wrap("input.step",function(next,game,dt)
      local ok,err=pcall(refresh,game);if not ok and mod.log and mod.log.warn then mod.log:warn("CP35 setup: %s",tostring(err)) end
      return next(game,dt)
    end)
    local registry=mod.content and mod.content.map_scripts
    if not registry or not registry.register then return end
    local function vendor(window,money)
      return function(game,ow,npc,done)
        if active then done();return end
        local initialSave=game.save
        if not money and not owned(game.save,"COIN_CASE") then show(game,"YOU NEED A COIN CASE.",done);return end
        -- Coins must be in the carried Case, not deposited in the PC.
        if not money and not (game.save.inventory and (game.save.inventory.COIN_CASE or 0)~=0) then show(game,"BRING YOUR COIN CASE.",done);return end
        local prizes=money and M.tmCatalog(game,window) or M.catalog(game,window)
        if #prizes==0 then show(game,"NO PRIZES AVAILABLE.",done);return end
        local rows={};for _,p in ipairs(prizes) do rows[#rows+1]={prize=p,name=rowName(game,p),cost=p.cost} end
        local state={game=game,prizes=rows,index=1,isMenu=true,isOpaque=false,money=money}
        local pageSize=3
        local function endTalk() if ow then ow.prizeWindow=nil end;done() end
        function state:draw() end
        function state:exit() if active==self then active=nil end end
        local function finish(msg)show(game,msg,endTalk) end
        function state.onPick(row)
          if not row or game.stack:top()~=state then return end
          local p=row.prize;local page=math.floor((state.index-1)/pageSize);local visible={}
          for i=page*pageSize+1,math.min(#rows,(page+1)*pageSize)do visible[#visible+1]=rows[i] end
          if not money and p.kind=="mon" and ow then ow.prizeWindow={prizes=visible,index=state.index-page*pageSize} end
          game.stack:pop()
          show(game,"EXCHANGE FOR "..row.name.."?\n"..(money and "$" or "COINS ")..p.cost.."",nil,{instant=true,choice=function(yes)
            if not yes or game.save~=initialSave then endTalk();return end
            if p.champion and not M.champion(game) then finish("CHAMPIONS ONLY.");return end
            if not money and (not game.save.inventory or not game.save.inventory.COIN_CASE or game.save.inventory.COIN_CASE==0) then finish("BRING YOUR COIN CASE.");return end
            if p.kind=="mon" then
              if (game.save.coins or 0)<p.cost then finish("NOT ENOUGH COINS.");return end
              if not ow or not ow.runner then finish("PLEASE TRY AGAIN.");return end
              ow.runner:run({{"give_pokemon",p.species,p.level,false,true},{"jump_if_false","full"},{"take_coins",p.cost},{"set_flag",M.prizeFlag(p.species)},{"jump","out"},{"label","full"},{"show_text","_BoxIsFullText"},{"label","out"}},{onDone=endTalk})
            else
              local _,msg=M.buyItem(game,p,money,require("src.inventory.Bag"));finish(msg)
            end
          end})
        end
        function state:update()
          local i=game.input
          if i:wasPressed("b") then game.stack:pop();endTalk();return end
          if i:wasPressed("select") then return end -- R34 inspector owns SELECT
          if i:wasPressed("left") then self.index=math.max(1,math.floor((self.index-1)/pageSize)*pageSize-pageSize+1)
          elseif i:wasPressed("right") then self.index=math.min(1+math.floor((#rows-1)/pageSize)*pageSize,math.floor((self.index-1)/pageSize)*pageSize+pageSize+1)
          elseif i:wasPressed("up") then self.index=(self.index-2)%#rows+1
          elseif i:wasPressed("down") then self.index=self.index%#rows+1
          elseif i:wasPressed("a") then state.onPick(rows[self.index]) end
        end
        active=state;game.stack:push(state)
      end
    end
    registry:register("GAME_CORNER_PRIZE_ROOM",{talk={TEXT_GAMECORNERPRIZEROOM_PRIZE_VENDOR_1=vendor(1,false),TEXT_GAMECORNERPRIZEROOM_PRIZE_VENDOR_2=vendor(2,false),TEXT_GAMECORNERPRIZEROOM_PRIZE_VENDOR_3=vendor(3,false)}})
    registry:register("CELADON_MART_2F",{talk={TEXT_CELADONMART2F_CLERK2=vendor(1,true),CP_R35_TM_VENDOR_2=vendor(2,true)}})
    for map,spec in pairs(addedNPCs)do if spec.index then
      local idx,flag,yellow=spec.index,spec.flag,spec.yellow
      registry:register(map,{talk={[spec.key]=function(game,ow,npc,done)
        M.patchTrades(game)
        if (yellow and M.version(game)~="yellow") or not (game.data.field and game.data.field.trades and game.data.field.trades[idx]) then done();return end
        ow.runner:run({{"face_player"},{"trade",idx,flag}},{npc=npc,onDone=done})
      end}})
    end end
    mod.hooks:wrap("render.hud",function(next,game,vp)
      next(game,vp)
      if not active or game.stack:top()~=active then return end
      local state=active;local g=love.graphics;g.push("all")
      local ok,err=pcall(function()
        local x,y,w,h,s=menuViewport(vp,pref(game,"menu_layout"),5);g.translate(x,y);g.scale(s,s)
        local page=math.floor((state.index-1)/3);local pages=math.ceil(#state.prizes/3)
        local title=(state.money and "TM SHOP" or "GAME CORNER").."  "..(page+1).."/"..pages
        menuChrome(g,w,h,title,"A BUY  B BACK  L/R PAGE"..(state.money and "" or "  SELECT INFO"),100)
        local balance=(state.money and "$"..tostring(game.save.money or 0) or "COINS "..tostring(game.save.coins or 0))
        menuText(g,balance,10,30,w-20,16,menuTheme.ink)
        for j=page*3+1,math.min(#state.prizes,page*3+3) do
          local r=state.prizes[j];local yy=49+(j-page*3-1)*42
          if j==state.index then menuColor(g,menuTheme.selected);g.rectangle("fill",8,yy,w-16,40) end
          menuText(g,r.name,12,yy+2,w*.66-16,17,menuTheme.ink)
          local detail=r.prize.kind=="mon" and ("LV "..r.prize.level..(r.prize.champion and " | CHAMPION" or "")) or (state.money and owned(game.save,r.prize.item) and "OWNED" or "")
          menuText(g,detail,12,yy+19,w*.66-16,16,menuTheme.ink,.85)
          menuText(g,tostring(r.cost),w*.67,yy+3,w*.33-12,18,menuTheme.ink)
        end
      end);g.pop();if not ok and mod.log then mod.log:warn("CP35 menu: %s",tostring(err)) end
    end)
  end
  return M
end)()
for map,spec in pairs(R35.addedNPCs)do if spec.index then tradeSpecs[spec.key]={map,spec.index,spec.flag} end end

local function pendingMarker(game,mapId,obj)
  if type(obj)~="table" or not game.save or not game.data then return end
  local save=game.save;local f=save.flags or {};local key=obj.text
  if not key then return end
  local t=tradeSpecs[key]
  if t and t[1]==mapId then
    local trades=game.data.field and game.data.field.trades
    local v=trades and trades[t[2]]
    if v and v.give and v.get and v.give~=v.get and not f[t[3]] then return "trade" end
    return
  end
  local r=giftSpecs[key] or staticSpecs[key]
  if r and r[1]==mapId then
    if (r[5] and f[r[5]]) or (r[6] and not isYellowGame(game)) then return end
    if (mapId=="OAKS_LAB" and f.EVENT_GOT_STARTER)
      or (mapId=="FIGHTING_DOJO" and (f.EVENT_GOT_HITMONLEE or f.EVENT_GOT_HITMONCHAN)) then return end
    if game.data.pokemon and game.data.pokemon[r[2]] then return "event" end
    return
  end
  if mapId=="CINNABAR_LAB_FOSSIL_ROOM" and key=="TEXT_CINNABARLABFOSSILROOM_SCIENTIST1" then
    if (f.EVENT_GAVE_FOSSIL_TO_LAB and save.labFossilMon)
      or nativeItemOwned(save,"HELIX_FOSSIL") or nativeItemOwned(save,"DOME_FOSSIL") or nativeItemOwned(save,"OLD_AMBER") then return "event" end
    return
  end
  if mapId=="CELADON_MART_ROOF" and key=="TEXT_CELADONMARTROOF_LITTLE_GIRL" then
    if not (f.EVENT_GOT_TM13 and f.EVENT_GOT_TM48 and f.EVENT_GOT_TM49) then return "event" end
    return
  end
  if mapId=="ROUTE_12_SUPER_ROD_HOUSE" and key=="TEXT_ROUTE12SUPERRODHOUSE_FISHING_GURU" then
    if not f.CLASSIC_PLUS_ROUTE12_GOLD_CAP and game.data.items and game.data.items.GOLD_BOTTLE_CAP
      and (f.EVENT_GOT_OLD_ROD or nativeItemOwned(save,"OLD_ROD"))
      and (f.EVENT_GOT_GOOD_ROD or nativeItemOwned(save,"GOOD_ROD")) then return "event" end
    return
  end
  if mapId=="SAFARI_ZONE_SECRET_HOUSE" and key=="TEXT_SAFARIZONESECRETHOUSE_FISHING_GURU"
     and (f.EVENT_GOT_HM03 or nativeItemOwned(save,"HM_SURF")) then
    if not f.EVENT_GOT_SUPER_ROD and not nativeItemOwned(save,"SUPER_ROD") then return "event" end
    return
  end
  r=questSpecs[key]
  if not r or r[1]~=mapId then return end
  for _,flag in ipairs(r[2]) do if f[flag] then return end end
  if nativeItemOwned(save,r[3]) then return end
  -- Before a starter is received the visible starter objects, not Oak's
  -- already-completed conversation, carry the lab's pending indicator.
  if key=="TEXT_VIRIDIANMART_CLERK" and not f.EVENT_GOT_STARTER then return end
  if key=="TEXT_BLUESHOUSE_DAISY_SITTING" and not (f.EVENT_GOT_POKEDEX or f.CLASSIC_PLUS_POKEDEX_RECEIVED) then return end
  if key=="TEXT_MRFUJISHOUSE_MR_FUJI" and not f.EVENT_RESCUED_MR_FUJI then return end
  return "event"
end
local function mapObjectVisible(game,mapId,obj)
  local save=game.save or {}
  local v=not obj.hidden
  local t=save.objectToggles and save.objectToggles[mapId]
  if obj.name and t and t[obj.name]~=nil then v=t[obj.name] end
  local k=mapId.."_obj_"..tostring(obj.index)
  if obj.hideFlag and save.flags and save.flags[obj.hideFlag] then v=false end
  if obj.item and save.itemsTaken and save.itemsTaken[k] then v=false end
  if obj.pokemon and save.defeatedTrainers and save.defeatedTrainers[k] then v=false end
  return v
end
local function warpDestination(v)
  if type(v)~="table" then return end
  local d=v.destMap or v.map or v.targetMap or v.destination or v.toMap
  if type(d)=="table" then d=d.map or d.mapId or d.id end
  return type(d)=="string" and d or nil
end
local function buildingFamily(id)
  if type(id)~="string" then return end
  for _,p in ipairs({"CINNABAR_LAB","CELADON_MANSION","CELADON_MART","SILPH_CO","SS_ANNE","POKEMON_TOWER","COPYCATS_HOUSE","MUSEUM","ROCKET_HIDEOUT","VICTORY_ROAD","SEAFOAM_ISLANDS","MT_MOON","ROCK_TUNNEL","CERULEAN_CAVE"}) do
    if id==p or id:sub(1,#p+1)==p.."_" then return p end
  end
  local gate=id:match("^(ROUTE_%d+_GATE)")
  if gate then return gate end
  return id:gsub("_B?%d+F$","")
end
-- R14: native text-entry metadata is the same classifier used by talkTo.
-- Only explicit known hand-written scripts supplement it.
local serviceData,serviceTextEntry,serviceCache=nil,nil,setmetatable({},{__mode="k"})
local function serviceKind(game,mapId,record,mapDef)
  if type(record)~="table" or not game.data then return end
  local key=tostring(record.text or ""):upper()
  local f=game.save and game.save.flags or {}
  if key=="TEXT_REDSHOUSE1F_MOM" then return f.EVENT_GOT_STARTER and "heal" or nil end
  if key=="TEXT_SILPHCO9F_NURSE" then return not f.EVENT_BEAT_SILPH_CO_GIOVANNI and "heal" or nil end
  if key=="TEXT_MTMOONPOKECENTER_MAGIKARP_SALESMAN" then return not f.EVENT_BOUGHT_MAGIKARP and "shop" or nil end
  if tostring(mapId):gsub("_",""):upper()=="BIKESHOP" then return nil end
  if key=="TEXT_VIRIDIANMART_CLERK"
    or key=="TEXT_GAMECORNER_CLERK" or key=="TEXT_GAMECORNER_CLERK1" or key=="CP_R35_TM_VENDOR_2"
    or key:match("^TEXT_GAMECORNERPRIZEROOM_PRIZE_VENDOR_[123]$")
    or key:match("^TEXT_CELADONMARTROOF_VENDING_MACHINE[123]$") then return "shop" end
  local d=game.data
  if d~=serviceData or d.textEntry~=serviceTextEntry then serviceData=d;serviceTextEntry=d.textEntry;serviceCache=setmetatable({},{__mode="k"}) end
  if serviceCache[record]~=nil then return serviceCache[record] or nil end
  local def=mapDef or (d.maps and d.maps[mapId])
  if def and type(d.textEntry)=="function" and record.text then
    local ok,entry=pcall(d.textEntry,d,def.label or mapId,record.text)
    if ok and type(entry)=="table" then
      if entry.nurse then serviceCache[record]="heal";return "heal" end
      if entry.mart then serviceCache[record]="shop";return "shop" end
      -- A cable receptionist or any plain clerk must not be misclassified.
      serviceCache[record]=false;return
    end
  end
  -- Conservative fallback for older runtimes with no textEntry access.
  if type(d.textEntry)~="function" and tostring(mapId):find("POKECENTER",1,true)
      and (key:match("_NURSE$") or (record.sprite=="SPRITE_NURSE" and key:match("_NURSE%d*$"))) then serviceCache[record]="heal";return "heal" end
  serviceCache[record]=false
end
local function slotPlayable(spot)
  return type(spot)=="table" and spot.state~="out_of_order" and spot.state~="out_to_lunch" and spot.state~="keys"
end
local function giftMarker(game,mapId,obj)
  local key=obj and obj.text
  if not key or pendingMarker(game,mapId,obj)~="event" then return false end
  if giftSpecs[key] and giftSpecs[key][1]==mapId then
    return key~="TEXT_MTMOONPOKECENTER_MAGIKARP_SALESMAN"
  end
  -- Native one-time item/Pokémon rewards (not general quests or paid shops).
  if key=="TEXT_CINNABARLABFOSSILROOM_SCIENTIST1" then return true end
  if key=="TEXT_CELADONMARTROOF_LITTLE_GIRL" then return true end
  if questSpecs[key] then
    return key~="TEXT_VIRIDIANMART_CLERK" and key~="TEXT_BIKESHOP_CLERK" and key~="TEXT_POKEMONTOWER7F_MR_FUJI"
  end
  return false
end
local function pokemonEventMarker(game,mapId,obj)
  local key=obj and obj.text
  if pendingMarker(game,mapId,obj)~="event" then return false end
  if key=="TEXT_CINNABARLABFOSSILROOM_SCIENTIST1" then return true end
  if key=="TEXT_MTMOONPOKECENTER_MAGIKARP_SALESMAN" then return false end
  return (giftSpecs[key] and giftSpecs[key][1]==mapId) or (staticSpecs[key] and staticSpecs[key][1]==mapId) or false
end
local function doorPending(game,from,dest)
  local maps=game.data and game.data.maps
  if not maps or not maps[dest] or dest==from then return false,false,false,false end
  -- From an exterior, follow actual warps only within the same building.
  -- From another floor of that building, only mark the target floor, not
  -- every staircase backtracking to an unrelated trade.
  local family=buildingFamily(dest)
  local traverse=buildingFamily(from)~=family
  local seen={[from]=true};local queue={dest};local i=1;local event,trade,heal,shop=false,false,false,false
  while i<=#queue do
    local id=queue[i];i=i+1
    if not seen[id] then
      seen[id]=true;local map=maps[id]
      if map then
        for _,obj in ipairs(map.objects or {}) do
          if mapObjectVisible(game,id,obj) then
            local k=pendingMarker(game,id,obj)
            event=event or k=="event";trade=trade or k=="trade"
            local service=serviceKind(game,id,obj,map);heal=heal or service=="heal";shop=shop or service=="shop"
          end
        end
        for _,sign in ipairs(map.signs or {}) do local service=serviceKind(game,id,sign,map);heal=heal or service=="heal";shop=shop or service=="shop" end
        for _,slot in ipairs(game.data.field and game.data.field.slotMachines and game.data.field.slotMachines[id] or {}) do if slotPlayable(slot) then shop=true;break end end
        if traverse then for _,v in ipairs(map.warps or {}) do
          local d=warpDestination(v)
          if d and maps[d] and not seen[d] and buildingFamily(d)==family then queue[#queue+1]=d end
        end end
      end
    end
  end
  return event,trade,heal,shop
end

-- R22: contextual field shortcuts. Native interaction and field action
-- eligibility retain ownership of all moves, badges, flags and animation.
local Field22={}
do
  local function idle(game,ow)
    local p=ow and ow.player;local runner=ow and ow.runner
    return game and game.save and ow and ow.map and p
      and not (p.moving or p.inputLocked or ow.transitioning or ow.flyAnim or ow.teleportOut
        or ow.engaging or ow.emote or ow.pikaHop or ow.healAnim or ow.cutAnim
        or ow.dustAnim or (tonumber(ow.poisonFlash) or 0)>0)
      and not (runner and runner.isRunning and runner:isRunning())
      and #(ow.scriptMoves or {})==0
  end
  local escapeIds={DIG="dig",TELEPORT="teleport"}
  local function knowsMove(mon,move)
    for _,v in ipairs(mon.moves or {}) do if type(v)=="table" and v.id==move then return true end end
  end
  local function hasEscapeTM(save,data,move)
    local function owns(box,id)
      local n=type(box)=="table" and box[id]
      return n==true or (type(n)=="number" and n>0)
    end
    for id,item in pairs(data.items or {}) do
      local m=type(item)=="table" and item.machine
      if type(m)=="table" and m.kind=="TM" and m.move==move and (owns(save.inventory,id) or owns(save.pcItems,id)) then return true end
    end
    return false
  end
  function Field22.escapeUser(game,pref,move,onlyMon)
    if not escapeIds[move] or not game or not game.save or not game.data then return end
    local save,data=game.save,game.data
    local mode=tonumber(pref(game,"field_"..escapeIds[move].."_mode"))
    if mode~=0 and mode~=2 then mode=1 end
    -- Known moves always retain native priority, including naturally learned moves.
    for _,mon in ipairs(save.party or {}) do
      if (not onlyMon or onlyMon==mon) and knowsMove(mon,move) then return mon end
    end
    if mode==0 or (mode==1 and not hasEscapeTM(save,data,move)) then return end
    for _,mon in ipairs(save.party or {}) do
      if not onlyMon or onlyMon==mon then
        local def=data.pokemon and data.pokemon[mon.species]
        for _,v in ipairs(def and def.tmhm or {}) do
          if (type(v)=="table" and (v.move or v.id) or v)==move then return mon end
        end
      end
    end
  end
  function Field22.escapeAllowed(game,move)
    local ow=game and game.overworld;local map=ow and ow.map
    if not escapeIds[move] or not (game and game.save and game.save.lastHeal and map and type(map.id)=="string" and type(map.def)=="table" and type(ow.beginTeleportOut)=="function") then return false end
    local id=map.id
    if game.save.safari or id:find("SAFARI_ZONE",1,true) or ({LORELEIS_ROOM=true,BRUNOS_ROOM=true,AGATHAS_ROOM=true,LANCES_ROOM=true,CHAMPIONS_ROOM=true,CHAMPION_ROOM=true,HALL_OF_FAME=true})[id] then return false end
    local ts=map.def.tileset
    local outside=ts=="OVERWORLD" or ts=="PLATEAU"
    local ok,Map=pcall(require,"src.world.Map")
    local ok2,Defaults=pcall(require,"src.world.FieldDefaults")
    if ok and ok2 and type(Map.isOutside)=="function" and type(Defaults.field)=="function" then
      local success,r=pcall(function()return Map.isOutside(map.def,Defaults.field(game.data,"outsideTilesets"))end)
      if success and type(r)=="boolean" then outside=r end
    end
    local items=game.cpEditionBridgeV1 and game.cpEditionBridgeV1.items
    if items and type(items.fieldEscapeMap)=="function" and items.fieldEscapeMap(game,map,move) then return true end
    if move=="TELEPORT" then return outside end
    return not not ({FOREST=true,CEMETERY=true,CAVERN=true,FACILITY=true,INTERIOR=true})[ts]
  end
  function Field22.useEscape(game,pref,move,onlyMon,partyState)
    local ow=game and game.overworld
    if not idle(game,ow) or not Field22.escapeAllowed(game,move) or not Field22.escapeUser(game,pref,move,onlyMon) then return false end
    if partyState then
      if game.stack:top()~=partyState or partyState.screenId~="PartyMenu" or partyState.game~=game or partyState.battle or partyState.pickOnly or partyState.itemUse or partyState.tmhm or partyState.forceSwitch then return false end
      game.stack:pop()
    elseif game.stack:top()~=ow then return false end
    -- Same native warp/animation as WorldAPI, never edit map, PP or inventory.
    ow:beginTeleportOut()
    return true
  end
  local function actions(mod)
    local ok,rows=pcall(function() return mod.world:availableFieldActions() end)
    local out={}
    if ok and type(rows)=="table" then
      for _,r in ipairs(rows) do if type(r)=="table" and r.id then out[r.id]=r end end
    end
    return out
  end
  -- R34: registration stores item IDs, never inventory positions. The
  -- immediate native World API covers Bicycle and rods; other owned Bag
  -- items enter the native Bag USE callback, never TOSS. If the runtime
  -- menu shape differs, leave the selected Bag row for manual use.
  local selectKeys={"up","down","left","right","a","b","start"}
  local menuShortcuts={{id="@MENU_DEXNAV",label="DEXNAV"},{id="@MENU_DEX",label="POKEDEX"},{id="@MENU_MAP",label="TOWN MAP"},{id="@MENU_PARTY",label="PARTY"},{id="@MENU_BAG",label="BAG"},{id="@MENU_PC",label="PC"},{id="@MENU_HM",label="FIELD MOVES"},{id="@MENU_FISHING",label="FISHING"},{id="@FIELD_DIG",label="DIG"},{id="@FIELD_TELEPORT",label="TELEPORT"},{id="@MAP_STYLE",label="MAP STYLE"},{id="@MAP_ZOOM_OUT",label="ZOOM OUT"},{id="@MAP_ZOOM_IN",label="ZOOM IN"}}
  function Field22.registrationLabel(id)
    for _,r in ipairs(menuShortcuts) do if r.id==id then return cpLabel(r.label) end end
  end
  function Field22.registerable(game,field)
    local rows={{id=false,label="NONE"}}
    for id,item in pairs(game.save and game.save.inventory or {}) do
      local d=game.data and game.data.items and game.data.items[id]
      if type(id)=="string" and d and bagHas(game,id) and not id:find("BADGE",1,true)
        and not (d.badge or d.kind=="badge") then
        rows[#rows+1]={id=id,label=tostring(d.name or id):gsub("_"," ")}
      end
    end
    table.sort(rows,function(a,b)
      if not a.id then return b.id~=false end
      if not b.id then return false end
      if a.label~=b.label then return a.label<b.label end
      return a.id<b.id
    end)
    if field then for i,r in ipairs(menuShortcuts) do table.insert(rows,i+1,r) end end
    return rows
  end
  function Field22.context(game)
    local ow=game and game.overworld
    local map=ow and ow.map
    local id=tostring(map and map.id or ""):upper()
    local ts=tostring(map and map.def and map.def.tileset or ""):upper()
    if ow and ow.player and ow.player.surfing then return "surf" end
    if ts=="FOREST" or id:find("FOREST",1,true) then return "forest" end
    if ts=="CAVERN" or ts=="CAVE" or id:find("CAVE",1,true) or id:find("MT_MOON",1,true) or id:find("ROCK_TUNNEL",1,true) or id:find("SEAFOAM",1,true) or id:find("VICTORY_ROAD",1,true) then return "cave" end
    if id:find("POKEMON_TOWER",1,true) or id:find("ROCKET_HIDEOUT",1,true) or id:find("SILPH_CO",1,true) or id:find("POWER_PLANT",1,true) or id:find("POKEMON_MANSION",1,true) or id:find("CINNABAR_MANSION",1,true) or id:find("SS_ANNE",1,true) then return "dungeon" end
    return "overworld"
  end
  function Field22.registered(mod,pref,game,key)
    local ctx=Field22.context(game)
    if ctx~="overworld" then
      local id=pref(game,"registered_"..ctx.."_"..key)
      if id=="@NONE" then return "" end
      if type(id)=="string" and id~="" then return id end
    end
    return pref(game,"registered_"..key)
  end
  local function partyKnows(game,move)
    for _,mon in ipairs(game.save.party or {}) do if knowsMove(mon,move) then return true end end
    return false
  end
  function Field22.fieldMoveRows(mod,pref,game)
    local rows={};local available=actions(mod)
    for _,move in ipairs({"CUT","FLY","SURF","STRENGTH","FLASH","DIG","TELEPORT"}) do
      local k=move:lower();local unlocked=partyKnows(game,move);local ready=false
      if escapeIds[move] then
        unlocked=unlocked or hasEscapeTM(game.save,game.data,move) or tonumber(pref(game,"field_"..k.."_mode"))==2
        ready=not not (Field22.escapeAllowed(game,move) and Field22.escapeUser(game,pref,move))
      else
        unlocked=unlocked or Field22.hmAcquired(game.save,game.data,move)
        if move=="FLY" then
          local ok,can=pcall(function()return mod.world:canFly()end);ready=ok and not not can
        else ready=available[k]~=nil end
      end
      if unlocked or ready then rows[#rows+1]={id=move,label=move,enabled=ready} end
    end
    if #rows==0 then rows[1]={id="NONE",label="NO FIELD MOVES UNLOCKED",enabled=false} end
    rows[#rows+1]={id="PARTY",label="PARTY",enabled=#(game.save.party or {})>0}
    rows[#rows+1]={id="BACK",label="BACK",enabled=true}
    return rows
  end
  function Field22.fishingRows(mod,pref,game)
    local rows={};local fish=actions(mod).fish;local native={}
    for _,rod in ipairs(fish and fish.rods or {}) do if type(rod)=="table" and rod.id then native[rod.id]=true end end
    for _,id in ipairs({"OLD_ROD","GOOD_ROD","SUPER_ROD"}) do
      local owned=not not bagHas(game,id)
      rows[#rows+1]={id=id,label=id:gsub("_"," "),enabled=owned and native[id]==true,status=not owned and "NOT ACQUIRED" or nil}
    end
    rows[#rows+1]={id="BACK",label="BACK",enabled=true}
    return rows
  end
  function Field22.openActionPanel(mod,pref,game,fishing)
    local ow,save=game.overworld,game.save
    local map=ow.map
    local build=fishing and Field22.fishingRows or Field22.fieldMoveRows
    local state={game=game,index=1,isMenu=true,isOpaque=false,screenId="CPFieldMoves",cpFieldActionPanel=true,fishing=fishing,rows=build(mod,pref,game)}
    function state:draw() end
    function state:update()
      if game.stack:top()~=self then return end
      if game.save~=save or game.overworld~=ow or ow.map~=map then game.stack:pop();return end
      local input=game.input
      if input:wasPressed("b") then game.stack:pop();return end
      if input:wasPressed("up") then self.index=(self.index-2)%#self.rows+1
      elseif input:wasPressed("down") then self.index=self.index%#self.rows+1 end
      if not input:wasPressed("a") then return end
      local row=self.rows[self.index];if not row or not row.enabled then return end
      game.stack:pop()
      if row.id=="BACK" then return end
      if game.stack:top()~=ow or not idle(game,ow) then return end
      local valid=false;for _,r in ipairs(build(mod,pref,game)) do if r.id==row.id and r.enabled then valid=true;break end end
      if not valid then Field22.openActionPanel(mod,pref,game,fishing);return end
      if fishing then mod.world:useFieldAction("fish",{rod=row.id})
      elseif row.id=="PARTY" then mod.ui.push(game,"PartyMenu",{})
      elseif row.id=="FLY" then mod.ui.push(game,"TownMap",{fly=true,onFly=function(mapId)
        if game.save==save and game.overworld==ow and ow.map==map then mod.world:flyTo(mapId) end
      end})
      elseif escapeIds[row.id] then Field22.useEscape(game,pref,row.id)
      else mod.world:useFieldAction(row.id:lower()) end
    end
    game.stack:push(state)
  end
  function Field22.drawActionPanel(game,vp,pref)
    local state=game.stack:top()
    if not (state and state.cpFieldActionPanel and state.game==game and love and love.graphics) then return end
    local g=love.graphics
    local x,y,w,h,sc=menuViewport(vp,pref(game,"menu_layout"),#state.rows,true)
    local rh=math.min(22,(h-56)/#state.rows)
    g.push("all");g.translate(x,y);g.scale(sc,sc)
    menuChrome(g,w,h,state.fishing and "FISHING" or "FIELD MOVES","A: USE   B: BACK",panelBorder(game,pref))
    for i,row in ipairs(state.rows) do
      local yy=28+(i-1)*rh
      if state.index==i then menuColor(g,menuTheme.selected);g.rectangle("fill",5,yy,w-10,rh) end
      local color=row.enabled and menuTheme.ink or {.42,.42,.42}
      local status=(row.id~="BACK" and row.id~="PARTY" and row.id~="NONE") and (row.status or (row.enabled and "AVAILABLE" or "UNAVAILABLE"))
      menuText(g,cpLabel(row.label),9,yy,status and (w-20)*.58 or w-20,rh,color,.95)
      if status then menuText(g,cpLabel(status),9+(w-20)*.60,yy,(w-20)*.40,rh,color,.72) end
    end
    g.pop()
  end
  local function openRegisteredMenu(mod,pref,game,id)
    local s,ow=game.save,game.overworld
    local flags=s.flags or {}
    local dex=flags.EVENT_GOT_POKEDEX or flags.CLASSIC_PLUS_POKEDEX_RECEIVED or dexUnlocked[s]
    if id=="@MENU_DEXNAV" or id=="@MENU_PC" then
      if dex and hasTownMap(game) and dexOpen and not (id=="@MENU_PC" and s.safari) then dexOpen(game,nil,id=="@MENU_PC" and "pc" or "root") end
    elseif id=="@MENU_DEX" then
      if dex then mod.ui.push(game,"PokedexMenu") end
    elseif id=="@MENU_MAP" then
      if hasTownMap(game) then openTownMap(game,mod) end
    elseif id=="@MENU_PARTY" then
      if #(s.party or {})>0 then mod.ui.push(game,"PartyMenu",{}) end
    elseif id=="@MENU_BAG" then
      mod.ui.push(game,"BagMenu",{})
    elseif id=="@MENU_HM" or id=="@MENU_FISHING" then
      Field22.openActionPanel(mod,pref,game,id=="@MENU_FISHING")
    end
  end
  local function invokeRegistered(mod,pref,game,key)
    local id=Field22.registered(mod,pref,game,key)
    local ow=game.overworld
    if not id or id=="" or game.stack:top()~=ow or not idle(game,ow) then return end
    if id=="@FIELD_DIG" or id=="@FIELD_TELEPORT" then return Field22.useEscape(game,pref,id:sub(8)) end
    if id=="@MAP_STYLE" then return Field22.toggleMapStyle(game) end
    if id=="@MAP_ZOOM_OUT" or id=="@MAP_ZOOM_IN" then
      return Field22.mapZoom(game,id=="@MAP_ZOOM_OUT" and "triggerleft" or "triggerright",false,true)
    end
    if id:match("^@MENU_") then return openRegisteredMenu(mod,pref,game,id) end
    if not bagHas(game,id) then return end
    if id=="BICYCLE" then
      if actions(mod).bicycle then mod.world:useFieldAction("bicycle") end
      return
    end
    if id=="OLD_ROD" or id=="GOOD_ROD" or id=="SUPER_ROD" then
      local fish=actions(mod).fish
      for _,rod in ipairs(fish and fish.rods or {}) do
        if rod.id==id then mod.world:useFieldAction("fish",{rod=id});return end
      end
      return
    end
    local BagMenu=require("src.ui.BagMenu")
    local list=BagMenu.new(game,{cpAll=true})
    if not list or type(list.items)~="table" then return end
    for i,row in ipairs(list.items) do
      if row.value==id and not row.cancel then
        list.index=i
        -- Keep the selected row visible; native scroll is zero-based.
        list.scroll=math.max(0,i-1)
        game.stack:push(list)
        -- Use the same native callbacks as selecting the row with A, then
        -- USE with A. Do not call ItemEffects directly or simulate inventory.
        if type(list.onChoose)=="function" then
          list.onChoose(row,list)
          local option=game.stack:top()
          local states=game.stack.states
          local entries=option and option.items
          local ok,strings=pcall(require,"src.core.Strings")
          if option~=list and type(states)=="table" and states[#states-1]==list
            and type(entries)=="table" and #entries==2 and ok then
            local use,toss=entries[1],entries[2]
            if use and toss and normLabel(use.label)==normLabel(strings("USE"))
              and normLabel(toss.label)==normLabel(strings("TOSS"))
              and not use.keepOpen and type(use.onSelect)=="function" then
              option.index=1
              game.stack:pop()
              use.onSelect()
            end
          end
        end
        return
      end
    end
  end
  -- R38 hotfix: the raw gamepad callback runs BEFORE input.step. Let
  -- SELECT+A/B reach the native Input source tracker rather than video
  -- hotkeys when the CP SELECT modifier owns the overworld. Physical
  -- extra controls are optional and claimed only with an assigned item.
  -- SELECT + shoulder/trigger/X/Y is a separate registered action. Wait until
  -- both controls are released; a modifier press never changes the map.
  function Field22.finishPadChord(mod,pref,game)
    local done=game.cpRegisteredPadChord
    if not done then return false end
    done.selectReleased=true
    if not done.released then return false end
    game.cpRegisteredPadChord=nil
    if not done.cancelled and done.game==game and done.save==game.save
      and done.ow==game.overworld and game.overworld and game.stack:top()==game.overworld
      and done.map==game.overworld.map and done.context==Field22.context(game)
      and idle(game,game.overworld) and Field22.registered(mod,pref,game,done.key)==done.id then
      local ok,err=pcall(invokeRegistered,mod,pref,game,done.key)
      if not ok then mod.log:warn("CP SELECT pad shortcut: %s",tostring(err)) end
    end
    return true
  end
  function Field22.rawController(mod,pref)
    local direct={x="x",y="y",leftshoulder="l1",rightshoulder="r1",triggerleft="l2",triggerright="r2",leftstick="l3",rightstick="r3"}
    local modified={leftshoulder="select_l1",rightshoulder="select_r1",triggerleft="select_l2",triggerright="select_r2",leftstick="select_l3",rightstick="select_r3",x="select_x",y="select_y"}
    local pending={}
    local chord={};local speedBlocked={}
    local function normalize(k)
      k=type(k)=="string" and k:lower() or k
      if k=="lefttrigger" or k=="l2" or k=="lt" then return "triggerleft" end
      if k=="righttrigger" or k=="r2" or k=="rt" then return "triggerright" end
      if k=="l1" or k=="lb" then return "leftshoulder" end
      if k=="r1" or k=="rb" then return "rightshoulder" end
      if k=="l3" or k=="ls" then return "leftstick" end
      if k=="r3" or k=="rs" then return "rightstick" end
      return k
    end
    local function inWorld(game)
      local ow=game and game.overworld
      return ow and game.stack and game.stack:top()==ow and game.save and ow.map and ow.player
    end
    local function selected(input,joystick)
      if (input.state and input.state.select) or (input.aliasHeld and input.aliasHeld.select) then return true end
      if input.padBindings and input.padBindings.back=="select" and joystick and joystick.isGamepadDown then
        local ok,down=pcall(joystick.isGamepadDown,joystick,"back")
        return ok and down==true
      end
      return false
    end
    local function assigned(game,key)
      local id=key and Field22.registered(mod,pref,game,key)
      return type(id)=="string" and id~=""
    end
    local function zoomEligible(game,button)
      return (button=="triggerleft" or button=="triggerright") and Field22.mapZoom and Field22.mapZoom(game,button,true)
    end
    local function nativeSpeed(game,button,ev)
      if button~="leftshoulder" and button~="rightshoulder" and button~="triggerleft" and button~="triggerright" then return false end
      local top=game.stack and game.stack:top()
      if not top or top.onGamepadPressed then return false end -- controller binding capture
      local action=ev and ev.rawSpeed or (game.input.padAction and game.input:padAction(button,game.input.shoulderGameplay))
      return action=="speedUp" or action=="speedDown"
    end
    local function claim(game,ev,button)
      local ow=game.overworld
      local keyMod=modified[button]
      if keyMod and inWorld(game) and selected(game.input,ev.joystick) and not pending[button] then
        local record={game=game,save=game.save,map=ow.map,ow=ow,joystick=ev.joystick,key=keyMod,
          context=Field22.context(game),id=Field22.registered(mod,pref,game,keyMod),modified=true,
          cancelled=not idle(game,ow)}
        local previous=game.cpRegisteredPadChord
        -- A second chord during the same SELECT hold is ambiguous. Neither
        -- registration fires. A fresh SELECT hold can recover a missed release.
        if previous and not previous.selectReleased then
          previous.cancelled=true;record.cancelled=true
        else
          if previous then previous.cancelled=true end
          game.cpRegisteredPadChord=record
        end
        pending[button]=record
        game.cpMapShoulderClaimed=true
        return true
      end
      local key=direct[button]
      local zoom=key and zoomEligible(game,button) and true or false
      if not key or pending[button] or not idle(game,ow) or selected(game.input,ev.joystick)
        or not (zoom or (inWorld(game) and assigned(game,key))) then return false end
      pending[button]={game=game,save=game.save,map=ow.map,ow=ow,joystick=ev.joystick,key=key,context=Field22.context(game),
        id=Field22.registered(mod,pref,game,key),zoom=zoom}
      if zoom then
        local ok,err=pcall(Field22.mapZoom,game,button,false)
        if not ok then mod.log:warn("CP map zoom: %s",tostring(err)) end
      end
      return true
    end
    local function release(game,ev,button)
      local done=pending[button]
      if not done or done.joystick~=ev.joystick then return false end
      pending[button]=nil
      if done.modified then
        done.released=true
        if game.cpRegisteredPadChord==done then game.cpMapShoulderClaimed=true end
        return true
      end
      if done.zoom then return true end
      if done.game==game and done.save==game.save and inWorld(game) and done.ow==game.overworld
        and done.map==game.overworld.map and done.context==Field22.context(game) and not selected(game.input,ev.joystick)
        and Field22.registered(mod,pref,game,done.key)==done.id then
        local ok,err
        ok,err=pcall(invokeRegistered,mod,pref,game,done.key)
        if not ok then mod.log:warn("CP registered gamepad item: %s",tostring(err)) end
      end
      return true
    end
    return function(next,game,ev)
      local input=game and game.input
      if type(input)~="table" or type(ev)~="table" then return next(game,ev) end
      local button=normalize(ev.button or ev.axis)
      if ev.phase=="pressed" then
        -- A fresh press also recovers from a missed release after disconnect.
        if pending[button] then pending[button].cancelled=true;pending[button]=nil end
        if modified[button] and selected(input,ev.joystick) and claim(game,ev,button) then return end
        if (button=="a" or button=="b") and inWorld(game) and selected(input,ev.joystick) then
          -- Native Input:gamepadpressed deliberately ignores video hotkeys.
          -- Route owned SELECT+A/B directly to the logical source tracker,
          -- with a paired release; standalone A/B keep the original mapping.
          local action=input.padBindings and input.padBindings[button]
          if action~="a" and action~="b" then action=button end
          if type(input.sourcePress)=="function" and type(input.sourceRelease)=="function" then
            local source="mod:cp_exploration:chord:"..button
            local old=chord[button]
            if old then old.input:sourceRelease(old.action,old.source) end
            chord[button]={input=input,action=action,source=source,joystick=ev.joystick}
            return input:sourcePress(action,source)
          end
          if type(input.gamepadpressed)=="function" and input.padBindings
             and (input.padBindings[button]=="a" or input.padBindings[button]=="b")
             and (not input.padAction or not input:padAction(button,input.shoulderGameplay)) then
            return input:gamepadpressed(ev.joystick,button)
          end
        end
        if claim(game,ev,button) then return end
        if nativeSpeed(game,button,ev) then speedBlocked[button]=ev.joystick or true;return end
      elseif ev.phase=="released" then
        if speedBlocked[button]==(ev.joystick or true) then speedBlocked[button]=nil;return end
        local owned=chord[button]
        if owned and owned.joystick==ev.joystick then
          chord[button]=nil
          return owned.input:sourceRelease(owned.action,owned.source)
        end
        if release(game,ev,button) then return end
      elseif ev.phase=="axis" and (button=="triggerleft" or button=="triggerright")
        and type(input.triggerAxis)=="function" then
        local owns=pending[button] and pending[button].joystick==ev.joystick
        local blocked=speedBlocked[button]==(ev.joystick or true)
        local speed=nativeSpeed(game,button,ev)
        local held=selected(input,ev.joystick)
        local eligible=not pending[button] and ((held and inWorld(game))
          or (not held and idle(game,game.overworld)
            and (zoomEligible(game,button) or (inWorld(game) and assigned(game,direct[button])))))
        -- Keep the native trigger hysteresis; never call it a second time
        -- through vanilla after consuming an edge.
        if owns or eligible or blocked or speed then
          local actual,phase=input:triggerAxis(button,ev.value)
          if actual then
            if phase=="pressed" then
              if not claim(game,ev,button) and speed then speedBlocked[button]=ev.joystick or true end
            elseif phase=="released" then
              if speedBlocked[button]==(ev.joystick or true) then speedBlocked[button]=nil else release(game,ev,button) end
            end
            return
          end
        end
      end
      return next(game,ev)
    end
  end
  -- Keep native engine input and the real physical/input alias state intact.
  -- Mask only this update, then restore even if another hook raises.
  local function maskedStep(next,game,dt)
    local input=game.input
    local keys={select=true,a=true,b=true,up=true,down=true,left=true,right=true,start=true}
    local down,pressed=input.isDown,input.wasPressed
    local oldDown,oldPressed=rawget(input,"isDown"),rawget(input,"wasPressed")
    local records={}
    for _,name in ipairs({"state","pressed","aliasHeld"}) do
      local t=input[name]
      if type(t)=="table" then
        local r={target=t,values={}}
        for k in pairs(keys) do r.values[k]=t[k];t[k]=nil end
        records[#records+1]=r
      end
    end
    input.isDown=function(self,k) if keys[k] then return false end;return down(self,k) end
    input.wasPressed=function(self,k) if keys[k] then return false end;return pressed(self,k) end
    local ok,err=pcall(next,game,dt)
    input.isDown=oldDown;input.wasPressed=oldPressed
    for _,r in ipairs(records) do for k in pairs(keys) do r.target[k]=r.values[k] end end
    if not ok then error(err,0) end
  end
  function Field22.selectController(mod,pref)
    local session,previous,restoreMask
    local function process(next,game,dt,mask,nativePhase)
      mask=mask or maskedStep
      local input,ow=game.input,game.overworld
      if type(input)~="table" or type(input.isDown)~="function" then
        session=nil;next(game,dt);return "native"
      end
      local top=game.stack:top()
      local held=input:isDown("select")
      local pad=game.cpRegisteredPadChord
      if pad and (pad.game~=game or pad.save~=game.save or pad.ow~=ow or not ow
        or pad.map~=ow.map or pad.context~=Field22.context(game) or top~=ow) then pad.cancelled=true end
      local soft=input.softResetHeld and input:softResetHeld()
      if not soft then
        soft=held and input:isDown("a") and input:isDown("b") and input:isDown("start")
        for _,key in ipairs({"up","down","left","right"}) do if input:isDown(key) then soft=false end end
      end
      if soft then
        session=nil
        local pad=game.cpRegisteredPadChord
        if pad then pad.cancelled=true;game.cpRegisteredPadChord=nil end
        -- The real engine reads RAW state for the reset; mask ordinary
        -- action predicates so the menu/field cannot steal the chord.
        if nativePhase then mask(next,game,dt) else next(game,dt) end
        return "suppress"
      end
      if not session and held and input:wasPressed("select") and ow and top==ow and game.save and ow.map and ow.player
        and not (ow.player.inputLocked or ow.transitioning or ow.flyAnim or ow.teleportOut
          or ow.engaging or ow.emote or ow.cutAnim or ow.healAnim
          or (ow.runner and ow.runner.isRunning and ow.runner:isRunning()))
        and #(ow.scriptMoves or {})==0 then
        session={game=game,save=game.save,world=ow,map=ow.map,context=Field22.context(game),blocked={}}
        -- A movement key already held before SELECT is not a registration.
        for _,k in ipairs(selectKeys) do
          if input:isDown(k) and not input:wasPressed(k) then session.blocked[k]=true;session.cancelTap=true end
        end
      end
      if game.cpMapShoulderClaimed then
        if session then session.cancelled=true end
        if not held then game.cpMapShoulderClaimed=nil end
        if not session then
          mask(next,game,dt)
          if not held then Field22.finishPadChord(mod,pref,game) end
          return "suppress"
        end
      end
      if not session then next(game,dt);return "native" end
      if session.game~=game or session.save~=game.save or ow~=session.world or not ow
        or ow.map~=session.map or session.context~=Field22.context(game) or top~=ow then session.cancelled=true end
      local count,key=0,nil
      local anyKey=false
      for _,k in ipairs(selectKeys) do
        local down=input:isDown(k) or input:wasPressed(k)
        if not input:isDown(k) then session.blocked[k]=nil end
        if down then
          anyKey=true
          if not session.blocked[k] then count=count+1;key=k end
        end
      end
      if game.cpRegisteredPadChord and (count>0 or anyKey or input:wasPressed("start")) then
        game.cpRegisteredPadChord.cancelled=true
      end
      if held then
        if count>1 or (session.key and key and session.key~=key) then session.cancelled=true
        elseif count==1 then session.key=key end
      elseif count>0 and session.key~=key then session.cancelled=true end
      if not held and not session.key and anyKey then
        -- Resume pre-existing movement as soon as SELECT is released.
        session=nil;next(game,dt);return "suppress"
      end
      if held or anyKey then
        mask(next,game,dt)
        return "suppress"
      end
      local done=session;session=nil
      mask(next,game,dt)
      if Field22.finishPadChord(mod,pref,game) then return "suppress" end
      if done.cancelled or game.stack:top()~=ow or game.save~=done.save or ow.map~=done.map
        or not idle(game,ow) or done.context~=Field22.context(game) then return "suppress" end
      if done.key then
        local ok,err=pcall(invokeRegistered,mod,pref,game,done.key)
        if not ok then mod.log:warn("CP R34 registered item: %s",tostring(err)) end
        return "suppress"
      end
      return done.cancelTap and "suppress" or "tap"
    end
    -- Gen1recomp v0.4.17 calls the input.step HOOK before Input:step
    -- promotes edges, and only then updates the stack. A temporary mask
    -- inside the hook alone would be gone before native movement. Instead,
    -- intercept exactly one real poll, mask the public input predicates for
    -- that logic tick, and restore before the next real poll. Never change
    -- physical state, source ownership, pressQueue or the raw soft-reset.
    local function nativeMask(next,game,dt)
      local input=game.input
      local keys={select=true,a=true,b=true,up=true,down=true,left=true,right=true,start=true}
      local down,pressed=input.isDown,input.wasPressed
      local oldDown,oldPressed=rawget(input,"isDown"),rawget(input,"wasPressed")
      local function maskedDown(self,k) if keys[k] then return false end;return down(self,k) end
      local function maskedPressed(self,k) if keys[k] then return false end;return pressed(self,k) end
      input.isDown=maskedDown;input.wasPressed=maskedPressed
      local function cleanupMask()
        if rawget(input,"isDown")==maskedDown then input.isDown=oldDown end
        if rawget(input,"wasPressed")==maskedPressed then input.wasPressed=oldPressed end
      end
      restoreMask=cleanupMask
      -- Also self-clean even if Exploration is disabled before the following
      -- hook. The one-shot poll restores the original methods automatically.
      local poll,rawPoll=input.step,rawget(input,"step")
      local cleanup
      cleanup=function(self,...)
        if rawget(self,"step")==cleanup then self.step=rawPoll end
        cleanupMask()
        return poll(self,...)
      end
      input.step=cleanup
      return next(game,dt)
    end
    return function(next,game,dt)
      local input=game.input
      -- Earlier engines and external fixtures without a native poll API keep
      -- the original synchronous hook path.
      if type(input)~="table" or type(input.step)~="function" or type(input.pressQueue)~="table" then
        if restoreMask then restoreMask();restoreMask=nil end
        previous=nil
        return process(next,game,dt,maskedStep)
      end
      local result=previous and previous.mode or "native"
      if previous and (previous.game~=game or previous.input~=input or previous.save~=game.save) then
        result="suppress";session=nil
      elseif result=="tap" and (game.stack:top()~=game.overworld or game.overworld~=previous.world
        or not game.overworld or game.overworld.map~=previous.map) then result="suppress" end
      local original=input.step;local raw=rawget(input,"step")
      local wrapper
      wrapper=function(self,...)
        if rawget(self,"step")==wrapper then self.step=raw end
        if restoreMask then restoreMask();restoreMask=nil end
        original(self,...)
        local mode=process(function()end,game,dt,nativeMask,true)
        previous={mode=mode,game=game,input=self,save=game.save,world=game.overworld,map=game.overworld and game.overworld.map}
      end
      input.step=wrapper
      next(game,dt)
      return result
    end
  end
  local function face(game,ow)
    if not idle(game,ow) or game.stack:top()~=ow or type(ow.player.facingCell)~="function" then return end
    local p=ow.player;local x,y=p:facingCell()
    if type(x)~="number" or type(y)~="number" then return end
    return x,y
  end
  local function cutObstacle(ow,x,y)
    local map=ow.map
    if not (map and type(map.inBounds)=="function" and map:inBounds(x,y)
      and type(map.cellTile)=="function" and type(map.isWalkableCell)=="function"
      and not map:isWalkableCell(x,y)) then return false end
    local tile,ts=map:cellTile(x,y),map.def and map.def.tileset
    -- Gen 1 cuttable trees and Gym plants; never prompt for ordinary grass.
    return (ts=="OVERWORLD" and tile==0x3d) or (ts=="GYM" and tile==0x50)
  end
  local function valid(mod,game,ow,id,x,y,target)
    local fx,fy=face(game,ow)
    if fx~=x or fy~=y then return false end
    if id=="surf" then
      if ow.player.surfing or type(ow.useSurfFieldMove)~="function" or ow:useSurfFieldMove()~="ok" then return false end
    elseif id=="cut" then
      if not cutObstacle(ow,x,y) or type(ow.useCutFieldMove)~="function" or ow:useCutFieldMove()~="ok" then return false end
    elseif id=="strength" then
      if not (target and not target.moving and not ow.strengthActive
        and type(ow.pushableAtCell)=="function" and ow:pushableAtCell(x,y)==target
        and type(ow.npcAtCell)=="function" and ow:npcAtCell(x,y)==target) then return false end
    else return false end
    return actions(mod)[id]~=nil
  end
  -- Field moves without occupying a move slot. Native learned moves retain
  -- priority; alternative eligibility requires a carried HM, badge and
  -- actual species compatibility (never grants the move to the mon).
  local hmOrder={"FLY","FLASH","CUT","SURF","STRENGTH"}
  local hmItems={CUT={"HM_CUT","HM01","CASCADEBADGE"},FLY={"HM_FLY","HM02","THUNDERBADGE"},
    SURF={"HM_SURF","HM03","SOULBADGE"},STRENGTH={"HM_STRENGTH","HM04","RAINBOWBADGE"},
    FLASH={"HM_FLASH","HM05","BOULDERBADGE"}}
  function Field22.hmAcquired(save,data,move)
    local row=hmItems[move];if not row or not save or not data then return false end
    local function ownsHM(id)
      local n=save.inventory and save.inventory[id];local p=save.pcItems and save.pcItems[id]
      return n==true or (type(n)=="number" and n>0) or p==true or (type(p)=="number" and p>0)
    end
    if ownsHM(row[1]) or ownsHM(row[2]) then return true end
    for id,item in pairs(data.items or {}) do
      local m=type(item)=="table" and item.machine
      if type(m)=="table" and m.kind=="HM" and m.move==move and ownsHM(id) then return true end
    end
    return false
  end
  function Field22.hmUser(save,data,move,onlyMon)
    local row=hmItems[move];if not row or not save or not data then return end
    local gate=data.constants and data.constants.hmBadges and data.constants.hmBadges[move]
    local badge=type(gate)=="table" and gate.badge or row[3]
    local n=save.inventory and save.inventory[badge]
    if not (n==true or (type(n)=="number" and n>0)) then return end
    if not Field22.hmAcquired(save,data,move) then return end
    for _,mon in ipairs(save.party or {}) do if not onlyMon or onlyMon==mon then
      local def=data.pokemon and data.pokemon[mon.species]
      for _,m in ipairs(def and def.tmhm or {}) do
        local id=type(m)=="table" and (m.move or m.id) or m
        if id==move then return mon end
      end
    end end
  end
  -- One permanent record per outdoor tree block. Only record after the
  -- engine's actual cut changes its block and starts the tree animation.
  -- Refuse stale/mismatched blocks and never preserve cut grass/Gym plants.
  function Field22.worldFeatures(mod,pref)
    local game,lastMap,lastSave
    local wrapped=setmetatable({},{__mode="k"})
    local cardWrapped=setmetatable({},{__mode="k"})
    local ledgerKey="permanentCutTreesV1"
    local function swapAfter(g,before)
      local field=g and g.data and g.data.field
      for _,r in ipairs(field and field.cutTreeSwaps or {}) do
        if r.before==before and type(r.after)=="number" and r.after~=before then return r.after end
      end
    end
    local function readLedger()
      local ok,t=pcall(function()return mod.save:get(ledgerKey,{})end)
      if ok and type(t)=="table" then return t end
      return {}
    end
    local function apply(g,ow)
      local map=ow and ow.map
      if not (g and g.save and map and map.def and map.def.tileset=="OVERWORLD"
        and pref(g,"permanent_cut") and type(map.blockAt)=="function" and type(map.setBlock)=="function"
        and type(map.cellTile)=="function" and type(map.inBounds)=="function") then return end
      local rows=readLedger()[map.id];if type(rows)~="table" then return end
      local changed=false
      for _,r in pairs(rows) do
        if type(r)=="table" and type(r.x)=="number" and type(r.y)=="number"
          and r.x%1==0 and r.y%1==0 and type(r.before)=="number" and type(r.after)=="number"
          and swapAfter(g,r.before)==r.after and map:inBounds(r.x,r.y)
          and map:cellTile(r.x,r.y)==0x3d then
          local bx,by=math.floor(r.x/2),math.floor(r.y/2)
          if map:blockAt(bx,by)==r.before then
            map:setBlock(bx,by,r.after)
            -- Let native reload/reset restore the original block before
            -- reapplying our ledger, or when the setting is disabled.
            ow.cutBlocks=ow.cutBlocks or {};ow.cutBlocks[map.id]=ow.cutBlocks[map.id] or {}
            table.insert(ow.cutBlocks[map.id],{bx=bx,by=by,block=r.before})
            changed=true
          end
        end
      end
      if changed and map.renderer and map.renderer.rebuild then map.renderer:rebuild() end
    end
    local function attach(g)
      game=g
      local ow=g and g.overworld
      if not ow or not g.save then return end
      if not wrapped[ow] and type(ow.startCutTreeAnim)=="function" then
        wrapped[ow]=true
        local original=ow.startCutTreeAnim
        ow.startCutTreeAnim=function(self,x,y,...)
          local map=self.map
          local res=original(self,x,y,...)
          if game~=g or self~=g.overworld or not g.save or not pref(g,"permanent_cut")
            or not map or map~=self.map or not map.def or map.def.tileset~="OVERWORLD"
            or type(x)~="number" or type(y)~="number" or not map:inBounds(x,y) then return res end
          local rows=self.cutBlocks and self.cutBlocks[map.id]
          local record=type(rows)=="table" and rows[#rows]
          local bx,by=math.floor(x/2),math.floor(y/2)
          local after=record and swapAfter(g,record.block)
          if not record or record.bx~=bx or record.by~=by or not after
            or map:blockAt(bx,by)~=after then return res end
          local ledger=readLedger()
          ledger[map.id]=type(ledger[map.id])=="table" and ledger[map.id] or {}
          ledger[map.id][bx..":"..by]={x=x,y=y,before=record.block,after=after}
          local ok,err=pcall(function()mod.save:set(ledgerKey,ledger)end)
          if not ok then mod.log:warn("CP permanent tree save: %s",tostring(err)) end
          return res
        end
      end
      if lastMap~=ow.map or lastSave~=g.save then
        lastMap,lastSave=ow.map,g.save;apply(g,ow)
      end
    end
    mod.events:on("game.ready",function(ev) if ev and ev.game then attach(ev.game) end end)
    mod.events:on("map.entered",function(ev)
      local ow=game and game.overworld
      if ow and ev and ow.map==ev.map then apply(game,ow);lastMap,lastSave=ow.map,game.save
      else lastMap=nil end
    end)
    mod.events:on("save.loaded",function()lastMap,lastSave=nil,nil end)
    mod.events:on("save.created",function()lastMap,lastSave=nil,nil end)
    mod.hooks:wrap("input.step",function(next,g,dt)attach(g);return next(g,dt)end)
    mod.hooks:wrap("fieldmove.eligibility",function(next,move,ctx)
      local known=next(move,ctx);if known then return known end
      if game and ctx and game.save==ctx.save then
        if escapeIds[move] then return Field22.escapeUser(game,pref,move) end
        if pref(game,"hm_without_teaching") then return Field22.hmUser(ctx.save,ctx.data,move) end
      end
    end)
    mod.hooks:wrap("ui.party.submenu",function(next,g,rows,mon,ctx)
      local items=next(g,rows,mon,ctx)
      if type(items)~="table" or not ctx or not ctx.overworld or ctx.battle or not g.save
        or not pref(g,"hm_without_teaching") then return items end
      local seen={};for _,r in ipairs(items) do
        if r.action then seen[r.action]=true end
        if type(r.move)=="string" then seen[r.move:lower()]=true end
      end
      if not (seen.stats and seen.switch and seen.cancel) then return items end
      local extra={}
      for _,move in ipairs(hmOrder) do
        if #items+#extra>=8 then break end
        if not seen[move:lower()] and Field22.hmUser(g.save,g.data,move,mon) then
          -- The native PartyMenu maps the move field to its real action.
          extra[#extra+1]={move=move}
        end
      end
      if #extra==0 then return items end
      local out={};for _,r in ipairs(extra) do out[#out+1]=r end
      for _,r in ipairs(items) do out[#out+1]=r end
      return out
    end)
    mod.hooks:wrap("ui.party.submenu",function(next,g,rows,mon,ctx)
      local items=next(g,rows,mon,ctx)
      if type(items)~="table" or not ctx or ctx.battle or not ctx.overworld or not g.save or not mon then return items end
      local seen={};for _,row in ipairs(items) do if row.action then seen[row.action]=true end end
      if not (seen.stats and seen.switch and seen.cancel) then return items end
      local out={}
      for _,row in ipairs(items) do
        if not escapeIds[row.move] then out[#out+1]=row end
      end
      for _,move in ipairs({"TELEPORT","DIG"}) do
        if #out<8 and Field22.escapeAllowed(g,move) and Field22.escapeUser(g,pref,move,mon) then
          local actualMove=move
          table.insert(out,1,{label=actualMove,move=actualMove,onSelect=function(member,actual)
            actual=actual or g
            if actual~=g or member~=mon then return end
            Field22.useEscape(actual,pref,actualMove,member,actual.stack:top())
          end})
        end
      end
      return out
    end)
    -- Add only a text line on the existing native Trainer Card; native
    -- position and all artwork remain untouched.
    mod.events:on("screen.pushed",function(ev)
      local st=ev and ev.state
      if not st or st.screenId~="TrainerCard" or cardWrapped[st] or type(st.draw)~="function" then return end
      cardWrapped[st]=true
      local original=st.draw
      st.draw=function(self,...)
        original(self,...)
        local g=self.game;local save=g and g.save
        if not save or not (love and love.graphics) then return end
        local ok,Font=pcall(require,"src.render.Font")
        if not ok or type(Font.draw)~="function" then return end
        local graphics=love.graphics
        graphics.push("all");graphics.setColor(0,0,0,1)
        Font.draw("COINS/"..math.max(0,math.floor(tonumber(save.coins) or 0)),16,40)
        local owned,seen=0,0;local dex=save.pokedex or {}
        for _,v in pairs(dex.owned or {}) do if v==true or v==1 then owned=owned+1 end end
        for _,v in pairs(dex.seen or {}) do if v==true or v==1 then seen=seen+1 end end
        Font.draw(string.format("DEX %03d/%03d",owned,math.max(seen,owned)),16,24)
        graphics.pop()
      end
    end)
  end
  function Field22.install(mod,pref)
    Field22.worldFeatures(mod,pref)
    mod.hooks:wrap("render.hud",function(next,game,vp) next(game,vp);Field22.drawActionPanel(game,vp,pref) end)
    local rawController=Field22.rawController(mod,pref)
    mod.hooks:wrap("input.gamepad",rawController)
    local rawAttached=setmetatable({}, {__mode="k"})
    local function attachRaw(g)
      if not g or rawAttached[g] or not g.joystickpressed or not g.joystickreleased then return end
      local ok,Pad=pcall(require,"src.core.GamepadMap")
      if not ok or type(Pad.mapRawToGamepadButton)~="function" then return end
      rawAttached[g]=true
      for _,edge in ipairs({{"joystickpressed","pressed"},{"joystickreleased","released"}}) do
        local name,phase=edge[1],edge[2];local original=g[name]
        g[name]=function(self,joystick,index,...)
          if not joystick or (joystick.isGamepad and joystick:isGamepad()) or (Pad.isAccelerometer and Pad.isAccelerometer(joystick)) then return original(self,joystick,index,...) end
          local button=Pad.mapRawToGamepadButton(index)
          if button~="triggerleft" and button~="triggerright" and button~="leftshoulder" and button~="rightshoulder" and button~="leftstick" and button~="rightstick" and button~="x" and button~="y" then return original(self,joystick,index,...) end
          local fallback=false;local rawSpeed=self.input and self.input.joyAction and self.input:joyAction(index)
          rawController(function()fallback=true end,self,{phase=phase,joystick=joystick,button=button,rawSpeed=rawSpeed})
          if fallback then return original(self,joystick,index,...) end
        end
      end
    end
    mod.events:on("game.ready",function(ev)attachRaw(ev and ev.game)end)
    mod.hooks:wrap("input.step",function(next,g,dt)attachRaw(g);return next(g,dt)end)
    local currentGame
    local prompts={surf="Use SURF to cross?",cut="Use CUT here?",strength="A movable boulder.\nUse STRENGTH?"}
    local function offer(game,ow,id,x,y,target)
      if not pref(game,"shortcut_hm") or not valid(mod,game,ow,id,x,y,target) then return false end
      local saved,player,map=game.save,ow.player,ow.map
      local px,py,facing=player.cellX,player.cellY,player.facing
      local ok,box=pcall(function()
        local TextBox=require("src.render.TextBox")
        return TextBox.new(game,prompts[id],nil,{choice=function(yes)
          if not yes or currentGame~=game or game.save~=saved or game.overworld~=ow
            or ow.map~=map or ow.player~=player or player.cellX~=px or player.cellY~=py
            or player.facing~=facing or not pref(game,"shortcut_hm") then return end
          if not valid(mod,game,ow,id,x,y,target) then return end
          -- Real game performs HM effects, animation, music, and progression;
          -- don't write blocks, Surf flags, badges or boulder state ourselves.
          local called,success=pcall(function() return mod.world:useFieldAction(id) end)
          if not called or not success then mod.log:warn("CP R22 field action unavailable: %s",id) end
        end})
      end)
      if not ok or not box then return false end
      game.stack:push(box)
      return true
    end
    mod.hooks:wrap("input.step",function(next,game,dt)
      currentGame=game
      return next(game,dt)
    end)
    -- Boulders are NPC objects, not terrain. Intercept ONLY the exact
    -- native pushable object before dialogue; all other NPCs fall through.
    mod.hooks:wrap("world.talk",function(next,ow,target)
      local game=currentGame
      if game and game.overworld==ow and target and not target.moving
        and not ow.strengthActive and type(ow.pushableAtCell)=="function" then
        local x,y=face(game,ow)
        if x and ow:pushableAtCell(x,y)==target and offer(game,ow,"strength",x,y,target) then return end
      end
      return next(ow,target)
    end)
    -- Only after native NPC/sign/hidden-item/door/bookshelf/map scripts have
    -- declined the A press. No input polling to guess terrain interactions.
    mod.events:on("world.interacted",function(ev)
      local game=currentGame;local ow=game and game.overworld
      if not (ow and ow.map and ev and ev.kind=="none" and ev.mapId==ow.map.id) then return end
      local x,y=face(game,ow)
      if not x or x~=ev.x or y~=ev.y then return end
      if cutObstacle(ow,x,y) then
        offer(game,ow,"cut",x,y)
      elseif not ow.player.surfing then
        offer(game,ow,"surf",x,y)
      end
    end)
  end
end

local function navigation(mod)
  local mode = 0
  local loadedSave, overview, cachedMap, renderError
  local settings, openSettings, custom = nil, nil, {}
  local previewLocal=false
  local migrateProfiles
  local explored, trails, waypoints = {}, {}, {}
  local lastTrailMap, lastDiscovery, fieldActions, fieldTick
  local function loadPreference(game)
    if loadedSave ~= game.save then
      loadedSave = game.save
      previewLocal=false
      explored=mod.save:get("explored94",{}); if type(explored)~="table" then explored={} end; trails={}; lastTrailMap=nil; lastDiscovery=nil; fieldActions={}; fieldTick=0
      waypoints=mod.save:get("waypointsR5",{}); if type(waypoints)~="table" then waypoints={} end
      mode = mod.save:get("mapMode", mod.save:get("minimap", true) and 3 or 0)
      if type(mode) ~= "number" or mode < 0 or mode > 3 or mode % 1 ~= 0 then mode = 0 end
      overview, cachedMap = nil, nil
      custom = mod.save:get("navigationSettings", {})
      if type(custom) ~= "table" then custom = {} end
      game.cpEditionBridgeV1=game.cpEditionBridgeV1 or {};game.cpEditionBridgeV1.language=custom.cp_language=="en" and "en" or "pt";cpPortuguese=game.cpEditionBridgeV1.language=="pt"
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
      if cpViola and not custom.cpViolaSeeded then
        custom.cpViolaSeeded=true;custom.circle_map=false;custom.world_attach=0;custom.radar_hud=false;custom.start_radar_hud=true
        custom.radar_size=50;custom.radar_corner=4;custom.radar_alpha=85;custom.world_size=15;custom.world_alpha=75;custom.world_corner=2
        custom.start_preview_mode=1;custom.start_preview=true;custom.start_map_first=true;custom.start_circle_map=false
        custom.profiles=custom.profiles or {};custom.profiles.classic=custom.profiles.classic or {}
        local t=custom.profiles.classic
        for k,v in pairs({local_size=25,local_alpha=85,local_corner=3,center_player=true,local_corners=true,local_corner_radius=12,local_round=true,local_arc=false,local_lower=false,show_items=false,hidden_item_count=false,show_trade_markers=false,show_gift_markers=false,fog=true,fog_radius=3,fog_alpha=90,fog_complete=false,local_trail_color=5,local_trail_length=30,local_trail_size=80,local_trail_alpha=55}) do t[k]=v end
        mode=1;mod.save:set("navigationSettings",custom);mod.save:set("mapMode",mode)
      end
    end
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
    if not hasTownMap(game) then return next(game,items) end
    -- Record acquisition in the campaign save before freeing the bag slot.
    local save=game.save
    local flags=save.flags
    if type(flags)=="table" then
      flags.CLASSIC_PLUS_TOWN_MAP_RECEIVED=true
      if dexUnlocked[save] and not flags.CLASSIC_PLUS_DEXNAV_INITIALIZED then
        custom.dexnav_enabled=true
        if custom.start_preview_mode==nil or custom.start_preview_mode==0 then custom.start_preview_mode=2 end
        custom.start_preview=true; custom.start_map_first=custom.start_preview_mode==1
        if custom.radar_hud==nil then custom.radar_hud=true end
        if custom.start_radar_hud==nil then custom.start_radar_hud=true end
        mod.save:set("navigationSettings",custom)
        flags.CLASSIC_PLUS_DEXNAV_INITIALIZED=true
      end
    end
    if custom.dexnav_enabled~=false and dexUnlocked[game.save] and dexOpen then
      for i,row in ipairs(items) do
        if normLabel(row.label)=="POKEDEX" and type(row.onSelect)=="function" then
          local original=row.onSelect
          local replacement={}; for k,v in pairs(row) do replacement[k]=v end
          replacement.label="DEXNAV"
          replacement.onSelect=function(...) local args={...}; dexOpen(game,function() original((table.unpack or unpack)(args)) end) end
          items[i]=replacement
          break
        end
      end
    end
    -- Do not add Town Map or PokeRadar rows to START. Both remain in DexNav.
    return next(game, items)
  end)
  mod.hooks:wrap("save.write", function(next, game)
    mod.save:set("explored94",explored)
    mod.save:set("waypointsR5",waypoints)
    return next(game)
  end)
  mod.hooks:wrap("input.step", function(next, game, dt)
    local before=game.stack:top()
    next(game, dt)
    local previewTop=game.stack:top()
    if before==game.overworld and previewTop~=before then previewLocal=false end
    if previewTop and previewTop.startCloses and previewTop.items then
      loadPreference(game)
      if hasTownMap(game) and dexUnlocked[game.save] and custom.start_preview then
        if game.input:wasPressed("left") or game.input:wasPressed("right") then
          previewLocal=not previewLocal
        end
      end
    end
  end)
  mod.events:on("map.entered", function() overview, cachedMap = nil, nil end)
  local defaults = { zoom_indoor=12, zoom_mode=1, zoom_tiles=24, local_size=40, local_alpha=90, local_x=5, local_y=5,
    world_size=20, world_alpha=90, world_x=95, world_y=5 }
  local toggles = {start_map_first=false,dexnav_enabled=true,start_preview=false,show_rival=true,show_event_npcs=true,show_gift_markers=true,show_trade_markers=true,show_tall_grass=true,fixed_map_size=true,center_player=true, circle_map=true, world_icons=true, important_doors=true, trail=true, fog=true, exits=true, player_direction=true, exploration_progress=true,show_boulders=true, show_cut=true, show_holes=true, show_stairs=true, show_elevators=true,stack_maps=false, swap=false, markers=true, detail=true, show_npcs=true, show_trainers=true, show_defeated=true, show_items=true, show_player=true, show_world_player=true, show_names=true, auto_palette=true, world_color=true, show_centers=true, show_marts=true, show_gyms=true, show_other_warps=true}
  local schema = {}
  for _, prefix in ipairs({"local", "world"}) do
    for _, spec in ipairs({{"size",15,60,5},{"alpha",20,100,5},{"x",0,100,5},{"y",0,100,5}}) do
      local key = prefix .. "_" .. spec[1]
      schema[#schema+1] = {key=key,type="number",label=prefix:upper().." "..spec[1]:upper(),default=defaults[key],min=spec[2],max=key=="local_size" and 65 or spec[3],step=spec[4]}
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
  extraPages.fieldshortcuts={}
  addToggle(extraPages.fieldshortcuts,"A: FIELD HMs","shortcut_hm",true)
  addToggle(extraPages.fieldshortcuts,"HMs WITHOUT TEACHING","hm_without_teaching",true)
  addNumber(extraPages.fieldshortcuts,"DIG MODE","field_dig_mode",1,0,2,1)
  addNumber(extraPages.fieldshortcuts,"TELEPORT MODE","field_teleport_mode",1,0,2,1)
  addToggle(extraPages.fieldshortcuts,"PERMANENT CUT TREES","permanent_cut",true)
  extraPages.fieldshortcuts[#extraPages.fieldshortcuts+1]={"REGISTERED SHORTCUTS","registereditems"}
  extraPages.registereditems={}
  local function registeredLabel(key)
    local modifier=key:match("^select_(l[123])$") or key:match("^select_(r[123])$") or key:match("^select_([xy])$")
    if modifier then return "SELECT + "..modifier:upper() end
    if key=="x" or key=="y" or key=="l1" or key=="r1" or key=="l2" or key=="r2" or key=="l3" or key=="r3" then return key:upper().." (PAD)" end
    return "SELECT + "..key:upper()
  end
  for _,context in ipairs({"cave","surf","forest","dungeon","wildbattle","trainerbattle"}) do
    local page="reg_"..context
    extraPages.registereditems[#extraPages.registereditems+1]={context=="wildbattle" and "WILD BATTLE" or context=="trainerbattle" and "TRAINER BATTLE" or context:upper(),page}
    extraPages[page]={}
    local fight=context=="wildbattle" or context=="trainerbattle"
    for _,key in ipairs(fight and {"up","down","left","right"} or {"up","down","left","right","a","b","start","select_l1","select_r1","select_l2","select_r2","select_l3","select_r3","select_x","select_y","x","y","l1","r1","l2","r2","l3","r3"}) do
      local label=fight and key:upper().." (START MENU)" or registeredLabel(key)
      extraPages[page][#extraPages[page]+1]={label,"registered_"..context.."_"..key}
    end
  end
  extraPages.registereditems[#extraPages.registereditems+1]={"OVERWORLD (DEFAULT)","reg_overworld"}
  extraPages.reg_overworld={}
  for _,key in ipairs({"up","down","left","right","a","b","start","select_l1","select_r1","select_l2","select_r2","select_l3","select_r3","select_x","select_y"}) do
    -- string values in private navigation save, not integer global options.
    extraPages.reg_overworld[#extraPages.reg_overworld+1]={registeredLabel(key),"registered_"..key}
  end
  for _,key in ipairs({"x","y","l1","r1","l2","r2","l3","r3"}) do
    extraPages.reg_overworld[#extraPages.reg_overworld+1]={key:upper().." (PAD)","registered_"..key}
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
  addNumber(extraPages.radarpage,"SIZE","radar_size",50,15,60,5)
  addNumber(extraPages.radarpage,"OPACITY","radar_alpha",80,10,100,5)
  addNumber(extraPages.radarpage,"POSITION X","radar_x",4,0,100,1)
  addNumber(extraPages.radarpage,"POSITION Y","radar_y",100,0,100,1)
  addNumber(extraPages.radarpage,"PRESET POSITION","radar_corner",3,0,4,1)
  addToggle(extraPages.radarpage,"ROUNDED CORNERS","radar_round",true)
  addToggle(extraPages.radarpage,"LAYOUT","radar_horizontal",true)
  addToggle(extraPages.radarpage,"NO SPOILERS","radar_secret",true)
  for _,k in ipairs({"grass","cave","indoor","water","old_rod","good_rod","super_rod","special","trade","gift"}) do
    addToggle(extraPages.radarpage,k=="water" and "WATER / SURF" or k:upper():gsub("_"," "),"radar_show_"..k,true)
  end
  extraPages.radarpage[#extraPages.radarpage+1]={"CATEGORY ORDER","radarorder"}
  extraPages.radarorder={}
  for _,k in ipairs({"grass","cave","indoor","water","old_rod","good_rod","super_rod","special","trade","gift"}) do
    extraPages.radarorder[#extraPages.radarorder+1]={k=="water" and "SURF" or k:upper():gsub("_"," "),"radar_rank_"..k,1,10,1}
    defaults["radar_rank_"..k]=#extraPages.radarorder
    schema[#schema+1]={key="radar_rank_"..k,type="number",label="RADAR ORDER "..k,default=#extraPages.radarorder,min=1,max=10,step=1}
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
        defaults[newKey]=key=="radar_size" and 40 or defaults[key]
        schema[#schema+1]={key=newKey,type="number",label="START "..row[1],default=defaults[newKey],min=newRow[3],max=newRow[4],step=newRow[5]}
      end
    end
  end
  addToggle(extraPages.radarpage,"ENCOUNTER SEARCH","search_enabled",true)
  addToggle(extraPages.radarpage,"AUTO SIZE","radar_auto_size",false)
  addToggle(extraPages.startradarconfig,"AUTO SIZE","start_radar_auto_size",false)
  extraPages.startradarconfig[#extraPages.startradarconfig+1]={"CATEGORY ORDER","startradarorder"}
  extraPages.startradarorder={}
  for _,row in ipairs(extraPages.radarorder) do
    local k="start_"..row[2]
    defaults[k]=defaults[row[2]]
    schema[#schema+1]={key=k,type="number",label="START "..row[1],default=defaults[k],min=1,max=10,step=1}
    extraPages.startradarorder[#extraPages.startradarorder+1]={row[1],k,1,10,1}
  end
  -- SURF uses the existing water encounter pool; never duplicate its toggle.
  addToggle({ },"AUTO SIZE LOCAL","local_auto_size",false)
  addToggle({ },"AUTO SIZE START LOCAL","start_local_auto_size",false)
  addToggle({},"MAP SIZE","local_size_auto",true)
  addToggle({},"START MAP SIZE","start_local_size_auto",true)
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
    localmap={"local_corners","local_corner_radius","local_round","local_match_label_corners","local_arc","local_arc_external","local_arc_full","local_arc_round","local_arc_length","local_arc_gap","local_arc_thickness","local_font","local_label_width","local_text_alpha","local_bg_alpha","local_label_on","local_lower","hidden_item_count","auto_palette","detail","trail","fog","fog_alpha","fog_radius","fog_complete","fog_threshold","show_npcs","show_rival","show_event_npcs","show_gift_markers","show_trade_markers","show_tall_grass","show_trainers","show_defeated","show_items","show_player","show_names","markers","exits","player_direction","exploration_progress","show_boulders","show_cut","show_holes","show_stairs","show_elevators","show_centers","show_marts","show_gyms","important_doors","show_other_warps"}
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
  addToggle({},"WORLD LOCATION NAMES","world_map_names",true)
  addToggle({},"START WORLD LOCATION NAMES","start_world_map_names",true)
  addNumber({},"WORLD ARTWORK","world_art_style",1,0,1,1)
  addNumber({},"START WORLD ARTWORK","start_world_art_style",0,0,1,1)
  addNumber({},"START WORLD ZOOM","start_world_zoom",100,60,200,10)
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
    addNumber({},"NAME STYLE",p.."_name_style",p=="start_world" and 1 or 0,0,2,1)
    addNumber({},"NAME SCALE",p.."_name_scale",100,50,150,10)
    addNumber({},"NAME OPACITY",p.."_name_alpha",90,0,100,5)
    addToggle({},"CITY / TOWN NAMES",p.."_name_cities",true)
    addToggle({},"ROUTE NAMES",p.."_name_routes",true)
    addToggle({},"SPECIAL PLACE NAMES",p.."_name_places",true)
    addToggle({},"CURRENT LOCATION ONLY",p.."_name_current",false)
    addToggle({},"SHORT ROUTES",p.."_name_short_routes",true)
    addToggle({},"SHORT CITY / TOWN NAMES",p.."_name_short_places",p=="start_world")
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
  addNumber({},"MAP SAFE MARGIN","start_map_margin",5,5,10,1)
  addNumber({},"MENU SIZE","menu_layout",0,0,2,1)
  addToggle({},"LINK ALL BORDERS","link_borders",true)
  addNumber({},"GLOBAL BORDER OPACITY","border_alpha",90,0,100,5)
  addNumber({},"GLOBAL BORDER SIZE","border_size",90,50,160,5)
  addToggle(extraPages.radarpage,"AUTO BESIDE MAP","radar_attach_local",true)
  for _,p in ipairs({"local","world","start_local","start_world"}) do
    addNumber({},"SCREEN MARGIN",p.."_margin",5,5,10,1)
  end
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
    addToggle({},"LEGACY TRAIL CONNECT",p.."_trail_connect",false)
    addNumber(nav,"TRAIL STYLE",p.."_trail_style",0,0,1,1)
    addNumber(nav,"TRAIL COLOR",p.."_trail_color",4,0,5,1)
    addNumber(nav,"TRAIL OUTLINE OPACITY",p.."_trail_outline_alpha",70,0,100,5)
    addNumber(nav,"TRAIL OUTLINE WIDTH",p.."_trail_outline_width",15,0,100,5)
    addNumber(nav,"TRAIL OUTLINE GAP",p.."_trail_gap",1,0,8,1)
    addToggle(nav,"RIVAL TRAIL",p.."_rival_trail",true)
    addToggle(nav,"DRAGON GRID",p.."_grid",false)
    addNumber(nav,"GRID SPACING (TILES)",p.."_grid_size",2,1,8,1)
    addNumber(nav,"GRID OPACITY",p.."_grid_alpha",38,0,100,5)
    addToggle({},"ITEMFINDER MODE",p.."_itemfinder",false)
    addNumber(nav,"ITEMFINDER VIEW",p.."_itemfinder_view",0,0,2,1)
    addToggle(nav,"BAG ITEMFINDER TOGGLE",p.."_itemfinder_bag",true)
    addToggle({},"FIRST 6 BAG SLOTS AUTO",p.."_itemfinder_first",false)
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
    addNumber(rows,"SCREEN MARGIN",p.."_margin",radarMarginDefault,5,10,1)
    addNumber(rows,"BIOME GAP",p.."_group_gap",25,0,100,5)
  end
  -- A schema key is registered only once. Boolean defaults must not live in numeric defaults.
  local unique,clean={},{}
  for i=#schema,1,-1 do local e=schema[i]; if not unique[e.key] then unique[e.key]=true; table.insert(clean,1,e) end end
  schema=clean
  for k in pairs(toggles) do defaults[k]=nil end
  for _,e in ipairs(schema) do
    local k=e.key:gsub("^start_","")
    if (k:match("^local_") or k:match("^world_")) and
        (borderControl(k)=="border_alpha" or k:match("_text_alpha$") or k:match("_name_alpha$") or k:match("_name_contrast$") or k=="local_alpha" or k=="world_alpha")
        or k=="radar_alpha" or k=="arrow_alpha" then
      e.default=90;defaults[e.key]=90
    elseif k=="local_arc_thickness" then e.default=60;defaults[e.key]=60 end
  end
  schema[#schema+1]={key="new_player_style",label="NEW GAME AVATAR",type="choice",default="male",choices={{"MALE","male"},{"FEMALE","female"}}}
  schema[#schema+1]={key="new_player_name",label="NEW GAME NAME SUGGESTION",type="choice",default="keep",choices={{"NATIVE","keep"},{"OHGRIMM","OHGRIMM"},{"RED","RED"},{"ASH","ASH"},{"VIOLA","VIOLA"},{"GREEN","GREEN"},{"LUNA","LUNA"},{"IRIS","IRIS"}}}
  addToggle({}, "L2 / R2 MAP ZOOM","trigger_zoom",true)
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
      custom.profiles={classic={center_player=false,zoom_mode=1},dragon={center_player=true,zoom_mode=1,local_arc=true,local_arc_external=true,local_arc_full=true,local_arc_thickness=60}}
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
    if previewScope and k~="search_enabled" and not k:match("^start_") then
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
    if k:match("^registered_") then return custom[k] or "" end
    local shared=borderControl(k)
    if shared then
      local enabled=custom.link_borders
      if enabled==nil then enabled=mod.options:get("link_borders");if enabled==nil then enabled=true end end
      if enabled then
        local v=custom[shared]
        if v==nil then v=mod.options:get(shared) end
        v=v~=nil and v or defaults[shared]
        if shared=="border_size" and k:match("_arc_thickness$") then
          return math.max(10,math.floor((tonumber(v) or 90)*2/30+.5)*10)
        end
        return v
      end
    end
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
        if detail==nil then detail=tonumber((mod.options:get(p.."_name_detail"))) end
        if custom[p.."_name_routes"]==nil then custom[p.."_name_routes"]=detail==nil or detail~=0 end
        if custom[p.."_name_current"]==nil then custom[p.."_name_current"]=detail==2 end
      end
      custom.previewFix2R7=true; mod.save:set("navigationSettings",custom)
    end
    if not custom.previewFix2R10 then
      local function oldAuto(pr,fixed,auto)
        if pr[auto]~=nil and pr[auto]==true then return true end
        if pr[fixed]~=nil then return pr[fixed]==false end
        return true
      end
      startProfile()
      for name,pr in pairs(custom.profiles) do if type(pr)=="table" and pr.local_size_auto==nil then pr.local_size_auto=name=="dragon" or oldAuto(pr,"fixed_map_size","local_auto_size") end end
      for name,pr in pairs(custom.startStyleProfiles) do if type(pr)=="table" then
        if pr.start_local_size_auto==nil then pr.start_local_size_auto=oldAuto(pr,"start_local_fixed_size","start_local_auto_size") end
        if name=="classic" then pr.start_local_label_on=true; pr.start_local_lower_label=true end
      end end
      custom.radar_auto_size=true
      custom.previewFix2R10=true; mod.save:set("navigationSettings",custom)
    end
    if not custom.previewFix2R16 then
      startProfile()
      local function refresh(pr,prefix)
        for _,key in ipairs({"hud_profile","local_follow_game_zoom","world_follow_game_zoom","radar_follow_game_zoom"}) do pr[prefix..key]=nil end
        local k=prefix.."local_trail_color";if pr[k]==nil or pr[k]==0 then pr[k]=4 end
        k=prefix.."local_trail_outline_width";if pr[k]==nil or pr[k]==25 then pr[k]=15 end
        for key,v in pairs(pr) do
          local spec=limits[key]
          if spec and defaults[key]==90 and (v==80 or v==85 or v==100 or v==78) and (borderControl(key) or key:match("_text_alpha$") or key:match("_name_alpha$") or key:match("_name_contrast$") or key:match("local_alpha$") or key:match("world_alpha$") or key:match("radar_alpha$")) then pr[key]=90 end
        end
      end
      refresh(custom,"");refresh(custom,"start_")
      for _,pr in pairs(custom.profiles) do refresh(pr,"") end
      for _,pr in pairs(custom.startStyleProfiles) do refresh(pr,"start_") end
      custom.profiles.dragon.local_arc_external=true
      custom.profiles.dragon.local_arc=true
      for _,k in ipairs({"hud_profile","start_hud_profile","local_follow_game_zoom","world_follow_game_zoom","radar_follow_game_zoom","start_local_follow_game_zoom","start_world_follow_game_zoom","start_radar_follow_game_zoom"}) do custom[k]=nil end
      custom.previewFix2R16=true;mod.save:set("navigationSettings",custom)
    end
    if not custom.previewFix2R17 then
      startProfile()
      for _,pr in pairs(custom.profiles) do
        if pr.local_arc_thickness==nil or pr.local_arc_thickness==90 or pr.local_arc_thickness==100 then pr.local_arc_thickness=60 end
      end
      for _,pr in pairs(custom.startStyleProfiles) do
        if pr.start_local_arc_thickness==nil or pr.start_local_arc_thickness==90 or pr.start_local_arc_thickness==100 then pr.start_local_arc_thickness=60 end
      end
      -- Apply Arthur's new default to existing R16 installations; manual controls remain available.
      custom.radar_attach_local=false;custom.radar_corner=3;custom.radar_x=4;custom.radar_y=100
      custom.previewFix2R17=true;mod.save:set("navigationSettings",custom)
    end
    if not custom.previewFix2R18 then
      custom.radar_auto_size=false
      custom.previewFix2R18=true;mod.save:set("navigationSettings",custom)
    end
    if not custom.previewFix2R19 then
      custom.world_art_style=1;custom.start_world_art_style=0
      custom.start_preview_mode=2;custom.start_preview=true;custom.start_map_first=false
      custom.start_circle_map=false
      custom.start_world_name_style=1;custom.start_world_map_names=true
      for _,key in ipairs({"cities","routes","places","short_routes","short_places","connector"}) do custom["start_world_name_"..key]=true end
      custom.start_world_name_current=false
      custom.radar_attach_local=true;custom.radar_auto_size=false
      custom.profiles.dragon.local_size=65
      startProfile().start_local_itemfinder_first=false
      custom.previewFix2R19=true;mod.save:set("navigationSettings",custom)
    end
    if not custom.fix9ManualItemfinder then
      -- Reset old active/automatic flags once, including inactive style profiles.
      profile();startProfile()
      for _,pr in pairs(custom.profiles) do if type(pr)=="table" then pr.local_itemfinder=false;pr.local_itemfinder_first=false end end
      for _,pr in pairs(custom.startStyleProfiles) do if type(pr)=="table" then pr.start_local_itemfinder=false;pr.start_local_itemfinder_first=false end end
      custom.fix9ManualItemfinder=true;mod.save:set("navigationSettings",custom)
    end
    if not custom.fix11RadarFixed then
      custom.radar_size=50;custom.radar_auto_size=false;custom.fix11RadarFixed=true
      mod.save:set("navigationSettings",custom)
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
    if custom.start_world_map_names==nil and custom.start_show_names~=nil then custom.start_world_map_names=custom.start_show_names end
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
    local span=math.min(W,H)*clamp(opt(prefix.."_size"),15,prefix=="local" and value("circle_map") and 65 or 60)/100
    local u=span/(scaleReference or math.max(w,h))
    u=math.min(u,(W-8)/w,(H-8)/h)
    local p,attach=mapSlot(prefix,mode,value("swap"),opt("world_attach"))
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
    -- Linked layouts use the effective direction, reversed after Swap.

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
  local gymSpecs={
    PEWTER_GYM={"BROCK","EVENT_BEAT_BROCK",{.66,.49,.29}},
    CERULEAN_GYM={"MISTY","EVENT_BEAT_MISTY",{.12,.55,.95}},
    VERMILION_GYM={"LT_SURGE","EVENT_BEAT_LT_SURGE",{1,.84,.13}},
    CELADON_GYM={"ERIKA","EVENT_BEAT_ERIKA",{.22,.72,.30}},
    FUCHSIA_GYM={"KOGA","EVENT_BEAT_KOGA",{.64,.29,.75}},
    SAFFRON_GYM={"SABRINA","EVENT_BEAT_SABRINA",{.96,.38,.64}},
    CINNABAR_GYM={"BLAINE","EVENT_BEAT_BLAINE",{.94,.28,.12}},
    VIRIDIAN_GYM={"GIOVANNI","EVENT_BEAT_GIOVANNI",{.78,.59,.32}}
  }
  local eliteSpecs={
    LORELEIS_ROOM={"LORELEI","EVENT_BEAT_LORELEIS_ROOM_TRAINER_0","E1"},
    BRUNOS_ROOM={"BRUNO","EVENT_BEAT_BRUNOS_ROOM_TRAINER_0","E2"},
    AGATHAS_ROOM={"AGATHA","EVENT_BEAT_AGATHAS_ROOM_TRAINER_0","E3"},
    LANCES_ROOM={"LANCE","EVENT_BEAT_LANCE","E4"},
    CHAMPIONS_ROOM={"RIVAL","EVENT_BEAT_CHAMPION_RIVAL_THIS_RUN","C"}
  }
  -- Query the active Battle Edition through the loader's optional mod.find API.
  -- Resolve again each render: disabled/reloaded mods must not leave stale markers.
  local function rematchProvider()
    if type(mod.find)~="function" then return nil end
    local ok,peer=pcall(mod.find,"classic_plus_battle")
    if not ok or not peer then return nil end
    return type(peer.exports)=="table" and peer.exports or {}
  end
  local function trainerMarkerColors(rematch)
    -- Preserve the old warm yellow for unbeaten trainers; use bright yellow
    -- with a darker outline for a verified rematch.
    if rematch then return {1,1,.08},{.25,.19,.03} end
    return {1,.85,.10},{.45,.45,.45}
  end
  local function battleMarker(game,mapId,obj,provider)
    local id=tostring(mapId).."_obj_"..tostring(obj.index)
    local flags=game.save.flags or {};local beaten=game.save.defeatedTrainers or {}
    local gyms,elite=gymSpecs[mapId],eliteSpecs[mapId]
    local text=tostring(obj.text or ""):upper()
    local class=tostring(obj.trainerClass or ""):upper()
    local spec=gyms or elite
    local special=spec and (class=="OPP_"..spec[1] or text=="TEXT_"..mapId:gsub("_","").."_"..spec[1] or
      (mapId=="CHAMPIONS_ROOM" and (text=="TEXT_CHAMPIONSROOM_RIVAL" or class:find("RIVAL",1,true))))
    local done=not not (beaten[id] or (special and flags[spec[2]]))
    -- Original one-off prize choices identify completed native story fights.
    if mapId=="MT_MOON_B2F" and text=="TEXT_MTMOONB2F_SUPER_NERD" then
      done=done or flags.EVENT_GOT_DOME_FOSSIL==true or flags.EVENT_GOT_HELIX_FOSSIL==true
    elseif mapId=="FIGHTING_DOJO" and text=="TEXT_FIGHTINGDOJO_KARATE_MASTER" then
      done=done or flags.EVENT_GOT_HITMONLEE==true or flags.EVENT_GOT_HITMONCHAN==true
    end
    if special and elite then
      -- League gates are reset by the native lobby each run; use run flags, not lifetime champion flag.
      done=not not (flags[spec[2]] or beaten[id])
      if mapId=="LANCES_ROOM" then done=done or flags.EVENT_BEAT_LANCES_ROOM_TRAINER_0==true end
    end
    local rematch=false
    if done then
      if provider and obj.trainerClass then
        -- New Battle hotfix has a read-only query that also works under START.
        -- For older alpha.2 use its action query only when it says yes.
        local ok,available=false,false
        if type(provider.rematchMarkerAvailable)=="function" then
          ok,available=pcall(provider.rematchMarkerAvailable,mapId,obj.index)
        elseif type(provider.rematchAvailable)=="function" and game.overworld then
          ok,available=pcall(provider.rematchAvailable,game.overworld,{id=id,def=obj})
        end
        rematch=ok and available==true
      elseif not provider then
        -- Standalone compatibility with an explicit external availability flag;
        -- a defeated NPC alone is never considered a rematch.
        local rematches=game.save.rematchAvailable
        rematch=(type(rematches)=="table" and rematches[id]==true) or obj.rematchAvailable==true
      end
    end
    if special and gyms then return "L",done,rematch end
    if special and elite then return spec[3],done,rematch end
    return nil,done,rematch
  end
  local function warpColor(dest)
    local d=tostring(dest or ""):lower():gsub("[^a-z0-9]","")
    if d:find("pokecenter",1,true) or d:find("pokemoncenter",1,true) then return {1,1,1},"+" end
    if d:find("mart",1,true) or d=="gamecorner" or d=="gamecornerprizeroom" then return {.15,.48,1},"M" end
    local gym=gymSpecs[dest]
    if gym then return gym[3],"G" end
    if d=="indigoplateaulobby" or d=="indigoplateau" or d=="pokemonleague" then return {.12,.22,.15},"LQ" end
    if d:find("gym",1,true) then return {.65,.30,.9},"G" end
    if d:find("cave",1,true) or d:find("tunnel",1,true) or d:find("mtmoon",1,true) or d:find("victoryroad",1,true) or d:find("seafoam",1,true) or d:find("digletts",1,true) then return {.28,.24,.22},"C" end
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
      thick=math.max(thick,math.max(3,math.min(unit*.28,labelBase(w,h)*(circular and .85 or 1.15))))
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
        r=math.min(r,fw/2,fh/2); if p=="local" and (topOn or bottomOn) then r=math.min(r,fw*.23) end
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
  -- R8: fit the decorated map inside its allocated region. Search the scale
  -- instead of assuming old frame extents remain valid after resizing.
  local function fitDecorated(p,rw,rh,box,circular,cap,px,py)
    local hi=math.min(cap or math.huge,box.w/rw,box.h/rh)
    local function geometry(u)
      local w,h=rw*u,rh*u
      local l,r,t,b=decorationExtents(p,w,h,circular)
      return w,h,l,r,t,b
    end
    local function fits(u)
      local w,h,l,r,t,b=geometry(u)
      return w+l+r<=box.w+1e-7 and h+t+b<=box.h+1e-7
    end
    if hi<=0 or not fits(0) then return box.x,box.y,0 end
    local u=hi
    if not fits(hi) then
      local lo=0
      for i=1,22 do
        local mid=(lo+hi)/2
        if fits(mid) then lo=mid else hi=mid end
      end
      u=lo
    end
    local w,h,l,r,t,b=geometry(u)
    return box.x+math.max(0,box.w-w-l-r)*(px or .5)+l,
           box.y+math.max(0,box.h-h-t-b)*(py or .5)+t,u,{l=l,r=r,t=t,b=b}
  end
  local function fitPreview(p,rw,rh,box,circular)
    return fitDecorated(p,rw,rh,box,circular)
  end
  local function safeBox(W,H,m)
    return {x=m,y=m,w=W-2*m,h=H-2*m}
  end
  local function anchor(p)
    local preset=opt(p.."_corner")
    if preset>0 then return (preset==1 or preset==3) and 0 or 1,(preset==1 or preset==2) and 0 or 1 end
    return clamp((opt(p.."_x")-5)/90,0,1),clamp((opt(p.."_y")-5)/90,0,1)
  end
  local function decoratedBounds(p,x,y,w,h,circular)
    local l,r,t,b=decorationExtents(p,w,h,circular)
    return {left=x-l,right=x+w+r,top=y-t,bottom=y+h+b}
  end
  -- Give linked maps a real allocation rather than clamping them over each other.
  local function sideBox(box,B,side,gap)
    local x,y,r,b=box.x,box.y,box.x+box.w,box.y+box.h
    if side==1 then y=math.max(y,B.bottom+gap)
    elseif side==2 then b=math.min(b,B.top-gap)
    elseif side==3 then x=math.max(x,B.right+gap)
    else r=math.min(r,B.left-gap) end
    return {x=x,y=y,w=r-x,h=b-y}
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
  local function directionVector(d)
    d=tostring(d or ""):lower()
    if d=="up" or d=="north" then return 0,-1 elseif d=="down" or d=="south" then return 0,1
    elseif d=="left" or d=="west" then return -1,0 elseif d=="right" or d=="east" then return 1,0 end
    return 0,0
  end
  local function directionalArrow(px,py,r,a,d,ink)
    local dx,dy=directionVector(d)
    if dx==0 and dy==0 then return false end
    color(ink,a);g.polygon("fill",px+dx*r,py+dy*r,px-dx*r-dy*r,py-dy*r+dx*r,px-dx*r+dy*r,py-dy*r-dx*r)
    return true
  end
  local function rivalFacing(game,obj,handle)
    for _,npc in ipairs(game.overworld and game.overworld.npcs or {}) do
      if npc.def==obj or (npc.def and obj.index~=nil and npc.def.index==obj.index) then
        if type(npc.facing)=="string" then return npc.facing end
      end
    end
    if handle and type(handle.facing)=="function" then local ok,d=pcall(handle.facing,handle);if ok and type(d)=="string" then return d end end
    local d=obj.facing or obj.direction or obj.range
    local dx,dy=directionVector(d);return (dx~=0 or dy~=0) and d or "down"
  end
  local function serviceBadge(px,py,r,a,kind)
    color({.12,.12,.12},a);g.rectangle("fill",px-r-1,py-r-1,2*r+2,2*r+2)
    color(kind=="heal" and {1,1,1} or {.15,.48,1},a);g.rectangle("fill",px-r,py-r,2*r,2*r)
    if kind=="heal" then
      color({.93,.10,.12},a);g.rectangle("fill",px-r*.72,py-r*.22,r*1.44,r*.44);g.rectangle("fill",px-r*.22,py-r*.72,r*.44,r*1.44)
    else
      color({1,1,1},a);g.setLineWidth(math.max(.8,r*.28));g.line(px-r*.62,py+r*.60,px-r*.62,py-r*.60,px,py+r*.03,px+r*.62,py-r*.60,px+r*.62,py+r*.60);g.setLineWidth(1)
    end
  end
  -- Original small geometric map pictograms: no copied sprite or bundled artwork.
  local function doorGlyph(px,py,r,a,ink,cave)
    if cave then
      color({.20,.13,.09},a);g.polygon("fill",px-r,py+r,px-r,py-r*.1,px-r*.57,py-r,px+r*.57,py-r,px+r,py-r*.1,px+r,py+r)
      color({.67,.47,.25},a);g.polygon("fill",px-r*.82,py+r*.84,px-r*.78,py-r*.06,px-r*.46,py-r*.78,px+r*.46,py-r*.78,px+r*.78,py-r*.06,px+r*.82,py+r*.84)
      color({.08,.08,.09},a);g.polygon("fill",px-r*.40,py+r*.82,px-r*.40,py-r*.05,px-r*.23,py-r*.38,px+r*.23,py-r*.38,px+r*.40,py-r*.05,px+r*.40,py+r*.82)
    else
      color({.17,.13,.09},a);g.rectangle("fill",px-r*.86,py-r,1.72*r,2*r)
      color(ink,a);g.rectangle("fill",px-r*.69,py-r*.83,1.38*r,1.83*r)
      color({.99,.87,.58},a);g.rectangle("fill",px-r*.54,py-r*.66,1.08*r,.12*r)
      color({.23,.19,.13},a);g.rectangle("fill",px-r*.48,py-r*.47,.96*r,.68*r)
      color(ink,a);g.rectangle("fill",px-r*.34,py-r*.33,.68*r,.40*r)
      color({.99,.87,.58},a);g.circle("fill",px+r*.42,py+r*.31,math.max(.35,r*.12))
    end
  end
  local function trophyGlyph(px,py,r,a)
    color({.10,.23,.15},a);g.rectangle("fill",px-r,py-r,2*r,2*r,r*.10)
    color({1,.78,.16},a);g.setLineWidth(math.max(.6,r*.16))
    g.line(px-r*.5,py-r*.58,px-r*.85,py-r*.58,px-r*.78,py-r*.14,px-r*.41,py+r*.06)
    g.line(px+r*.5,py-r*.58,px+r*.85,py-r*.58,px+r*.78,py-r*.14,px+r*.41,py+r*.06)
    g.setLineWidth(1)
    g.polygon("fill",px-r*.55,py-r*.75,px+r*.55,py-r*.75,px+r*.35,py+r*.12,px-r*.35,py+r*.12)
    g.rectangle("fill",px-r*.13,py+r*.10,r*.26,r*.53);g.rectangle("fill",px-r*.45,py+r*.60,r*.90,r*.19)
  end
  -- R34: a high-contrast geometric R remains legible on tiny HUDs.
  local function rematchGlyph(px,py,r,a)
    color({.25,.19,.03},a);g.circle("fill",px,py,r+1)
    color({1,1,.08},a);g.circle("fill",px,py,r)
    color({.10,.10,.06},a);g.setLineWidth(math.max(.85,r*.22))
    g.line(px-r*.38,py+r*.60,px-r*.38,py-r*.60,px+r*.15,py-r*.60,
      px+r*.40,py-r*.37,px+r*.40,py-r*.10,px+r*.15,py+r*.05,px-r*.38,py+r*.05)
    g.line(px-r*.02,py+r*.05,px+r*.42,py+r*.60)
    g.setLineWidth(1)
  end
  local function battleGlyph(px,py,r,a,label,done,rematch)
    if rematch then return rematchGlyph(px,py,r,a) end
    color({.10,.10,.10},a);g.circle("fill",px,py,r+1)
    local gold={1,.78,.16}
    local base=label=="L" and (rematch and gold or done and {1,1,1} or {1,.48,.10}) or (label=="C" and {.22,.43,.9} or {.03,.03,.03})
    color(base,a);g.circle("fill",px,py,r)
    if label~="L" then
      local pts={};for i=0,9 do local t=-math.pi/2+i*math.pi/5;local rr=i%2==0 and r*.94 or r*.42;pts[#pts+1]=px+math.cos(t)*rr;pts[#pts+1]=py+math.sin(t)*rr end
      color(gold,a);for j=1,19,2 do local k=j==19 and 1 or j+2;g.polygon("fill",px,py,pts[j],pts[j+1],pts[k],pts[k+1]) end
    end
    local f=g.getFont();local scale=math.min(r*(label=="L" and 1.45 or 1.1)/f:getHeight(),r*1.48/math.max(1,f:getWidth(label)))
    color({.08,.08,.08},a);g.print(label,px-f:getWidth(label)*scale/2,py-f:getHeight()*scale/2,0,scale,scale)
  end
  local rivalTrailMap,rivalTrails
  mod.events:on("map.entered",function() rivalTrailMap=nil;rivalTrails=nil end)
  local function rivalTrail(mapId,index,px,py,x,y,sx,sy,a,inside,visited)
    if rivalTrailMap~=mapId then rivalTrailMap=mapId;rivalTrails={} end
    local t=rivalTrails[index] or {};rivalTrails[index]=t
    local nx,ny=math.floor(px),math.floor(py)
    local q=t[#t]
    if not q or q.x~=nx or q.y~=ny then
      -- A teleport is not an observed path; discard rather than invent steps.
      if q and math.abs(q.x-nx)+math.abs(q.y-ny)>1 then t={};rivalTrails[index]=t end
      t[#t+1]={x=nx,y=ny};if #t>120 then table.remove(t,1) end
    end
    if not value("local_rival_trail") then return end
    local cell=math.min(sx,sy);local r=math.min(cell*.10,cell*.067*opt("local_trail_size")/100)
    local gap=cell*.01;local width=r*.13
    local first=math.max(1,#t-opt("local_trail_length"))
    for i=first,#t-1 do
      local q=t[i];local xx,yy=x+(q.x+.5)*sx,y+(q.y+.5)*sy
      if inside(xx,yy,r+gap+width) and (not value("fog") or visited[q.x..":"..q.y]) then
        local aa=a*(.30+.70*(i-first+1)/math.max(1,#t-first))
        color({1,1,1},aa);g.setLineWidth(width);g.circle("line",xx,yy,r+gap+width/2);g.setLineWidth(1)
        color({0,0,0},aa);g.circle("fill",xx,yy,r)
      end
    end
  end
  local function pokemonEventGlyph(px,py,r,a)
    color({.10,.10,.12},a);g.circle("fill",px,py,r+1)
    color({1,1,1},a);g.circle("fill",px,py,r)
    color({.9,.15,.15},a);g.arc("fill",px,py,r,math.pi,2*math.pi)
    color({.1,.10,.12},a);g.rectangle("fill",px-r,py-math.max(.5,r*.13),2*r,math.max(1,r*.26))
    g.circle("fill",px,py,r*.29)
    color({1,1,1},a);g.circle("fill",px,py,r*.16)
  end
  local function giftGlyph(px,py,r,a)
    color({.1,.10,.12},a);g.rectangle("fill",px-r-1,py-r*.49-1,2*r+2,r*1.30+2,r*.12)
    color({.98,.70,.24},a);g.rectangle("fill",px-r*.87,py-r*.31,r*1.74,r*1.05,r*.09)
    color({1,.83,.42},a);g.rectangle("fill",px-r,py-r*.48,2*r,r*.38,r*.06)
    color({.78,.18,.37},a);g.rectangle("fill",px-r*.15,py-r*.48,r*.30,r*1.22)
    g.setLineWidth(math.max(.7,r*.16));g.line(px,py-r*.48,px-r*.54,py-r*.88,px-r*.67,py-r*.55,px,py-r*.48,px+r*.67,py-r*.55,px+r*.54,py-r*.88,px,py-r*.48);g.setLineWidth(1)
  end
  local function pendingBadge(px,py,r,a,kind)
    color({.08,.10,.12},a);g.rectangle("fill",px-r-1,py-r-1,2*r+2,2*r+2,math.max(0,r*.15))
    color(kind=="event" and {1,.84,.17} or {.45,.85,1},a);g.rectangle("fill",px-r,py-r,2*r,2*r,math.max(0,r*.15))
    color({.10,.13,.15},a)
    if kind=="event" then
      -- R32: bold glyph geometry, independent of tiny font metrics.
      g.rectangle("fill",px-r*.25,py-r*.77,r*.50,r*.98)
      g.circle("fill",px,py+r*.58,r*.23)
    else
      -- A thick hook and separated dot remain legible at minimap scale.
      g.setLineWidth(r*.37)
      g.line(px-r*.43,py-r*.40,px-r*.43,py-r*.59,px-r*.27,py-r*.66,
        px+r*.30,py-r*.66,px+r*.46,py-r*.48,px+r*.46,py-r*.19,
        px,py+r*.04,px,py+r*.19)
      g.setLineWidth(1)
      g.circle("fill",px,py+r*.58,r*.23)
    end
  end
  local function tradeNpcGlyph(px,py,r,a)
    -- Two original handheld silhouettes, a visible link and screen/button marks.
    color({.07,.11,.15},a);g.rectangle("fill",px-r-1,py-r*.73-1,2*r+2,r*1.46+2,r*.15)
    color({.75,.9,1},a);g.setLineWidth(math.max(.7,r*.13));g.line(px-r*.27,py-r*.15,px,py-r*.67,px+r*.27,py-r*.15);g.setLineWidth(1)
    for _,d in ipairs({-1,1}) do
      local x=px+d*r*.56;local w=r*.68;local h=r*1.15
      color({.68,.81,.85},a);g.rectangle("fill",x-w/2,py-h/2,w,h,r*.09)
      color({.18,.43,.34},a);g.rectangle("fill",x-w*.35,py-h*.38,w*.7,h*.42)
      color({.14,.22,.27},a);g.rectangle("fill",x-w*.30,py+h*.16,w*.32,math.max(.45,r*.11))
      color({.23,.40,.82},a);g.circle("fill",x+w*.22,py+h*.22,math.max(.4,r*.10))
    end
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
    local field=game.data and game.data.field
    local native=field and field.darkMaps and field.darkMaps.maps
    local darkArea=false
    if type(native)=="table" then
      for _,name in ipairs(native) do if name==pos.mapId then darkArea=true;break end end
    else
      darkArea=(id:find("ROCKTUNNEL",1,true)~=nil and not id:find("POKECENTER",1,true) and not id:find("GATE",1,true)) or (def and def.dark==true)
    end
    if not darkArea then return false,nil end
    local ow=game.overworld or {}
    if ow.map and ow.map.id==pos.mapId and type(ow.dark)=="boolean" then return true,not ow.dark end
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
    R36.sample(trail,px,py,R36.mode(game))
  end
  -- R15: Lua 5.1/LuaJIT accepts at most 60 upvalues per function.
  -- Group immutable marker helpers into one reference; keep live state
  -- and every rendering / progression rule unchanged.
  -- R18: terrain coverage is independent of the physical HUD footprint.
  -- Long corridors fill their short axis, rather than shrinking to a strip.
  local function adaptiveRange(w,h,reference,dragon,large,centered,targetRatio)
    local ratio=w/h
    if dragon then
      local balanced=math.max(ratio,1/ratio)<=2
      local side=(large and not centered and balanced) and math.sqrt(w*w+h*h) or math.min(w,h)
      return side,side
    end
    local target=targetRatio or clamp(ratio,2/3,1.5)
    if large and not centered and math.max(ratio/target,target/ratio)<=1.3 then return w,h end
    local height=math.min(h,w/target)
    return height*target,height
  end
  local function viewOrigin(w,h,rw,rh,px,py,centered)
    if centered then return px-rw/2,py-rh/2 end
    return rw>=w and (w-rw)/2 or clamp(math.floor(px-rw/2),0,w-rw),
           rh>=h and (h-rh)/2 or clamp(math.floor(py-rh/2),0,h-rh)
  end
  local markerOps={
    adaptiveRange=adaptiveRange,viewOrigin=viewOrigin,
    warpDestination=warpDestination,
    warpColor=warpColor,
    doorGlyph=doorGlyph,
    trophyGlyph=trophyGlyph,
    battleMarker=battleMarker,transportGlyph=R36.glyph,
    rematchProvider=rematchProvider,
    trainerMarkerColors=trainerMarkerColors,
    battleGlyph=battleGlyph,
    rematchGlyph=rematchGlyph,
    rivalTrail=rivalTrail,
    doorPending=doorPending,
    warpKind=warpKind,
    styled=styled,
    serviceBadge=serviceBadge,
    pendingBadge=pendingBadge,
    obstacle=obstacle,
    serviceKind=serviceKind,
    slotPlayable=slotPlayable,
    giftMarker=giftMarker,
    pokemonEventMarker=pokemonEventMarker,
    pendingMarker=pendingMarker,
    directionalArrow=directionalArrow,
    rivalFacing=rivalFacing,
    pokemonEventGlyph=pokemonEventGlyph,
    giftGlyph=giftGlyph,
    tradeNpcGlyph=tradeNpcGlyph
  }
  -- R32: read the engine's live encounter-grass predicate, not the
  -- overview's luminance/palette or an assumed tile number. This is the
  -- same native predicate used when rolling grass encounters.
  function markerOps.drawTallGrass(map,o,ox,oy,rw,rh,w,h,u,bx,by,x,y,sx,sy,grassColor,a)
    if not map then return end
    local isGrass
    if type(map.isGrassCell)=="function" then isGrass=map.isGrassCell
    elseif type(map.cellTile)=="function" and type(map.tileset)=="table" and map.tileset.grassTile~=nil then
      local grassTile=map.tileset.grassTile
      isGrass=function(m,xx,yy)
        return (type(m.inBounds)~="function" or m:inBounds(xx,yy)) and m:cellTile(xx,yy)==grassTile
      end
    elseif type(map.isGrass)=="function" then isGrass=map.isGrass
    elseif type(map.isGrassAt)=="function" then isGrass=map.isGrassAt end
    if not isGrass then return end
    for yy=math.max(0,math.floor(oy*o.height/h)),math.min(o.height-1,math.ceil((oy+rh)*o.height/h)-1) do
      for xx=math.max(0,math.floor(ox*o.width/w)),math.min(o.width-1,math.ceil((ox+rw)*o.width/w)-1) do
        if isGrass(map,xx,yy) then
          local l,t=math.max(bx,x+xx*sx),math.max(by,y+yy*sy)
          local r,b=math.min(bx+rw*u,x+(xx+1)*sx),math.min(by+rh*u,y+(yy+1)*sy)
          if r>l and b>t then
            color(grassColor,a);g.rectangle("fill",l,t,r-l,b-t)
            -- At tiny zooms use an uninterrupted high-contrast fill. At
            -- readable scales add a bright original three-blade motif.
            local cell=math.min(r-l,b-t)
            if cell>=4 then
              local px,py=(l+r)/2,(t+b)/2;local d=cell*.26
              color({.86,.98,.56},a)
              g.setLineWidth(math.max(.7,math.min(1.5,cell*.13)))
              g.line(px-d,py-d*.65,px,py+d,px,py-d,px,py+d,px+d,py-d*.65)
              g.setLineWidth(1)
            end
          end
        end
      end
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
    local dragon=value("circle_map")
    local itemfinderActive,autoFinder=mapItemfinderActive(game,value("local_itemfinder"),value("local_itemfinder_first"))
    local finderView=mapItemfinderView(itemfinderActive,dragon,opt("local_itemfinder_view"))
    local hiddenMode=finderView=="hidden"
    local finder=dragon and hiddenMode
    local grid=itemfinderActive or (dragon and value("local_grid"))
    local autoSize=value("local_size_auto") and not finder
    local adaptive=zm==1 and not finder
    local centered=(finder or value("center_player")) and type(pos.x)=="number" and type(pos.y)=="number"
    -- Only uncentered, proportionate large maps receive a full-area overview.
    -- The preview's actual slot determines the Classic adaptive aspect.
    local far=adaptive and math.max(o.width,o.height)>(indoor and 28 or 48)
    local span=reference
    if finder and zm==1 then span=clamp(reference*clamp(math.sqrt(math.max(o.width,o.height)/reference),.80,1.25),8,48) end
    local rw,rh=span*aspectX,span*aspectY
    if adaptive then
      local ratio=preview and clamp(preview.w/preview.h,.5,2) or nil
      rw,rh=markerOps.adaptiveRange(w,h,reference,dragon,far,centered,ratio)
    else
      if dragon then local side=math.max(rw,rh);rw,rh=side,side end
      if autoSize then
        rw,rh=math.min(rw,w),math.min(rh,h)
        if dragon then local side=math.max(rw,rh);rw,rh=side,side end
      end
    end
    if preview and autoSize and not adaptive and not centered then
      rw,rh=w,h
      if dragon then rw,rh=math.max(w,h),math.max(w,h) end
    end
    local bx,by,u,a
    if not preview then bx,by,u,a=layout(vp,"local",rw,rh) end
    local ox,oy=markerOps.viewOrigin(w,h,rw,rh,
      ((tonumber(pos.x) or 0)+.5)*aspectX,((tonumber(pos.y) or 0)+.5)*aspectY,centered)
    if not preview then
      local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
      local m=safeMargin(W,H,opt("local_margin"))
      local p,attach=mapSlot("local",mode,value("swap"),opt("world_attach"))
      local px,py=anchor(p)
      local box=safeBox(W,H,m)
      -- Total decorated height, not only artwork. Preserve manual corner.
      local cap=math.max(0,H*(dragon and .65 or .50)-m)
      box.y=m+math.max(0,box.h-cap)*py;box.h=math.min(box.h,cap)
      if attach>0 then
        local wm=safeMargin(W,H,opt("world_margin"))
        local ws=linkedSpan(W,H,rw*u,rh*u)
        local d=decorationPad("world",ws,ws*.9,false)
        local gap=math.max(math.min(W,H)*.025,math.min(W,H)*opt("world_link_gap")/100)
        -- Reserve space for the attached world map, but keep at least half the
        -- local allocation; world rendering fits into the actual remaining space.
        -- Reserve only the missing space on the linked side. This is also
        -- necessary for Auto Size: after a Swap, a map attached above/left
        -- must not disappear just because Local starts at the safe margin.
        if attach<=2 then
          local needed=wm+gap+ws*.9+2*d
          local missing=attach==2 and needed-box.y or box.y+box.h-(H-needed)
          local reserve=math.min(box.h*.49,math.max(0,missing))
          box.h=box.h-reserve
          if attach==2 then box.y=box.y+reserve end
        else
          local needed=wm+gap+ws+2*d
          local missing=attach==4 and needed-box.x or box.x+box.w-(W-needed)
          local reserve=math.min(box.w*.49,math.max(0,missing))
          box.w=box.w-reserve
          if attach==4 then box.x=box.x+reserve end
        end
      end
      -- Apply the selected SIZE to the complete decorated footprint.
      -- CENTER PLAYER and VIEW RANGE must never enlarge this allocation.
      local sizeLimit=math.min(W,H)*clamp(opt("local_size"),15,dragon and 65 or 60)/100
      local bw,bh=math.min(box.w,sizeLimit),math.min(box.h,sizeLimit)
      box.x,box.y=box.x+(box.w-bw)*px,box.y+(box.h-bh)*py
      box.w,box.h=bw,bh
      if dragon then box=fitWithoutDpad(game,box,W,H,m,px,py) end
      bx,by,u=fitDecorated("local",rw,rh,box,value("circle_map"),u,px,py)
    end
    if preview then
      bx,by,u=fitPreview("local",rw,rh,preview,value("circle_map"))
      a=opt("local_alpha")/100
    end
    if not u or u<=0 then return end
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
    localBounds=decoratedBounds("local",bx,by,rw*u,rh*u,circular)
    if preview then preview.actual={x=circular and cx-radius or bx,y=circular and cy-radius or by,w=circular and radius*2 or rw*u,h=circular and radius*2 or rh*u} end
    if not preview then localBounds.kind="local" end
    hudBounds[#hudBounds+1]=localBounds
    local sx,sy=w*u/o.width,h*u/o.height
    local function drawGrid()
      if not grid then return end
      local gap=math.max(1,opt("local_grid_size"))
      local alpha=a*math.max(itemfinderActive and 45 or 0,opt("local_grid_alpha"))/100
      color({.27,.85,.38},alpha);g.setLineWidth(math.max(.6,math.min(sx,sy)*.045))
      local stepX,stepY=sx*gap,sy*gap
      local startX=bx+((cx-bx)%stepX);local startY=by+((cy-by)%stepY)
      for xx=startX,bx+rw*u,stepX do g.line(xx,by,xx,by+rh*u) end
      for yy=startY,by+rh*u,stepY do g.line(bx,yy,bx+rw*u,yy) end
      g.setLineWidth(1)
    end
    local function hiddenItems(includeCoins)
      local field=game.data and game.data.field or {}
      local out={};local taken=game.save and game.save.hiddenTaken or {}
      local itemCount,coinCount=0,0
      local function append(kind,rows)
        for _,it in ipairs(rows or {}) do
          if type(it.x)=="number" and type(it.y)=="number" and not taken[pos.mapId.."_"..it.x.."_"..it.y] then
            out[#out+1]={x=it.x,y=it.y,item=it.item,coin=kind=="coin"}
            if kind=="coin" then coinCount=coinCount+1 else itemCount=itemCount+1 end
          end
        end
      end
      append("item",field.hiddenItems and field.hiddenItems[pos.mapId])
      if includeCoins then append("coin",field.hiddenCoins and field.hiddenCoins[pos.mapId]) end
      return out,itemCount,coinCount
    end
    -- Refresh visible item markers independently of cached terrain.
    markerTick=(markerTick or 0)+1
    if markerMap~=pos.mapId or not liveMarkers or markerTick>=30 then
      liveMarkers=mod.world:mapOverview(); markerMap=pos.mapId; markerTick=0
    end
    local live=liveMarkers
    local hiddenSuffix=""
    if value("hidden_item_count") then
      local field=game.data and game.data.field
      local indexed=field and field.hiddenItems
      local remaining
      if type(indexed)=="table" and type(indexed[pos.mapId])=="table" then
        local _,n=hiddenItems(false);remaining=n
      elseif live and type(live.markers)=="table" then
        remaining=0
        for _,marker in ipairs(live.markers) do
          if marker.kind=="hidden" then remaining=remaining+1 end
        end
      end
      if remaining~=nil then hiddenSuffix=string.format("?=%d",remaining) end
    end
    local function appendAreaCounts(parts)
      local c,t,e=areaCounts(game,pos,live)
      parts[#parts+1]=string.format("C=%d",c)
      if t~=nil then parts[#parts+1]=string.format("T=%d",t) end
      if e~=nil then parts[#parts+1]=string.format("E=%d",e) end
      if hiddenSuffix~="" then parts[#parts+1]=hiddenSuffix end
    end
    local function drawGroundItems()
      if finderView~="ground" or not value("show_items") then return end
      for _,m in ipairs(live and live.markers or {}) do
        if m.kind=="item" and type(m.x)=="number" and type(m.y)=="number" then
          local px,py=x+(m.x+.5)*sx,y+(m.y+.5)*sy
          local r,alpha=markerOps.styled("item",math.max(2,math.min(sx,sy)*.48),a)
          if inside(px,py,r+1) then
            color({.12,.12,.12},alpha); g.circle("fill",px,py,r+1)
            color({1,1,1},alpha); g.circle("fill",px,py,r)
            color({.9,.15,.15},alpha); g.arc("fill",px,py,r,math.pi,2*math.pi)
            color({.12,.12,.12},alpha); g.rectangle("fill",px-r,py-.5,2*r,1)
          end
        end
      end
    end
    local function drawHiddenTargets(projectToRim)
      local t=love.timer and love.timer.getTime and love.timer.getTime() or 0
      local blink=.30+.70*(.5+.5*math.sin(t*7))
      local targets,itemCount,coinCount=hiddenItems(true)
      for _,it in ipairs(targets) do
        local px,py=x+(it.x+.5)*sx,y+(it.y+.5)*sy
        local rr=math.max(1.2,math.min(sx,sy)*.29)
        if projectToRim then
          local dx,dy=px-cx,py-cy;local dist=math.sqrt(dx*dx+dy*dy)
          local reach=math.max(0,radius-rr*2.1-2)
          if dist>reach and dist>0 then px,py=cx+dx*reach/dist,cy+dy*reach/dist end
        else
          -- No false edge position on the square map. An in-view pulse
          -- stays exactly on its tile and shrinks near a clipped boundary.
          rr=math.min(rr,math.min(px-bx,bx+rw*u-px,py-by,by+rh*u-py)/2.1)
        end
        if rr>0 and inside(px,py,rr*2.05) then
          color({1,.74,.08},a*blink*.16);g.circle("fill",px,py,rr*2.0)
          color({1,.86,.12},a*blink*.36);g.circle("fill",px,py,rr*1.45)
          color({1,.98,.30},a*blink);g.circle("fill",px,py,rr)
          if it.coin then
            g.setLineWidth(math.max(.6,rr*.22));g.circle("line",px,py,rr*1.68);g.setLineWidth(1)
          end
        end
      end
      return itemCount,coinCount
    end
    if finder then
      -- Retain the centered Dragon hidden radar and its direction markers.
      color({.025,.055,.035},a);g.rectangle("fill",bx,by,rw*u,rh*u)
      drawGrid()
      local _,coinCount=drawHiddenTargets(true)
      dot(cx,cy,math.max(2,math.min(sx,sy)*.42),a)
      if circular or roundedLocal then g.setStencilTest() end
      local parts={}
      if value("exploration_progress") then parts[#parts+1]=string.format("MAP=%d%%",exploredPercent(explored[pos.mapId] or {},o.width,o.height)) end
      appendAreaCounts(parts)
      parts[#parts+1]=string.format("COINS=%d",coinCount)
      if coinCount>0 and not bagHas(game,"COIN_CASE") then parts[#parts+1]="NEED COIN CASE" end
      decoration(bx,by,rw*u,rh*u,"local",autoFinder and "HIDDEN AUTO" or "HIDDEN",table.concat(parts," | "),circular,roundedLocal and localCornerRadius or 0)
      return
    end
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
    local waterColor={.25,.55,.85}; local grassColor={.19,.63,.23}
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
      grassColor=terrainMode==2 and {.10,.74,.22} or {.26,.65,.23}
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
    if value("show_tall_grass") then pcall(markerOps.drawTallGrass,
      game.overworld.map,o,ox,oy,rw,rh,w,h,u,bx,by,x,y,sx,sy,grassColor,a) end
    if not hiddenMode then
    if value("markers") then
      local def=game.overworld.map and game.overworld.map.def
      local warps=def and def.warps or {};local pendingByDest={}
      for _,m in ipairs(o.markers or {}) do
        if m.kind=="warp" and type(m.x)=="number" and type(m.y)=="number" then
          local dest, warp
          for _,v in ipairs(warps) do if v.x==m.x and v.y==m.y then warp=v;dest=markerOps.warpDestination(v);break end end
          local c,tag=markerOps.warpColor(dest)
          local status=dest and pendingByDest[dest]
          if not status then local e,t,h,m=markerOps.doorPending(game,pos.mapId,dest);status={e,t,h,m};if dest then pendingByDest[dest]=status end end
          local event,trade=status[1],status[2]
          if status[3] then tag="+";c={1,1,1} elseif status[4] and tag~="+" then tag="M";c={.15,.48,1} end
          event=event and value("important_doors");trade=trade and value("show_trade_markers")
          local visible=(tag=="+" and value("show_centers")) or (tag=="M" and value("show_marts")) or (tag=="G" and value("show_gyms")) or ((tag==nil or tag=="C" or tag=="LQ") and value("show_other_warps"))
          local kind=markerOps.warpKind(warp,dest)
          if kind then visible=value("show_"..(kind=="hole" and "holes" or kind=="elevator" and "elevators" or "stairs")) end
          if (visible or event or trade) and (not value("local_known_exits") and not darkArea or visited[m.x..":"..m.y]) then
            local px,py=x+(m.x+.5)*sx,y+(m.y+.5)*sy
            local r,aa=markerOps.styled((event or trade) and "important" or kind and "obstacle" or "door",math.max(2,math.min(sx,sy)*.55),a)
            local service=visible and ((tag=="+" and "heal") or (tag=="M" and "shop"))
            if service and (event or trade) then
              -- Preserve the permanent service; lay pending badges beside it.
              local n=(event and 1 or 0)+(trade and 1 or 0)
              local rr=r*(n==2 and .57 or .68)
              if inside(px,py,rr*(n+1)+1) then
                local xx=px-n*rr;markerOps.serviceBadge(xx,py,rr,aa,service)
                if event then xx=xx+2*rr;markerOps.pendingBadge(xx,py,rr,aa,"event") end
                if trade then xx=xx+2*rr;markerOps.pendingBadge(xx,py,rr,aa,"trade") end
              end
            elseif event and trade then
              local rr=r*.72
              if inside(px,py,r*1.5+1) then markerOps.pendingBadge(px-rr*.95,py,rr,aa,"event");markerOps.pendingBadge(px+rr*.95,py,rr,aa,"trade") end
            elseif inside(px,py,r+1) then
              if event or trade then markerOps.pendingBadge(px,py,r,aa,event and "event" or "trade")
              elseif kind then markerOps.obstacle(px,py,r,aa,kind)
              elseif service then markerOps.serviceBadge(px,py,r,aa,service)
              elseif visible then
                if tag=="LQ" then markerOps.trophyGlyph(px,py,r,aa)
                else markerOps.doorGlyph(px,py,r,aa,c,tag=="C") end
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
              local r,a=markerOps.styled("obstacle",math.max(2,math.min(sx,sy)*.48),a)
              if inside(xx,yy,r+1) and (not darkArea or visited[cx..":"..cy] or nowVisible(cx,cy)) then markerOps.obstacle(xx,yy,r,a,"cut") end
            end
          end
        end
      end
    end) end
    drawGroundItems()
    -- BG service events are not NPCs: vending machines, prize counters,
    -- and actual playable Game Corner machines at the engine's coordinates.
    do
      local def=game.overworld.map and game.overworld.map.def
      local seen={}
      local function stationaryService(record,kind)
        if not kind or type(record.x)~="number" or type(record.y)~="number" then return end
        if not value(kind=="heal" and "show_centers" or "show_marts") then return end
        local key=record.x..":"..record.y;if seen[key] then return end;seen[key]=true
        local xx,yy=x+(record.x+.5)*sx,y+(record.y+.5)*sy
        local r,aa=markerOps.styled("door",math.max(2,math.min(sx,sy)*.45),a)
        if inside(xx,yy,r+1) and (not darkArea or visited[key] or nowVisible(record.x,record.y)) then markerOps.serviceBadge(xx,yy,r,aa,kind) end
      end
      for _,sign in ipairs(def and def.signs or {}) do stationaryService(sign,markerOps.serviceKind(game,pos.mapId,sign,def)) end
      local field=game.data and game.data.field
      for _,slot in ipairs(field and field.slotMachines and field.slotMachines[pos.mapId] or {}) do
        if markerOps.slotPlayable(slot) then stationaryService(slot,"shop") end
      end
    end
    -- Only live mapped actors; no hidden or absent objects.
    local okActors, actorError=pcall(function()
      local provider=markerOps.rematchProvider()
      local def=game.overworld.map and game.overworld.map.def
      for _,obj in ipairs(def and def.objects or {}) do
        local isGift=markerOps.giftMarker(game,pos.mapId,obj);local isPokemon=markerOps.pokemonEventMarker(game,pos.mapId,obj)
        if obj.index and (isPokemon or isGift or (not obj.item and not obj.itemId and obj.sprite~="SPRITE_POKE_BALL" and obj.sprite~="SPRITE_POKEBALL")) then
          local handle=mod.world:npc(pos.mapId,obj.index)
          if handle then
            local px,py=handle:position()
            if type(px)=="table" then px,py=px.x,px.y end
            if type(px)=="number" and type(py)=="number" and px>=0 and py>=0 and px<o.width and py<o.height then
              local id=pos.mapId.."_obj_"..obj.index
              local beaten=game.save.defeatedTrainers or {}
              local c,outline={1,1,1},{.45,.45,.45}
              local flags=game.save.flags or {}
              local rivalFlag
              if pos.mapId=="ROUTE_22" then
                if obj.index==1 then rivalFlag="EVENT_BEAT_ROUTE22_RIVAL_1ST_BATTLE" elseif obj.index==2 then rivalFlag="EVENT_BEAT_ROUTE22_RIVAL_2ND_BATTLE" end
              elseif pos.mapId=="CERULEAN_CITY" and obj.index==1 then rivalFlag="EVENT_BEAT_CERULEAN_RIVAL"
              elseif pos.mapId=="SS_ANNE_2F" and obj.index==2 then rivalFlag="EVENT_BEAT_SS_ANNE_RIVAL"
              elseif pos.mapId=="SILPH_CO_7F" and obj.index==9 then rivalFlag="EVENT_BEAT_SILPH_CO_RIVAL" end
              local sprite=tostring(obj.sprite or ""):upper();local textId=tostring(obj.text or ""):upper()
              local rival=sprite=="SPRITE_BLUE" or sprite:find("RIVAL",1,true)~=nil or tostring(obj.trainerClass or ""):upper():find("RIVAL",1,true)~=nil or tostring(obj.name or ""):upper()=="RIVAL" or textId:match("_RIVAL$")~=nil
              local badge,done,rematch=markerOps.battleMarker(game,pos.mapId,obj,provider)
              local battleActor=obj.trainerClass or rivalFlag or badge
              done=done or (rivalFlag and flags[rivalFlag])
              local trainer=battleActor and (not done or rematch)
              local visible=(trainer and value("show_trainers")) or (battleActor and not trainer and value("show_defeated")) or (not battleActor and value("show_npcs"))
              if trainer then c,outline=markerOps.trainerMarkerColors(rematch) end
              local pending=not battleActor and markerOps.pendingMarker(game,pos.mapId,obj)
              local service=not battleActor and markerOps.serviceKind(game,pos.mapId,obj,def)
              local boulder=obj.pushable==true or (obj.pushable==nil and obj.sprite=="SPRITE_BOULDER")
              if boulder then
                local xx,yy=x+(px+.5)*sx,y+(py+.5)*sy
                local r,a=markerOps.styled("obstacle",math.max(2,math.min(sx,sy)*.48),a)
                if value("show_boulders") and inside(xx,yy,r+1) and (not darkArea or visited[px..":"..py] or nowVisible(px,py)) then markerOps.obstacle(xx,yy,r,a,"boulder") end
              elseif rival or badge=="C" then
                local xx,yy=x+(px+.5)*sx,y+(py+.5)*sy
                local r,aa=markerOps.styled("rival",math.max(2,math.min(sx,sy)*.45),a)
                if value("show_rival") and inside(xx,yy,r+1) and (not value("fog") or visited[px..":"..py]) then
                  markerOps.rivalTrail(pos.mapId,obj.index,px,py,x,y,sx,sy,aa,inside,visited)
                  if rematch or (badge=="C" and not done) then markerOps.battleGlyph(xx,yy,r*1.25,aa,badge,done,rematch)
                  else markerOps.directionalArrow(xx,yy,r,aa,markerOps.rivalFacing(game,obj,handle),{.22,.43,.9}) end
                end
              elseif badge and visible then
                local xx,yy=x+(px+.5)*sx,y+(py+.5)*sy
                local r,aa=markerOps.styled(trainer and "trainer" or "defeated",math.max(2.5,math.min(sx,sy)*.55),a)
                if inside(xx,yy,r+1) and (not darkArea or visited[px..":"..py] or nowVisible(px,py)) then markerOps.battleGlyph(xx,yy,r,aa,badge,done,rematch) end
              elseif service and value(service=="heal" and "show_centers" or "show_marts") then
                local xx,yy=x+(px+.5)*sx,y+(py+.5)*sy
                local r,aa=markerOps.styled("door",math.max(2,math.min(sx,sy)*.55),a)
                if inside(xx,yy,r+1) and (not darkArea or visited[px..":"..py] or nowVisible(px,py)) then markerOps.serviceBadge(xx,yy,r,aa,service) end
              elseif (isGift or isPokemon) and value("show_gift_markers") then
                local xx,yy=x+(px+.5)*sx,y+(py+.5)*sy
                local r,aa=markerOps.styled("important",math.max(2.5,math.min(sx,sy)*.68),a)
                if inside(xx,yy,r+1) and (not darkArea or visited[px..":"..py] or nowVisible(px,py)) then if isPokemon then markerOps.pokemonEventGlyph(xx,yy,r,aa) else markerOps.giftGlyph(xx,yy,r,aa) end end
              elseif (pending=="trade" and value("show_trade_markers")) or (pending=="event" and not isGift and not isPokemon and value("show_event_npcs")) then
                local k=pending
                local xx,yy=x+(px+.5)*sx,y+(py+.5)*sy
                local r,aa=markerOps.styled("important",math.max(2.5,math.min(sx,sy)*.68),a)
                if inside(xx,yy,r+1) and (not darkArea or visited[px..":"..py] or nowVisible(px,py)) then
                  if k=="trade" then markerOps.tradeNpcGlyph(xx,yy,r,aa) else markerOps.pendingBadge(xx,yy,r,aa,"event") end
                end
              elseif visible then
              local r,a=markerOps.styled(trainer and "trainer" or battleActor and "defeated" or "npc",math.max(rematch and 3 or 2,math.min(sx,sy)*(rematch and .53 or .38)),a)
              local xx,yy=x+(px+.5)*sx,y+(py+.5)*sy
              if inside(xx,yy,r+1) then
              if rematch then markerOps.rematchGlyph(xx,yy,r,a)
              else color(outline,a); g.circle("fill",xx,yy,r+1)
              color(c,a); g.circle("fill",xx,yy,r) end
              end
              end
            end
          end
        end
      end
    end)
    if not okActors and not actorWarned then actorWarned=true; mod.log:warn("CP03 actors: %s",tostring(actorError)) end
    end -- ordinary positional markers are suppressed in Hidden view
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
    drawGrid()
    local hiddenCoins
    if hiddenMode then
      -- Square map remains recognisable: dim the actual terrain and fog,
      -- then paint brilliant pulses at real hidden-item coordinates.
      color({.025,.055,.035},a*.78);g.rectangle("fill",bx,by,rw*u,rh*u)
      local _,coins=drawHiddenTargets(false);hiddenCoins=coins
    end
    -- R10: discrete dots or alternating footprints, with independent color and outline.
    if not hiddenMode and value("trail") then
      local cell=math.min(sx,sy)
      -- Preserve existing size preferences, but constrain the footprint to a
      -- small fraction of each tile even for migrated 300% settings.
      local r=math.min(cell*.14,math.max(cell*.045,cell*.067*opt("local_trail_size")/100))
      local first=math.max(1,#trail-opt("local_trail_length")+1)
      local feet=opt("local_trail_style")==1
      local ink=({{1,.88,.55},{1,.24,.22},{.25,.85,.37},{.22,.62,1},{1,1,1},{.85,.40,1}})[opt("local_trail_color")+1]
      local outline=opt("local_trail_outline_width")/100
      local outlineAlpha=opt("local_trail_outline_alpha")/100
      local contrast=opt("local_trail_color")==1 and {1,1,1} or {.05,.08,.06}
      for i=first,#trail do
        local q=trail[i]; local px,py=x+(q.x+.5)*sx,y+(q.y+.5)*sy
        local fade=a*(.28+.72*(i-first+1)/math.max(1,#trail-first+1))
        local alpha=fade*opt("local_trail_alpha")/100
        local function borderDot(xx,yy,rr)
          local width=r*outline*.7
          if width<=0 or outlineAlpha<=0 then return end
          color(contrast,fade*outlineAlpha)
          g.setLineWidth(width);g.circle("line",xx,yy,rr+width/2+cell*opt("local_trail_gap")/100);g.setLineWidth(1)
        end
        if q.mode=="bike" or q.mode=="surf" then
          if inside(px,py,r*2+cell*opt("local_trail_gap")/100) and (not darkArea or visited[q.x..":"..q.y]) then
            markerOps.transportGlyph(g,q,px,py,r,ink,alpha,contrast,fade,outline,outlineAlpha,cell*opt("local_trail_gap")/100)
          end
        elseif feet then
          local prev=trail[i-1]; local dx,dy=0,1
          if prev and math.abs(q.x-prev.x)+math.abs(q.y-prev.y)==1 then dx,dy=q.x-prev.x,q.y-prev.y end
          local sign=i%2==0 and 1 or -1
          px=px-dy*cell*.10*sign; py=py+dx*cell*.10*sign
          if inside(px,py,r*2) and (not darkArea or visited[q.x..":"..q.y]) then
            borderDot(px,py,r*.78)
            borderDot(px+dx*r*.95,py+dy*r*.95,r*.48)
            color(ink,alpha);g.circle("fill",px,py,r*.78)
            g.circle("fill",px+dx*r*.95,py+dy*r*.95,r*.48)
          end
        elseif inside(px,py,r*(.82+outline*.7)+cell*opt("local_trail_gap")/100) and (not darkArea or visited[q.x..":"..q.y]) then
          borderDot(px,py,r*.82)
          color(ink,alpha);g.circle("fill",px,py,r*.82)
        end
      end
    end
    if not hiddenMode and value("local_waypoints") then
      for _,q in pairs(waypoints[id] or {}) do
        local px,py=x+(q.x+.5)*sx,y+(q.y+.5)*sy; local r=math.max(3,math.min(sx,sy)*.45)
        if inside(px,py,r+1) then color({.08,.10,.15},a); g.polygon("fill",px,py-r-1,px+r+1,py,px,py+r+1,px-r-1,py)
          color({.9,.35,.85},a); g.polygon("fill",px,py-r,px+r,py,px,py+r,px-r,py) end
      end
    end
    -- Directional indicators for declared map connections, not exact exit coordinates unless supplied.
    if not hiddenMode and value("exits") and not darkArea and not value("local_known_exits") then pcall(function()
      local def=game.overworld.map.def
      local connections=def.connections or o.connections or {}
      for key,c in pairs(connections) do
        local d=tostring(type(c)=="table" and (c.direction or c.dir or key) or key):lower()
        local dx,dy=0,0
        if d=="north" or d=="up" then dy=-1 elseif d=="south" or d=="down" then dy=1 elseif d=="west" or d=="left" then dx=-1 elseif d=="east" or d=="right" then dx=1 end
        if (dx~=0 or dy~=0) and c~=false then
          local r,aa=markerOps.styled("connection",math.max(3,math.min(sx,sy)*.55),a)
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
      local r,aa=markerOps.styled("player",math.max(2,math.min(sx,sy)*.45),a)
      if not value("player_direction") or not markerOps.directionalArrow(px,py,r,aa,pos.direction or pos.facing,{1,.25,.22}) then dot(px,py,r,aa) end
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
      appendAreaCounts(parts)
      if hiddenCoins~=nil then
        parts[#parts+1]=string.format("COINS=%d",hiddenCoins)
        if hiddenCoins>0 and not bagHas(game,"COIN_CASE") then parts[#parts+1]="NEED COIN CASE" end
      end
      if value("local_hm_status") then
        local ready={}; for _,hm in ipairs({"cut","strength","surf","flash","dig","teleport"}) do if fieldActions and fieldActions[hm] then ready[#ready+1]=hm:upper() end end
        if #ready>0 then parts[#parts+1]="READY: "..table.concat(ready,"/") end
      end
      if value("local_rope_count") then
        local inv=game.save and game.save.inventory
        local n=type(inv)=="table" and inv.ESCAPE_ROPE
        if type(n)=="number" then parts[#parts+1]="ROPE="..n elseif n==true then parts[#parts+1]="ROPE=1" elseif type(inv)=="table" and n==nil then parts[#parts+1]="ROPE=0" end
      end
      decoration(lx,ly,lw,circular and radius*2 or rh*u,"local",hiddenMode and "HIDDEN | "..areaName(game,pos) or finderView=="ground" and "GROUND | "..areaName(game,pos) or areaName(game,pos),table.concat(parts," | "),circular,roundedLocal and localCornerRadius or 0)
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
  local nativePaletteShader, nativePaletteTried
  local function nativePalette(game)
    local ok,fx=pcall(require,"src.render.PaletteFX")
    if not ok then fx=nil end
    local pal; if fx then local good,c=pcall(function() return fx.effectiveColors(fx.pal(game.data,"TOWNMAP")) end); if good then pal=c end end
    if not pal and townMapViewer and townMapViewer.game==game and townMapViewer.sgbPalettes then local good,z=pcall(townMapViewer.sgbPalettes,townMapViewer,game); if good and z and z[1] then pal=z[1].colors end end
    if not pal then local p=game.data and game.data.palettes; pal=p and p.palettes and p.palettes.TOWNMAP end
    if type(pal)~="table" or type(pal[4])~="table" then return nil end
    if not nativePaletteTried then
      nativePaletteTried=true
      local good,sh=pcall(g.newShader,[[extern vec3 shades[4];
        vec4 effect(vec4 tint, Image tex, vec2 uv, vec2 screen){
          vec4 p=Texel(tex,uv);
          vec3 c=p.r>.83?shades[0]:(p.r>.5?shades[1]:(p.r>.17?shades[2]:shades[3]));
          return vec4(c,p.a)*tint;
        }]])
      if good then nativePaletteShader=sh end
    end
    if not nativePaletteShader then return nil end
    local c={}; for i=1,4 do c[i]={pal[i][1]/255,pal[i][2]/255,pal[i][3]/255} end
    local good=pcall(function() nativePaletteShader:send("shades",c[1],c[2],c[3],c[4]) end)
    return good and nativePaletteShader or nil
  end
  local playerArt,playerData,playerWalk
  local function playerMarker(game)
    local walk=game.data and game.data.field and game.data.field.playerSprites and game.data.field.playerSprites.walk
    if townMapViewer and townMapViewer.game==game and townMapViewer.playerSheet and (walk=="SPRITE_RED" or walk==nil) then return townMapViewer.playerSheet,townMapViewer.playerQuad end
    if playerData==game.data and playerWalk==walk then return playerArt and playerArt.img,playerArt and playerArt.quad end
    playerData=game.data;playerWalk=walk;playerArt=nil
    local ok,img,quad=pcall(function()
      local fx=require("src.render.PaletteFX");local sr=require("src.render.SpriteRenderer")
      local f=game.data.field or {};local sp=f.playerSprites or {};local sprites=game.data.sprites or {}
      local def=sprites[sp.walk or "SPRITE_RED"] or sprites.SPRITE_RED
      if not def then return end
      local colors,group
      if fx.usesGbcPack() then colors,group=fx.spriteObp(def,"player") end
      if not colors then if fx.usesSpriteObp() then colors,group=fx.ogObjNormal() else colors,group=fx.dmgObjLit() end end
      local im=sr.obpImage(def.image,colors,group)
      return im,g.newQuad(0,0,16,16,im:getDimensions())
    end)
    if ok and img and quad then playerArt={img=img,quad=quad};return img,quad end
    local rawOk,raw,rawQuad=pcall(function()
      local field=game.data.field or {};local sp=field.playerSprites or {};local defs=game.data.sprites or {}
      local def=defs[sp.walk or "SPRITE_RED"] or defs.SPRITE_RED
      local path=def and def.image and def.image.path
      if type(path)~="string" then return end
      local im=g.newImage(path);return im,g.newQuad(0,0,16,16,im:getDimensions())
    end)
    if rawOk and raw and rawQuad then playerArt={img=raw,quad=rawQuad};return raw,rawQuad end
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
      local cursor
      if bg.cursor and type(bg.cursor.path)=="string" then
        local ok,image=pcall(g.newImage,bg.cursor.path); if ok then cursor=image end
      end
      return {img=img,quads=quads,map=bg.map,cursor=cursor}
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
      elseif k==2 then doorGlyph(xx,yy,r,aa,nil,true)
      elseif k==3 then trophyGlyph(xx,yy,r,aa)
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
    else
      local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
      u=math.min(W,H)*opt("world_size")/2000
      a=opt("world_alpha")/100
    end
    if u<=0 then return end
    local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
    if not preview then
      local m=safeMargin(W,H,opt("world_margin"))
      local box=safeBox(W,H,m)
      local p,attach=mapSlot("world",mode,value("swap"),opt("world_attach"))
      local px,py=anchor(p)
      if attach>0 and localBounds then
        local gap=math.max(math.min(W,H)*.025,math.min(W,H)*opt("world_link_gap")/100)
        box=sideBox(box,localBounds,attach,gap)
        u=linkedSpan(W,H,localBounds.right-localBounds.left,localBounds.bottom-localBounds.top)/20
        px,py=.5,.5
        if attach==1 then py=0 elseif attach==2 then py=1 elseif attach==3 then px=0 else px=1 end
      end
      x,y,u=fitDecorated("world",20,18,box,false,u,px,py)
    end
    if u<=0 then return end
    local worldBounds=decoratedBounds("world",x,y,20*u,18*u,false)
    if not preview then worldBounds.kind="world";worldBounds.both=mode==3 end
    hudBounds[#hudBounds+1]=worldBounds
    local rounded=value("world_corners")
    local worldRadius=math.min(20*u,18*u)*opt("world_corner_radius")/100
    if rounded then color({.12,.18,.14},a); g.rectangle("fill",x-2,y-2,20*u+4,18*u+4,worldRadius+2) else frame(x,y,20*u,18*u,a) end
    local viewX,viewY,viewU=x,y,u
    local zoom=preview and math.max(1,opt("start_world_zoom")/100) or 1
    local clipped=rounded or zoom>1
    if clipped then
      g.stencil(function() g.rectangle("fill",viewX,viewY,20*viewU,18*viewU,rounded and worldRadius or 0) end,"replace",1); g.setStencilTest("equal",1)
    end
    if zoom>1 then
      local cx,cy=coords(locations[pos.mapId]); cx,cy=(cx or 7.5)+2.5,(cy or 7.5)+1.5
      u=viewU*zoom
      x=clamp(viewX+10*viewU-cx*u,viewX+20*viewU-20*u,viewX)
      y=clamp(viewY+9*viewU-cy*u,viewY+18*viewU-18*u,viewY)
    end
    local classic=opt("world_art_style")==1
    local function finish()
      if clipped then g.setStencilTest() end
      decoration(viewX,viewY,20*viewU,18*viewU,"world","KANTO",areaName(game,pos),false,rounded and worldRadius or 0)
    end
    color(classic and {1,1,1} or (value("world_color") and {.27,.55,.76} or {.7,.7,.7}),a); g.rectangle("fill",x,y,20*u,18*u)
    local native = nativeArt(tm)
    if native and not artFailed then
      local ok = pcall(function()
        g.setColor(1,1,1,a)
        local sh=classic and nativePalette(game) or (not classic and value("world_color") and worldShader()); if sh then g.setShader(sh) end
        for i,t in ipairs(native.map) do
          if i<=360 and native.quads[t] then
            g.draw(native.img,native.quads[t],x+((i-1)%20)*u,y+math.floor((i-1)/20)*u,0,u/8,u/8)
          end
        end
      end)
      g.setShader()
      if ok then
        local cx,cy=coords(locations[pos.mapId])
        if classic then
          -- Draw the runtime's unmodified Town Map art/cursor, not mod artwork.
          if value("show_world_player") and cx and cy then
            g.setColor(1,1,1,a)
            local sheet,quad=playerMarker(game)
            if sheet and quad then g.draw(sheet,quad,x+(cx+1.5)*u,y+(cy+.625)*u,0,u/8,u/8)
            elseif native.cursor then g.draw(native.cursor,x+(cx+1.5)*u,y+(cy+.625)*u,0,u/8,u/8)
            else color({.12,.12,.12},a); g.rectangle("line",x+(cx+2)*u,y+(cy+1)*u,u,u) end
          end
        else
          if value("show_world_player") and cx and cy then dot(x+(cx+2)*u,y+(cy+1)*u,styled("world_player",math.max(2,u*.38),a)) end
        end
        worldIcons(locations,x,y,u,a)
        worldNames(locations,x,y,u,a,pos.mapId)
        finish()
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
    color(not classic and value("world_color") and {.47,.68,.36} or {.45,.45,.45},a)
    for key in pairs(seen) do
      local cx,cy=key:match("([^:]+):([^:]+)"); cx,cy=tonumber(cx),tonumber(cy)
      g.rectangle("fill",x+(cx+1.75)*u,y+(cy+.75)*u,1.5*u,1.5*u)
    end
    for key,kind in pairs(seen) do
      local cx,cy=key:match("([^:]+):([^:]+)"); cx,cy=tonumber(cx),tonumber(cy)
      color(not classic and value("world_color") and (kind==1 and {.94,.83,.49} or {.95,.65,.18}) or (kind==1 and {.85,.85,.85} or {.3,.3,.3}),a)
      g.rectangle("fill",x+(cx+2)*u,y+(cy+1)*u,u,u)
    end
    worldIcons(locations,x,y,u,a)
    local cx,cy=coords(locations[pos.mapId])
    if value("show_world_player") and cx and cy then dot(x+(cx+2.5)*u,y+(cy+1.5)*u,styled("world_player",math.max(2,u*.38),a)) end
    worldNames(locations,x,y,u,a,pos.mapId)
    finish()
  end
  local function previewMap(game,vp,pos)
    local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
    if W/H<1.5 then return end
    local radarVisible=value("start_radar_hud") and dexUnlocked[game.save]
    local sidebar=radarVisible and W*opt("start_radar_column_width")/100 or 0
    local localFirst=(custom.start_preview_mode==1) or mapItemfinderActive(game,value("start_local_itemfinder"),value("start_local_itemfinder_first"))
    local showLocal=(previewLocal ~= localFirst)
    local p=showLocal and "local" or "world"
    previewScope=p; previewHeight=H
    local safe=math.max(safeMargin(W,H,opt("start_map_margin")),safeMargin(W,H,opt(p.."_margin")))
    local mapLeft=sidebar+safe; local mapRight=W*.765-safe
    local available=mapRight-mapLeft
    if available<8 then previewScope=nil; previewHeight=nil; return end
    local scale=opt(p=="local" and "start_local_scale" or "start_world_scale")/100
    local auto
    if showLocal then auto=value("local_size_auto") else auto=value("world_auto_size") and not value("world_fixed_size") end
    local arrowAlpha=opt("start_arrow_alpha")/100
    local arrowSize=math.min(available*.18,math.max(3,H*.024)*opt("start_arrow_scale")/100)
    local arrowReserve=arrowAlpha>0 and arrowSize*1.72+H*.008 or 0
    local maxW=math.max(1,available-2*arrowReserve)
    local maxH=math.max(8,H-2*safe)
    local factor=math.min(1,showLocal and scale or (auto and 1 or scale))
    if not showLocal then factor=factor*math.min(1,opt("start_world_zoom")/100) end
    local pw,ph=maxW*factor,maxH*factor
    local box={x=mapLeft+(available-pw)/2,y=(H-ph)/2,w=pw,h=ph}
    startRadarSlot=nil
    if radarVisible then local m=safeMargin(W,H,opt("start_radar_margin")); if sidebar>2*m then startRadarSlot={x=m,y=m,w=sidebar-2*m,h=H-2*m} end end
    local bounds
    if showLocal then localMap(game,vp,pos,box); bounds=box.actual
    else
      local x,y,u=fitPreview("world",20,18,box,false)
      if u>0 then worldMap(game,vp,pos,{x=x,y=y,u=u}); bounds={x=x,y=y,w=20*u,h=18*u} end
    end
    if bounds and startRadarSlot then
      local _,_,_,bottom=decorationExtents(p,bounds.w,bounds.h,showLocal and value("circle_map"))
      -- The column starts at the upper safe edge and may grow only to the
      -- decorated map's bottom edge, never past the screen safe area.
      startRadarSlot.h=math.min(startRadarSlot.h,math.max(1,bounds.y+bounds.h+bottom-startRadarSlot.y))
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
    main={{"OVERWORLD MINI MAPS","overworldpage"},{"START MENU MAP","startmenupage"},{"CUSTOMIZE MENU","customize_menu"},{"RESTORE DEFAULTS","reset"}},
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
    
    localmap={{"SIZE","local_size",15,65,5},{"OPACITY","local_alpha",20,100,5},{"POSITION PRESET","local_corner",0,4,1},{"POSITION X","local_x",0,100,1},{"POSITION Y","local_y",0,100,1},{"AUTO PALETTE","auto_palette"},{"HIGH DETAIL","detail"},{"FIXED MAP SIZE","fixed_map_size"},{"AUTO SIZE","local_auto_size"},{"TRAIL","trail"},{"FOG OF WAR","fog"},{"BACK","back"}},
    worldmap={{"SIZE","world_size",15,60,5},{"OPACITY","world_alpha",20,100,5},{"ATTACH TO LOCAL","world_attach",0,4,1},{"POSITION PRESET","world_corner",0,4,1},{"POSITION X","world_x",0,100,1},{"POSITION Y","world_y",0,100,1},{"WORLD COLOR","world_color"},{"WORLD ICONS","world_icons"},{"WORLD PLAYER","show_world_player"},{"LINK GAP","world_link_gap",0,10,1},{"AUTO SIZE","world_auto_size"},{"FIXED SIZE","world_fixed_size"},{"BACK","back"}},
    markerpage={{"NPCS","show_npcs"},{"EVENT NPCS","show_event_npcs"},{"GIFT NPCS","show_gift_markers"},{"TRADE MARKERS","show_trade_markers"},{"RIVAL","show_rival"},{"TALL GRASS","show_tall_grass"},{"TRAINERS","show_trainers"},{"DEFEATED TRAINERS","show_defeated"},{"GROUND ITEMS","show_items"},{"LOCAL PLAYER","show_player"},{"AREA NAMES","show_names"},{"ENTRANCES","markers"},{"MAP CONNECTIONS","exits"},{"PLAYER DIRECTION","player_direction"},{"EXPLORATION %","exploration_progress"},{"BUILDINGS","buildingpage"},{"OBSTACLES","obstaclepage"},{"MARKER STYLES","stylepage"},{"BACK","back"}},
    obstaclepage={{"STRENGTH BOULDERS","show_boulders"},{"CUT TREES","show_cut"},{"HOLES","show_holes"},{"STAIRS","show_stairs"},{"ELEVATORS","show_elevators"},{"BACK","back"}},
    buildingpage={{"HEALING SERVICES","show_centers"},{"SHOPS / DEVICES","show_marts"},{"GYMS","show_gyms"},{"PENDING EVENT DOORS","important_doors"},{"OTHER ENTRANCES","show_other_warps"},{"BACK","back"}},
    legendpage={{"MAP% = EXPLORED AREA","legend_map"},{"C = COLLECTABLE ITEMS","legend_c"},{"T = AVAILABLE TRAINERS","legend_t"},{"E = EVENTS","legend_eq"},{"? COUNT = HIDDEN ITEMS","legend_hidden"},{"! = PENDING EVENT","legend_event"},{"? DOOR = PENDING TRADE","legend_trade"},{"LINKED HANDHELDS = TRADE NPC","legend_link"},{"BLUE ARROW = RIVAL","legend_rival"},{"YELLOW / WHITE = TRAINERS","legend_trainers"},{"R = REMATCH AVAILABLE","legend_rematch"},{"L = GYM LEADER","legend_leader"},{"GOLD CUP = LEAGUE","legend_league"},{"E1-E4 / C = LEAGUE TRAINERS","legend_elite"},{"DOOR / CAVE = ENTRANCE","legend_entrance"},{"RED CROSS = HEAL","legend_heal"},{"BLUE M = SHOP / DEVICE","legend_shop"},{"PRESENT = PENDING ITEM GIFT","legend_gift"},{"POKE BALL = PENDING POKEMON","legend_pokegift"},{"COUNTS: CURRENT AREA","legend_scope"},{"B: RETURN TO SETTINGS","back"}}
  }
  -- Optional quick menu: keeps the complete settings menu always accessible.
  local quickCatalog={
    {"START MENU MAP","start_preview_mode"},{"DISPLAY MODE","mode"},{"MAP STYLE","circle_map"},
    {"LOCAL MAP","local"},{"WORLD MAP","world"},{"SWAP POSITION","swap"},
    {"CENTER PLAYER","center_player"},{"FIXED MAP SIZE","fixed_map_size"},
    {"ZOOM MODE","zoom_mode"},{"OUTDOOR TILES","zoom_tiles"},{"INDOOR TILES","zoom_indoor"},
    {"MAP MARKERS","markerpage"},{"RADAR SETTINGS","radarpage"}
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
  for i=#pages.startradarconfig,1,-1 do local k=pages.startradarconfig[i][2]; if k=="start_radar_horizontal" or k=="start_radar_x" or k=="start_radar_y" or k=="start_radar_corner" or k=="start_radar_fill_rows" or k=="start_radar_content_align" then table.remove(pages.startradarconfig,i) end end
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
  for _,pair in ipairs({{"localmap","local_size_auto","fixed_map_size","local_auto_size","zoom_mode","zoom_tiles","zoom_indoor"},{"startlocalpage","start_local_size_auto","start_local_fixed_size","start_local_auto_size","start_zoom_mode","start_zoom_tiles","start_zoom_indoor"}}) do
    local page=pages[pair[1]]
    local removed={};for i=2,#pair do removed[pair[i]]=true end
    for i=#page,1,-1 do if removed[page[i][2]] then table.remove(page,i) end end
    page[#page+1]={"MAP SIZE",pair[2]}
    page[#page+1]={"VIEW RANGE",pair[5],0,1,1}
    page[#page+1]={"OUTDOOR VIEW (TILES)",pair[6],8,48,2}
    page[#page+1]={"INDOOR VIEW (TILES)",pair[7],8,48,2}
  end
  for i=#quickCatalog,1,-1 do if quickCatalog[i][2]=="fixed_map_size" then quickCatalog[i]={"MAP SIZE","local_size_auto"} end end
  table.insert(pages.worldmap,1,{"MAP ARTWORK","world_art_style",0,1,1})
  table.insert(pages.startworldpage,1,{"MAP ARTWORK","start_world_art_style",0,1,1})
  table.insert(pages.startworldpage,2,{"MAP ZOOM","start_world_zoom",60,200,10})
  table.insert(pages.main,1,{"MENU SIZE","menu_layout",0,2,1})
  table.insert(pages.main,2,{"GLOBAL BORDERS","globalborders"})
  table.insert(pages.main,3,{"FIELD SHORTCUTS","fieldshortcuts"})
  table.insert(pages.main,4,{"LANGUAGE","cp_language"})
  table.insert(pages.overworldpage,5,{"L2 / R2 MAP ZOOM","trigger_zoom"})
  pages.globalborders={{"LINK ALL BORDERS","link_borders"},{"OPACITY","border_alpha",0,100,5},{"THICKNESS / SIZE","border_size",50,160,5}}
  local advancedUnlocked,advancedView=false,false
  local advancedParents={localadvanced="localmap",worldadvanced="worldmap",startlocaladvanced="startlocalpage",startworldadvanced="startworldpage",radaradvanced="radarpage",startradaradvanced="startradarconfig",startmenuadvanced="startmenupage"}
  for adv,parent in pairs(advancedParents) do
    local basic,advanced={},{}
    for _,r in ipairs(pages[parent]) do
      local k=r[2]
      if k=="back" or k=="reset" or k=="reset_page" or k=="customize_menu" then
      elseif r[1]=="SIZE" or r[1]=="MAP SCALE" or r[1]=="MAP ARTWORK" or r[1]=="MAP ZOOM" or r[1]=="OPACITY" or r[1]=="MAP STYLE" or r[1]=="DISPLAY MODE" or r[1]=="RADAR HUD" or r[1]=="ENCOUNTER SEARCH" or r[1]=="LAYOUT" or r[1]=="LABELS" or r[1]=="LABEL SETTINGS" or r[1]=="LOCAL MAP" or r[1]=="WORLD MAP" or r[1]=="RADAR CONFIG" or r[1]=="START MENU MAP" or r[1]=="FOG OF WAR" or r[1]=="MARKERS" then basic[#basic+1]=r
      else advanced[#advanced+1]=r end
    end
    if parent=="startmenupage" then
      advanced[#advanced+1]={"SAFE MARGIN","start_map_margin",5,10,1}
      -- R33: hide the hub's master switch behind the existing advanced page.
      -- Do not add another top-level entry or a shortcut to the quick menu.
      advanced[#advanced+1]={"DEXNAV","dexnav_enabled"}
    end
    local mkp=({localmap="local",worldmap="world",startlocalpage="start_local",startworldpage="start_world"})[parent]
    if mkp then advanced[#advanced+1]={"SCREEN MARGIN",mkp.."_margin",5,10,1} end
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
      if not (advancedUnlocked and advancedView) then
        if advancedParents[k] or k=="radar_secret" or k=="customize_menu" or k=="globalborders" or k=="reset" or k=="reset_page" or k=="quick_mode" or k=="quickpage" or k=="allsettings" or k=="unlock_help" or k:match("^quickitem:") or k:match("markerpage$") or k:match("worldmarkers$") or k:match("labelpage$") then show=false end
      end
      if borderControl(k) and value("link_borders") then show=false end
      -- Customize controls the main menu itself; never hide the recovery entry.
      if not compactPages[page] and page~="customize_menu" and page~="quickpage" and k~="menu_layout" and k~="globalborders" and k~="customize_menu" and k~="reset" and k~="reset_page" and custom.menuHidden and custom.menuHidden[page=="fullmain" and "main" or page] and custom.menuHidden[page=="fullmain" and "main" or page][k] then show=false end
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
      if base:match("^local_grid") then
        local dr=page:match("^start") and value("start_circle_map") or (not page:match("^start") and value("circle_map"))
        if not dr then show=false end
      end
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
      swap="BOTH: exchange the configured map positions, or reverse the linked direction. Single-map modes keep their own positions.",
      trail="Show the recent player movement trail on the local map.",
      local_dark_mode="OFF: normal fog. CLASSIC: short radius. DYNAMIC: expand the radius when FLASH is detected.",
      local_flash_state="AUTO: inspect native runtime if exposed; otherwise assume dark. DARK or LIT: manual override for older engines.",
      local_dark_radius="Reveal this many cells around the player in dark caves.",
      local_flash_radius="Reveal this many cells after FLASH in dynamic mode.",
      local_dark_memory="Dim explored cells outside the current light radius.",
      local_trail_connect="Legacy setting retained in saves; R9 trail never draws connecting lines.",
      local_trail_style="Walk: dots or footsteps. Bike: tire tracks. Surf: waves. Separate profile styling.",
      local_trail_color="Choose one of six trail colors.",
      local_trail_outline_alpha="Independent opacity of the trail contrast outline.",
      local_trail_outline_width="Width of the outline compared with the trail dot; zero disables it.",
      local_trail_gap="Separation from the trail contrast outline, in percent of one tile.",
      local_grid="Dragon only: show the radar grid.",
      local_grid_size="Dragon grid spacing in map cells; smaller means denser grid.",
      local_grid_alpha="Independent grid opacity.",
      local_itemfinder="Requires actual use of the Itemfinder in the Bag. Area counters do not require activation.",
      local_itemfinder_view="AUTO: Ground in Classic, Hidden in Dragon. GROUND: show uncollected visible items on the normal map. HIDDEN: dark map with pulsing hidden items and coins only.",
      local_itemfinder_bag="Use the native Itemfinder in the Bag: GROUND > HIDDEN > OFF. Bag position cannot activate it. Selected profiles with this shortcut enabled follow the same view. Native item use is retained.",
      local_itemfinder_first="Automatic activation is disabled. Use the actual Itemfinder to enable or cycle its view.",
      local_size_auto="AUTO crops the manual range to the map extent; FIXED keeps the chosen manual tile span. Adaptive range and CENTER PLAYER are independent; SIZE limits the complete HUD.",
      world_zoom="Zoom the visible World Map in the Start menu.",
      quickrestore="Restore the default menu order.",allsettings="Open all map and radar settings.",
      legend_map="Percentage of actual map cells explored.",legend_c="Visible uncollected items.",legend_t="Available trainers.",legend_eq="Recognized events in the current area.",legend_hidden="Remaining hidden items.",legend_scope="Counts apply to the current area.",legend_event="An unfinished native event; the symbol disappears after completion.",legend_trade="A door leading to an unfinished in-game trade, not a hidden item.",legend_link="Two linked handhelds mark the NPC offering an unfinished trade.",legend_rival="Blue arrow follows the live rival direction. Observed footsteps are black with a white outline.",
      legend_trainers="Warm yellow: unbeaten. White: beaten. Bright yellow R: verified rematch.",legend_rematch="Yellow R appears only when the Battle Edition confirms the rematch is currently available. During cooldown the normal defeated marker returns.",
      legend_leader="Orange L: undefeated leader; white: defeated; yellow R: actual rematch available. Gym doors use type colors.",
      legend_league="Gold trophy on dark green marks the League.",
      legend_elite="Black star circle E1-E4: the Elite Four. Blue star C: current-run Champion before victory.",
      legend_entrance="Wooden door and rocky arch mark ordinary and cave entrances.",legend_heal="White square with red cross marks active healing services.",legend_shop="Blue M marks verified sellers, vending devices, prize counters and available slot machines.",legend_gift="Gift box marks a pending item reward; disappears when received.",legend_pokegift="Poke Ball marks a pending Pokemon gift or recognized one-time Pokemon encounter; disappears when completed.",
      start_local_trail_style="Walk: dots or footsteps. Bike: tire tracks. Surf: waves.",
      world_art_style="Exploration overlays or the live game's original Town Map art without our labels and icons.",
      start_world_art_style="Choose original Town Map or Exploration artwork for Start only.",
      start_world_zoom="60-100% zoom out; above 100% zoom into current location inside a fixed, safely clipped frame.",
      local_known_exits="Display only visited warp markers; suppress generic directional arrows.",
      local_hm_status="Show the field action availability reported by the engine, when accessible.",
      local_rope_count="Display Escape Rope inventory count, not permission to escape.",
      r5_preset_classic="Apply a minimal navigation preset to this profile. Existing map and HUD styling is retained.",
      r5_preset_explorer="Enable trail, dynamic cave lighting, discovered exits and waypoints for this profile.",
      r5_preset_navigator="Enable Explorer features plus available field actions and Escape Rope count.",
      r5_waypoint="Toggle a marker at the player's current tile. Shared map data, independent visibility.",
      r5_clear_waypoints="Remove all manual waypoints in the current area.",
      menu_layout="Full screen fills the viewport; Auto fits the current content; Fixed uses one centered panel size across the mod.",
      globalborders="Synchronize all map frame and label border opacity and thickness. Turn linking off to restore independent controls.",
      link_borders="On applies the same opacity and size to all Local and World frames and label backgrounds; individual choices are preserved.",
      border_alpha="Shared frame and label-background opacity.",
      border_size="Shared relative frame thickness and label bar height. Dragon rings use two-thirds of this value, rounded to the nearest 10%.",
      radar_attach_local="BOTH: follow the top-left rendered map, Local or World, and prefer its right side. LOCAL: follow Local. OFF keeps your selected corner and avoids the map HUDs.",
      local_trail_gap="Gap between a trail dot and its contrast ring, as a percentage of a tile.",
      local_rival_trail="Show only the rival's observed movement, in black with a white ring and 1% space.",
      radar_margin="Minimum screen inset for the radar, at least five percent of the shorter screen dimension.",

      radar_group_gap="Spacing between encounter biome blocks.",
      markers="Show entrance and other map markers.",
      exits="Show directional connections to neighboring maps.",
      important_doors="Highlight entrances associated with important NPCs or events.",
      radar_hud="Show or hide the encounter radar HUD in this display environment.",
      radar_padding="Adjust the internal margins around radar text and percentages.",
      radar_round="Round the corners of the radar background.",
      start_preview_mode="Choose the initial map in START, or OFF. Using Itemfinder opens the configured Local preview. LEFT / RIGHT switches maps.",
      circle_map="CLASSIC uses a rectangular local map. DRAGON uses a circular map. Each style keeps its own settings.",
      fixed_map_size="Keep a fixed local viewport instead of cropping to the map extent.",
      local_fixed_size="Keep a fixed local viewport; unlocks the preview zoom and centering controls.",
      world_fixed_size="Use a fixed world-map footprint instead of auto sizing.",
      center_player="Keep the player at the exact center of the Local Map, even with Adaptive range or at map edges.",
      zoom_mode="MANUAL uses the chosen tile span. ADAPTIVE fills one dimension and scrolls long areas; large balanced maps can zoom out with CENTER PLAYER off. HUD size stays independent.",
      zoom_tiles="Reference number of outdoor tiles displayed.", zoom_indoor="Reference number of indoor tiles displayed.",
      fog="Shade areas that have not been explored. This is independent of the other display profile.",
      fog_alpha="Set the darkness of unexplored map areas.", fog_radius="Number of tiles revealed around the player.",
      fog_complete="Allow the map to become fully revealed after reaching the completion threshold.",
      fog_threshold="Exploration percentage needed for automatic full reveal.",
      radar_fit="ON: fit the width to visible text. OFF: keep the manual width / START column. Height always follows displayed rows.",
      radar_horizontal="Choose horizontal encounter groups or a vertical list in the Overworld.",
      radar_fill_rows="Spread rows across the full START column. Overrides fit-to-content height while enabled.",
      radar_content_align="Align the radar content at the top, center or bottom of the reserved column.",
      radar_column_width="Maximum width of the left column; the map uses the remaining central area.",
      radar_terrain_color="Intensity of the distinct colors for grass, caves, indoor encounters, surf and fishing rods. 0 uses a neutral background.",
      radar_secret="Hide names of unseen species; portraits remain black silhouettes.",
      shortcut_hm="A in front of native cut trees, water or movable boulders opens a YES/NO prompt, only when the HM is usable.",
      cp_language="Switch English / Brazilian Portuguese for new CP menus. Legacy game text stays unchanged.",
      hm_without_teaching="Use HMs in the Bag OR item PC with a compatible party member and the required badge, without teaching the move.",
      field_dig_mode="CLASSIC: learned move. TM REQUIRED: owned TM in Bag/PC + compatible member. FREE: compatible member. Learned moves always work; map restrictions remain.",
      field_teleport_mode="CLASSIC: learned move. TM REQUIRED: owned TM in Bag/PC + compatible member. FREE: compatible member. Learned moves always work; map restrictions remain.",
      trigger_zoom="L2 zooms out, R2 zooms in. Only tile range changes; the HUD size setting is preserved. Turn OFF to use bare trigger registrations, including registered zoom actions.",
      permanent_cut="Outdoor trees you cut remain removed in this save. Grass and Gym plants still follow native behavior.",
      search_enabled="Controls R25 Party affinity. Compatible Items Edition owns the first six Bag slots independently. Without Items, the legacy stone effects remain. BASE > EFFECTIVE odds.",
      radar_auto_size="Automatically scale radar text within the available area. The panel always contracts to its displayed rows, even with AUTO SIZE off.",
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
      show_rival="Show the rival as a blue arrow pointing in their live facing direction.",
      important_doors="Mark entrances with pending verified native events using !; after completion the normal entrance remains.",
      show_event_npcs="Mark NPCs with pending verified events with !.",
      show_gift_markers="Show a gift box for item rewards and Poke Ball for Pokemon gifts or unique encounters. The glyph disappears after completion.",
      show_centers="White square/red cross for recognized active healing NPCs and entrances.",
      show_marts="Blue M for actual shops, selling NPCs, vending machines, prize counters and playable slot machines.",
      show_trade_markers="Mark pending trade doors with ? and trade NPCs with two linked handhelds; both vanish after completion.",
      dexnav_enabled="Replace the native Pokedex menu entry with DexNav after the required items are acquired. If OFF, press SELECT on POKEDEX to reopen DexNav and its settings.",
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
      {"_margin$","Safe margin around this HUD, including external decorations (at least 5%)."},
      {"_map_names$","Show names on the world map itself, independently of its top and bottom captions."},
      {"^radar_rank_","Choose the order of this encounter category in the radar."},
      {"^radar_show_","Show or hide this encounter category in the radar."},
      {"^show_","Show or hide the selected map feature or marker."},
      {"^registered_","LEFT/RIGHT or A cycles owned items, field menus and map style/tile zoom actions. INHERIT uses Overworld; NONE disables. Battle slots accept items only; native Bag confirms use."},
      {"^quickitem:","A toggles visibility; LEFT / RIGHT changes menu order."},
    }
    for _,item in ipairs(patterns) do if key:match(item[1]) then return item[2] end end
    if row[2]=="unlock_help" then return "IN MOD SETTINGS: UP UP DOWN DOWN SELECT. Repeat to lock. All installed advanced module settings are grouped together." end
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
  openSettings=function(game,page,fromDexNav,fromAdvanced)
    loadPreference(game)
    if settings then return end
    advancedView=advancedUnlocked and fromAdvanced==true
    local state={isMenu=true,isOpaque=false,page=page or "main",index=1,root=page or "main",fromDexNav=fromDexNav==true,history={}}
    function state:draw() end
    function state:exit() if settings==self then settings=nil;advancedView=false end end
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
      if k=="unlock_help" and a then self.help={title="ADVANCED / SPOILERS",text=helpFor(r)};return
      elseif k=="cp_language" then
        custom.cp_language=custom.cp_language=="en" and "pt" or "en";cpPortuguese=custom.cp_language=="pt"
        game.cpEditionBridgeV1=game.cpEditionBridgeV1 or {};game.cpEditionBridgeV1.language=custom.cp_language;persist()
      elseif k:match("^registered_") and (self.page=="registereditems" or self.page:match("^reg_")) then
        local choices=Field22.registerable(game,self.page~="reg_wildbattle" and self.page~="reg_trainerbattle");local index=1
        if self.page~="reg_overworld" and self.page~="reg_wildbattle" and self.page~="reg_trainerbattle" then
          choices[1]={id="",label="INHERIT"};table.insert(choices,2,{id="@NONE",label="NONE"})
        end
        for i,r in ipairs(choices) do if (r.id or "")==(custom[k] or "") then index=i;break end end
        local selected=choices[(index-1+(d~=0 and d or 1))%#choices+1]
        put(k,selected.id or "")
      elseif k:match("^quickitem:") and self.page=="customize_menu" then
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
      elseif k:match("_itemfinder_view$") then
        put(k,(opt(k)+(d~=0 and d or 1))%3)
      elseif k=="field_dig_mode" or k=="field_teleport_mode" then
        put(k,(opt(k)+(d~=0 and d or 1))%3)
      elseif k=="zoom_mode" or k=="start_zoom_mode" then
        put(k,(opt(k)+1)%2)
      elseif k=="mode" then mode=(mode+(d~=0 and d or 1))%4
      elseif r[3] then
        local nextValue=clamp(opt(k)+(d~=0 and d or 1)*r[5],r[3],r[4])
        put(k,nextValue)
        local prefix=k:match("^(local)_corner$") or k:match("^(world)_corner$") or k:match("^(radar)_corner$")
        if prefix and nextValue>0 then
          if prefix=="radar" then put("radar_attach_local",false) end
          put(prefix.."_x",(nextValue==1 or nextValue==3) and 4 or 96)
          put(prefix.."_y",(nextValue==1 or nextValue==2) and 4 or 96)
        end
        local axis=k:match("^(local)_[xy]$") or k:match("^(world)_[xy]$") or k:match("^(radar)_[xy]$")
        if axis then put(axis.."_corner",0);if axis=="radar" then put("radar_attach_local",false) end end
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
          elseif key:match("^registered_") then put(key,"")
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
    local f=g.getFont(); local x,y,mw,hUnits,scale=menuViewport(vp,opt("menu_layout"),math.min(8,#rows),true)
    local visible=8; local first=math.max(1,math.min(settings.index-3,#rows-visible+1))
    g.push(); g.translate(x,y); g.scale(scale,scale)
    local title=settings.page=="legendpage" and "MAP SYMBOLS GUIDE" or (settings.page=="main" and "MAP SETTINGS" or (settings.page=="localmap" and "LOCAL MAP SETTINGS" or (settings.page=="worldmap" and "WORLD MAP SETTINGS" or (settings.page=="markerpage" and "MAP MARKERS" or (settings.page=="obstaclepage" and "OBSTACLE MARKERS" or "BUILDING MARKERS")))))
    if settings.page=="quickpage" then title="QUICK SETTINGS" end
    if settings.page=="customize_menu" then title="CUSTOMIZE: A TOGGLE, LEFT/RIGHT MOVE" end
    if settings.page=="fullmain" then title="ALL MAP SETTINGS" end
    local pageTitles={registereditems="REGISTERED ITEMS",fieldshortcuts="FIELD SHORTCUTS",overworldpage="OVERWORLD MINI MAPS",startmenupage="START MENU MAP",startlocalpage="START MENU > LOCAL",startworldpage="START MENU > WORLD",startradarpage="START MENU > RADAR",startlocallabelpage="START > LOCAL > LABELS",startworldlabelpage="START > WORLD > LABELS",radarpage="OVERWORLD > RADAR CONFIG",startradarconfig="START MENU > RADAR CONFIG",startradarorder="START > RADAR > ORDER",startlocaltoplabel="START > LOCAL > TOP LABEL",startlocalbottomlabel="START > LOCAL > BOTTOM LABEL",startworldtoplabel="START > WORLD > TOP LABEL",startworldbottomlabel="START > WORLD > BOTTOM LABEL",localmap="OVERWORLD > LOCAL MAP",worldmap="OVERWORLD > WORLD MAP",markerpage="OVERWORLD > MAP MARKERS",stylepage="OVERWORLD > MARKER STYLES"}
    if pageTitles[settings.page] then title=pageTitles[settings.page] end
    if extraPages[settings.page] then title=pageTitles[settings.page] or settings.page:upper():gsub("_"," ") end
    if settings.page:match("framepage$") or settings.page:match("toplabel$") or settings.page:match("bottomlabel$") then
      local prefix=settings.page:match("^start") and "START" or "OVERWORLD"; local kind=settings.page:find("world",1,true) and "WORLD" or "LOCAL"
      title=prefix.." > "..kind.." > "..(settings.page:match("framepage$") and "FRAME" or settings.page:match("toplabel$") and "TOP LABEL" or "BOTTOM LABEL")
    end
    if settings.page=="customize_menu" then title="CUSTOMIZE > "..tostring(settings.customTarget or "MAIN"):upper() end
    if settings.page=="main" or settings.page=="fullmain" then title="MAP SETTINGS - FIX 9" end
    if advancedParents[settings.page] then
      local env=settings.page:match("^start") and "START" or "OVERWORLD"
      local kind=settings.page:find("radar",1,true) and "RADAR" or (settings.page:find("world",1,true) and "WORLD" or (settings.page:find("local",1,true) and "LOCAL" or "MENU"))
      title=env.." > "..kind.." > ADVANCED"
    elseif settings.page:match("namepage$") then title=(settings.page:match("^start") and "START" or "OVERWORLD").." > WORLD > NAMES"
    elseif settings.page:match("nameappearance$") then title=(settings.page:match("^start") and "START" or "OVERWORLD").." > WORLD > NAME APPEARANCE"
    elseif settings.page:match("worldmarkers$") then title=(settings.page:match("^start") and "START" or "OVERWORLD").." > WORLD > MARKERS" end
    if settings.page=="worldstyles" then title="OVERWORLD > WORLD > MARKERS" elseif settings.page=="startworldstyles" then title="START > WORLD > MARKERS" end
    menuChrome(g,mw,hUnits,title,"D-PAD: ADJUST  A: OPEN  B: BACK  SELECT: HELP",value("link_borders") and opt("border_alpha") or 90,value("link_borders") and opt("border_size") or 90)
    for i=first,math.min(#rows,first+visible-1) do
      local r=rows[i]; local yy=28+(i-first)*20; local k=r[2]; local v=""
      if k:match("^registered_") then
        local id=custom[k]
        v=Field22.registrationLabel(id) or (id=="@NONE" and cpLabel("NONE") or id and id~="" and tostring(id):gsub("_"," ") or (settings.page=="reg_cave" or settings.page=="reg_surf" or settings.page=="reg_forest" or settings.page=="reg_dungeon") and cpLabel("INHERIT") or cpLabel("NONE"))
      elseif k=="start_preview_mode" then v=({"OFF","LOCAL","WORLD"})[(custom.start_preview_mode or 0)+1]
      elseif k=="quick_mode" then v=quickConfig().active and "ON" or "OFF"
      elseif k:match("^quickitem:") then
        local key=k:sub(11); local target=settings.customTarget or "main"
        v=custom.menuHidden and custom.menuHidden[target] and custom.menuHidden[target][key] and "OFF" or "ON"
      elseif k:match("^frame_mode:") then local n,dragon=frameMode(k:sub(12)); v=({"NONE",dragon and "FULL RING" or "FULL SQUARE","ARC"})[n+1]
      elseif k=="unlock_help" then v=advancedUnlocked and "UNLOCKED" or "LOCKED"
      elseif k=="cp_language" then v=custom.cp_language~="en" and "PT-BR" or "ENGLISH"
      elseif k=="circle_map" or k=="start_circle_map" then v=value(k) and "DRAGON" or "CLASSIC"
      elseif k=="mode" then v=modes[mode+1]
      elseif k=="field_dig_mode" or k=="field_teleport_mode" then v=({"CLASSIC","TM REQUIRED","FREE"})[opt(k)+1] or "TM REQUIRED"
      elseif k=="zoom_mode" or k=="start_zoom_mode" then v=({"MANUAL","ADAPTIVE"})[opt(k)+1] or "ADAPTIVE"
      elseif k:match("_art_style$") then v=({"EXPLORATION","TOWN MAP"})[opt(k)+1]
      elseif k:match("_trail_style$") then v=({"DOTS","FOOTSTEPS"})[opt(k)+1]
      elseif k:match("_trail_color$") then v=({"YELLOW","RED","GREEN","BLUE","WHITE","PURPLE"})[opt(k)+1]
      elseif k:match("_size_auto$") then v=value(k) and "AUTO" or "FIXED"
      elseif k:match("_grid_size$") then v=tostring(opt(k)).." tiles"
      elseif k:match("_itemfinder_view$") then v=({"AUTO","GROUND","HIDDEN"})[opt(k)+1]
      elseif k:match("_terrain_mode$") then v=({"LEGACY","SOFT","VIVID"})[opt(k)+1]
      elseif k:match("_name_detail$") then v=({"PLACES","ALL","CURRENT"})[opt(k)+1]
      elseif k:match("_name_style$") then v=({"CLEAN","BOXED","OUTLINED"})[opt(k)+1]
      elseif k:match("_dark_mode$") then v=({"OFF","CLASSIC","DYNAMIC"})[opt(k)+1]
      elseif k:match("_flash_state$") then v=({"AUTO","DARK","LIT"})[opt(k)+1]
      elseif k=="menu_layout" then v=({"FULL SCREEN","AUTO","FIXED"})[opt(k)+1]
      elseif k=="radar_horizontal" then v=value(k) and "HORIZONTAL" or "VERTICAL"
      elseif k=="start_radar_content_align" then v=({"TOP","CENTER","BOTTOM"})[opt(k)+1]
      elseif k=="start_radar_corner" then v=({"OFF","TOP LEFT","BOTTOM LEFT"})[opt(k)+1] or "OFF"
      elseif k=="local_corner" or k=="world_corner" or k=="radar_corner" then v=({"OFF","TOP LEFT","TOP RIGHT","BOTTOM LEFT","BOTTOM RIGHT"})[opt(k)+1]
      elseif k=="world_attach" then v=({"OFF","BELOW","ABOVE","RIGHT","LEFT"})[opt(k)+1]
      elseif k=="fog_radius" or k:match("_dark_radius$") or k:match("_flash_radius$") then v=tostring(opt(k)).." tiles"
      elseif k=="zoom_tiles" or k=="zoom_indoor" or k=="start_zoom_tiles" or k=="start_zoom_indoor" or k:match("_trail_length$") then v=tostring(opt(k))
      elseif r[3] then v=tostring(opt(k)).."%"
      elseif toggles[k]~=nil then v=value(k) and "ON" or "OFF" end
      if i==settings.index then menuColor(g,menuTheme.selected); g.rectangle("fill",4,yy-2,mw-8,19) end
      if not k:match("^registered_") then v=cpLabel(v) end
      local vs=math.min(1,math.min(110,mw*.37)/math.max(1,f:getWidth(v)),16/math.max(1,f:getHeight()))
      local vw=f:getWidth(v)*vs
      menuText(g,(i==settings.index and "> " or "  ")..cpLabel(r[1]),8,yy,math.max(1,mw-26-vw),16,menuTheme.ink)
      menuText(g,v,mw-10-vw,yy,math.max(1,vw),16,menuTheme.ink,vs)
    end
    g.pop()
    if settings.help then
      local text=settings.help.text; if cpPortuguese then
        if settings.help.title=="DIG MODE" or settings.help.title=="TELEPORT MODE" then text="CLASSIC: GOLPE APRENDIDO. EXIGE TM: TM NA BAG OU PC E POKEMON COMPATIVEL. LIVRE: POKEMON COMPATIVEL. GOLPES APRENDIDOS CONTINUAM VALIDOS. RESTRICOES DO MAPA PERMANECEM."
        elseif settings.help.title=="L2 / R2 MAP ZOOM" then text="L2 AFASTA E R2 APROXIMA OS TILES, SEM MUDAR O TAMANHO CONFIGURADO DO HUD. DESLIGUE PARA REGISTRAR L2/R2, INCLUSIVE ACOES DE ZOOM."
        elseif settings.page:match("^reg_") then text="ESQ/DIR OU A: ESCOLHA ITEM, MENU, ESTILO DO MAPA OU ZOOM DOS TILES. HERDAR USA MAPA EXTERNO. NENHUM DESATIVA. BATALHA USA APENAS ITENS. SAIA AO CAMPO PARA USAR O ATALHO."
        elseif settings.help.title=="ADVANCED / SPOILERS" or settings.help.title=="ADVANCED SETTINGS" then text="NA TELA CONFIG. DO MOD, PRESSIONE CIMA CIMA BAIXO BAIXO SELECT. REPITA PARA BLOQUEAR."
        else text="CONFIGURACAO: "..cpLabel(settings.help.title)..". USE ESQ/DIR PARA AJUSTAR, A PARA ABRIR E B PARA VOLTAR." end
      end; local lines={}; local line=""
      local xx,yy,ww,hh,ss=menuViewport(vp,opt("menu_layout"),5)
      for word in text:gmatch("%S+") do
        local candidate=line=="" and word or line.." "..word
        if f:getWidth(candidate)>ww-24 and line~="" then lines[#lines+1]=line; line=word else line=candidate end
      end
      if line~="" then lines[#lines+1]=line end
      local lh=math.min(f:getHeight()+4,(hh-70)/math.max(1,#lines))
      g.setColor(0,0,0,.5); g.rectangle("fill",0,0,W,H)
      g.push(); g.translate(xx,yy); g.scale(ss,ss)
      menuChrome(g,ww,hh,settings.help.title,"A / B / SELECT: CLOSE",value("link_borders") and opt("border_alpha") or 90,value("link_borders") and opt("border_size") or 90)
      for i,l in ipairs(lines) do menuText(g,l,12,36+(i-1)*lh,ww-24,lh,menuTheme.ink) end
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
      local row=top and top.items and top.items[top.index]
      local pocketBridge=game.cpEditionBridgeV1 and game.cpEditionBridgeV1.items
      local passiveHint=pocketBridge and pocketBridge.pockets and top and top.startCloses and row and normLabel(row.label)=="ITEM"
      local radarHint=top and top.startCloses and row and normLabel(row.label)=="DEXNAV" and hasTownMap(game)
      if radarHint or passiveHint then
        local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
        local f=g.getFont();local label=passiveHint and "SELECT: PASSIVES" or "SELECT: POKE RADAR"
        local sc=math.min(H*.025/f:getHeight(),W*.40/math.max(1,f:getWidth(label)))
        local ww,hh=f:getWidth(label)*sc+H*.022,f:getHeight()*sc+H*.012
        local xx,yy=(W-ww)/2,radarHint and H*.025 or H-hh-H*.055
        g.push("all");menuColor(g,menuTheme.band,.90);g.rectangle("fill",xx,yy,ww,hh,H*.008)
        menuColor(g,menuTheme.text,.95);g.print(label,xx+H*.011,yy+H*.006,0,sc,sc);g.pop()
      end
      return
    end
    loadPreference(game)
    if not hasTownMap(game) then return end
    local pos=mod.world:current()
    if not pos then return end
    local tracked,err=pcall(trackMovement,game,pos)
    if not tracked and not renderError then renderError=true; mod.log:warn("R5 trail: %s",tostring(err)) end
    if mode==0 then hudBounds={};return end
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
  mod.hooks:wrap("item.use",function(next,game,battle,id,target,...)
    if not battle and id=="ITEMFINDER" and bagHas(game,"ITEMFINDER") then
      loadPreference(game)
      local op,sp=profile(),startProfile()
      local useOver=op.local_itemfinder_bag~=false
      local useStart=sp.start_local_itemfinder_bag~=false
      local overAuto,startAuto=false,false
      if useOver or useStart then
        -- Use the selected Overworld profile as the reference, or START if
        -- the Overworld shortcut is disabled. Explicit view selections are
        -- copied to both enabled current profiles so their Bag action agrees.
        local current,automatic
        if useOver then
          automatic=overAuto
          current=mapItemfinderView(overAuto or op.local_itemfinder==true,custom.circle_map~=false,tonumber(op.local_itemfinder_view) or 0)
        else
          automatic=startAuto
          current=mapItemfinderView(startAuto or sp.start_local_itemfinder==true,custom.start_circle_map==true,tonumber(sp.start_local_itemfinder_view) or 0)
        end
        local chosen=nextItemfinderView(current,automatic)
        local function apply(pr,prefix,auto)
          local base=prefix.."local_itemfinder"
          if chosen=="off" then
            if auto then pr[base.."_view"]=1 else pr[base]=false end
          else
            pr[base.."_view"]=chosen=="hidden" and 2 or 1
            if not auto then pr[base]=true end
          end
        end
        if useOver then apply(op,"",overAuto) end
        if useStart then apply(sp,"start_",startAuto) end
        if chosen~="off" then
          if useOver then
            if mode==0 then mode=1 elseif mode==2 then mode=3 end
          end
          if useStart then
            custom.start_preview_mode=1;custom.start_preview=true;custom.start_map_first=true
            previewLocal=false
          end
        end
        persist()
      end
    end
    return next(game,battle,id,target,...)
  end)
  Field22.mapZoom=function(game,button,probe,registered)
    loadPreference(game)
    if (not registered and not value("trigger_zoom")) or not hasTownMap(game) then return false end
    local top=game.stack:top()
    local start=top~=game.overworld and top and top.startCloses and top.items
    if start then
      if not value("start_preview") or not dexUnlocked[game.save] then return false end
      local localFirst=custom.start_preview_mode==1 or mapItemfinderActive(game,value("start_local_itemfinder"),value("start_local_itemfinder_first"))
      if previewLocal==localFirst then return false end
    elseif top~=game.overworld or (mode~=1 and mode~=3) then return false end
    if probe then return true end
    local id=tostring(game.overworld and game.overworld.map and game.overworld.map.id or ""):lower():gsub("[^a-z0-9]","")
    local indoor=not (id:match("city$") or id:match("town$") or id:match("route%d+$") or id:find("forest") or id:find("cave") or id:find("mtmoon") or id:find("rocktunnel") or id:find("victoryroad") or id:find("seafoam"))
    local prefix=start and "start_" or ""
    local k=prefix..(indoor and "zoom_indoor" or "zoom_tiles")
    -- Tile zoom changes the visible range, not local_size, radar_size or HUD scale.
    -- Use a fixed manual viewport so zoom works even when the map is small.
    put(prefix.."zoom_mode",0);put(prefix.."local_size_auto",false)
    put(k,clamp(opt(k)+(button=="triggerleft" and 2 or -2),8,48));persist();return true
  end
  Field22.toggleMapStyle=function(game)
    loadPreference(game);if (mode~=1 and mode~=3) or not hasTownMap(game) then return false end
    custom.circle_map=not value("circle_map");persist();return true
  end
  return function(game,k) loadPreference(game); return value(k) end, openSettings, function(game,k,v) loadPreference(game); put(k,v); persist() end, function(v) if type(v)=="boolean" then advancedUnlocked=v;if not v then advancedView=false end end;return advancedUnlocked end
end

-- R21: conditional encounter weights. The native roll always decides whether
-- an encounter/bite happens; the mod only chooses among existing native slots.
local Search21={}
do
  local defaultBuckets={51,102,141,166,191,216,229,242,253,256}
  local stones={FIRE_STONE="FIRE",WATER_STONE="WATER",THUNDER_STONE="ELECTRIC",LEAF_STONE="GRASS"}
  Search21.bag=passiveBagSlots
  function Search21.items(game)
    local bridge=game and game.cpEditionBridgeV1
    local items=type(bridge)=="table" and bridge.items
    return type(items)=="table" and items or nil
  end
  function Search21.raw(def,ctx,original,game)
    if type(def)~="table" then return nil end
    if def.slots then return def end
    if not def.water then return def.grass or def end
    local terrain=ctx and (ctx.terrain or ctx.biome or ctx.kind)
    if ctx and (ctx.surfing==true or terrain=="water" or terrain=="surf") then return def.water end
    if terrain=="grass" or terrain=="land" or terrain=="cave" or terrain=="indoor" then return def.grass end
    -- If both tables exist, only select when the native result identifies
    -- the terrain unambiguously. Never reroll against an unrelated pool.
    local function matches(raw)
      for _,r in ipairs(Search21.slots(game,raw,false)) do if original and r.species==original.species and r.level==original.level then return true end end
    end
    local player=game and game.overworld and game.overworld.player
    if player and type(player.surfing)=="boolean" then return player.surfing and def.water or def.grass end
    local land,water=matches(def.grass),matches(def.water)
    if land and not water then return def.grass end
    if water and not land then return def.water end
    if not def.grass then return def.water end
    return nil
  end
  function Search21.signature(game,pref)
    local p=game.save.party or {};local b=Search21.bag(game)
    local items=Search21.items(game)
    local sig=items and items.signature(game) or ""
    return table.concat({tostring(pref(game,"search_enabled")),p[1] and p[1].species or "",p[2] and p[2].species or "",p[3] and p[3].species or "",b[1] or "",b[2] or "",b[3] or "",b[4] or "",b[5] or "",b[6] or "",sig},"|")
  end
  local function types(d)
    local out={};for _,t in pairs(d and d.types or {}) do if type(t)=="string" then out[t:upper()]=true end end;return out
  end
  -- R34: an early Poliwag route for the existing Cerulean trade.
  -- Change only the conditional species pool after a native Old Rod bite.
  function Search21.fishingPool(game,rod,map,raw)
    local id=type(map)=="table" and (map.id or map.mapId or (map.def and map.def.id)) or map
    if type(id)~="string" then id=game.overworld and game.overworld.map and game.overworld.map.id end
    if rod~="OLD_ROD" or not (id=="VIRIDIAN_CITY" or id=="ROUTE_6" or id=="ROUTE_25" or id=="CELADON_CITY" or id=="ROUTE_22")
      or not (game.data.pokemon and game.data.pokemon.POLIWAG)
      or type(raw)~="table" or #raw==0 then return raw,false end
    local out={};local present=false
    for _,r in ipairs(raw) do
      out[#out+1]=r
      if r.species=="POLIWAG" then present=true end
    end
    if not present then out[#out+1]={species="POLIWAG",level=5} end
    return out,#out>1
  end
  function Search21.slots(game,raw,fish)
    local out={}
    if type(raw)~="table" then return out end
    if fish then
      for i=1,#raw do local r=raw[i];if r and r.species and r.level then out[#out+1]={species=r.species,level=r.level,base=1,weight=1} end end
    else
      if (tonumber(raw.rate) or 0)<=0 then return out end
      local prev=0;local limits=raw.buckets or (game.data.constants or {}).encounterBuckets or defaultBuckets
      for i,limit in ipairs(limits) do
        local bound=math.min(256,tonumber(limit) or prev)
        local r=(raw.slots or {})[i];local w=bound-prev;prev=bound
        if w>0 and type(r)=="table" and r.species and r.level then out[#out+1]={species=r.species,level=r.level,base=w,weight=w} end
      end
    end
    return out
  end
  function Search21.model(game,raw,fish,enabled)
    local rows=Search21.slots(game,raw,fish)
    local items=Search21.items(game)
    if #rows==0 or (not enabled and not items) then return rows,false end
    local mons=game.data.pokemon or {};local p=game.save.party or {};local bag=Search21.bag(game)
    local leads={};if enabled then for i=1,(cpViola and 1 or 3) do if p[i] and mons[p[i].species] then leads[#leads+1]={id=p[i].species,types=types(mons[p[i].species])} end end end
    -- Keep R25 Party tuning and identical-leader bonus intact. Compatible
    -- Items owns ALL bag effects; never apply the legacy stone bonus twice.
    if not enabled or items then bag={} end
    for _,r in ipairs(rows) do
      local d=mons[r.species];local t=types(d);local m=1
      for _,lead in ipairs(leads) do
        local n=0;for typ in pairs(lead.types) do if t[typ] then n=n+1 end end
        if r.species==lead.id then m=m*(cpViola and 1.75 or 4) elseif n>0 then m=m*(cpViola and (n>=2 and 1.3 or 1.15) or (1+n)) end
      end
      for _,id in ipairs(bag) do
        if stones[id] and t[stones[id]] then m=m*2
        elseif id=="MOON_STONE" then
          for _,e in ipairs(d and d.evolutions or {}) do if e.item==id then m=m*2;break end end
        end
      end
      r.weight=r.base*m
    end
    -- Preserve the existing identical-leader bonus when at least two
    -- of the first three match (at most one repeated species).
    local repeated
    for i=1,#leads do
      for j=i+1,#leads do
        if leads[i].id==leads[j].id then repeated=leads[i].id end
      end
    end
    if repeated then
      local target,other,nativeTarget,nativeOther=0,0,0,0
      for _,r in ipairs(rows) do
        if r.species==repeated then target=target+r.weight;nativeTarget=nativeTarget+r.base
        else other=other+r.weight;nativeOther=nativeOther+r.base end
      end
      if target>0 and other>0 and nativeOther>0 then
        local ratio=math.max(9,nativeTarget/nativeOther)
        for _,r in ipairs(rows) do if r.species==repeated then r.weight=r.weight*ratio*other/target end end
      end
    end
    if items then
      local native={}
      for _,r in ipairs(rows) do native[r.species]=(native[r.species] or 0)+r.base end
      local modified=items.bagWeights(game,native)
      for _,r in ipairs(rows) do r.weight=r.weight*(modified[r.species] or 0)/native[r.species] end
    end
    local total,base=0,0
    for _,r in ipairs(rows) do total=total+r.weight;base=base+r.base end
    if total<=0 then return rows,true end
    for _,r in ipairs(rows) do if math.abs(r.weight/total-r.base/base)>1e-9 then return rows,true end end
    return rows,false
  end
  function Search21.pick(rows,original,rng)
    if type(original)~="table" then return original end
    local native,total=false,0
    for _,r in ipairs(rows) do
      if r.species==original.species and r.level==original.level then native=true end
      total=total+r.weight
    end
    if not native then return original end
    if total<=0 then return nil end
    if type(rng)~="function" then return original end
    local v=(rng(1,1000000)-.5)*total/1000000
    for _,r in ipairs(rows) do v=v-r.weight;if v<0 then return {species=r.species,level=r.level} end end
    return original
  end
  function Search21.install(mod,pref)
    local game
    local function register(g)
      if not g then return end
      game=g;g.cpEditionBridgeV1=g.cpEditionBridgeV1 or {};g.cpEditionBridgeV1.exploration=true
    end
    mod.events:on("game.ready",function(ev) if ev then register(ev.game) end end)
    mod.hooks:wrap("input.step",function(next,g,dt) register(g);return next(g,dt) end)
    mod.hooks:wrap("encounter.roll",function(next,def,ctx)
      local enc=next(def,ctx)
      if not game or not game.save then return enc end
      local items=Search21.items(game)
      if enc then
        local rows,changed=Search21.model(game,Search21.raw(def,ctx,enc,game),false,pref(game,"search_enabled"))
        if changed then enc=Search21.pick(rows,enc,ctx and ctx.rng) end
      end
      if items then items.record(enc,false) end
      return enc
    end)
    mod.hooks:wrap("encounter.fishing",function(next,rod,map,pool)
      local enc=next(rod,map,pool)
      if not game or not game.save then return enc end
      local items=Search21.items(game)
      if items and items.rescueFishing then enc=items.rescueFishing(game,enc,pool,love.math.random) end
      if enc then
        local raw=type(pool)=="table" and #pool>0 and pool or (rod=="OLD_ROD" and {enc} or {})
        local extended;raw,extended=Search21.fishingPool(game,rod,map,raw)
        if extended or rod~="OLD_ROD" or items then
          local rows,changed=Search21.model(game,raw,true,pref(game,"search_enabled"))
          if changed or extended then enc=Search21.pick(rows,enc,love.math.random) end
        end
      end
      if items then items.record(enc,true) end
      return enc
    end)
  end
end
local function swapRodRewards21(mod)
  -- Runtime NPCs use native map cells and the original item definitions.
  -- Existing saves preserve their rods, HMs and received flags.
  local active,relocatedSprite,fishingSprite
  local retries=setmetatable({},{__mode="k"})
  local patched=setmetatable({},{__mode="k"})
  local oldKey="CP_EXP_ROUTE22_OLD_ROD"
  local flashKey="CP_EXP_MTMOON_FLASH_AIDE"
  local function say(g,msg)
    local ok,Box=pcall(require,"src.render.TextBox")
    if ok and Box.new then g.stack:push(Box.new(g,msg)) end
  end
  local function ready(g)
    if not g or not g.data then return end
    active=g
    if patched[g.data] or not g.data.maps then return end
    patched[g.data]=true
    local fishHouse=g.data.maps.VERMILION_OLD_ROD_HOUSE
    for _,o in ipairs(fishHouse and fishHouse.objects or {}) do if o.text=="TEXT_VERMILIONOLDRODHOUSE_FISHING_GURU" then fishingSprite=o.sprite end end
    local source=g.data.maps.ROUTE_2_GATE
    for _,o in ipairs(source and source.objects or {}) do
      if o.text=="TEXT_ROUTE2GATE_OAKS_AIDE" then
        relocatedSprite=o.sprite;o.hidden=true
      end
    end
  end
  local function grant(g,id,flag,success,already,stackable)
    local save=g.save;save.flags=save.flags or {}
    if save.flags[flag] or (not stackable and nativeItemOwned(save,id)) then
      save.flags[flag]=true;say(g,already or "Enjoy your "..id:gsub("_"," ").."!");return
    end
    if not (g.data.items and g.data.items[id]) then say(g,"This reward requires Items Edition.");return end
    local ok,Bag=pcall(require,"src.inventory.Bag")
    if ok and Bag.add and Bag.add(save,id,1,g.data) then
      save.flags[flag]=true;say(g,success)
    else say(g,"Make room in your BAG first.") end
  end
  local function spawn(g)
    local ow=g.overworld;local map=ow and ow.map
    if not map or not mod.world or not mod.world.spawnNpc or not g.data.sprites then return end
    local key,sprites,predicate
    if map.id=="ROUTE_22" then
      key=oldKey;sprites={fishingSprite or "SPRITE_FISHER","SPRITE_FISHER","SPRITE_FISHING_GURU","SPRITE_FISHING_GURU1"}
      predicate=function(m,x,y)
        if not m.isWaterCell then return false end
        for _,d in ipairs({{1,0},{-1,0},{0,1},{0,-1},{2,0},{-2,0},{0,2},{0,-2}}) do
          if m:isWaterCell(x+d[1],y+d[2]) then return true end
        end
        return false
      end
    elseif map.id=="MT_MOON_POKECENTER" then
      key=flashKey;sprites={relocatedSprite or "SPRITE_OAK_AIDE","SPRITE_SCIENTIST","SPRITE_OAK_AIDE"}
    else return end
    for _,o in ipairs(map.def.objects or {}) do if o.text==key then return end end
    for _,n in ipairs(ow.npcs or {}) do if n.def and n.def.text==key then return end end
    if ow.player and ow.player.moving or ow.runner and ow.runner.isRunning and ow.runner:isRunning() then return end
    if (retries[map] or 0)>0 then retries[map]=retries[map]-1;return end
    retries[map]=60
    local sprite
    for _,id in ipairs(sprites) do if g.data.sprites[id] then sprite=id;break end end
    if not sprite then return end
    local x,y=R35.safeCell(ow,predicate)
    if not x then return end
    local npc=mod.world:spawnNpc(map.id,{x=x,y=y,sprite=sprite,movement="STAY",range="DOWN",text=key,passable=false})
    if npc and mod.world.npc then local h=mod.world:npc(map.id,npc);if h and h.setPassable then h:setPassable(false) end end
  end
  mod.events:on("game.ready",function(ev)ready(ev and ev.game)end)
  mod.hooks:wrap("input.step",function(next,g,dt)
    ready(g)
    if g and g.save and g.stack and g.overworld and g.stack:top()==g.overworld then spawn(g) end
    return next(g,dt)
  end)
  mod.hooks:wrap("world.talk",function(next,ow,target)
    local g=active;local map=ow and ow.map;local key=target and target.def and target.def.text
    if not g or not g.save or not map or not key then return next(ow,target) end
    local save=g.save;save.flags=save.flags or {};local f=save.flags
    if key==oldKey and map.id=="ROUTE_22" then
      grant(g,"OLD_ROD","EVENT_GOT_OLD_ROD","Take this OLD ROD! Try fishing in this pond.");return
    elseif key=="TEXT_VERMILIONOLDRODHOUSE_FISHING_GURU" and map.id=="VERMILION_OLD_ROD_HOUSE" then
      grant(g,"GOOD_ROD","EVENT_GOT_GOOD_ROD","Take this GOOD ROD! You can hook even more POKEMON.");return
    elseif key=="TEXT_FUCHSIAGOODRODHOUSE_FISHING_GURU" and map.id=="FUCHSIA_GOOD_ROD_HOUSE" then
      say(g,"Try the SECRET HOUSE in the SAFARI ZONE for the SUPER ROD.");return
    elseif key=="TEXT_SAFARIZONESECRETHOUSE_FISHING_GURU" and map.id=="SAFARI_ZONE_SECRET_HOUSE" then
      if f.EVENT_GOT_HM03 or nativeItemOwned(save,"HM_SURF") then
        grant(g,"SUPER_ROD","EVENT_GOT_SUPER_ROD","You made it all the way here! Take this SUPER ROD.");return
      end
      return next(ow,target) -- first preserve the native SURF reward
    elseif key=="TEXT_ROUTE12SUPERRODHOUSE_FISHING_GURU" and map.id=="ROUTE_12_SUPER_ROD_HOUSE" then
      if (f.EVENT_GOT_OLD_ROD or nativeItemOwned(save,"OLD_ROD")) and (f.EVENT_GOT_GOOD_ROD or nativeItemOwned(save,"GOOD_ROD")) then
        grant(g,"GOLD_BOTTLE_CAP","CLASSIC_PLUS_ROUTE12_GOLD_CAP","I fished up this GOLD BOTTLE CAP! You can have it.","Enjoy the GOLD BOTTLE CAP!",true);return
      end
      say(g,"Come back when you have both an OLD ROD and a GOOD ROD.");return
    elseif key==flashKey and map.id=="MT_MOON_POKECENTER" then
      local caught=0;for _,v in pairs(save.pokedex and save.pokedex.owned or {}) do if v==true or v==1 then caught=caught+1 end end
      if not (f.EVENT_GOT_HM05 or f.EVENT_GOT_HM_FLASH or nativeItemOwned(save,"HM_FLASH")) and caught<10 then
        say(g,"Prof. OAK asked me to give FLASH to trainers who caught 10 species.");return
      end
      if f.EVENT_GOT_HM_FLASH then f.EVENT_GOT_HM05=true end
      grant(g,"HM_FLASH","EVENT_GOT_HM05","Prof. OAK sent me! Take HM05 FLASH for the dark caves.");return
    elseif key=="TEXT_ROUTE2GATE_OAKS_AIDE" and map.id=="ROUTE_2_GATE" then
      say(g,"The FLASH aide moved to the POKEMON CENTER near MT. MOON.");return
    end
    return next(ow,target)
  end)
end

-- R25: the horizontal dashboard has one real header and independently
-- sized columns, not a solid max-height rectangle. All stacks start at
-- the top. Only configured inter-column gaps are left transparent.
local function radarCompactGeometry(cols,widths,head,rowH,gap)
  local blocks={};local w,maxHeight=0,0
  for i,col in ipairs(cols) do
    local cw=widths[i]
    if #col>0 then
      if #blocks>0 then w=w+gap end
      local ch=#col*rowH
      blocks[#blocks+1]={x=w,y=head,w=cw,h=ch,col=col}
      w=w+cw;maxHeight=math.max(maxHeight,ch)
    end
  end
  if #blocks==0 then return 0,0,blocks,{} end
  local h=head+maxHeight
  -- When the content genuinely is rectangular, keep its single outline.
  local solid=#blocks==1 or gap==0
  for _,b in ipairs(blocks) do if b.h~=maxHeight then solid=false;break end end
  local contours
  if solid then contours={{x=0,y=0,w=w,h=h}}
  else
    contours={{x=0,y=0,w=w,h=head}}
    for _,b in ipairs(blocks) do contours[#contours+1]=b end
  end
  return w,h,blocks,contours
end

local function radar(mod,pref,openSettings,setPref)
  local g=love.graphics
  local panel
  local colors={grass={.24,.43,.24},cave={.40,.30,.22},indoor={.30,.34,.43},water={.16,.34,.53},old_rod={.22,.42,.40},good_rod={.22,.38,.47},super_rod={.27,.32,.49},gift={.43,.28,.44},trade={.32,.43,.50},special={.47,.34,.19}}
  -- R9: all views use the same live progression gate. Never mutate items,
  -- party or vanilla quest flags. A rod/HM already received remains known
  -- via the real story flag even if stored or removed from the bag.
  local function present(v)
    return v==true or (type(v)=="number" and v>0) or (type(v)=="table" and (tonumber(v.count or v.quantity) or 0)>0)
  end
  local function hasItem(save,id)
    return present(type(save.inventory)=="table" and save.inventory[id])
      or present(type(save.pcItems)=="table" and save.pcItems[id])
  end
  local function acquired(save,id,flag)
    return hasItem(save,id) or (type(save.flags)=="table" and present(save.flags[flag]))
  end
  local function partySurfs(save)
    for _,mon in ipairs(save.party or {}) do
      for _,move in ipairs(mon.moves or {}) do
        if move=="SURF" or (type(move)=="table" and move.id=="SURF") then return true end
      end
    end
    return false
  end
  local function available(game,group)
    if type(group)~="table" then return false,"NO SPOT" end
    local save=game.save or {}
    if group.rod then
      local ok=acquired(save,group.rod,"EVENT_GOT_"..group.rod)
      if ok then return true end
      return false,"GET "..group.name
    elseif group.key=="water" then
      local gate=game.data and game.data.constants and game.data.constants.hmBadges
      local badge=type(gate)=="table" and type(gate.SURF)=="table" and gate.SURF.badge or "SOULBADGE"
      if not present(type(save.inventory)=="table" and save.inventory[badge]) then return false,"SOUL BADGE" end
      if not (acquired(save,"HM_SURF","EVENT_GOT_HM03") or hasItem(save,"HM03")) then return false,"GET HM03" end
      if not partySurfs(save) and not (pref(game,"hm_without_teaching") and Field22.hmUser(save,game.data,"SURF")) then return false,"PARTY NEEDS SURF" end
    end
    return true
  end
  local function completed(game,row)
    if row.receipt then local saved=mod.save:get("giftReceiptsR11",{});if type(saved)=="table" and saved[row.receipt] then return true end end
    return row.flag and game.save and game.save.flags and game.save.flags[row.flag]==true
  end
  local function closedGift(game,row)
    if not row.gift or completed(game,row) then return false end
    local flags=game.save and game.save.flags or {}
    for _,flag in ipairs(row.closeFlags or {}) do if flags[flag] then return true end end
    return false
  end
  local function availableGroups(game,groups,forHud)
    local out={}
    for _,group in ipairs(groups or {}) do if available(game,group) and not (forHud and group.noEncounters) then
      if forHud and group.event then
        local copy={};for k,v in pairs(group) do copy[k]=v end;copy.rows={}
        for _,row in ipairs(group.rows) do if row.prize or (not completed(game,row) and not closedGift(game,row)) then copy.rows[#copy.rows+1]=row end end
        if #copy.rows>0 then out[#out+1]=copy end
      else out[#out+1]=group end
    end end
    return out
  end
  local function rateText(game,row,group,secret)
    if group.event then
      if row.prize then return row.hint end
      if completed(game,row) then return "[DONE]" end
      if closedGift(game,row) then return "[UNAVAILABLE]" end
      if row.hint then return row.hint end
      if row.give then return "GIVE "..tostring(row.give):gsub("_"," ") end
      return "ONCE"
    end
    if secret then return "" end
    if group.search and group.baseTotal>0 then return string.format("%.1f>%.1f%%",100*(row.baseWeight or 0)/group.baseTotal,(group.total>0 and 100*row.weight/group.total or 0)) end
    return string.format("%.1f%%",group.total>0 and 100*row.weight/group.total or 0)
  end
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
    local secret=hide and not seen and not row.give and not row.gift
    return secret,secret and ("! "..j) or (row.name..(owned and " [C]" or (seen and " [S]" or "")))
  end
  -- R12: derive the three Pokédex appearances from the user's installed
  -- runtime sprite and palette. Never bundle images, palettes, or ROM data.
  local portraits,portraitData,portraitShader={},nil,nil
  local portraitFx,portraitSprites
  local function portraitModule(current,path)
    if current~=nil then return current end
    local ok,lib=pcall(require,path);return ok and lib or false
  end
  local function portraitPalette(game,id,def)
    local data=game.data
    local native=data and data.palettes
    local function lookup(pack,override)
      if type(pack)~="table" or type(pack.palettes)~="table" then return end
      local name=override or (pack.pokemon and pack.pokemon[id])
      local pal=name and pack.palettes[name]
      if type(pal)=="table" and type(pal[4])=="table" then return pal end
    end
    -- An explicit mod palette has priority, then the port's per-species
    -- color packs, then the palettes extracted by the installed game.
    portraitFx=portraitModule(portraitFx,"src.render.PaletteFX")
    local fx=portraitFx;local gbc,yellow
    if fx then
      local good,p=pcall(function() return fx.gbcPack() end);if good then gbc=p end
      if isYellowGame(game) then
        local good,p=pcall(function() return fx.yellowPack() end);if good then yellow=p end
      end
    end
    if def.palette then
      local p=lookup(native,def.palette) or lookup(gbc,def.palette) or lookup(yellow,def.palette)
      if p then return p end
    end
    return lookup(gbc) or lookup(yellow) or lookup(native)
  end
  local function portraitColors(pal)
    if type(pal)~="table" then return end
    local colors={}
    for i=1,4 do
      local c=pal[i]; if type(c)~="table" then return end
      local r,gr,b=tonumber(c[1]),tonumber(c[2]),tonumber(c[3])
      if not r or not gr or not b then return end
      colors[i]={r/255,gr/255,b/255}
    end
    return colors
  end
  local function portraitAsset(game,id,def,state)
    local path=def.spriteFront;local trueColor=def.trueColor==true
    portraitSprites=portraitModule(portraitSprites,"src.pokemon.Sprites")
    local sprites=portraitSprites
    if sprites then
      local good,p,tc=pcall(sprites.path,game.data,id,"front",{kind="dex"})
      if good and type(p)=="string" then path=p;trueColor=tc==true end
    end
    if type(path)~="string" then return end
    if portraitData~=game.data then portraits={};portraitData=game.data end
    local colors=state=="owned" and not trueColor and portraitColors(portraitPalette(game,id,def)) or nil
    local key=id.."|"..path.."|"..state.."|"..tostring(trueColor)
    if colors then for i=1,4 do key=key.."|"..table.concat(colors[i],",") end end
    if portraits[key]~=nil then return portraits[key] or nil end
    local made,img=pcall(function()
      local pixels=love.image.newImageData(path)
      local w,h=pixels:getDimensions()
      local hasTransparency=false;local chromatic=trueColor
      for y=0,h-1 do for x=0,w-1 do
        local r,gr,b,a=pixels:getPixel(x,y)
        if a<.01 then hasTransparency=true end
        if a>.01 and math.max(r,gr,b)-math.min(r,gr,b)>.04 then chromatic=true end
      end end
      -- Preserve internal white (eyes etc.) while removing only the white
      -- paper connected to the outside of opaque native sprites.
      local paper,q={},{}
      if not hasTransparency then
        local function visit(x,y)
          if x<0 or y<0 or x>=w or y>=h then return end
          local k=y*w+x;if paper[k] then return end
          local r,gr,b=pixels:getPixel(x,y)
          if math.min(r,gr,b)>.97 then paper[k]=true;q[#q+1]=k end
        end
        for x=0,w-1 do visit(x,0);visit(x,h-1) end
        for y=0,h-1 do visit(0,y);visit(w-1,y) end
        local i=1
        while i<=#q do local k=q[i];i=i+1;local x,y=k%w,math.floor(k/w)
          visit(x-1,y);visit(x+1,y);visit(x,y-1);visit(x,y+1)
        end
      end
      for y=0,h-1 do for x=0,w-1 do
        local r,gr,b,a=pixels:getPixel(x,y)
        if paper[y*w+x] then a=0 end
        local v=.299*r+.587*gr+.114*b
        if state=="unknown" then r,gr,b=0,0,0
        elseif state=="seen" then r,gr,b=v,v,v
        elseif colors and not chromatic then
          local c=colors[v>.83 and 1 or (v>.5 and 2 or (v>.17 and 3 or 4))]
          r,gr,b=c[1],c[2],c[3]
        end
        pixels:setPixel(x,y,r,gr,b,a)
      end end
      local im=g.newImage(pixels);if im.setFilter then im:setFilter("nearest","nearest") end
      return im
    end)
    if made and img then
      local entry={image=img};portraits[key]=entry;return entry
    end
    -- Some sandbox builds expose graphics but not image decoding. Use a
    -- keyed shader instead; its white key cannot distinguish interior paper.
    local loaded,raw=pcall(g.newImage,path)
    if not loaded or not raw then portraits[key]=false;return end
    local entry={image=raw,raw=true,state=state,colors=colors}
    portraits[key]=entry;return entry
  end
  local function portrait(game,row,x,y,side,alpha,forceSilhouette)
    local dex=game.save and game.save.pokedex
    local id=row.id or row.name
    local obtained=dex and dex.owned and dex.owned[id]==true
    local seen=obtained or (dex and dex.seen and dex.seen[id]==true)
    local state=forceSilhouette and "unknown" or (obtained and "owned" or (seen and "seen" or "unknown"))
    local def=game.data and game.data.pokemon and game.data.pokemon[id]
    if type(def)~="table" then return false end
    local entry=portraitAsset(game,id,def,state)
    if not entry then return false end
    local ok=pcall(function()
      local img=entry.image;local iw,ih=img:getDimensions();local sc=side/math.max(iw,ih)
      g.setColor(1,1,1,alpha or 1)
      if entry.raw then
        if portraitShader==nil then
          local success,sh=pcall(g.newShader,[[extern number cpMode;extern vec3 cpColors[4];
            vec4 effect(vec4 tint, Image tex, vec2 uv, vec2 screen) {
              vec4 p=Texel(tex,uv);float v=dot(p.rgb,vec3(.299,.587,.114));
              float a=p.a;if(min(p.r,min(p.g,p.b))>.97) a=0.0;
              vec3 c=p.rgb;
              if(cpMode==1.0) c=vec3(v);
              else if(cpMode==2.0) c=vec3(0.0);
              else if(cpMode==3.0 && max(p.r,max(p.g,p.b))-min(p.r,min(p.g,p.b))<.04)
                c=v>.83?cpColors[0]:(v>.5?cpColors[1]:(v>.17?cpColors[2]:cpColors[3]));
              return vec4(c,a)*tint;
            }]])
          portraitShader=success and sh or false
        end
        if not portraitShader then error("portrait shader unavailable") end
        local mode=entry.state=="unknown" and 2 or (entry.state=="seen" and 1 or (entry.colors and 3 or 0))
        portraitShader:send("cpMode",mode)
        if mode==3 then local c=entry.colors;portraitShader:send("cpColors",c[1],c[2],c[3],c[4]) end
        g.setShader(portraitShader)
      end
      g.draw(img,x+(side-iw*sc)/2,y+(side-ih*sc)/2,0,sc,sc)
    end)
    g.setShader()
    return ok
  end
  local function groupTitle(game,group)
    if group.event then local done=0;for _,row in ipairs(group.rows) do if completed(game,row) then done=done+1 end end;return group.name.." "..done.."/"..#group.rows end
    local seen,caught=0,0; local dex=game.save and game.save.pokedex or {}
    for _,row in ipairs(group.rows) do local id=row.id or row.name; local own=dex.owned and dex.owned[id]==true; if own then caught=caught+1 end; if own or (dex.seen and dex.seen[id]==true) then seen=seen+1 end end
    return string.format("%s %d/%d%s",group.name,seen,#group.rows,group.total==0 and " [BLOCKED]" or group.search and " [BASE>EFF]" or "")
  end
  local function capturePercent(game,groups)
    local unique,total,caught={},0,0
    local dex=game.save and game.save.pokedex or {}
    for _,group in ipairs(groups or {}) do if not group.event then for _,row in ipairs(group.rows) do
      local id=row.id or row.name
      if not unique[id] then unique[id]=true; total=total+1; if dex.owned and dex.owned[id]==true then caught=caught+1 end end
    end end end
    return total>0 and string.format("%d%%",math.floor(100*caught/total+.5)) or "--"
  end
  -- R8: an encounter journal stores only map IDs actually entered. It never
  -- enumerates game.data.maps to unlock future locations.
  local journal, journalSave, lastVisited
  local function journalFor(game)
    if journalSave~=game.save then
      journalSave=game.save; lastVisited=nil
      journal=mod.save:get("radarVisitedR8",{})
      if type(journal)~="table" then journal={} end
      local prior=mod.save:get("explored94",{})
      if type(prior)=="table" then
        for id,cells in pairs(prior) do
          if type(id)=="string" and type(cells)=="table" and next(cells) and journal[id]==nil then journal[id]={} end
        end
      end
    end
    return journal
  end
  local function currentWater(game,id)
    local map=game.overworld and game.overworld.map
    if not map or map.id~=id or type(map.isWaterCell)~="function" then return nil end
    if type(map.widthCells)~="number" or type(map.heightCells)~="number" then return nil end
    local field=game.data and game.data.field
    local allowed=field and field.waterTilesets
    if type(allowed)=="table" and map.def and map.def.tileset then
      local found=false; for _,name in ipairs(allowed) do if name==map.def.tileset then found=true;break end end
      if not found then return false end
    end
    for y=0,map.heightCells-1 do
      for x=0,map.widthCells-1 do
        if map:isWaterCell(x,y) then return true end
      end
    end
    return false
  end
  local function markVisited(game)
    if not game.save or not game.overworld then return end
    local pos=mod.world:current()
    if not pos or type(pos.mapId)~="string" then return end
    local j=journalFor(game); local id=pos.mapId
    if lastVisited==id then return end
    lastVisited=id
    if type(j[id])~="table" then j[id]={} end
    local ok,water=pcall(currentWater,game,id)
    if ok and water~=nil then j[id].water=water end
    mod.save:set("radarVisitedR8",j)
  end
  mod.hooks:wrap("save.write",function(next,game)
    if journal and journalSave==game.save then mod.save:set("radarVisitedR8",journal) end
    return next(game)
  end)
  mod.events:on("map.entered",function() lastVisited=nil end)
  local function mapName(game,id)
    local tm=game.data and game.data.field and game.data.field.townMap
    local e=type(tm)=="table" and (tm.locations or tm)[id]
    return type(e)=="table" and type(e.name)=="string" and e.name or tostring(id):gsub("_"," ")
  end
  local function knownWater(game,id,enc)
    local j=journalFor(game); local recorded=j[id]
    if type(recorded)=="table" and recorded.water==true then return true end
    if type(recorded)~="table" or recorded.water==nil then
      local ok,live=pcall(currentWater,game,id)
      if ok and live~=nil and type(recorded)=="table" then recorded.water=live end
      if ok and live==true then return true end
    end
    local d=game.data or {}; local f=d.field or {}
    local water=enc and enc.water
    -- Old visits may precede the new water flag. Positive map-specific data
    -- establishes water; absent data does not establish a fishing spot.
    local fishing=type(f.fishing)=="table" and f.fishing.SUPER_ROD
    local key=type(fishing)=="table" and fishing.perMap or "superRod"
    local super=type(f[key])=="table" and f[key][id]
    return (type(water)=="table" and (tonumber(water.rate) or 0)>0) or (type(super)=="table" and #super>0)
  end
  local function addLevel(levels,slot,weight)
    if type(slot)~="table" or not slot.species or type(weight)~="number" or weight<=0 then return end
    local level=tonumber(slot.level); if not level or level<=0 then return end
    local l=levels[slot.species] or {}; levels[slot.species]=l
    l[level]=(l[level] or 0)+weight
  end
  local function rowsFrom(dist,levels)
    local rows,total={},0
    for species,w in pairs(dist or {}) do
      if type(w)=="number" and w>0 then
        total=total+w; rows[#rows+1]={id=species,name=tostring(species),weight=w,levels=levels[species]}
      end
    end
    table.sort(rows,function(a,b) if a.weight==b.weight then return a.name<b.name end return a.weight>b.weight end)
    return rows,total
  end
  local staticSpots={
    SEAFOAM_ISLANDS_B4F={{"ARTICUNO",50,"EVENT_BEAT_ARTICUNO"}},
    POWER_PLANT={{"ZAPDOS",50,"EVENT_BEAT_ZAPDOS"}},
    VICTORY_ROAD_2F={{"MOLTRES",50,"EVENT_BEAT_MOLTRES"}},
    CERULEAN_CAVE_B1F={{"MEWTWO",70,"EVENT_BEAT_MEWTWO"}},
    ROUTE_12={{"SNORLAX",30,"EVENT_BEAT_ROUTE12_SNORLAX"}},
    ROUTE_16={{"SNORLAX",30,"EVENT_BEAT_ROUTE16_SNORLAX"}}
  }
  for i=0,7 do local electrode=i==3 or i==6; staticSpots.POWER_PLANT[#staticSpots.POWER_PLANT+1]={electrode and "ELECTRODE" or "VOLTORB",electrode and 43 or 40,"EVENT_BEAT_POWER_PLANT_VOLTORB_"..i} end
  local tradeSpots={
    ROUTE_11_GATE_2F={{1,"EVENT_TRADED_NIDORINO_FOR_NIDORINA"}},
    ROUTE_2_TRADE_HOUSE={{2,"EVENT_TRADED_ABRA_FOR_MR_MIME"}},
    CINNABAR_LAB_FOSSIL_ROOM={{4,"EVENT_TRADED_PONYTA_FOR_SEEL"}},
    VERMILION_TRADE_HOUSE={{5,"EVENT_TRADED_SPEAROW_FOR_FARFETCHD"}},
    ROUTE_18_GATE_2F={{6,"EVENT_TRADED_SLOWBRO_FOR_LICKITUNG"}},
    CERULEAN_TRADE_HOUSE={{7,"EVENT_TRADED_POLIWHIRL_FOR_JYNX"}},
    CINNABAR_LAB_TRADE_ROOM={{8,"EVENT_TRADED_RAICHU_FOR_ELECTRODE"},{9,"EVENT_TRADED_VENONAT_FOR_TANGELA"}},
    UNDERGROUND_PATH_ROUTE_5={{10,"EVENT_TRADED_NIDORAN_M_FOR_NIDORAN_F"}}
  }
  for map,spec in pairs(R35.addedNPCs)do if spec.index then tradeSpots[map]={{spec.index,spec.flag}} end end
  local function eventGroups(d,id,groups,game)
    if not (d.maps and d.maps[id] and d.pokemon) then return end
    local static={};for _,ev in ipairs(staticSpots[id] or {}) do
      if d.pokemon[ev[1]] then static[#static+1]={id=ev[1],name=ev[1],flag=ev[3],levels={[ev[2]]=1}} end
    end
    if #static>0 then groups[#groups+1]={key="special",name="UNIQUE",rows=static,event=true} end
    local trades=d.field and d.field.trades;local rows={}
    for _,ev in ipairs(tradeSpots[id] or {}) do
      local t=trades and trades[ev[1]]
      if t and t.give and t.get and t.give~=t.get and d.pokemon[t.get] and d.pokemon[t.give] then rows[#rows+1]={id=t.get,name=t.get,give=t.give,flag=ev[2]} end
    end
    if #rows>0 then groups[#groups+1]={key="trade",name="TRADES",rows=rows,event=true} end
    if id=="GAME_CORNER_PRIZE_ROOM" then
      local prizes={}
      for window=1,2 do for _,p in ipairs(R35.catalog(game,window))do
        prizes[#prizes+1]={id=p.species,name=p.species,flag=R35.prizeFlag(p.species),gift=true,prize=true,hint=tostring(p.cost).." COINS",levels={[p.level]=1}}
      end end
      if #prizes>0 then groups[#groups+1]={key="prize",name="PRIZES",rows=prizes,event=true} end
    end
    -- Choice alternatives are retained in the journal but are not falsely
    -- marked obtained. Native completion flags, not species ownership, decide.
    local gifts={}
    local function gift(species,lv,flag,closeFlags,hint,receipt)
      if d.pokemon[species] then gifts[#gifts+1]={id=species,name=species,flag=flag,gift=true,closeFlags=closeFlags,hint=hint,receipt=receipt,levels={[lv]=1}} end
    end
    local yellow=isYellowGame(game)
    if id=="OAKS_LAB" then
      if yellow then gift("PIKACHU",5,"EVENT_GOT_STARTER")
      else for _,mon in ipairs({"CHARMANDER","SQUIRTLE","BULBASAUR"}) do gift(mon,5,"EVENT_CHOSE_"..mon,{"EVENT_GOT_STARTER"}) end end
    elseif id=="FIGHTING_DOJO" then
      local choice={"EVENT_GOT_HITMONLEE","EVENT_GOT_HITMONCHAN"}
      gift("HITMONLEE",30,choice[1],choice);gift("HITMONCHAN",30,choice[2],choice)
    elseif id=="MT_MOON_POKECENTER" then gift("MAGIKARP",5,"EVENT_BOUGHT_MAGIKARP",nil,"PRICE 500")
    elseif id=="CELADON_MANSION_ROOF_HOUSE" then gift("EEVEE",25,"EVENT_GOT_EEVEE")
    elseif id=="SILPH_CO_7F" then gift("LAPRAS",15,"EVENT_GOT_LAPRAS")
    elseif yellow and id=="CERULEAN_MELANIES_HOUSE" then gift("BULBASAUR",10,"EVENT_GOT_BULBASAUR_IN_CERULEAN")
    elseif yellow and id=="ROUTE_24" then gift("CHARMANDER",10,"EVENT_54F")
    elseif yellow and id=="VERMILION_CITY" then gift("SQUIRTLE",10,"EVENT_GOT_SQUIRTLE_FROM_OFFICER_JENNY")
    elseif id=="CINNABAR_LAB_FOSSIL_ROOM" then
      local saved=mod.save:get("giftReceiptsR11",{});if type(saved)~="table" then saved={} end
      for _,fossil in ipairs({{"DOME_FOSSIL","KABUTO"},{"HELIX_FOSSIL","OMANYTE"},{"OLD_AMBER","AERODACTYL"}}) do
        local receipt=id..":"..fossil[2]
        -- Unlike other gifts, the native event clears its flags after revival.
        -- Only list actual fossils acquired/deposited, or a recorded handover.
        if hasItem(game.save,fossil[1]) or game.save.labFossilMon==fossil[2] or saved[receipt] then
          gift(fossil[2],30,nil,nil,"REVIVE "..fossil[1]:gsub("_"," "),receipt)
        end
      end
    end
    if #gifts>0 then groups[#groups+1]={key="gift",name="GIFTS",rows=gifts,event=true} end
  end
  local function searchedRows(game,raw,fish)
    local slots,changed=Search21.model(game,raw,fish,pref(game,"search_enabled"))
    if not changed then return end
    local dist,levels,base,baseLevels,baseTotal={},{},{},{},0
    for _,r in ipairs(slots) do
      dist[r.species]=(dist[r.species] or 0)+r.weight
      base[r.species]=(base[r.species] or 0)+r.base
      baseTotal=baseTotal+r.base
      addLevel(levels,r,r.weight);addLevel(baseLevels,r,r.base)
    end
    local rows,total=rowsFrom(dist,levels)
    -- Keep blocked species visible at 0%, so completion and original
    -- probabilities remain correct even when Max Repel blocks the whole pool.
    for id,w in pairs(base) do if (dist[id] or 0)==0 then rows[#rows+1]={id=id,name=tostring(id),weight=0,levels=baseLevels[id],blocked=true} end end
    table.sort(rows,function(a,b) if a.weight==b.weight then return a.name<b.name end return a.weight>b.weight end)
    for _,r in ipairs(rows) do r.baseWeight=base[r.id or r.name];r.baseLevels=baseLevels[r.id] end
    return rows,total,baseTotal
  end
  local function read(game,mapId)
    markVisited(game)
    local pos=mod.world:current()
    local id=mapId or (pos and pos.mapId)
    local groups={}
    if not id or not journalFor(game)[id] then return "UNKNOWN",groups end
    local d=game.data or {}; local field=d.field or {}
    local enc=type(d.encounters)=="table" and d.encounters[id] or {}
    if type(enc)~="table" then enc={} end
    local map=tostring(id):lower():gsub("[^a-z0-9]","")
    local cave=map:find("cave") or map:find("mtmoon") or map:find("rocktunnel") or map:find("victoryroad") or map:find("seafoam")
    local def=type(d.maps)=="table" and d.maps[id]
    local outdoor=map:match("city$") or map:match("town$") or map:match("route%d+$") or map:find("forest") or map:match("^safarizone")
    local land=cave and "cave" or (outdoor and "grass" or "indoor")
    local buckets=(type(d.constants)=="table" and d.constants.encounterBuckets) or {51,102,141,166,191,216,229,242,253,256}
    for _,terrain in ipairs({land,"water"}) do
      local query=terrain=="cave" and "indoor" or terrain
      local ok,info=pcall(function() return mod.world:effectiveEncounters(id,query) end)
      local levels,base={},{}
      local raw=enc[terrain=="water" and "water" or "grass"]
      if type(raw)=="table" and type(raw.slots)=="table" and (tonumber(raw.rate) or 0)>0 then
        local before=0
        for i,limit in ipairs(raw.buckets or buckets) do
          local slot=raw.slots[i]; local weight=tonumber(limit) and limit-before or 0
          if type(slot)=="table" and slot.species and weight>0 then
            base[slot.species]=(base[slot.species] or 0)+weight; addLevel(levels,slot,weight)
          end
          before=tonumber(limit) or before
        end
      end
      local dist
      if ok and type(info)=="table" and type(info.dist)=="table" then
        dist=info.chance==0 and {} or info.dist
      else dist=base end
      local rows,total,baseTotal=searchedRows(game,raw,false)
      if not rows then rows,total=rowsFrom(dist,levels) end
      if #rows>0 then groups[#groups+1]={key=terrain,name=terrain=="water" and "WATER / SURF" or terrain:upper(),rows=rows,total=total,levelBase=not baseTotal,search=baseTotal~=nil,baseTotal=baseTotal} end
    end
    -- Record all genuine local possibilities, even if still locked.
    -- The live gate is applied to the HUD and journal selection, not the
    -- source distribution, so acquiring equipment never needs a map reload.
    if knownWater(game,id,enc) then
      local hasSurf=false
      for _,grp in ipairs(groups) do if grp.key=="water" then hasSurf=true;break end end
      if not hasSurf then
        -- A real body of water can support Surf and fishing even where the
        -- native water encounter rate is zero. Journal only; no invented species.
        groups[#groups+1]={key="water",name="WATER / SURF",rows={},total=0,noEncounters=true}
      end
      local defs=field.fishing
      if type(defs)~="table" then
        defs={OLD_ROD={always={species="MAGIKARP",level=5}},GOOD_ROD={pool={{species="GOLDEEN",level=10},{species="POLIWAG",level=10}}},SUPER_ROD={perMap="superRod"}}
      end
      for _,rod in ipairs({"OLD_ROD","GOOD_ROD","SUPER_ROD"}) do
        local f=defs[rod]; local pool
        if type(f)=="table" then
          if type(f.always)=="table" then pool={f.always}
          elseif type(f.pool)=="table" then pool=f.pool
          elseif type(f.perMap)=="string" and type(field[f.perMap])=="table" then pool=field[f.perMap][id] end
        end
        local extended;pool,extended=Search21.fishingPool(game,rod,id,pool)
        local dist,levels={},{}
        if type(pool)=="table" then
          for _,slot in ipairs(pool) do
            if type(slot)=="table" and slot.species then
              dist[slot.species]=(dist[slot.species] or 0)+1;addLevel(levels,slot,1)
            end
          end
        end
        local rows,total,baseTotal
        if extended or rod~="OLD_ROD" or Search21.items(game) then rows,total,baseTotal=searchedRows(game,pool,true) end
        if not rows then rows,total=rowsFrom(dist,levels) end
        if #rows>0 then groups[#groups+1]={key=rod:lower(),name=rod:gsub("_"," "),rows=rows,total=total,rod=rod,search=baseTotal~=nil,baseTotal=baseTotal} end
      end
    end
    eventGroups(d,id,groups,game)
    table.sort(groups,function(a,b)
      local av=pref(game,"radar_rank_"..a.key) or 7
      local bv=pref(game,"radar_rank_"..b.key) or 7
      if av==bv then return a.name<b.name end
      return av<bv
    end)
    return mapName(game,id),groups
  end
  local function entries(game)
    markVisited(game)
    local ids={}
    for id,v in pairs(journalFor(game)) do
      if type(id)=="string" and type(v)=="table" then local _,groups=read(game,id);if #groups>0 then for _,grp in ipairs(groups) do if #grp.rows>0 then ids[#ids+1]=id;break end end end end
    end
    table.sort(ids,function(a,b)
      local ar,br=a:match("^ROUTE_(%d+)$"),b:match("^ROUTE_(%d+)$")
      if ar and br then return tonumber(ar)<tonumber(br) end
      if ar~=nil then return true elseif br~=nil then return false end
      return a<b
    end)
    return ids
  end
  local selectedCache={}
  local function selectedWorldArea(game,viewer)
    if not viewer or viewer.fly or viewer.nestSpecies or type(viewer.locs)~="table" or type(viewer.byMap)~="table" then return nil end
    local loc=viewer.locs[viewer.sel]
    if not loc then return nil end
    local pos=mod.world:current()
    local pid=pos and pos.mapId
    if selectedCache.save==game.save and selectedCache.loc==loc and selectedCache.pid==pid then return selectedCache.id,loc.name end
    local ids=entries(game)
    local best,score
    local name=normLabel(loc.name or ""):gsub("[^A-Z0-9]","")
    for _,id in ipairs(ids) do
      if viewer.byMap[id]==loc then
        local n=normLabel(id):gsub("[^A-Z0-9]","")
        local rank=n==name and 3 or (pos and id==pos.mapId and 2 or 1)
        if not score or rank>score then best,score=id,rank end
      end
    end
    selectedCache={save=game.save,loc=loc,pid=pid,id=best}
    return best,loc.name
  end
  local function owned(game,row)
    local dex=game.save and game.save.pokedex
    return dex and dex.owned and dex.owned[row.id or row.name]==true
  end
  local function levelText(row)
    if row.blocked then return "BLOCKED BY PASSIVE EFFECT" end
    if type(row.levels)~="table" then return "LEVEL DATA UNAVAILABLE" end
    local levels,den={},0
    for lv,w in pairs(row.levels) do levels[#levels+1]=lv; den=den+w end
    table.sort(levels)
    local parts={}
    local baseDen=0
    for _,w in pairs(row.baseLevels or {}) do baseDen=baseDen+w end
    for _,lv in ipairs(levels) do
      local pct=100*row.levels[lv]/den
      local base=baseDen>0 and 100*(row.baseLevels[lv] or 0)/baseDen
      parts[#parts+1]=base and math.abs(base-pct)>.05 and string.format("L%d %.0f>%.0f%%",lv,base,pct) or string.format("L%d %.0f%%",lv,pct)
    end
    return table.concat(parts,"  ")
  end
  local function open(game,direct,initialId)
    if panel then return end
    local ids=entries(game)
    local state={isMenu=true,isOpaque=false,index=1,offset=0,view=direct==true,ids=ids,area=1,spot=1,detail=false}
    local pos=mod.world:current()
    for k,id in ipairs(ids) do if id==(initialId or (pos and pos.mapId)) then state.area=k;break end end
    local function selectSpot(step)
      local count=#state.groups
      if count==0 then state.spot=nil; return end
      local index=state.spot or (step>0 and 0 or 1)
      for _=1,count do
        index=(index-1+step)%count+1
        if available(game,state.groups[index]) then state.spot=index; return end
      end
      state.spot=nil
    end
    local function refresh()
      if state.ids[state.area] then state.name,state.groups=read(game,state.ids[state.area]) else state.name,state.groups="NO VISITED ENCOUNTERS",{} end
      state.spot=nil; state.offset=0;state.detail=false;state.speciesIndex=1
      selectSpot(1)
    end
    refresh()
    function state:draw() end
    function state:exit() if panel==self then panel=nil end end
    function state:update(dt)
      local i=game.input
      if i:wasPressed("b") then
        if self.detail then self.detail=false;self.offset=0
        elseif self.view and not direct then self.view=false; self.offset=0
        else panel=nil;game.stack:pop() end
        return
      end
      if self.view then
        if self.detail then
          local grp=self.groups[self.spot]
          if not grp or not available(game,grp) then self.detail=false; self.offset=0; selectSpot(1); return end
          if grp and #grp.rows>0 then
            if i:wasPressed("down") then self.speciesIndex=math.min(#grp.rows,self.speciesIndex+1) end
            if i:wasPressed("up") then self.speciesIndex=math.max(1,self.speciesIndex-1) end
            self.offset=math.max(0,math.min(self.speciesIndex-1,math.max(self.offset,self.speciesIndex-4)))
            local row=grp.rows[self.speciesIndex]
            if i:wasPressed("a") and row then
              local dex=game.save.pokedex or {}
              if (dex.owned and dex.owned[row.id]) or (dex.seen and dex.seen[row.id]) then
                mod.ui.push(game,"DexEntryMenu",row.id)
              end
            end
          end
        else
          if i:wasPressed("left") and #self.ids>0 then self.area=(self.area-2)%#self.ids+1;refresh() end
          if i:wasPressed("right") and #self.ids>0 then self.area=self.area%#self.ids+1;refresh() end
          if not self.spot or not available(game,self.groups[self.spot]) then selectSpot(1) end
          if i:wasPressed("up") then selectSpot(-1) end
          if i:wasPressed("down") then selectSpot(1) end
          if i:wasPressed("a") and self.spot and available(game,self.groups[self.spot]) then self.detail=true; self.offset=0;self.speciesIndex=1 end
        end
        return
      end
      if i:wasPressed("up") then self.index=(self.index-2)%3+1 end
      if i:wasPressed("down") then self.index=self.index%3+1 end
      if i:wasPressed("a") then
        if self.index==1 then setPref(game,"radar_hud",not pref(game,"radar_hud"))
        elseif self.index==2 then openSettings(game,"radarpage")
        else self.view=true;refresh() end
      end
    end
    game.stack:push(state);panel=state
  end
  radarOpen=open
  mod.hooks:wrap('input.step',function(next,game,dt)
    next(game,dt)
    pcall(markVisited,game)
    if panel or not game.input:wasPressed('select') then return end
    local top=game.stack:top()
    if top and top==townMapViewer then
      local id=selectedWorldArea(game,top)
      if id and dexUnlocked[game.save] then open(game,true,id) end
      return
    end
    local row=top and top.items and top.items[top.index]
    if not (top and top.startCloses and row) then return end
    local label=tostring(row.label):upper():gsub('é','E'):gsub('É','E')
    if label=='DEXNAV' and hasTownMap(game) and dexUnlocked[game.save] then open(game,true)
    elseif label=='POKEDEX' then dexUnlocked[game.save]=true; if hasTownMap(game) and dexOpen then dexOpen(game) else open(game) end end
  end)
  local cacheId,cacheGroups,cacheName,tick,hudWarned,cacheSave,cacheSearch
  local function radarPosition(W,H,w,h,scale,px,py,margin,box)
    box=box or {x=margin,y=margin,w=W-2*margin,h=H-2*margin}
    return fixedRadarPosition(hudBounds,W,H,box,w,h,scale,function(sc)
      return box.x+(box.w-w*sc)*px/100,box.y+(box.h-h*sc)*py/100
    end)
  end
  local worldCacheId,worldCacheSave,worldCacheGroups,worldCacheName,worldCacheTick,worldCacheSearch
  local function worldRadar(game,vp,viewer)
    if not dexUnlocked[game.save] or not pref(game,"start_radar_hud") then return end
    local id,hint=selectedWorldArea(game,viewer)
    worldCacheTick=(worldCacheTick or 0)+1
    local signature=Search21.signature(game,pref)
    if worldCacheId~=id or worldCacheSave~=game.save or worldCacheSearch~=signature or worldCacheTick>=120 then
      worldCacheId,worldCacheSave,worldCacheTick,worldCacheSearch=id,game.save,0,signature
      worldCacheName,worldCacheGroups=nil,nil
      if id then worldCacheName,worldCacheGroups=read(game,id) end
    end
    local groups=availableGroups(game,worldCacheGroups,true)
    local shown={}; for _,grp in ipairs(groups) do
      if pref(game,"start_radar_show_"..grp.key)~=false then shown[#shown+1]=grp end
    end
    local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
    local m=safeMargin(W,H,pref(game,"start_radar_margin"))
    local gx,gw=vp.gameX or 0,vp.gameWidth or W
    local left,right=gx-2*m,W-(gx+gw)-2*m
    local entries={}
    for _,grp in ipairs(shown) do entries[#entries+1]={text=groupTitle(game,grp),grp=grp} end
    if #entries==0 then entries[1]={text=id and "NO UNLOCKED SPOTS" or "AREA NOT VISITED"} end
    local h=68+#entries*17
    local slot=math.max(left,right)
    if slot>=H*.18 then
      local w=184; local sc=math.min(slot/w,(H-2*m)/h)
      local x=left>=right and m or gx+gw+m
      g.translate(x,m);g.scale(sc,sc)
      menuChrome(g,w,h,"POKE RADAR",id and "SELECT: AREA JOURNAL" or "VISIT AREA FIRST",panelBorder(game,pref))
      menuText(g,id and (worldCacheName or tostring(id)) or (hint or "UNKNOWN"),7,26,w-14,13,menuTheme.ink,.80)
      for j,e in ipairs(entries) do
        local y=39+(j-1)*17
        if e.grp then tint(e.grp,1);g.rectangle("fill",5,y,w-10,15);menuText(g,e.text,8,y,w-16,15,menuTheme.text,.85)
        else menuText(g,e.text,7,y,w-14,15,menuTheme.ink,.85) end
      end
    else
      -- Narrow screens: a single small footer (no covering the native map
      -- with a species list). SELECT opens the same area summary.
      local label=id and ("POKE RADAR: "..#shown.." SPOTS  |  SELECT: JOURNAL") or "POKE RADAR: AREA NOT VISITED"
      local hh=math.max(10,H*.055)
      menuColor(g,menuTheme.band,.93);g.rectangle("fill",m,H-m-hh,W-2*m,hh)
      menuText(g,label,m+4,H-m-hh,W-2*m-8,hh,menuTheme.text,.80)
    end
  end
  local function radarEdge(game,w,h,round,radius)
    local alpha,size=panelBorder(game,pref)
    if alpha<=0 then return end
    local line=math.max(.4,math.min(math.min(w,h)*.12,2*size/100))
    menuColor(g,menuTheme.border,alpha/100)
    g.setLineWidth(line);g.rectangle("line",line/2,line/2,math.max(0,w-line),math.max(0,h-line),round and math.max(0,math.min(w,h)*radius/100-line/2) or 0);g.setLineWidth(1)
  end
  local function hud(game,vp)
    if not game.overworld then return end
    local top=game.stack:top()
    if top and top==townMapViewer then worldRadar(game,vp,top); return end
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
    local signature=Search21.signature(game,pref)
    if cacheSave~=game.save or cacheId~=pos.mapId or cacheSearch~=signature or tick>=120 then cacheName,cacheGroups=read(game); cacheId=pos.mapId; cacheSave=game.save;cacheSearch=signature; tick=0 end
    local groups=availableGroups(game,cacheGroups,true)
    table.sort(groups,function(a,b) local aa,bb=hudPref("radar_rank_"..a.key) or 7,hudPref("radar_rank_"..b.key) or 7; if aa==bb then return a.name<b.name end; return aa<bb end)
    local lines={}
    local function shownGroup(group) local v=hudPref("radar_show_"..group.key);return v~=false end
    local fish={};local ordered={}
    for _,grp in ipairs(groups) do if shownGroup(grp) and #grp.rows>0 then
      if grp.rod then fish[#fish+1]=grp;if #fish==1 then ordered[#ordered+1]=fish end
      else ordered[#ordered+1]=grp end
    end end
    groups={};for _,grp in ipairs(ordered) do if grp==fish then for _,rod in ipairs(fish) do groups[#groups+1]=rod end else groups[#groups+1]=grp end end
    for _,group in ipairs(groups) do
      if #group.rows>0 and shownGroup(group) then
        lines[#lines+1]={heading=group.name,group=group,sub=group.rod and group~=fish[1]}
        for j,r in ipairs(group.rows) do lines[#lines+1]={row=r,group=group,j=j} end
      end
    end
    if #lines==0 then
      if not startPreview then return end
      lines[1]={empty=true}
    end
    local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
    local margin=safeMargin(W,H,hudPref("radar_margin"))
    local radarBox={x=margin,y=margin,w=W-2*margin,h=H-2*margin}
    local function attachedPosition(w,h,scale)
      if startPreview or not hudPref("radar_attach_local") then return end
      return attachedRadarPosition(hudBounds,W,H,margin,w,h,scale)
    end
    if not startPreview and hudPref("radar_auto_size") then
      local corner=hudPref("radar_corner") or 0
      local upper=corner==1 or corner==2 or (corner==0 and hudPref("radar_y")<50)
      radarBox.y=upper and margin or H/2+margin
      radarBox.h=math.max(1,H/2-2*margin)
    end
    if not startPreview and hudPref('radar_horizontal') then
      local cols={}
      for _,group in ipairs(ordered) do
        local col={}
        if group==fish then for _,rod in ipairs(fish) do col[#col+1]={heading=rod.name,group=rod};for j,row in ipairs(rod.rows) do col[#col+1]={row=row,j=j,group=rod} end end
        else col[#col+1]={heading=group.name,group=group};for j,row in ipairs(group.rows) do col[#col+1]={row=row,j=j,group=group} end end
        if #col>0 then cols[#cols+1]=col end
      end
      local f=g.getFont(); local pad=math.max(2,f:getHeight()*hudPref("radar_padding")/100)
      local rowH=f:getHeight()*(1+hudPref("radar_row_spacing")/100)+2
      local widths={}; local w=0; local head=f:getHeight()+2*pad
      for j,col in ipairs(cols) do
        local cw=180
        if hudPref("radar_fit") then
          cw=0
          for _,line in ipairs(col) do
            if line.heading then cw=math.max(cw,f:getWidth(groupTitle(game,line.group))+2*pad)
            else local secret,name=reveal(game,line.row,line.j,hudPref("radar_secret"));cw=math.max(cw,f:getWidth(name)+f:getWidth(rateText(game,line.row,line.group,secret))+3*pad+rowH) end
          end
        end
        widths[j]=cw;w=w+cw
      end
      local groupGap=f:getHeight()*hudPref("radar_group_gap")/100
      w=w+math.max(0,#cols-1)*groupGap
      local minW=f:getWidth("POKE RADAR")+f:getWidth("100%")+3*pad
      if #widths==0 then return end
      if w<minW then widths[#widths]=widths[#widths]+minW-w end
      local h,blocks,contours
      w,h,blocks,contours=radarCompactGeometry(cols,widths,head,rowH,groupGap)
      if w<=0 or h<=0 then return end
      local scale=math.min(math.min(W,H)*hudPref('radar_size')/100/180,W/w,H/h)
      if hudPref('radar_auto_size') then scale=math.min(W*.48/w,H*.55/h) end
      local autoX,autoY,autoScale=attachedPosition(w,h,scale)
      scale=autoScale or math.min(scale,radarBox.w/w,radarBox.h/h)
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
        if autoX then rx,ry=autoX,autoY else rx,ry,scale=radarPosition(W,H,w,h,scale,px,py,margin,radarBox) end
        if not rx or scale<=0 then return end
      end
      g.translate(rx,ry); g.scale(scale,scale)
      local rounded=hudPref("radar_round");local radius=hudPref("radar_radius") or 5
      if rounded then
        g.stencil(function()
          for _,b in ipairs(contours) do g.rectangle("fill",b.x,b.y,b.w,b.h,math.min(b.w,b.h)*radius/100) end
        end,"replace",1);g.setStencilTest("equal",1)
      end
      g.setColor(.12,.22,.15,a); g.rectangle('fill',0,0,w,head)
      g.setColor(.95,.97,.88,a); g.print('POKE RADAR',pad,pad); local pct=capturePercent(game,groups); g.print(pct,w-pad-f:getWidth(pct),pad)
      for _,b in ipairs(blocks) do
        local x,cw=b.x,b.w
        for j,line in ipairs(b.col) do
          local group=line.group;local y=b.y+(j-1)*rowH;local textY=y+(rowH-f:getHeight())/2
          tint(group,a,line.heading and hudPref("radar_terrain_color") or hudPref("radar_terrain_color")*.68)
          g.rectangle("fill",x,y,cw,rowH)
          g.setColor(.95,.97,.88,a)
          if line.heading then g.print(groupTitle(game,group),x+pad,textY)
          else
            local secret,name=reveal(game,line.row,line.j,hudPref("radar_secret"));local pct=rateText(game,line.row,group,secret)
            local side=math.min(rowH-2,f:getHeight()*1.15);portrait(game,line.row,x+pad,y+1,side,a)
            g.setColor(.95,.97,.88,a)
            local ts=math.min(1,(cw-3*pad-f:getWidth(pct)-side-2)/math.max(1,f:getWidth(name)))
            if ts>0 then g.print(name,x+pad+side+2,textY,0,ts,ts) end
            g.print(pct,x+cw-pad-f:getWidth(pct),textY)
          end
        end
      end
      -- No full-size border around empty space beneath shorter columns.
      for _,b in ipairs(contours) do
        g.push();g.translate(b.x,b.y);radarEdge(game,b.w,b.h,rounded,radius);g.pop()
      end
      g.setStencilTest()
      return
    end
    local f=g.getFont()
    local pad=math.max(2,f:getHeight()*hudPref("radar_padding")/100)
    local fit=hudPref("radar_fit")
    local minW=f:getWidth("POKE RADAR")+f:getWidth("100%")+3*pad
    for _,line in ipairs(lines) do
      local secret,name
      if line.empty then name="NO UNLOCKED ENCOUNTERS"
      elseif line.heading then name=groupTitle(game,line.group)
      else secret,name=reveal(game,line.row,line.j,hudPref("radar_secret")) end
      local width=f:getWidth(name)+2*pad+(line.row and f:getWidth(rateText(game,line.row,line.group,secret))+3*pad+f:getHeight()*1.15+2 or 0)
      minW=math.max(minW,width)
    end
    local w=fit and minW or math.max(180,minW)
    local rowUnit=f:getHeight()*(1+hudPref("radar_row_spacing")/100)+2
    local headUnit=f:getHeight()+2*pad
    local groupGap=f:getHeight()*hudPref("radar_group_gap")/100
    local gapCount=0; for j,line in ipairs(lines) do if j>1 and line.heading and not line.sub then gapCount=gapCount+1 end end
    local h=headUnit+#lines*rowUnit+gapCount*groupGap
    local s=math.min(math.min(W,H)*hudPref("radar_size")/100/180,W/w,H/h)
    if not startPreview and hudPref("radar_auto_size") then s=math.min(W*.35/w,H*.75/h) end
    local autoX,autoY,autoScale=attachedPosition(w,h,s)
    s=autoScale or math.min(s,radarBox.w/w,radarBox.h/h)
    local a=hudPref("radar_alpha")/100
    local rx,ry
    if startPreview then
      local target=H*.032/f:getHeight()*hudPref("radar_size")/40
      if hudPref("radar_auto_size") then target=H*.043/f:getHeight() end
      s=math.min(startRadarSlot.w/w,startRadarSlot.h/h,target)
      if s<=0 then return end
      rx,ry=startRadarSlot.x,startRadarSlot.y
      if not fit then w=startRadarSlot.w/s end
      -- START is always a compact vertical column anchored at its upper left.
      -- Groups stack immediately below the previous group, not across the slot.
    else
      local corner=hudPref("radar_corner") or 0; local px,py=hudPref("radar_x"),hudPref("radar_y")
      if corner>0 then px=(corner==1 or corner==3) and 0 or 100; py=(corner==1 or corner==2) and 0 or 100 end
      if autoX then rx,ry=autoX,autoY else rx,ry,s=radarPosition(W,H,w,h,s,px,py,margin,radarBox) end
      if not rx or s<=0 then return end
    end
    g.translate(rx,ry); g.scale(s,s)
    if hudPref("radar_round") then g.stencil(function() g.rectangle("fill",0,0,w,h,math.min(w,h)*(hudPref("radar_radius") or 5)/100) end,"replace",1); g.setStencilTest("equal",1) end
    local pct=capturePercent(game,groups)
    g.setColor(.08,.15,.10,a); g.rectangle("fill",0,0,w,headUnit)
    g.setColor(.95,.97,.88,a); g.print("POKE RADAR",pad,pad); g.print(pct,w-pad-f:getWidth(pct),pad)
    local rowH=rowUnit
    -- START uses the same compact row height for every category. Paint only
    -- configured biome spacing, not a second alpha layer below all rows.
    local gaps=0
    for j,line in ipairs(lines) do
      if j>1 and line.heading and not line.sub and groupGap>0 then
        g.setColor(.12,.22,.15,a)
        g.rectangle("fill",0,headUnit+(j-1)*rowH+gaps,w,groupGap)
        gaps=gaps+groupGap
      end
      local y=headUnit+(j-1)*rowH+gaps
      local textY=y+(rowH-f:getHeight())/2
      if line.empty then
        g.setColor(.12,.22,.15,a);g.rectangle("fill",0,y,w,rowH)
        g.setColor(.95,.97,.88,a);g.print("NO UNLOCKED ENCOUNTERS",pad,textY)
      elseif line.heading then
        tint(line.group,a,hudPref("radar_terrain_color")); g.rectangle("fill",0,y,w,rowH)
        g.setColor(.95,.97,.88,a); g.print(groupTitle(game,line.group),pad,textY)
      else
        local secret,name=reveal(game,line.row,line.j,hudPref("radar_secret"))
        tint(line.group,a,hudPref("radar_terrain_color")*.68); g.rectangle('fill',0,y,w,rowH)
        g.setColor(.95,.97,.88,a)
        local pct=rateText(game,line.row,line.group,secret)
        local side=math.min(rowH-2,f:getHeight()*1.15)
        portrait(game,line.row,pad,y+1,side,a)
        g.setColor(.95,.97,.88,a)
        g.print(name,2*pad+side+2,textY);g.print(pct,w-pad-f:getWidth(pct),textY)
      end
    end
    radarEdge(game,w,h,hudPref("radar_round"),hudPref("radar_radius") or 5);g.setStencilTest()
  end
  mod.hooks:wrap('render.hud',function(next,game,vp)
    next(game,vp)
    if not panel or game.stack:top()~=panel then
      g.push("all"); local ok,err=pcall(hud,game,vp); g.pop(); if not ok and not hudWarned then hudWarned=true; mod.log:warn("Radar widget: %s",tostring(err)) end; return
    end
    g.push('all')
    local ok,err=pcall(function()
      local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
      local x,y,mw,mh,s=menuViewport(vp,pref(game,"menu_layout"),panel.detail and 8 or (panel.view and math.min(8,#panel.groups+1) or 4))
      g.translate(x,y); g.scale(s,s)
      local footer=panel.detail and "UP/DOWN: SELECT  A: POKEDEX  B: BACK" or (panel.view and "LEFT/RIGHT: AREA  UP/DOWN: SPOT  A: OPEN" or "UP/DOWN: SELECT   A: OPEN   B: BACK")
      menuChrome(g,mw,mh,"POKE RADAR",footer,panelBorder(game,pref))
      menuColor(g,menuTheme.secondary);g.rectangle("fill",5,27,mw-10,19)
      local title=panel.name:gsub("_"," ")
      if panel.view then title=string.format("%s  %d/%d  |  %s CAUGHT",title,panel.area,#panel.ids,capturePercent(game,availableGroups(game,panel.groups))) end
      menuText(g,title,10,28,mw-20,17,menuTheme.ink)
      if not panel.view then
        local entries={"RADAR HUD: "..(pref(game,"radar_hud") and "ON" or "OFF"),"HUD SETTINGS","VIEW VISITED AREAS"}
        for j,label in ipairs(entries) do
          local y=52+(j-1)*30
          if panel.index==j then menuColor(g,menuTheme.selected);g.rectangle("fill",8,y-3,mw-16,26) end
          menuText(g,label,12,y,mw-24,20,menuTheme.ink)
        end
      elseif not panel.detail then
        if #panel.groups==0 then menuText(g,cpLabel("NO KNOWN ENCOUNTER SPOTS"),12,70,mw-24,20,menuTheme.ink) end
        local first=math.max(1,(panel.spot or 1)-6)
        for j=first,math.min(#panel.groups,first+6) do
          local grp=panel.groups[j]
          local y=49+(j-first)*20
          local ready,reason=available(game,grp)
          if not ready then
            g.setColor(.035,.045,.04,1);g.rectangle("fill",6,y,mw-12,19)
            menuText(g,cpLabel(grp.name),13,y+2,96,15,{.58,.61,.56},.85)
            menuText(g,cpLabel("LOCKED")..": "..cpLabel(reason),118,y,mw-132,19,{.66,.68,.62},.78)
          else
            if j==panel.spot then menuColor(g,menuTheme.selected);g.rectangle("fill",6,y,mw-12,19) end
            tint(grp,1);g.rectangle("fill",10,y+2,100,15)
            menuText(g,cpLabel(grp.name),13,y+2,92,15,menuTheme.text,.9)
            local caught=0;for _,row in ipairs(grp.rows) do if owned(game,row) then caught=caught+1 end end
            local done=0;for _,row in ipairs(grp.rows) do if completed(game,row) then done=done+1 end end
            menuText(g,grp.noEncounters and cpLabel("NO WILD SURF ENCOUNTERS") or grp.event and string.format(cpPortuguese and "%d/%d EVENTOS CONCLUIDOS" or "%d/%d EVENTS COMPLETE",done,#grp.rows) or string.format(cpPortuguese and "%d ESPECIES | %d/%d CAPTURADAS" or "%d SPECIES | %d/%d CAUGHT",#grp.rows,caught,#grp.rows),118,y,mw-132,19,menuTheme.ink,.85)
          end
        end
      else
        local grp=panel.groups[panel.spot]
        if grp and available(game,grp) then
          tint(grp,1);g.rectangle("fill",8,47,mw-16,20)
          menuText(g,cpLabel(grp.name)..(grp.total==0 and (" | "..cpLabel("BLOCKED")) or grp.search and (" | "..cpLabel("BASE > EFFECTIVE")) or ""),12,48,mw-24,18,menuTheme.text,.85)
          if grp.noEncounters then
            menuText(g,cpLabel("SURF AVAILABLE - NO WILD ENCOUNTERS HERE"),12,82,mw-24,20,menuTheme.ink,.9)
            menuText(g,cpLabel("CHECK FISHING SPOTS IN THE AREA SUMMARY."),12,112,mw-24,18,menuTheme.ink,.85)
          end
          for j=1,4 do
            local row=grp.rows[panel.offset+j];local y=69+(j-1)*31
            if row then
              if panel.offset+j==panel.speciesIndex then menuColor(g,menuTheme.selected) else tint(grp,.20) end;g.rectangle("fill",8,y,mw-16,29)
              local secret,name=reveal(game,row,panel.offset+j,true)
              if completed(game,row) then local f=g.getFont();local check=f.hasGlyphs and f:hasGlyphs("✓") and "✓ " or "[X] ";name=check..name end
              portrait(game,row,11,y+2,25,1)
              menuText(g,name,40,y+1,math.max(10,mw*.60-40),14,menuTheme.ink,.85)
              if not secret or grp.event then menuText(g,rateText(game,row,grp,secret),mw*.64,y+1,mw*.36-12,14,menuTheme.ink,.9) end
              local detail=(row.prize and ("LV "..levelText(row).." | REPEATABLE")) or (completed(game,row) and "EVENT COMPLETED") or (closedGift(game,row) and "CHOICE ALREADY MADE") or row.give and ("GIVE "..tostring(row.give):gsub("_"," ")) or owned(game,row) and (((grp.levelBase and "BASE LV / SPECIES: ") or "LV / SPECIES: ")..levelText(row)) or "LEVELS LOCKED - OBTAIN SPECIES"
              menuText(g,detail,40,y+15,mw-52,13,menuTheme.ink,.73)
            end
          end
        end
      end
    end)
    g.pop()
    if not ok then mod.log:warn('CP04 HUD: %s',tostring(err)); panel=nil; game.stack:pop() end
  end)
  return portrait
end

-- R10: original companion panels. All entries come from the loaded version.
local function dexKnows(game,id)
  local dex=game.save and game.save.pokedex
  return dex and ((dex.owned and dex.owned[id]==true) or (dex.seen and dex.seen[id]==true))
end
-- Read only the native version. Traverse backwards, never sideways into sibling branches.
local function levelCatalog(data,id)
  local all=data.pokemon or {};local visited,byMove={},{}
  local function visit(species)
    if visited[species] or not all[species] then return end
    visited[species]=true
    local def=all[species]
    local function add(move,lv)
      if type(move)=="table" then move=move.move or move.id end
      if type(move)~="string" or type(lv)~="number" then return end
      local old=byMove[move]
      if not old or lv<old.level or (lv==old.level and species==id) then
        byMove[move]={move=move,level=lv,source=species}
      end
    end
    for _,m in ipairs(def.level1Moves or {}) do add(m,1) end
    for _,m in ipairs(def.learnset or {}) do if type(m)=="table" then add(m.move or m.id,tonumber(m.level)) end end
    for parent,d in pairs(all) do
      if type(d)=="table" then
        for _,ev in ipairs(d.evolutions or {}) do if ev.species==species then visit(parent) end end
      end
    end
  end
  visit(id)
  local rows={};for _,r in pairs(byMove) do rows[#rows+1]=r end
  table.sort(rows,function(a,b) if a.level==b.level then return a.move<b.move end return a.level<b.level end)
  return rows
end
local function speciesMetadata(game,id,defeated)
  local data=game.data or {};local def=data.pokemon and data.pokemon[id]
  if not def then return {} end
  local sections={{title="BASE STATS / STAT EXP",rows={},stats={}}, {title="MEASUREMENTS / EVOLUTION",rows={},links={}}, {title="LEVEL-UP MOVES",rows={}}, {title="TM / HM / OTHER",rows={}}}
  local function add(n,t) sections[n].rows[#sections[n].rows+1]=t end
  local stats=def.baseStats or {}
  for _,k in ipairs({"hp","attack","defense","speed","special"}) do
    sections[1].stats[#sections[1].stats+1]={k:upper(),stats[k],defeated and stats[k] or nil}
  end
  sections[1].defeated=defeated
  local e=def.dexEntry or {};local height=tonumber(e.heightM)
  if not height and e.heightFt~=nil then height=(tonumber(e.heightFt) or 0)*.3048+(tonumber(e.heightIn) or 0)*.0254 end
  local weight=tonumber(e.weightKg)
  if not weight and e.weight~=nil then weight=(tonumber(e.weight) or 0)*.045359237 end
  add(2,height and string.format("HEIGHT: %.2f m",height) or "HEIGHT: --")
  add(2,weight and string.format("WEIGHT: %.2f kg",weight) or "WEIGHT: --")
  add(2,height and string.format("VS 1.70 m PERSON: %.0f%%",height/1.70*100) or "HEIGHT COMPARISON: --")
  local function label(v) return tostring(v or "?"):gsub("_"," ") end
  local function requirement(ev)
    local method=tostring(ev.method or "?"):upper()
    return method=="LEVEL" and ("LV "..tostring(ev.level or "?")) or method=="ITEM" and label(ev.item) or method
  end
  local function link(other,prefix,ev)
    if not data.pokemon[other] then return end
    local known=dexKnows(game,other)
    add(2,prefix..(known and label(other) or "???").." - "..requirement(ev))
    if known then sections[2].links[#sections[2].rows]=other end
  end
  local parents={}
  for parent,d in pairs(data.pokemon or {}) do
    if type(d)=="table" then
      for _,ev in ipairs(d.evolutions or {}) do if ev.species==id then parents[#parents+1]={id=parent,ev=ev} end end
    end
  end
  table.sort(parents,function(a,b) return tostring(a.id)<tostring(b.id) end)
  for _,parent in ipairs(parents) do link(parent.id,"FROM ",parent.ev) end
  for _,ev in ipairs(def.evolutions or {}) do link(ev.species,"TO ",ev) end
  if #(def.evolutions or {})==0 then add(2,"NO FURTHER EVOLUTION IN THIS DATA") end
  for _,m in ipairs(levelCatalog(data,id)) do
    add(3,(m.level==1 and "START: " or "LV "..m.level..": ")..label(m.move)..(m.source~=id and (" ["..label(m.source).."]") or ""))
  end
  local machines={}
  for item,entry in pairs(data.items or {}) do if type(entry)=="table" and type(entry.machine)=="table" and entry.machine.move then machines[entry.machine.move]=entry.name or item end end
  for _,move in ipairs(def.tmhm or {}) do
    local mid=type(move)=="table" and (move.move or move.id) or move
    add(4,label(machines[mid] or "TM/HM")..": "..label(mid))
  end
  for _,key in ipairs({"tutorMoves","eggMoves","otherMoves"}) do for _,move in ipairs(def[key] or {}) do add(4,key:upper()..": "..label(type(move)=="table" and (move.move or move.id) or move)) end end
  table.sort(sections[4].rows)
  return sections
end
local function companionPanels(mod,pref,portrait)
  local g=love.graphics;local info,battlePanel;local intentId=0
  local function defeatedSpecies(id)
    local known=mod.save:get("defeatedSpeciesR19",{})
    return type(known)=="table" and known[id]==true
  end
  -- Mark only a real opposing battler faint; neither capture nor player faint unlocks yield.
  pcall(function() mod.events:on("battle.fainted",function(ev)
    local battle=ev and ev.battle
    local battler=ev and ev.battler
    if not battle or not battler or battle.enemy~=battler or not battler.mon then return end
    local id=battler.mon.species
    if type(id)~="string" then return end
    local known=mod.save:get("defeatedSpeciesR19",{})
    if type(known)~="table" then known={} end
    if not known[id] then known[id]=true;mod.save:set("defeatedSpeciesR19",known) end
  end) end)
  local function isOwnedEntry(game,top)
    return top and top.species and top.def and top.pageCount and top.picDelay~=nil and not top.forceOwned and (dexKnows(game,top.species) or defeatedSpecies(top.species))
  end
  local function openInfo(game,entry)
    local function getPages(id) return speciesMetadata(game,id,defeatedSpecies(id)) end
    local pages=getPages(entry.species);if #pages==0 then return end
    local state={isMenu=true,isOpaque=false,page=1,offset=0,cursor=1,pages=pages,species=entry.species,history={},combined=false}
    function state:draw() end
    function state:exit() if info==self then info=nil end end
    function state:update()
      local i=game.input
      if i:wasPressed("b") then
        local prior=table.remove(self.history)
        if prior then self.species=prior;self.pages=getPages(prior);self.page=2;self.offset=0;self.cursor=1
        else game.stack:pop() end
        return
      end
      if i:wasPressed("left") or i:wasPressed("right") then
        local step=i:wasPressed("left") and -1 or 1
        local count=self.combined and 3 or #self.pages
        self.page=(self.page-1+step)%count+1;self.offset=0;self.cursor=1
      end
      local rows=self.pages[self.page].rows
      if self.page==2 then
        if i:wasPressed("down") then self.cursor=math.min(math.max(1,#rows),self.cursor+1) end
        if i:wasPressed("up") then self.cursor=math.max(1,self.cursor-1) end
        self.offset=math.max(0,math.min(self.offset,self.cursor-1));self.offset=math.max(self.offset,self.cursor-8)
        if i:wasPressed("a") then
          local dest=self.pages[2].links[self.cursor]
          if dest then
            self.history[#self.history+1]=self.species;self.species=dest;self.pages=getPages(dest)
            self.offset=0;self.cursor=1
          end
        end
      else
        local count=self.combined and self.page==3 and math.max(#rows,#self.pages[4].rows) or #rows
        if i:wasPressed("down") then self.offset=math.min(math.max(0,count-8),self.offset+1) end
        if i:wasPressed("up") then self.offset=math.max(0,self.offset-1) end
      end
    end
    info=state;game.stack:push(state)
  end
  mod.hooks:wrap("input.step",function(next,game,dt)
    local before=game.stack:top()
    next(game,dt)
    local top=game.stack:top()
    if not info and before==top and top and game.input:wasPressed("select") then
      if isOwnedEntry(game,top) and top.picDelay<=0 then openInfo(game,top)
      elseif top.screenId=="PokedexMenu" and type(top.items)=="table" then
        local row=top.items[top.index];local id=row and row.value
        if type(id)=="string" and dexKnows(game,id) and game.data.pokemon[id] then openInfo(game,{species=id}) end
      end
    end
  end)
  -- Battle auxiliary API is optional. Only the engine-supported settled menu hook may open this panel.
  if mod.battle and mod.battle.snapshot and mod.battle.submit then
    pcall(function() mod.hooks:wrap("battle.menu_auxiliary",function(next,game,context)
      if battlePanel or not context or (context.kind~="wild" and context.kind~="trainer") then return next(game,context) end
      local snap=mod.battle:snapshot()
      if not snap or snap.kind~=context.kind or not snap.enemy then return next(game,context) end
      local assigned={}
      for _,key in ipairs({"up","down","left","right"}) do
        local id=pref(game,"registered_"..context.kind.."battle_"..key)
        if type(id)=="string" and id~="" then assigned[#assigned+1]={id=id,key=key} end
      end
      if context.kind=="trainer" and #assigned==0 then return next(game,context) end
      local state={isMenu=true,isOpaque=false,snapshot=snap,kind=context.kind,assigned=assigned,cursor=1,quick=context.kind=="trainer",battleState=game.stack:top(),save=game.save}
      function state:draw() end
      function state:exit() if battlePanel==self then battlePanel=nil end end
      function state:update()
        local i=game.input
        if i:wasPressed("b") then game.stack:pop();return end
        if i:wasPressed("select") and #self.assigned>0 and self.kind=="wild" then self.quick=not self.quick;return end
        if self.quick then
          local n=math.max(1,#self.assigned)
          if i:wasPressed("up") then self.cursor=(self.cursor-2)%n+1 end
          if i:wasPressed("down") then self.cursor=self.cursor%n+1 end
          if i:wasPressed("left") or i:wasPressed("right") then
            local wanted=i:wasPressed("left") and "left" or "right"
            for j,r in ipairs(self.assigned) do if r.key==wanted then self.cursor=j;break end end
          end
        end
        if i:wasPressed("a") then
          local selected=self.quick and self.assigned[self.cursor]
          if selected and not bagHas(game,selected.id) then self.notice="ITEM NOT IN BAG";return end
          game.stack:pop()
          local fresh=mod.battle:snapshot()
          if fresh and fresh.kind==self.kind and game.save==self.save and game.stack:top()==self.battleState then
            if selected then game.cpBattleItemFocusV1={id=selected.id,battle=self.battleState,save=game.save,ticks=0} end
            intentId=intentId+1
            local ok,result=pcall(function()return mod.battle:submit({id=intentId,revision=fresh.revision,kind="menu",choice="item"})end)
            if not ok or result==false then game.cpBattleItemFocusV1=nil end
          end
        end
      end
      battlePanel=state;game.stack:push(state);return true
    end) end)
  end
  mod.hooks:wrap("input.step",function(next,game,dt)
    local result=next(game,dt)
    local focus=game.cpBattleItemFocusV1
    if focus then
      focus.ticks=focus.ticks+1
      local top=game.stack:top()
      if focus.save~=game.save or focus.ticks>90 then game.cpBattleItemFocusV1=nil
      elseif top and (top.screenId=="BagMenu" or top.kind=="bag") and type(top.items)=="table" then
        local states=game.stack.states
        if type(states)=="table" and states[#states-1]==focus.battle then
          if type(top.cpFocusItem)=="function" then top.cpFocusItem(focus.id)
          else
            for j,r in ipairs(top.items) do if r.value==focus.id and not r.cancel then top.index=j;top.scroll=math.max(0,j-(top.cursorRows or top.rows or 3));break end end
          end
        end
        game.cpBattleItemFocusV1=nil
      elseif top~=focus.battle then game.cpBattleItemFocusV1=nil end
    end
    return result
  end)
  mod.hooks:wrap("render.hud",function(next,game,vp)
    next(game,vp)
    local top=game.stack:top()
    if not top then return end
    if top~=info and top~=battlePanel and not isOwnedEntry(game,top) then return end
    g.push("all")
    local ok,err=pcall(function()
      local x,y,w,h,sc=menuViewport(vp,pref(game,"menu_layout"),8)
      g.translate(x,y);g.scale(sc,sc)
      if top==info then
        info.combined=w>=285
        if info.combined and info.page==4 then info.page=3;info.offset=0 end
        local page=info.pages[info.page]
        local footer=info.page==2 and "LEFT/RIGHT: PAGE   UP/DOWN: SELECT   A: OPEN   B: BACK" or "LEFT/RIGHT: PAGE   UP/DOWN: SCROLL   B: BACK"
        local title=info.combined and info.page==3 and "MOVE CATALOG" or page.title
        menuChrome(g,w,h,tostring(info.species).." - "..title,footer,panelBorder(game,pref))
        menuText(g,"PAGE "..info.page.."/"..(info.combined and 3 or #info.pages),9,27,w-18,13,menuTheme.ink,.85)
        if info.page==1 then
          menuColor(g,menuTheme.band);g.rectangle("fill",6,43,w-12,18)
          menuText(g,cpLabel("STAT"),10,43,w*.35,18,menuTheme.text)
          menuText(g,cpLabel("BASE"),w*.44,43,w*.25,18,menuTheme.text)
          menuText(g,cpLabel("STAT EXP YIELD"),w*.68,43,w*.29,18,menuTheme.text)
          for j,row in ipairs(page.stats) do
            local yy=63+(j-1)*18
            menuColor(g,j%2==0 and menuTheme.secondary or menuTheme.body);g.rectangle("fill",6,yy,w-12,17)
            menuText(g,row[1],10,yy,w*.35,17,menuTheme.ink)
            menuText(g,tostring(row[2] or "--"),w*.44,yy,w*.22,17,menuTheme.ink)
            menuText(g,row[3] and ("+"..row[3]) or "?",w*.68,yy,w*.29,17,menuTheme.ink)
          end
          menuText(g,page.defeated and "GEN I: YIELD BEFORE EXP SPLIT / MODIFIERS" or "DEFEAT THIS SPECIES TO REVEAL ITS STAT EXP YIELD",9,160,w-18,15,menuTheme.ink,.88)
        elseif info.combined and info.page==3 then
          local cw=(w-24)/2
          menuBand(g,6,43,cw,17,"LEVEL / INHERITED")
          menuBand(g,12+cw,43,cw,17,"TM / HM / OTHER")
          for j=1,8 do
            local yy=62+(j-1)*15
            local left,right=page.rows[info.offset+j],info.pages[4].rows[info.offset+j]
            if left then menuText(g,left,10,yy,cw-8,14,menuTheme.ink,.94) end
            if right then menuText(g,right,16+cw,yy,cw-8,14,menuTheme.ink,.94) end
          end
          menuText(g,"READ ONLY | [SPECIES] = INHERITED",9,183,w-18,12,menuTheme.ink,.80)
        else
          for j=1,8 do
            local idx=info.offset+j;local row=page.rows[idx]
            if row then
              local yy=43+(j-1)*18
              if info.page==2 and idx==info.cursor then menuColor(g,menuTheme.selected);g.rectangle("fill",6,yy,w-12,17) end
              local narrow=info.page==2 and info.offset==0 and idx<=3 and portrait
              menuText(g,(info.page==2 and page.links[idx] and "> " or "")..row,9,yy,w-(narrow and 75 or 18),16,menuTheme.ink,.95)
            end
          end
          if info.page==2 and info.offset==0 and portrait then
            portrait(game,{id=info.species},w-61,43,48,1,true)
          end
          if #page.rows==0 then menuText(g,cpLabel("NO DATA PROVIDED BY THE GAME"),9,60,w-18,18,menuTheme.ink) end
        end
      elseif top==battlePanel then
        local snap=battlePanel.snapshot;local enemy=snap.enemy;local d=game.data.pokemon and game.data.pokemon[enemy.species] or {};local bs=d.baseStats or {}
        if battlePanel.quick then
          menuChrome(g,w,h,snap.kind:upper().." | REGISTERED ITEMS","A: OPEN BAG  B: BACK"..(snap.kind=="wild" and "  SEL: DVs" or ""),panelBorder(game,pref))
          for j,r in ipairs(battlePanel.assigned) do
            if j==battlePanel.cursor then menuColor(g,menuTheme.selected);g.rectangle("fill",6,35+(j-1)*23,w-12,21) end
            local def=game.data.items[r.id] or {}
            menuText(g,r.key:upper().." | "..tostring(def.name or r.id)..(bagHas(game,r.id) and "" or " [EMPTY]"),10,35+(j-1)*23,w-20,21,menuTheme.ink)
          end
          menuText(g,battlePanel.notice or "ITEM USE REQUIRES NATIVE BAG CONFIRMATION.",10,149,w-20,25,menuTheme.ink)
          return
        end
        menuChrome(g,w,h,tostring(enemy.name or enemy.species).."  LV "..tostring(enemy.level),"A: OPEN BAG   B: BACK"..(#battlePanel.assigned>0 and "  SEL: ITEMS" or ""),panelBorder(game,pref))
        local dv=enemy.dvs or enemy.ivs
        local yy=29
        menuText(g,cpLabel("BASE STATS / DVs (GEN I: 0-15)"),9,yy,w-18,15,menuTheme.ink);yy=yy+17
        for _,key in ipairs({"hp","attack","defense","speed","special"}) do
          menuText(g,key:upper().."  BASE: "..tostring(bs[key] or "?").."   DV: "..tostring(type(dv)=="table" and dv[key] or "N/A"),9,yy,w-18,13,menuTheme.ink,.9);yy=yy+14
        end
        menuText(g,cpLabel("POKE BALLS IN BAG"),9,yy,w-18,13,menuTheme.ink);yy=yy+14
        local balls={};for _,item in ipairs(snap.items or {}) do if item.ball then balls[#balls+1]=tostring(item.name or item.id)..": "..tostring(item.count) end end
        menuText(g,#balls>0 and table.concat(balls,"  |  ") or "NONE",9,yy,w-18,18,menuTheme.ink,.9)
        if not dv then menuText(g,cpLabel("DVs NOT EXPOSED BY THIS PORT API"),9,yy+20,w-18,13,menuTheme.ink,.8) end
      else
        -- Native entry itself remains untouched, including its B behavior.
        menuColor(g,menuTheme.band,.95);g.rectangle("fill",4,h-18,w-8,14)
        menuText(g,cpLabel("SELECT: SPECIES DATA"),8,h-18,w-16,14,menuTheme.text,.82)
      end
    end)
    g.pop();if not ok then mod.log:warn("CP R10 companion: %s",tostring(err)) end
  end)
end

-- R24: Only a real SummaryMenu opened from the field Party can expose
-- that party member's DVs / MOVE7. Box, battle and picker states are excluded.
local function summaryPartyIndex(game,top)
  if not (game and game.save and type(top)=="table" and top.screenId=="SummaryMenu"
    and top.game==game and not top.closing and (tonumber(top.whiteHold) or 0)<=0) then return end
  local states=game.stack and game.stack.states
  if type(states)~="table" or states[#states]~=top then return end
  local parent=states[#states-1]
  if not (type(parent)=="table" and parent.screenId=="PartyMenu" and parent.game==game)
    or parent.battle or parent.pickOnly or parent.itemUse or parent.tmhm or parent.evoStone
    or parent.forceSwitch or parent.heal or parent.swapAnim or parent.swapFrom or parent.softboiledFrom then return end
  -- Match by identity, not species or the old Party cursor: a summary
  -- may have been scrolled to another member by a compatible mod.
  for i,mon in ipairs(game.save.party or {}) do
    if mon==top.mon and (not parent.party or parent.party[i]==mon) then return i end
  end
end

-- R11: only read existing native gift/capture/trade records; never pre-roll DVs.
-- R21: commit to the live native party, never to API3's temporary Mon record.
local function relearn21(mod,pref)
  local panel
  if mod.events and mod.events.on then mod.events:on("screen.pushed",function(ev)
    local st=ev and ev.state
    if not st or st.screenId~="SummaryMenu" or type(st.draw)~="function" or st.cp15Hint then return end
    st.cp15Hint=true;local original=st.draw
    st.draw=function(self,...)
      original(self,...)
      if not summaryPartyIndex(self.game,self) then return end
      local ok,Font=pcall(require,"src.render.Font")
      if not ok or not Font.draw or not love or not love.graphics then return end
      love.graphics.push("all");love.graphics.setColor(0,0,0,1)
      Font.draw(self.page==2 and "SEL: MOVE7" or "SEL: STATUS",72,0)
      love.graphics.pop()
    end
  end) end
  local g=love.graphics
  local protected={CUT=true,FLY=true,SURF=true,STRENGTH=true,FLASH=true}
  local function label(id) return tostring(id or "EMPTY"):gsub("_"," ") end
  -- Read-only, live move information. Gen 1's engine uses the explicit
  -- move category first, then the loaded type chart, not a modern split.
  local defaultSpecial={FIRE=true,WATER=true,GRASS=true,ELECTRIC=true,PSYCHIC_TYPE=true,PSYCHIC=true,ICE=true,DRAGON=true}
  local defaultPhysical={NORMAL=true,FIGHTING=true,FLYING=true,POISON=true,GROUND=true,ROCK=true,BUG=true,GHOST=true}
  local descriptions={
    NO_ADDITIONAL_EFFECT="NONE",
    CPB_SAND_ATTACK_EFFECT="TARGET ACCURACY -1",
    CPB_FLASH_EFFECT="TARGET ACCURACY -2",
    BURN_SIDE_EFFECT1="10% BURN",BURN_SIDE_EFFECT2="30% BURN",
    FREEZE_SIDE_EFFECT1="10% FREEZE",
    PARALYZE_SIDE_EFFECT1="10% PARALYSIS",PARALYZE_SIDE_EFFECT2="30% PARALYSIS",
    POISON_SIDE_EFFECT1="20% POISON",POISON_SIDE_EFFECT2="40% POISON",
    FLINCH_SIDE_EFFECT1="10% FLINCH",FLINCH_SIDE_EFFECT2="30% FLINCH",
    CONFUSION_SIDE_EFFECT="10% CONFUSION",
    ATTACK_DOWN_SIDE_EFFECT="33% TARGET ATTACK -1",
    DEFENSE_DOWN_SIDE_EFFECT="33% TARGET DEFENSE -1",
    SPEED_DOWN_SIDE_EFFECT="33% TARGET SPEED -1",
    SPECIAL_DOWN_SIDE_EFFECT="33% TARGET SPECIAL -1",
    ATTACK_UP1_EFFECT="USER ATTACK +1",ATTACK_UP2_EFFECT="USER ATTACK +2",
    DEFENSE_UP1_EFFECT="USER DEFENSE +1",DEFENSE_UP2_EFFECT="USER DEFENSE +2",
    SPEED_UP1_EFFECT="USER SPEED +1",SPEED_UP2_EFFECT="USER SPEED +2",
    SPECIAL_UP1_EFFECT="USER SPECIAL +1",SPECIAL_UP2_EFFECT="USER SPECIAL +2",
    EVASION_UP1_EFFECT="USER EVASION +1",EVASION_UP2_EFFECT="USER EVASION +2",
    ATTACK_DOWN1_EFFECT="TARGET ATTACK -1",ATTACK_DOWN2_EFFECT="TARGET ATTACK -2",
    DEFENSE_DOWN1_EFFECT="TARGET DEFENSE -1",DEFENSE_DOWN2_EFFECT="TARGET DEFENSE -2",
    SPEED_DOWN1_EFFECT="TARGET SPEED -1",SPEED_DOWN2_EFFECT="TARGET SPEED -2",
    SPECIAL_DOWN1_EFFECT="TARGET SPECIAL -1",SPECIAL_DOWN2_EFFECT="TARGET SPECIAL -2",
    ACCURACY_DOWN1_EFFECT="TARGET ACCURACY -1",ACCURACY_DOWN2_EFFECT="TARGET ACCURACY -2",
    SLEEP_EFFECT="PUTS TARGET TO SLEEP",POISON_EFFECT="POISONS TARGET",
    PARALYZE_EFFECT="PARALYZES TARGET",CONFUSION_EFFECT="CONFUSES TARGET",
    LEECH_SEED_EFFECT="DRAIN AND HEAL EACH TURN",
    HEAL_EFFECT="RESTORES USER HP",LIGHT_SCREEN_EFFECT="BOOSTS SPECIAL DEFENSE",
    REFLECT_EFFECT="BOOSTS PHYSICAL DEFENSE",MIST_EFFECT="PREVENTS STAT DROPS",
    FOCUS_ENERGY_EFFECT="MODIFIES CRITICAL HIT RATE",HAZE_EFFECT="RESETS STAT CHANGES",
    SUBSTITUTE_EFFECT="CREATES HP SUBSTITUTE",CONVERSION_EFFECT="COPIES TARGET TYPE",
    TRANSFORM_EFFECT="TRANSFORMS INTO TARGET",DISABLE_EFFECT="DISABLES A MOVE",
    SPLASH_EFFECT="NO EFFECT",TWO_TO_FIVE_ATTACKS_EFFECT="2-5 HITS",
    ATTACK_TWICE_EFFECT="2 HITS",TWINEEDLE_EFFECT="2 HITS; 20% POISON",
    SPECIAL_DAMAGE_EFFECT="FIXED OR LEVEL-BASED DAMAGE",SUPER_FANG_EFFECT="HALVES TARGET CURRENT HP",
    OHKO_EFFECT="ONE-HIT KO; CAN FAIL",
    RECOIL_EFFECT="RECOIL: 1/4 DAMAGE DEALT",DRAIN_HP_EFFECT="HEAL 1/2 DAMAGE DEALT",
    DREAM_EATER_EFFECT="SLEEPING TARGET; HEAL 1/2 DAMAGE",
    CHARGE_EFFECT="CHARGE FOR 1 TURN",FLY_EFFECT="CHARGE; AVOID MOST HITS",
    TRAPPING_EFFECT="2-5 LOCKED HITS; TARGET CANNOT ACT",
    THRASH_PETAL_DANCE_EFFECT="LOCKED ATTACKS; THEN CONFUSION",
    JUMP_KICK_EFFECT="RECOIL ON MISS",EXPLODE_EFFECT="USER FAINTS",
    HYPER_BEAM_EFFECT="RECHARGE IF REQUIRED",PAY_DAY_EFFECT="GENERATES MONEY",
    SWIFT_EFFECT="NEVER MISSES",RAGE_EFFECT="ATTACK RISES WHEN HIT",
    BIDE_EFFECT="STORES AND RETURNS DAMAGE",
    SWITCH_AND_TELEPORT_EFFECT="ESCAPE WILD BATTLE",
    METRONOME_EFFECT="CALLS RANDOM MOVE",MIRROR_MOVE_EFFECT="COPIES LAST FOE MOVE",
    MIMIC_EFFECT="COPIES ONE MOVE",COUNTER_EFFECT="RETURNS 2X ELIGIBLE DAMAGE",
  }
  local function moveInfo(game,id,record)
    local d=game.data or {};local m=(d.moves or {})[id]
    if type(m)~="table" then return nil end
    local typ=m.type
    local tr=d.type_chart and d.type_chart.types and d.type_chart.types[typ]
    local name=type(tr)=="table" and tr.name or typ=="PSYCHIC_TYPE" and "PSYCHIC" or typ
    local effect=type(m.effect)=="string" and m.effect or "NO_ADDITIONAL_EFFECT"
    local rec=d.move_effects and d.move_effects[effect]
    local power=tonumber(m.power)
    local fixed=effect=="SPECIAL_DAMAGE_EFFECT" or effect=="SUPER_FANG_EFFECT" or effect=="OHKO_EFFECT" or effect=="BIDE_EFFECT" or id=="COUNTER"
    local cat=m.category
    if cat~="physical" and cat~="special" and cat~="status" then
      if power==0 and not fixed then cat="status"
      elseif type(tr)=="table" then cat=tr.category
      elseif defaultSpecial[typ] then cat="special"
      elseif defaultPhysical[typ] then cat="physical" end
    end
    local acc=tonumber(m.accuracy)
    local accuracy=acc and acc>0 and tostring(acc).."%" or "--"
    if effect=="SWIFT_EFFECT" or type(rec)=="table" and rec.neverMiss==true then accuracy="ALWAYS"
    elseif type(rec)=="table" and rec.kind=="primary" and not rec.accuracyChecked then accuracy="--" end
    local desc=descriptions[effect] or (label(effect:gsub("_EFFECT$","")).." [CUSTOM]")
    local b=game.cpEditionBridgeV1 and game.cpEditionBridgeV1.battle
    local cp=(b and b.profile and b.profile~="original") or (d.move_effects and d.move_effects.CPB_SAND_ATTACK_EFFECT~=nil)
    
    if id=="COUNTER" then desc="RETURNS 2X ELIGIBLE DAMAGE"
    elseif id=="REST" then desc="FULL HEAL; USER SLEEPS"
    elseif id=="TOXIC" then desc=cp and "BAD POISON: 1/8 MAX HP/TURN" or "BAD POISON; DAMAGE INCREASES"
    elseif effect=="LEECH_SEED_EFFECT" and cp then desc="DRAIN 1/8 MAX HP/TURN"
    elseif effect=="TRAPPING_EFFECT" and cp then desc="TRAP 4-5 TURNS; 1/8 HP/TURN"
    elseif effect=="FOCUS_ENERGY_EFFECT" and cp then desc="INCREASES CRITICAL HIT RATE"
    elseif effect=="SPECIAL_DAMAGE_EFFECT" then
      if type(m.fixedDamage)=="number" then desc="FIXED "..m.fixedDamage.." HP"
      elseif m.fixedDamage=="level" or id=="NIGHT_SHADE" or id=="SEISMIC_TOSS" then desc="DAMAGE = USER LEVEL"
      elseif id=="SONICBOOM" or id=="SONIC_BOOM" then desc="FIXED 20 HP"
      elseif id=="DRAGON_RAGE" then desc="FIXED 40 HP"
      elseif id=="PSYWAVE" then desc="VARIABLE LEVEL-BASED DAMAGE" end
    end
    local high=m.highCrit==true
    local extra=effect=="CPB_FLASH_EFFECT" and "USER EVASION +1" or high and "HIGH CRITICAL HIT RATE" or effect=="TRAPPING_EFFECT" and cp and "NO SWITCH / RUN; TARGET CAN ACT" or nil
    return {type=name and tostring(name):upper() or "--",cat=type(cat)=="string" and cat:upper() or "--",
      power=not fixed and power and power>0 and tostring(power) or "--",accuracy=accuracy,
      pp=record and (tostring(record.pp or "--").."/"..tostring(tonumber(m.pp) and (m.pp+math.min(3,math.max(0,tonumber(record.ppUps) or 0))*math.min(7,math.floor(m.pp/5))) or "--")) or (tonumber(m.pp) and tostring(m.pp) or "--"),effect=desc,extra=extra}
  end
  -- R28: TMs are taught from their real item metadata and the live save,
  -- independent of the first-three-slot passive encounter rules.
  local function quantity(box,id)
    local n=type(box)=="table" and box[id]
    return n==true and 1 or (type(n)=="number" and n>0 and math.floor(n) or 0)
  end
  local function tmReusable(game,item)
    local bridge=game.cpEditionBridgeV1
    return item.effect=="CP_ITEMS_TM" or (type(bridge)=="table" and type(bridge.items)=="table")
  end
  local function machineLocation(save,id)
    local bag=quantity(save.inventory,id)>0
    local pc=quantity(save.pcItems,id)>0
    return bag and "BAG" or pc and "PC" or nil,bag and pc
  end
  local function machineLabel(item,id)
    local number=tonumber(item.machine.number)
    local kind=item.machine.kind=="HM" and "HM" or "TM"
    if number and number>=1 and number<=99 and number%1==0 then return string.format("%s%02d",kind,number) end
    local name=tostring(item.name or id)
    return name:match(kind.."%s*%d+") or kind
  end
  local function compatibility(data,mon)
    local species=(data.pokemon or {})[mon.species]
    local compatible={}
    for _,m in ipairs(species and species.tmhm or {}) do
      local id=type(m)=="table" and (m.move or m.id) or m
      if type(id)=="string" then compatible[id]=true end
    end
    return compatible
  end
  local function fieldHM(game,id)
    if protected[id] then return true end
    for _,item in pairs(game.data.items or {}) do
      local m=type(item)=="table" and item.machine
      if type(m)=="table" and m.kind=="HM" and m.move==id then return true end
    end
    return false
  end
  local function removalSafety(game,mon,slot,deleting)
    local old=mon.moves[slot]
    if deleting and (not old or #mon.moves<=1) then return false,"KEEP AT LEAST ONE MOVE." end
    if not old or not fieldHM(game,old.id) then return true end
    for _,member in ipairs(game.save.party or {}) do
      for j,move in ipairs(member.moves or {}) do
        if (member~=mon or j~=slot) and type(move)=="table" and move.id==old.id then return true end
      end
    end
    local ow=game.overworld
    if old.id=="SURF" and ((ow and ow.player and ow.player.surfing) or game.save.surfing) then
      return false,"KEEP SURF WHILE IN WATER."
    end
    if old.id=="STRENGTH" and ow and ow.strengthActive then
      return false,"KEEP STRENGTH WHILE ACTIVE."
    end
    -- Conservative recovery rule: a last field HM can only be lost if the
    -- same party member can immediately learn it again here, for free.
    local def=(game.data.moves or {})[old.id]
    if def and type(def.pp)=="number" and def.pp>0 and compatibility(game.data,mon)[old.id] then
      for id,item in pairs(game.data.items or {}) do
        local m=type(item)=="table" and item.machine
        if type(m)=="table" and m.kind=="HM" and m.move==old.id and machineLocation(game.save,id) then return true end
      end
    end
    return false,"LAST HM: NO SAFE WAY TO RELEARN."
  end
  local function eligible(game,mon)
    local known={};for _,r in ipairs(mon.moves or {}) do
      local id=type(r)=="table" and r.id or r
      if type(id)=="string" then known[id]=true end
    end
    local rows={}
    local data=game.data or {}
    local function validMove(id)
      local def=(data.moves or {})[id]
      return not known[id] and def and type(def.pp)=="number" and def.pp>0
    end
    for _,r in ipairs(levelCatalog(data,mon.species)) do
      if r.level<=(tonumber(mon.level) or 0) and validMove(r.move) then
        rows[#rows+1]=r;known[r.move]=true
      end
    end
    -- Compatibility belongs to the CURRENT species, not an ancestor or
    -- sibling. Level-up rows win over a TM for the same move (no cost).
    local compatible=compatibility(data,mon)
    local candidates={}
    for id,item in pairs(data.items or {}) do
      local m=type(item)=="table" and item.machine
      if type(id)=="string" and type(m)=="table" and (m.kind=="TM" or m.kind=="HM")
        and type(m.move)=="string" and compatible[m.move] and validMove(m.move) then
        local source,both=machineLocation(game.save,id)
        if source then
          candidates[#candidates+1]={move=m.move,item=id,source=source,both=both,
            tm=machineLabel(item,id),number=tonumber(m.number) or 999,reusable=m.kind=="HM" or tmReusable(game,item),kind=m.kind}
        end
      end
    end
    -- Prefer a reusable copy, then the Bag, then stable native TM order.
    table.sort(candidates,function(a,b)
      if a.reusable~=b.reusable then return a.reusable end
      if a.source~=b.source then return a.source=="BAG" end
      if a.kind~=b.kind then return a.kind=="TM" end
      if a.number~=b.number then return a.number<b.number end
      return a.item<b.item
    end)
    local machines={}
    for _,r in ipairs(candidates) do
      if not known[r.move] then known[r.move]=true;machines[#machines+1]=r end
    end
    table.sort(machines,function(a,b)
      if a.kind~=b.kind then return a.kind=="TM" end
      if a.number~=b.number then return a.number<b.number end
      return a.item<b.item
    end)
    for _,r in ipairs(machines) do rows[#rows+1]=r end
    return rows
  end
  local function copyTable(t)
    local out={}
    for k,v in pairs(type(t)=="table" and t or {}) do out[k]=type(v)=="table" and copyTable(v) or v end
    return out
  end
  -- Plan removal on isolated inventory copies before writing either the
  -- party or inventory. Bag.remove maintains native order and split stacks.
  local function plannedRemoval(game,r)
    if not r.item or r.reusable then return {} end
    local save=game.save
    local pc=r.source=="PC"
    local inventory,order,stacks=pc and "pcItems" or "inventory",pc and "pcOrder" or "bagOrder",pc and "pcStacks" or "bagStacks"
    local before=quantity(save[inventory],r.item)
    if before<1 then return nil end
    local scratch={inventory=copyTable(save[inventory]),bagOrder=copyTable(save[order])}
    if type(save[stacks])=="table" then scratch.bagStacks=copyTable(save[stacks]) end
    if pc and not scratch.bagStacks then
      -- The native PC stores aggregate counts in pcItems and an ordered
      -- item list in pcOrder. Only remove its order entry at quantity zero.
      scratch.inventory[r.item]=before>1 and before-1 or nil
      if before==1 then
        for j=#scratch.bagOrder,1,-1 do if scratch.bagOrder[j]==r.item then table.remove(scratch.bagOrder,j) end end
      end
    else
      local ok,Bag=pcall(require,"src.inventory.Bag")
      if not ok or type(Bag)~="table" or type(Bag.remove)~="function" then return nil end
      local removed=pcall(Bag.remove,scratch,r.item,1,game.data)
      if not removed then return nil end
    end
    if quantity(scratch.inventory,r.item)~=before-1 then return nil end
    for id in pairs(save[inventory]) do
      if id~=r.item and quantity(scratch.inventory,id)~=quantity(save[inventory],id) then return nil end
    end
    for id in pairs(scratch.inventory) do
      if id~=r.item and quantity(scratch.inventory,id)~=quantity(save[inventory],id) then return nil end
    end
    local plan={{key=inventory,old=save[inventory],new=scratch.inventory},{key=order,old=save[order],new=scratch.bagOrder}}
    if scratch.bagStacks~=nil then plan[#plan+1]={key=stacks,old=save[stacks],new=scratch.bagStacks} end
    return plan
  end
  local function valid(game,top,index)
    if summaryPartyIndex(game,top)==index and index~=nil then
      local mon=game.save.party[index]
      if mon and type(mon.moves)=="table" then return mon end
      return
    end
    if not (game and game.save and top and top.game==game and top.screenId=="PartyMenu"
      and not (top.battle or top.pickOnly or top.itemUse or top.tmhm or top.evoStone or top.forceSwitch or top.heal or top.swapAnim or top.swapFrom or top.softboiledFrom)) then return end
    local party=game.save.party
    local mon=party and party[index]
    if mon and (not top.party or top.party[index]==mon) and type(mon.moves)=="table" then return mon end
  end
  local function live(s,game)
    if game.save~=s.save or not game.save.party or game.save.party[s.partyIndex]~=s.mon then return end
    return s.mon
  end
  local function commit(s,game)
    local mon=live(s,game)
    if not mon or mon.moves~=s.moves then return false,"PARTY CHANGED. REOPEN MENU." end
    local old=mon.moves[s.slot]
    if old~=s.old or (old and (old.id~=s.oldId or old.pp~=s.oldPP)) then return false,"MOVE CHANGED. REOPEN MENU." end
    local safe,reason=removalSafety(game,mon,s.slot,s.deleting)
    if not safe then return false,reason end
    if s.deleting then
      -- Keep the original contiguous native array and all surviving records.
      local before={};for j,r in ipairs(mon.moves) do before[j]=r end
      local ok=pcall(table.remove,mon.moves,s.slot)
      local verified=ok and #mon.moves==#before-1
      for j,r in ipairs(mon.moves) do
        if r~=before[j<s.slot and j or j+1] then verified=false end
      end
      if not verified then
        pcall(function() for j=#mon.moves,1,-1 do mon.moves[j]=nil end;for j,r in ipairs(before) do mon.moves[j]=r end end)
        return false,"WRITE FAILED. NO CHANGE CONFIRMED."
      end
      return true,label(old.id).." FORGOTTEN!"
    end
    local allowed
    for _,r in ipairs(eligible(game,mon)) do
      if r.move==s.chosen.move and r.item==s.chosen.item then allowed=r;break end
    end
    if not allowed or s.slot<1 or s.slot>4 or (not old and s.slot~=#mon.moves+1) then return false,"MOVE NOT AVAILABLE." end
    -- Recheck the inventory and displayed cost at the final confirmation;
    -- do not silently switch a player from a reusable TM to a consumed one.
    if allowed.item and (allowed.source~=s.chosen.source or allowed.reusable~=s.chosen.reusable) then
      return false,"MACHINE LOCATION OR COST CHANGED. REOPEN."
    end
    local plan=plannedRemoval(game,allowed)
    if not plan then return false,"TM COULD NOT BE USED. NO CHANGE." end
    local def=game.data.moves[allowed.move]
    -- No PP-refill exploit when repeatedly replacing moves, no inherited PP Ups.
    local pp=old and math.min(math.max(0,tonumber(old.pp) or 0),def.pp) or def.pp
    local ok=pcall(function()
      mon.moves[s.slot]={id=allowed.move,pp=pp}
      for _,change in ipairs(plan) do game.save[change.key]=change.new end
    end)
    local saved=game.save.party[s.partyIndex];local written=saved and saved.moves[s.slot]
    local verified=ok and written and written.id==allowed.move and written.pp==pp
    for _,change in ipairs(plan) do if game.save[change.key]~=change.new then verified=false end end
    if not verified then
      pcall(function() mon.moves[s.slot]=old end)
      for _,change in ipairs(plan) do pcall(function() game.save[change.key]=change.old end) end
      return false,"WRITE FAILED. NO CHANGE CONFIRMED."
    end
    return true,label(allowed.move).." LEARNED!  PP "..pp.."/"..def.pp
  end
  local function open(game,index,source,initial)
    if panel then return end
    local mon=valid(game,source,index)
    if not mon then return end
    local s={isMenu=true,isOpaque=false,mon=mon,moves=mon.moves,save=game.save,partyIndex=index,rows=eligible(game,mon),index=1,slot=1,mode=initial or "current",
      renameText=type(mon.nickname)=="string" and not mon.nickname:find("[^ -~]") and mon.nickname:sub(1,10) or "",renameIndex=1}
    local keyboard={}
    for c in ("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -.!?"):gmatch(".") do keyboard[#keyboard+1]=c end
    keyboard[#keyboard+1]="DEL";keyboard[#keyboard+1]="RESET";keyboard[#keyboard+1]="OK";keyboard[#keyboard+1]="CANCEL"
    s.keyboard=keyboard
    local function renameDone()
      local native=live(s,game);if not native then game.stack:pop();return end
      local species=game.data.pokemon[native.species]
      local name=s.renameText:gsub("^%s+",""):gsub("%s+$","")
      if name=="" or species and name==species.name then native.nickname=nil else native.nickname=name end
      s.message="NICKNAME SAVED: "..tostring(native.nickname or (species and species.name) or native.species)
      s.success=true;s.mode="result"
    end
    function s:draw() end
    function s:exit() if panel==self then panel=nil end end
    function s:update()
      local i=game.input
      if not live(self,game) then game.stack:pop();return end
      if self.mode=="nickname" then
        if i:wasPressed("b") then game.stack:pop();return end
        if i:wasPressed("start") then renameDone();return end
        local delta=i:wasPressed("left") and -1 or i:wasPressed("right") and 1 or i:wasPressed("up") and -8 or i:wasPressed("down") and 8 or 0
        if delta~=0 then self.renameIndex=(self.renameIndex-1+delta)%#keyboard+1 end
        if i:wasPressed("a") then
          local key=keyboard[self.renameIndex]
          if key=="DEL" then self.renameText=self.renameText:sub(1,-2)
          elseif key=="RESET" then self.renameText=""
          elseif key=="OK" then renameDone()
          elseif key=="CANCEL" then game.stack:pop()
          elseif #self.renameText<10 then self.renameText=self.renameText..key end
        end
        return
      end
      if self.mode=="current" then
        local n=#mon.moves
        if i:wasPressed("b") then game.stack:pop();return end
        if i:wasPressed("up") then self.slot=math.max(1,(self.slot-2)%math.max(1,n)+1) end
        if i:wasPressed("down") then self.slot=self.slot%math.max(1,n)+1 end
        if i:wasPressed("a") or i:wasPressed("right") or i:wasPressed("left") then self.mode="catalog";self.index=1 end
        if i:wasPressed("select") then self.mode="nickname" end
        return
      end
      if self.mode=="catalog" and (i:wasPressed("left") or i:wasPressed("right")) then self.mode="current";return end
      if i:wasPressed("b") then
        if self.mode=="confirm" then self.mode="slot"
        elseif self.mode=="slot" then self.mode="catalog"
        elseif self.mode=="catalog" and initial~="catalog" then self.mode="current"
        else game.stack:pop() end
        return
      end
      if self.mode=="result" then if i:wasPressed("a") then game.stack:pop() end;return end
      if self.mode=="confirm" then
        if i:wasPressed("a") then
          local ok,msg=commit(self,game);self.message=msg;self.success=ok;self.mode="result"
        end
        return
      end
      local n=self.mode=="catalog" and (#self.rows+1) or (self.deleting and #mon.moves or math.min(4,#mon.moves+1))
      local key=self.mode=="catalog" and "index" or "slot"
      if n>0 then
        if i:wasPressed("up") then self[key]=(self[key]-2)%n+1 end
        if i:wasPressed("down") then self[key]=self[key]%n+1 end
      end
      if not i:wasPressed("a") or n==0 then return end
      if self.mode=="catalog" then
        self.chosen=self.rows[self.index];self.deleting=self.chosen==nil;self.slot=1;self.notice=nil;self.mode="slot"
      else
        local old=mon.moves[self.slot]
        local safe,reason=removalSafety(game,mon,self.slot,self.deleting)
        if not safe then self.notice=reason;return end
        self.old=old;self.oldId=old and old.id;self.oldPP=old and old.pp;self.notice=nil;self.mode="confirm"
      end
    end
    panel=s;game.stack:push(s)
  end
  -- Nickname and MOVE7 live in Summary/party inspector only.
  -- SELECT on party continues to open DVs; A in that panel is a fallback
  -- for Pokémon with a full native field-move submenu.
  mod.hooks:wrap("render.hud",function(next,game,vp)
    next(game,vp)
    if not panel or game.stack:top()~=panel then return end
    g.push("all")
    local ok,err=pcall(function()
      local x,y,w,h,sc=menuViewport(vp,pref(game,"menu_layout"))
      g.translate(x,y);g.scale(sc,sc)
      local s=panel
      menuChrome(g,w,h,(s.mode=="current" and "MOVESET | " or "MOVE7 | ")..label(s.mon.species),s.mode=="confirm" and "A: CONFIRM   B: CANCEL" or s.mode=="result" and "A / B: BACK" or s.mode=="current" and "LEFT/RIGHT: MOVE7  A: LEARN  SEL: NAME  B: BACK" or s.mode=="nickname" and "A: KEY   START: SAVE   B: CANCEL" or (s.mode=="catalog" and "LEFT/RIGHT: MOVESET  A: OPEN  B: BACK" or "UP/DOWN: SELECT   A: OPEN   B: BACK"),panelBorder(game,pref))
      local function row(yy,txt,selected)
        menuColor(g,selected and menuTheme.selected or menuTheme.secondary);g.rectangle("fill",6,yy,w-12,18)
        menuText(g,txt,11,yy,w-22,18,menuTheme.ink)
      end
      -- Shared detail card updates as the cursor moves. 218 logical
      -- height: reserve the footer; keep list and detail bounds disjoint.
      local function moveCard(id,yy,heading,record)
        local m=moveInfo(game,id,record)
        menuColor(g,menuTheme.secondary);g.rectangle("fill",6,yy,w-12,59)
        if not m then
          menuText(g,cpLabel(heading or (id and "MOVE DATA UNAVAILABLE" or "SELECT A MOVE")),11,yy+3,w-22,16,menuTheme.ink)
          return
        end
        menuText(g,(heading and heading.." | " or "")..(cpPortuguese and "TIPO: " or "TYPE: ")..m.type.."  |  "..m.cat,11,yy+2,w-22,14,menuTheme.ink)
        menuText(g,(cpPortuguese and "PODER: " or "POWER: ")..m.power..(cpPortuguese and "  PREC: " or "  ACC: ")..m.accuracy.."  PP: "..m.pp,11,yy+16,w-22,14,menuTheme.ink)
        menuText(g,(cpPortuguese and "EFEITO: " or "EFFECT: ")..m.effect,11,yy+30,w-22,14,menuTheme.ink)
        if m.extra then menuText(g,m.extra,11,yy+44,w-22,13,menuTheme.ink) end
      end
      if s.mode=="current" then
        menuText(g,cpLabel("CURRENT MOVES | UP / DOWN: DETAILS"),10,27,w-20,14,menuTheme.ink)
        for j=1,4 do
          local r=s.mon.moves[j];local m=r and moveInfo(game,r.id,r)
          row(43+(j-1)*19,r and (j..". "..label(r.id).." | "..(m and m.type or "--").." "..(m and m.cat:sub(1,3) or "--").." P"..(m and m.power or "--").." A"..(m and m.accuracy or "--").." PP "..(m and m.pp or tostring(r.pp))) or (j..". EMPTY"),s.slot==j)
        end
        local r=s.mon.moves[s.slot]
        moveCard(r and r.id,124,r and "CURRENT" or "EMPTY SLOT",r)
      elseif s.mode=="nickname" then
        local d=game.data.pokemon[s.mon.species] or {}
        menuText(g,cpLabel("NICKNAME | 10 CHARACTERS"),10,28,w-20,15,menuTheme.ink)
        menuText(g,s.renameText=="" and "(SPECIES NAME: "..tostring(d.name or s.mon.species)..")" or s.renameText,10,48,w-20,20,menuTheme.ink)
        local cw=(w-14)/8
        for j,key in ipairs(s.keyboard) do
          local xx,yy=7+((j-1)%8)*cw,77+math.floor((j-1)/8)*18
          menuColor(g,s.renameIndex==j and menuTheme.selected or menuTheme.secondary)
          g.rectangle("fill",xx,yy,cw-2,17)
          menuText(g,key==" " and "SPACE" or key,xx+2,yy,cw-5,16,menuTheme.ink)
        end
      elseif s.mode=="catalog" then
        menuText(g,"LEVEL-UP / TMs / HMs | LV "..s.mon.level,10,27,w-20,14,menuTheme.ink)
        local first=math.max(1,s.index-3)
        for j=first,math.min(first+3,#s.rows+1) do
          local r=s.rows[j]
          local detail=r and (r.item and (r.tm.." | "..(r.both and "BAG+PC" or r.source)) or ("LV "..r.level.." "..label(r.source)))
          row(43+(j-first)*19,r and (label(r.move).."  /  "..detail) or "FORGET A MOVE",s.index==j)
        end
        local chosen=s.rows[s.index]
        moveCard(chosen and chosen.move,124,not chosen and "SELECT A KNOWN MOVE TO INSPECT" or nil)
      elseif s.mode=="slot" then
        menuText(g,s.deleting and cpLabel("FORGET - CHOOSE MOVE") or ((cpPortuguese and "APRENDER " or "LEARN ")..label(s.chosen.move)..(cpPortuguese and " - ESCOLHA SLOT" or " - CHOOSE SLOT")),10,27,w-20,15,menuTheme.ink)
        for j=1,s.deleting and #s.mon.moves or math.min(4,#s.mon.moves+1) do
          local r=s.mon.moves[j];row(44+(j-1)*19,j..". "..(r and label(r.id).." | PP "..tostring(r.pp)..(fieldHM(game,r.id) and " [HM]" or "") or "EMPTY"),s.slot==j)
        end
        local old=s.mon.moves[s.slot]
        moveCard(old and old.id or (s.chosen and s.chosen.move),120,old and "CURRENT" or "NEW",old)
        menuText(g,s.notice or (s.deleting and "KEEP AT LEAST ONE MOVE" or "REPLACEMENT WILL NOT RESTORE PP"),10,180,w-20,11,menuTheme.ink)
      elseif s.mode=="confirm" then
        menuText(g,s.deleting and "DELETE MOVE?" or ("LEARN "..label(s.chosen.move).."?"),10,31,w-20,22,menuTheme.ink)
        menuText(g,s.old and ("FORGET "..label(s.old.id).."?") or "USE EMPTY SLOT?",10,57,w-20,20,menuTheme.ink)
        moveCard(s.deleting and s.old and s.old.id or s.chosen and s.chosen.move,84,nil)
        local cost=s.chosen and s.chosen.item and (s.chosen.reusable and (s.chosen.tm.." | REUSABLE ("..s.chosen.source..")") or ("USE 1 "..s.chosen.tm.." FROM "..s.chosen.source)) or "OTHER MOVES AND PP ARE UNCHANGED"
        menuText(g,cost,10,151,w-20,18,menuTheme.ink)
      else
        menuText(g,cpLabel(s.success and "CHANGE SAVED" or "MOVE NOT COMPLETED"),10,48,w-20,24,menuTheme.ink)
        menuText(g,s.message,10,86,w-20,26,menuTheme.ink)
        if s.success then menuText(g,cpLabel("SAVE IN GAME TO KEEP YOUR PROGRESS"),10,143,w-20,18,menuTheme.ink) end
      end
    end)
    g.pop()
    if not ok then mod.log:warn("CP R21 relearn: %s",tostring(err));if game.stack:top()==panel then game.stack:pop() end end
  end)
  return open
end

local function eventInspector(mod,pref,openRelearn)
  local g=love.graphics
  local panel,activeGame,armed,pending,recent
  local selectInput=Field22.selectController(mod,pref)
  local function eventTarget(game,target,mapId)
    if not (game.save and game.data and target and target.def and not target.moving) then return end
    local key=target.def.text
    local flags=game.save.flags or {}
    local rec=giftSpecs[key] or staticSpecs[key]
    local spec
    if rec and rec[1]==mapId and not (rec[5] and flags[rec[5]]) and (not rec[6] or isYellowGame(game)) then
      if mapId=="FIGHTING_DOJO" and (flags.EVENT_GOT_HITMONLEE or flags.EVENT_GOT_HITMONCHAN) then return end
      spec={species=rec[2],level=rec[3],kind=rec[4],mapId=mapId,key=key}
    else
      local t=tradeSpecs[key]
      local trades=game.data.field and game.data.field.trades
      if t and t[1]==mapId and not flags[t[3]] then
        local v=trades and trades[t[2]]
        if v and v.get and v.give and v.get~=v.give then spec={species=v.get,give=v.give,kind="TRADE",mapId=mapId,key=key} end
      end
    end
    if not spec and mapId=="CINNABAR_LAB_FOSSIL_ROOM" and key=="TEXT_CINNABARLABFOSSILROOM_SCIENTIST1" and flags.EVENT_GAVE_FOSSIL_TO_LAB and game.save.labFossilMon then
      spec={species=game.save.labFossilMon,level=30,kind="GIFT",mapId=mapId,key=key}
    end
    if spec and game.data.pokemon and game.data.pokemon[spec.species] then return spec end
  end
  local function facedEvent(game)
    local ow=game.overworld
    if not ow or game.stack:top()~=ow or not ow.player or ow.player.moving or not ow.npcAtCell then return end
    local pos=mod.world:current()
    if not pos or type(pos.x)~="number" or type(pos.y)~="number" then return end
    local dir=({up={0,-1},down={0,1},left={-1,0},right={1,0}})[pos.facing]
    if not dir then return end
    local target=ow:npcAtCell(pos.x+dir[1],pos.y+dir[2])
    return eventTarget(game,target,pos.mapId)
  end
  local function allMons(save)
    local result={}
    local function add(rows)
      for _,mon in ipairs(rows or {}) do if type(mon)=="table" and mon.species then result[mon]=true end end
    end
    add(save.party);add(save.box)
    for _,box in pairs(save.boxes or {}) do if type(box)=="table" then add(box) end end
    return result
  end
  local function actualDVs(mon)
    local d=mon and mon.dvs
    if type(d)~="table" then return nil end
    local out={}
    for _,key in ipairs({"attack","defense","speed","special"}) do
      local v=d[key]
      if type(v)~="number" or v%1~=0 or v<0 or v>15 then return nil end
      out[key]=v
    end
    out.hp=(out.attack%2)*8+(out.defense%2)*4+(out.speed%2)*2+(out.special%2)
    return out
  end
  local function resetAvailable(game)
    return type(game.touchSkinHotkey)=="function" or type(game.returnToTitle)=="function"
  end
  local function resetGame(game)
    -- Same native route as the port's controller reset/QUIT (power-cycle
    -- semantics); never erase, write or modify a save file.
    if type(game.touchSkinHotkey)=="function" then game:touchSkinHotkey("soft_reset",true)
    elseif type(game.returnToTitle)=="function" then
      if game.input and type(game.input.reset)=="function" then game.input:reset() end
      game:returnToTitle()
    end
  end
  local function openEvent(game,spec,mon)
    if panel then return end
    local d=game.data.pokemon and game.data.pokemon[spec.species]
    if not d then return end
    local state={isMenu=true,isOpaque=false,spec=spec,mon=mon,confirm=false}
    function state:draw() end
    function state:exit() if panel==self then panel=nil end end
    function state:update()
      local i=game.input
      if self.confirm then
        if i:wasPressed("b") then self.confirm=false;return end
        if i:wasPressed("a") and resetAvailable(game) then
          armed=nil;pending=nil;recent=nil
          local ok,err=pcall(resetGame,game)
          if not ok then self.confirm=false;mod.log:warn("CP R11 reset: %s",tostring(err)) end
        end
        return
      end
      if i:wasPressed("b") then game.stack:pop();return end
      if self.spec.kind=="PARTY" and self.spec.partyIndex then
        if i:wasPressed("a") or i:wasPressed("select") then
          local index=self.spec.partyIndex
          local rename=i:wasPressed("select")
          game.stack:pop()
          openRelearn(game,index,game.stack:top(),rename and "nickname" or "current")
        end
        return
      end
      if i:wasPressed("start") and resetAvailable(game) then self.confirm=true end
    end
    panel=state;game.stack:push(state)
  end
  local function partySelection(game,top)
    if type(top)~="table" or top.screenId~="PartyMenu" or top.game~=game
      or top.battle or top.pickOnly or top.itemUse or top.tmhm or top.evoStone or top.forceSwitch
      or top.heal or top.swapAnim or top.swapFrom or top.softboiledFrom or top.submenu then return end
    local party=top.party or game.save.party or {}
    local mon=party[top.index]
    if mon and game.data.pokemon and game.data.pokemon[mon.species] then return mon end
  end
  local function prizeSelection(game,top)
    if not (game.overworld and game.overworld.map and game.overworld.map.id=="GAME_CORNER_PRIZE_ROOM") then return end
    if type(top)~="table" or type(top.prizes)~="table" or type(top.index)~="number" then return end
    local row=top.prizes[top.index];local p=row and row.prize
    if type(p)~="table" or p.kind~="mon" or not game.data.pokemon or not game.data.pokemon[p.species] then return end
    return {species=p.species,level=p.level,kind="PRIZE",mapId="GAME_CORNER_PRIZE_ROOM",cost=tonumber(p.cost)}
  end
  local function partyPanel(game,mon)
    local top=game.stack:top();local index=top and top.index
    local native=index and game.save.party[index]
    if native and (not top.party or top.party[index]==native) and game.data.pokemon[native.species] then
      openEvent(game,{species=native.species,level=native.level,kind="PARTY",partyIndex=index},native)
    end
  end
  -- R24: DVs now lives in Stats (SELECT) instead of adding a second
  -- entry to the crowded native Party action submenu.
  local function watch(game,spec,automatic)
    pending={save=game.save,old=allMons(game.save),spec=spec,automatic=automatic,ticks=0,idle=0,coins=game.save.coins}
  end
  -- The live prize row comes from the actual native prize window (including
  -- native version-specific stock). Never fabricate or pre-roll a prize DV.
  mod.events:on("pokemon.before_give",function(gift)
    local game=gift.ctx and gift.ctx.game
    if not game or not game.save or not game.data or not game.data.pokemon or not game.data.pokemon[gift.species] then return end
    local spec={species=gift.species,level=gift.level,kind="GIFT",mapId=game.overworld and game.overworld.map and game.overworld.map.id}
    local prize=prizeSelection(game,game.overworld and game.overworld.prizeWindow)
    local auto=false
    if prize and prize.species==gift.species and prize.level==gift.level and prize.cost and prize.cost>0 then
      spec=prize;auto=true
    else
      auto=armed and armed.started and armed.save==game.save and armed.spec.species==gift.species
      if auto then spec.kind=armed.spec.kind end
    end
    watch(game,spec,auto==true)
  end)
  -- A preview arms only that particular interaction. Native talk continues.
  -- Static/caught and in-game trades are observed after creation, with no
  -- changes to battle, scripts, trade selection or RNG.
  mod.hooks:wrap("world.talk",function(next,ow,target)
    local game=activeGame
    if game and armed and armed.save==game.save and ow==game.overworld and ow.map then
      local spec=eventTarget(game,target,ow.map.id)
      if spec and spec.key==armed.spec.key and spec.species==armed.spec.species then
        if spec.kind=="STATIC" or spec.kind=="TRADE" then watch(game,spec,true) end
        armed.started=true
      end
    end
    return next(ow,target)
  end)
  mod.hooks:wrap("input.step",function(next,game,dt)
    local before=game.stack:top()
    local selectMode=selectInput(next,game,dt);activeGame=game
    if not game.save or not game.overworld then armed=nil;pending=nil;recent=nil;return end
    local top=game.stack:top()
    if pending then
      if pending.save~=game.save then pending=nil
      else
        pending.ticks=pending.ticks+1
        if top==game.overworld then pending.idle=pending.idle+1 else pending.idle=0 end
        local found,count
        for mon in pairs(allMons(game.save)) do
          if not pending.old[mon] and mon.species==pending.spec.species and actualDVs(mon) then found=mon;count=(count or 0)+1 end
        end
        local prizeDone=pending.spec.kind~="PRIZE" or
          (game.overworld and not game.overworld.prizeWindow and top==game.overworld
            and type(pending.coins)=="number" and type(game.save.coins)=="number"
            and game.save.coins<=pending.coins-pending.spec.cost)
        if count==1 and prizeDone then
          local pos=mod.world:current()
          recent={save=game.save,mon=found,spec=pending.spec,ticks=0,sourceTop=top,where=pos and {mapId=pos.mapId,x=pos.x,y=pos.y}}
          if pending.spec.kind=="GIFT" and pending.spec.mapId=="CINNABAR_LAB_FOSSIL_ROOM" and (found.species=="KABUTO" or found.species=="OMANYTE" or found.species=="AERODACTYL") then
            local receipts=mod.save:get("giftReceiptsR11",{});if type(receipts)~="table" then receipts={} end
            receipts[pending.spec.mapId..":"..found.species]=true;mod.save:set("giftReceiptsR11",receipts)
          end
          local auto=pending.automatic;pending=nil;armed=nil
          if auto and top and top.screenId~="TitleState" then openEvent(game,recent.spec,recent.mon);return end
        elseif (count and count>1) or pending.ticks>36000 or (pending.idle>180) then
          -- In a real script the resulting box/naming/battle screen remains
          -- on the stack. Cancel a declined interaction on return to field.
          pending=nil;armed=nil
        end
      end
    end
    if recent then
      recent.ticks=recent.ticks+1
      if recent.save~=game.save or recent.ticks>1800 or not allMons(game.save)[recent.mon] then recent=nil end
    end
    if armed then
      if armed.save~=game.save or (top and top.screenId=="TitleState") then armed=nil
      elseif top==game.overworld then
        local face=facedEvent(game)
        if face and face.key==armed.spec.key then armed.idle=0
        elseif not armed.started then armed=nil
        elseif not pending then armed.idle=(armed.idle or 0)+1;if armed.idle>180 then armed=nil end end
      end
    end
    if panel or selectMode=="suppress" or (selectMode~="tap" and not game.input:wasPressed("select")) then return end
    -- One arbitration point: a claimed field SELECT never reaches the
    -- faced/recent event, party or prize inspectors on the same press.
    -- Leave A/B and the native Summary page transitions untouched.
    if top==before and not game.input:wasPressed("a") and not game.input:wasPressed("b") then
      local index=summaryPartyIndex(game,top)
      if index then
        local native=game.save.party[index]
        if top.page==2 then openRelearn(game,index,top);return end
        if game.data.pokemon and game.data.pokemon[native.species] then
          openEvent(game,{species=native.species,level=native.level,kind="PARTY",partyIndex=index},native)
          return
        end
      end
    end
    local mon=partySelection(game,top)
    if mon then partyPanel(game,mon);return end
    local prize=prizeSelection(game,top)
    if prize and top.game==game and type(top.onPick)=="function" then openEvent(game,prize,nil);return end
    -- A START shortcut can return to the field in this very step. Only a
    -- press that STARTED and ENDED in the field may inspect a faced event;
    -- otherwise the same SELECT could mount the bike and open an inspector.
    local spec=top==before and top==game.overworld and facedEvent(game)
    if spec then armed={save=game.save,spec=spec};openEvent(game,spec,nil);return end
    if recent and top and top.screenId~="TitleState" then
      local pos=mod.world:current();local loc=recent.where
      local same=top==before and top==game.overworld and pos and loc and pos.mapId==loc.mapId and pos.x==loc.x and pos.y==loc.y
      if same or (top==recent.sourceTop and top~=game.overworld) then openEvent(game,recent.spec,recent.mon) end
    end
  end)
  mod.hooks:wrap("render.hud",function(next,game,vp)
    next(game,vp)
    if not panel or game.stack:top()~=panel then
      local top=game.stack:top()
      if prizeSelection(game,top) and top.game==game and type(top.onPick)=="function" then
        g.push("all");pcall(function()
          local x,y,w,h,sc=menuViewport(vp,pref(game,"menu_layout"));g.translate(x,y);g.scale(sc,sc)
          menuBand(g,6,h-16,w-12,14,"SELECT: BASE STATS / DVs")
        end);g.pop()
      end
      return
    end
    g.push("all")
    local ok,err=pcall(function()
      local x,y,w,h,sc=menuViewport(vp,pref(game,"menu_layout"))
      g.translate(x,y);g.scale(sc,sc)
      local spec,mon=panel.spec,panel.mon
      local d=game.data.pokemon[spec.species];local bs=d.baseStats or {};local dvs=actualDVs(mon)
      local title=tostring(spec.species):gsub("_"," ").."  |  "..spec.kind
      menuChrome(g,w,h,title,panel.confirm and "A: CONFIRM RESET   B: CANCEL" or (spec.kind=="PARTY" and "A: MOVE7   SELECT: NICKNAME   B: BACK" or (resetAvailable(game) and "START: RESET   B: BACK" or "B: BACK   RESET UNAVAILABLE")),panelBorder(game,pref))
      if panel.confirm then
        menuText(g,cpLabel("RETURN TO TITLE?"),10,38,w-20,22,menuTheme.ink)
        menuText(g,cpLabel("ALL UNSAVED PROGRESS WILL BE LOST."),10,77,w-20,20,menuTheme.ink)
        menuText(g,cpLabel("YOUR LAST SAVE IS NOT DELETED."),10,104,w-20,20,menuTheme.ink)
        menuText(g,cpLabel("SAVE BEFORE THE ENCOUNTER."),10,137,w-20,20,menuTheme.ink)
        return
      end
      local lv=mon and mon.level or spec.level
      menuText(g,(lv and ("LEVEL "..lv.."  |  ") or "")..(dvs and "REAL DVs" or (mon and "DVs NOT AVAILABLE" or "DVs NOT ROLLED YET")),9,28,w-18,16,menuTheme.ink)
      if spec.kind=="PARTY" and mon then
        local cols={.03,.28,.43,.59,.74}
        menuColor(g,menuTheme.band);g.rectangle("fill",6,47,w-12,18)
        for j,label in ipairs({"STAT","BASE","CURRENT","DV","STAT EXP"}) do
          local nx=cols[j+1] or .98
          menuText(g,cpLabel(label),w*cols[j],47,w*(nx-cols[j]) - 2,18,menuTheme.text)
        end
        local st=type(mon.stats)=="table" and mon.stats or {}
        local exp=type(mon.statExp)=="table" and mon.statExp or {}
        for j,key in ipairs({"hp","attack","defense","speed","special"}) do
          local yy=68+(j-1)*19
          menuColor(g,j%2==0 and menuTheme.secondary or menuTheme.body);g.rectangle("fill",6,yy,w-12,18)
          local se=tonumber(exp[key])
          local vals={key:upper(),tostring(bs[key] or "--"),tostring(st[key] or "--"),dvs and tostring(dvs[key]).."/15" or "--",se and tostring(math.floor(se)) or "--"}
          for k,v in ipairs(vals) do
            local nx=cols[k+1] or .98
            menuText(g,v,w*cols[k],yy,w*(nx-cols[k])-2,13,menuTheme.ink)
          end
          if se then
            local width=w*.22
            menuColor(g,menuTheme.secondary);g.rectangle("fill",w*.74,yy+14,width,3)
            menuColor(g,menuTheme.band);g.rectangle("fill",w*.74,yy+14,width*math.max(0,math.min(1,se/65535)),3)
          end
        end
        local items=game.cpEditionBridgeV1 and game.cpEditionBridgeV1.items
        local ability=items and items.supportLabel and items.supportLabel(game,spec.partyIndex or 0)
        menuText(g,ability and ("SUPPORT: "..ability) or "CURRENT: MAX HP / ACTUAL STATS   |   STAT EXP: 0-65535",9,166,w-18,19,menuTheme.ink,.86)
        return
      end
      menuColor(g,menuTheme.band);g.rectangle("fill",6,47,w-12,18)
      menuText(g,cpLabel("STAT"),10,47,w*.36,18,menuTheme.text)
      menuText(g,cpLabel("BASE"),w*.44,47,w*.22,18,menuTheme.text)
      menuText(g,"DV (0-15)",w*.73,47,w*.24,18,menuTheme.text)
      for j,key in ipairs({"hp","attack","defense","speed","special"}) do
        local yy=68+(j-1)*19
        menuColor(g,j%2==0 and menuTheme.secondary or menuTheme.body);g.rectangle("fill",6,yy,w-12,18)
        menuText(g,cpLabel(key:upper()),10,yy,w*.36,18,menuTheme.ink)
        menuText(g,tostring(bs[key] or "--"),w*.44,yy,w*.22,18,menuTheme.ink)
        menuText(g,dvs and tostring(dvs[key]).."/15" or "--",w*.73,yy,w*.24,18,menuTheme.ink)
      end
      local footer=spec.give and ("TRADE REQUEST: "..tostring(spec.give):gsub("_"," "))
        or (spec.kind=="PRIZE" and (dvs and ("PURCHASED | "..tostring(spec.cost).." COINS") or ("COST: "..tostring(spec.cost).." COINS | BUY TO ROLL DVs")))
        or (spec.kind=="PARTY" and "NATIVE PARTY DATA")
        or (dvs and "NATIVE GIFT / CAPTURE DATA" or "ACCEPT TO ROLL REAL DVs")
      menuText(g,footer,9,166,w-18,19,menuTheme.ink,.86)
    end)
    g.pop()
    if not ok then mod.log:warn("CP R11 inspector: %s",tostring(err));if game.stack:top()==panel then game.stack:pop() end end
  end)
end

-- R37: original pass-selection UI using the native Safari session and gate.
local R37=(function()
  local M={}
  M.passes={{steps=500,price=500},{steps=1000,price=900},{steps=2000,price=1600}}
  function M.total(st)
    if not st then return 500 end
    local n=st.cpPassSteps
    if n==500 or n==1000 or n==2000 then return n end
    local steps=tonumber(st.steps) or 0
    return steps>1000 and 2000 or steps>500 and 1000 or 500
  end
  function M.purchase(save,pass)
    if save.safari or not pass or (save.money or 0)<pass.price then return false end
    save.money=save.money-pass.price
    save.safari={balls=30,steps=pass.steps,cpPassSteps=pass.steps}
    save.safariNags=nil;save.safariGameOver=nil
    return true
  end
  function M.install(mod,pref)
    local registry=mod.content and mod.content.map_scripts
    if not registry or not registry.register then return end
    local active
    local function prompt(game,msg,done,opts)
      local Box=require("src.render.TextBox")
      game.stack:push(Box.new(game,msg,done,opts))
    end
    local function gate(game,ow,x,y)
      if y~=2 or (x~=3 and x~=4) or game.save.safari then return false end
      -- Yellow's native no-money safety net remains intact below $500.
      if R35.version(game)=="yellow" and (game.save.money or 0)<500 then return false end
      if active then return true end
      if not ow.map or not ow.map.warpAtCell or not ow.scriptMove or not ow.takeWarp then return false end
      local warp=ow.map:warpAtCell(x,0)
      if not warp or not warp.def then return false end
      local snapshot=game.save
      local state={game=game,index=1,isMenu=true,isOpaque=false,screenId="CP37Safari"}
      local function back()
        if game.save~=snapshot or game.overworld~=ow then return end
        ow:scriptMove(ow.player,"down",1,function() end,{collide=true})
      end
      function state:draw() end
      function state:exit() if active==self then active=nil end end
      function state:update()
        local i=game.input
        if i:wasPressed("b") then game.stack:pop();back();return end
        if i:wasPressed("up") then self.index=(self.index-2)%3+1
        elseif i:wasPressed("down") then self.index=self.index%3+1
        elseif i:wasPressed("a") then
          local pass=M.passes[self.index]
          game.stack:pop()
          if snapshot~=game.save or game.overworld~=ow or snapshot.safari then return end
          if (snapshot.money or 0)<pass.price then
            prompt(game,"NOT ENOUGH MONEY.",back);return
          end
          prompt(game,"BUY "..pass.steps.." STEPS?\n$"..pass.price.." / 30 BALLS",nil,{choice=function(yes)
            if game.save~=snapshot or game.overworld~=ow then return end
            if not yes then back();return end
            if not M.purchase(snapshot,pass) then prompt(game,"PASS UNAVAILABLE.",back);return end
            -- Native scripted walking does not decrement the interior counter.
            -- The purchased allowance therefore starts exactly on arrival.
            ow:scriptMove(ow.player,"up",2,function()
              if game.save~=snapshot or not snapshot.safari then return end
              if ow.refreshStandingOnWarp then ow:refreshStandingOnWarp() end
              ow:takeWarp(warp.def)
            end)
          end})
        end
      end
      active=state;game.stack:push(state);return true
    end
    registry:register("SAFARI_ZONE_GATE",{onStep=gate})
    -- Replace only the native Start Safari counter with actual pass data.
    -- A separate physical HUD is used in the field; game mechanics remain native.
    mod.events:on("screen.pushed",function(ev)
      local state=ev and ev.state;local game=state and (state.game or ev.game)
      if not state or not game or not game.save or not game.save.safari or
         not (state.screenId=="StartMenu" or state.startCloses and state.items) or state.cp37SafariDraw or type(state.draw)~="function" then return end
      local ow=game.overworld
      if not ow or not ow.inSafariStepZone or not ow:inSafariStepZone() then return end
      local old=state.draw
      state.cp37SafariDraw=true
      state.draw=function(self,...)
        old(self,...)
        local st=game.save.safari;if not st then return end
        local Font=require("src.render.Font");local g=love.graphics
        g.push("all");Font.drawBox(0,0,9,5);g.setColor(0,0,0,1)
        Font.draw("STEPS",8,8)
        g.push();g.translate(8,16);g.scale(.75,.75)
        Font.draw(tostring(math.max(0,math.floor(st.steps or 0))).."/"..M.total(st),0,0);g.pop()
        Font.draw("BALL "..math.max(0,math.floor(st.balls or 0)),8,24);g.pop()
      end
    end)
    mod.events:on("save.loaded",function() active=nil end)
    mod.events:on("save.created",function() active=nil end)
    mod.hooks:wrap("render.hud",function(next,game,vp)
      next(game,vp)
      local top=game.stack and game.stack:top();local g=love.graphics
      if active and top==active then
        g.push("all")
        local x,y,w,h,sc=menuViewport(vp,pref(game,"menu_layout"),5)
        g.translate(x,y);g.scale(sc,sc)
        menuChrome(g,w,h,"SAFARI PASSES","A BUY  B LEAVE",100)
        menuText(g,"30 SAFARI BALLS | $"..(game.save.money or 0),12,30,w-24,18,menuTheme.ink)
        for k,pass in ipairs(M.passes) do
          local yy=56+(k-1)*39
          if k==active.index then menuColor(g,menuTheme.selected);g.rectangle("fill",8,yy,w-16,35) end
          menuText(g,pass.steps.." STEPS",12,yy+3,w*.62-16,26,menuTheme.ink)
          menuText(g,"$"..pass.price,w*.65,yy+3,w*.35-12,26,menuTheme.ink)
        end
        g.pop();return
      end
      local ow=game.overworld;local st=game.save and game.save.safari
      if not st or top~=ow or not ow or not ow.inSafariStepZone or not ow:inSafariStepZone() then return end
      local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
      if not W or not H then return end
      local label="SAFARI  "..math.max(0,math.floor(st.steps or 0)).."/"..M.total(st).."  |  BALLS "..math.max(0,math.floor(st.balls or 0))
      local f=g.getFont();local sc=math.min(H*.029/f:getHeight(),W*.60/math.max(1,f:getWidth(label)))
      local ww,hh=f:getWidth(label)*sc+H*.024,f:getHeight()*sc+H*.011
      local xx,yy=(W-ww)/2,H*.025
      g.push("all");menuColor(g,menuTheme.band,.94);g.rectangle("fill",xx,yy,ww,hh,H*.008)
      menuColor(g,menuTheme.text);g.print(label,xx+H*.012,yy+H*.005,0,sc,sc);g.pop()
    end)
  end
  return M
end)()

-- CP original player profile selector. Uses only compatible sprites already
-- supplied by the host or an authorized installed player pack. No copied art.
local function cpPlayerProfile(mod)
  local api={}
  local key="cpPlayerProfileV1"
  local game,pending
  local presetOwner,presetOriginal,presetApplied
  local slots={"walk","bike","surf"}
  local originals=setmetatable({},{__mode="k"})
  local chosen=setmetatable({},{__mode="k"})
  local ownSprites={walk="CP_VIOLA_WALK",bike="CP_VIOLA_BIKE",surf="CP_VIOLA_SURF"}
  local reg=mod.content and mod.content.sprites
  if reg and type(reg.register)=="function" then
    for k,id in pairs(ownSprites) do
      pcall(function()
        if not reg:get(id) then reg:register(id,{image="mods/classic_plus_cp03/avatar/"..k..".png",frames=6,walker=true,frameWidth=16,frameHeight=16}) end
      end)
    end
  end
  local function read()
    local ok,v=pcall(function()return mod.save:get(key,{})end)
    if not ok or type(v)~="table" then v={} end
    return {style=v.style=="female" and "female" or "male",name=type(v.name)=="string" and v.name or "keep"}
  end
  local function write(v)
    local ok,r=pcall(function()return mod.save:set(key,v)end);return ok and r~=false
  end
  local male={{"KEEP NAME","keep"},{"OHGRIMM","OHGRIMM"},{"RED","RED"},{"ASH","ASH"}}
  local female={{"KEEP NAME","keep"},{"VIOLA","VIOLA"},{"GREEN","GREEN"},{"LUNA","LUNA"},{"IRIS","IRIS"}}
  local function femaleSet(data)
    local field=data and data.field;local sp=field and field.playerSprites;local sprites=data and data.sprites
    if type(sp)~="table" or type(sprites)~="table" then return end
    local provided=field.femalePlayerSprites or sp.female
    local out={}
    local candidates={walk={"SPRITE_PLAYER_FEMALE","SPRITE_FEMALE_PLAYER","SPRITE_PLAYER_FEMALE_WALK"},
      bike={"SPRITE_PLAYER_FEMALE_BIKE","SPRITE_FEMALE_PLAYER_BIKE"},surf={"SPRITE_PLAYER_FEMALE_SURF","SPRITE_FEMALE_PLAYER_SURF"}}
    for _,k in ipairs(slots) do
      local explicit=type(provided)=="table" and provided[k] or nil
      if sprites[ownSprites[k]] then out[k]=ownSprites[k]
      elseif type(explicit)=="string" and sprites[explicit] then out[k]=explicit
      else for _,id in ipairs(candidates[k]) do if sprites[id] then out[k]=id;break end end end
    end
    -- Do not substitute an NPC sprite for a missing protagonist asset. The
    -- native player may require additional frames, especially bike and surf.
    return out
  end
  function api.attach(g)
    if not g or not g.save or not g.data then return end
    game=g
    local data=g.data;local sp=data.field and data.field.playerSprites
    if type(sp)~="table" then return end
    local orig=originals[data]
    if not orig then orig={};for _,k in ipairs(slots) do orig[k]=sp[k] end;originals[data]=orig end
    local v=read();local set=v.style=="female" and femaleSet(data) or nil
    local prior=chosen[data]
    if prior and prior.style==v.style then return end
    local applied={}
    for _,k in ipairs(slots) do
      -- Restore only values this module owned; respect a competing external pack.
      if not prior or sp[k]==prior.applied[k] then
        if set and set[k] then sp[k]=set[k]
        elseif prior and prior.applied[k]~=nil then sp[k]=orig[k] end
      end
      applied[k]=sp[k]
    end
    chosen[data]={style=v.style,applied=applied,matched=set or {}}
  end
  function api.reset()
    if game and game.data then
      local data=game.data;local sp=data.field and data.field.playerSprites;local prior=chosen[data];local orig=originals[data]
      if sp and prior and orig then for _,k in ipairs(slots) do if sp[k]==prior.applied[k] then sp[k]=orig[k] end end end
      chosen[data]=nil
    end
    game=nil
  end
  -- Native NEW GAME starts only after avatar confirmation. Native Oak naming
  -- still offers NEW NAME and the version's normal rival naming flow.
  local function restorePresets()
    if presetOwner and presetOwner.player==presetApplied then presetOwner.player=presetOriginal end
    presetOwner,presetOriginal,presetApplied=nil,nil,nil
  end
  local function installPresets(g,style)
    restorePresets()
    local boot=g and g.data and g.data.field and g.data.field.boot
    if type(boot)~="table" then return end
    if type(boot.namePresets)~="table" then boot.namePresets={} end
    presetOwner=boot.namePresets;presetOriginal=presetOwner.player
    presetApplied=style=="female" and {"GREEN","VIOLA","LUNA"} or {"RED","OHGRIMM","ASH"}
    presetOwner.player=presetApplied
  end
  function api.chooseNew(g,style)
    pending={game=g,style=style=="female" and "female" or "male"}
  end
  function api.cancelNew() pending=nil;restorePresets() end
  function api.newGameMenu(next,g,items)
    local rows=next(g,items)
    if type(rows)~="table" or not g or not g.stack then return rows end
    local ok,Strings=pcall(require,"src.core.Strings")
    local nativeLabel=ok and Strings("NEW GAME") or "NEW GAME"
    for _,r in ipairs(rows) do
      if (r.label==nativeLabel or r.label=="NEW GAME" or r.label=="NOVO JOGO") and type(r.onSelect)=="function" then
        local original=r.onSelect;r.keepOpen=true
        r.onSelect=function()
          local ok,Menu=pcall(require,"src.ui.Menu")
          if not ok or not Menu.new then g.stack:pop();original();return end
          local parent=g.stack:top()
          local pt=not g.cpEditionBridgeV1 or g.cpEditionBridgeV1.language~="en"
          local function choose(style)
            api.chooseNew(g,style);if g.stack:top()==parent then g.stack:pop() end
            original()
          end
          g.stack:push(Menu.new(g,{
            {label=pt and "MENINO" or "BOY",onSelect=function()choose("male")end},
            {label=pt and "MENINA" or "GIRL",onSelect=function()choose("female")end}
          },{tx=2,ty=5,tw=15,th=6}))
        end
        break
      end
    end
    return rows
  end
  function api.seed()
    if pending then
      local n=pending;pending=nil
      local saved=write({style=n.style,name="keep"})
      installPresets(n.game,n.style)
      api.attach(n.game)
      return saved
    end
    local ok,v=pcall(function()return mod.save:get(key,nil)end)
    if ok and v~=nil then return false end
    if not mod.options or not mod.options.get then return false end
    local good,style,name=pcall(function()return mod.options:get("new_player_style"),mod.options:get("new_player_name")end)
    if not good then return false end
    style=style=="female" and "female" or "male"
    local suggestion="keep"
    for _,c in ipairs(style=="female" and female or male) do if c[2]==name then suggestion=name end end
    if style=="male" and suggestion=="keep" then return true end
    return write({style=style,name=suggestion})
  end
  function api.rows()
    local v=read()
    return {
      {key="style",label="PLAYER AVATAR",choices={{"MALE","male"},{"FEMALE","female"}},help="Select a female or male player profile. Experimental original female walking, bike and surf art. Falls back to compatible installed player sprites when available."},
      {key="name",label="SUGGESTED NAME",choices=v.style=="female" and female or male,help="Choose a suggestion. Existing name is preserved until you explicitly apply it. Custom native names remain available."},
      {key="apply",label="APPLY NAME",action=true,help="Press A, then confirm the selected name. This is the only action that changes the native player name."},
      {key="art",label="PLAYER ART",help="FULL: walk/bike/surf available; PARTIAL: some poses unavailable; NEED PACK: no compatible female asset found. No original assets are overwritten."}
    }
  end
  function api.get(k)
    local v=read()
    if k=="style" or k=="name" then return v[k] end
    if k=="apply" then return v.name=="keep" and "KEEP" or "CONFIRM" end
    if k=="art" then
      if v.style=="male" then return "NATIVE" end
      local set=game and femaleSet(game.data)
      if not set or not set.walk then return "NEED PACK" end
      return set.bike and set.surf and "FULL" or "PARTIAL"
    end
  end
  function api.set(k,v)
    local s=read();local valid=false
    for _,r in ipairs(api.rows()) do if r.key==k then for _,c in ipairs(r.choices or {}) do if c[2]==v then valid=true end end end end
    if not valid then return false end
    if k=="style" then s.style=v;s.name="keep" elseif k=="name" then s.name=v else return false end
    if not write(s) then return false end
    if game and game.data then
      api.attach(game)
    end
    return true
  end
  function api.apply()
    local s=read()
    if s.name=="keep" or #s.name>7 or not s.name:match("^[A-Z]+$") then return false end
    if not game or not game.save or type(game.save.player)~="table" then return false end
    game.save.player.name=s.name
    return true
  end
  return api
end

-- Optional native New Game preparation. No direct reset or save-file writes.
local function cpNGPlus(mod)
  local api={}
  local g,advanced,armed,applied=nil,false,nil,nil
  local cfg={money="off",coins="off",settings=true,profile=true,party=false,box=false,bag=false,keys=false,pc=false,badges=false,dex=false,trainerid=false}
  local deferredKey="cpNGPlusDeferredV2"
  local function clone(v,depth)
    depth=depth or 0;if depth>16 then return nil end
    if type(v)=="table" then local copy={};for k,x in pairs(v) do if type(k)=="string" or type(k)=="number" then copy[k]=clone(x,depth+1) end end;return copy end
    if type(v)=="boolean" or type(v)=="string" or type(v)=="number" then return v end
  end
  local function won()
    local s=g and g.save
    return s and ((s.flags and s.flags.EVENT_BEAT_CHAMPION_RIVAL==true) or (type(s.hallOfFame)=="table" and #s.hallOfFame>0))
  end
  local ready=false
  function api.attach(game,unlocked)g=game;advanced=unlocked==true end
  -- Apply imported team/resources after the native starter/rival sequence,
  -- at an idle field screen outside Oak's lab. No story flags are cloned.
  function api.deliver(game)
    if not game or not game.save or not game.overworld or not game.stack or game.stack:top()~=game.overworld then return end
    local s=game.save;local ow=game.overworld
    if not (s.flags and s.flags.EVENT_GOT_STARTER and ow.map and ow.map.id~="OAKS_LAB") or (ow.runner and ow.runner.isRunning and ow.runner:isRunning()) or ow.transitioning or ow.engaging then return end
    local ok,a=pcall(function()return mod.save:get(deferredKey,nil)end)
    if not ok or type(a)~="table" or a.version~=s.version then return end
    local inv=clone(s.inventory or {});local p=clone(s.party or {})
    local storage={box=clone(s.box),boxes=clone(s.boxes),currentBox=s.currentBox}
    local boxOK,Boxes=pcall(require,"src.pokemon.Boxes")
    local function deposit(m)
      if boxOK and Boxes.deposit then return Boxes.deposit(storage,m)~=nil end
      storage.box=storage.box or {};if #storage.box>=20 then return false end;storage.box[#storage.box+1]=m;return true
    end
    local function validMon(m)return type(m)=="table" and type(m.species)=="string" and game.data and game.data.pokemon and game.data.pokemon[m.species]~=nil end
    if type(a.party)=="table" then
      local imported={};for _,m in ipairs(a.party) do if validMon(m) and #imported<6 then imported[#imported+1]=clone(m)end end
      for _,m in ipairs(p) do if #imported<6 then imported[#imported+1]=m elseif not deposit(m) then return end end
      p=imported
    end
    if type(a.box)=="table" then for _,m in ipairs(a.box) do if validMon(m) and not deposit(clone(m)) then return end end end
    local order=clone(s.bagOrder or {});local stacks=clone(s.bagStacks or {})
    local BagOK,Bag=pcall(require,"src.inventory.Bag")
    -- Merge via native Bag.add; unplaceable imports move to item PC.
    local pc=clone(s.pcItems or {})
    if a.pc then for id,n in pairs(a.pc) do if game.data.items[id] then pc[id]=math.max(pc[id] or 0,tonumber(n) or 0) end end end
    local scratch={inventory=inv,bagOrder=order,bagStacks=stacks}
    if type(a.items)=="table" then for id,n in pairs(a.items) do
      if game.data.items[id] then
        local qty=math.max(0,math.floor(tonumber(n) or 0)-(inv[id] or 0))
        if qty>0 then
          if a.badgeIds and a.badgeIds[id] then inv[id]=math.max(inv[id] or 0,n)
          elseif BagOK and Bag.add then
            local before=inv[id] or 0;pcall(Bag.add,scratch,id,qty,game.data)
            local remainder=qty-math.max(0,(scratch.inventory[id] or 0)-before)
            if remainder>0 then pc[id]=(pc[id] or 0)+remainder end
          else pc[id]=(pc[id] or 0)+qty end
        end
      end
    end end
    -- Retain the newly caught starter and newly seen/owned records.
    local dex=clone(s.pokedex or {seen={},owned={}})
    if a.dex then for _,k in ipairs({"seen","owned"}) do dex[k]=dex[k] or {};for id,v in pairs(a.dex[k] or {}) do if v then dex[k][id]=v end end end end
    -- Consume the pending record before assigning, so it cannot duplicate on
    -- another step. If persistence rejects the removal, do not grant anything.
    local saved,result=pcall(function()return mod.save:set(deferredKey,false)end)
    if not saved or result==false then return end
    s.party,s.box,s.boxes,s.currentBox,s.inventory,s.bagOrder,s.bagStacks,s.pcItems,s.pokedex=p,storage.box,storage.boxes,storage.currentBox,scratch.inventory,scratch.bagOrder,scratch.bagStacks,pc,dex
  end
  function api.available()return ready and g and g.save and (advanced or won()) and not g.save.safari end
  local labels={{"money","MONEY"},{"coins","COINS"},{"party","KEEP PARTY"},{"box","KEEP PC POKEMON"},{"bag","KEEP BAG ITEMS"},{"keys","KEEP KEY ITEMS"},{"pc","KEEP PC ITEMS"},{"badges","KEEP BADGES"},{"dex","KEEP POKEDEX"},{"trainerid","KEEP TRAINER ID"},{"settings","KEEP MAP SETTINGS"},{"profile","KEEP PLAYER PROFILE"}}
  function api.rows()
    local r={{key="mode",label="NG+ ACCESS",help="Standard: after the League. Developer: unlock advanced settings to prepare NG+ at any point."}}
    for _,p in ipairs(labels) do
      local c=(p[1]=="money" or p[1]=="coins") and {{"OFF","off"},{"KEEP","on"},{"MAX","max"}} or {{"OFF","off"},{"ON","on"}}
      r[#r+1]={key=p[1],label=p[2],choices=c,help="Choose what to carry. Party and inventory arrive after the starter sequence. Story flags and Nuzlocke history stay reset."}
    end
    r[#r+1]={key="arm",label=armed and "CANCEL PREPARATION" or "PREPARE NEW GAME",action=true,help="Back up the current native save externally first. Confirm preparation, return to title, and choose native NEW GAME without closing the app. Does not start or write a save."}
    return r
  end
  function api.get(k)
    if k=="mode" then return won() and "STANDARD" or (advanced and "DEVELOPER" or "LOCKED") end
    if k=="arm" then return armed and "ARMED" or api.notice or "READY" end
    return type(cfg[k])=="string" and cfg[k] or cfg[k] and "on" or "off"
  end
  function api.set(k,v)
    if not api.available() or armed or cfg[k]==nil or (v~="on" and v~="off" and not (v=="max" and (k=="money" or k=="coins"))) then return false end
    if k=="money" or k=="coins" then cfg[k]=v else cfg[k]=v=="on" end;return true
  end
  function api.arm(backupConfirmed)
    if armed then armed=nil;return true end
    if not backupConfirmed or not api.available() then return false end
    local s=g.save;local a={prefs={},deferred={version=s.version}}
    if cfg.money~="off" then a.money=cfg.money=="max" and 999999 or math.max(0,math.min(999999,math.floor(tonumber(s.money) or 0))) end
    if cfg.coins~="off" then a.coins=cfg.coins=="max" and 9999 or math.max(0,math.min(9999,math.floor(tonumber(s.coins) or 0))) end
    if cfg.trainerid then a.trainerid=s.player and s.player.id end
    local d=a.deferred
    if cfg.party then d.party=clone(s.party or {}) end
    if cfg.box then
      d.box={};if type(s.boxes)=="table" then
        for _,box in ipairs(s.boxes) do for _,m in ipairs(box) do d.box[#d.box+1]=clone(m) end end
      else d.box=clone(s.box or {}) end
    end
    -- Avoid silently discarding a native starter in a completely full
    -- old roster. Leave the preparation unarmed and show a reason.
    if #(d.party or {})+#(d.box or {})>=246 then api.notice="FREE ONE POKEMON SLOT";return false end
    api.notice=nil
    if cfg.pc then d.pc=clone(s.pcItems or {}) end
    if cfg.dex then d.dex=clone(s.pokedex or {}) end
    if cfg.bag or cfg.keys or cfg.badges then
      d.items={};d.badgeIds={}
      for id,n in pairs(s.inventory or {}) do
        local def=g.data and g.data.items and g.data.items[id] or {}
        local badge=id:find("BADGE",1,true)~=nil or def.badge==true
        if badge then d.badgeIds[id]=true end
        local key=def.keyItem==true or def.tossable==false
        if (badge and cfg.badges) or (not badge and ((key and cfg.keys) or (not key and cfg.bag))) then d.items[id]=n end
      end
    end
    local function pref(k)
      local ok,v=pcall(function()return mod.save:get(k,nil)end)
      if ok then a.prefs[k]=clone(v) end
    end
    if cfg.settings then
      for _,k in ipairs({"navigationSettings","mapMode","minimap","cpAreaBannerV1"}) do pref(k) end
      a.modulePrefs={}
      local allow={cpPocketOrderV1=true,cpBagProfilesV1=true,dexnavItemsSettingsV1=true,dexnavBattleSettingsV1=true}
      for id,values in pairs(s.modData or {}) do
        if id=="classic_plus_complete" or id=="classic_plus_items_edition" or id=="classic_plus_battle_edition" then
          local dst={};for k,v in pairs(values) do local leaf=type(k)=="string" and k:match("([^.]+)$");if leaf and allow[leaf] then dst[k]=clone(v) end end
          if next(dst) then a.modulePrefs[id]=dst end
        end
      end
    end
    if cfg.profile then pref("cpPlayerProfileV1") end
    armed=a;return true
  end
  local function onNew(next,save)
    local fresh=next(save)
    if armed and type(fresh)=="table" then
      local a=armed;armed=nil;applied=a
      if a.trainerid and fresh.player then fresh.player.id=a.trainerid end
      if a.modulePrefs then fresh.modData=fresh.modData or {};for id,values in pairs(a.modulePrefs) do fresh.modData[id]=fresh.modData[id] or {};for k,v in pairs(values) do fresh.modData[id][k]=clone(v)end end end
      if a.money~=nil and type(fresh.money)=="number" then fresh.money=a.money end
      if a.coins~=nil then fresh.coins=a.coins end
    end
    return fresh
  end
  local function created()
    local p=applied;applied=nil
    if p then
      for k,v in pairs(p.prefs or {}) do pcall(function()mod.save:set(k,v)end) end
      if p.deferred and (p.deferred.party or p.deferred.box or p.deferred.items or p.deferred.pc or p.deferred.dex) then
        pcall(function()mod.save:set(deferredKey,p.deferred)end)
      end
    end
  end
  if mod.hooks and mod.hooks.wrap and mod.events and mod.events.on then
    local yes=true
    if type(mod.supports)=="function" then local ok,v=pcall(function()return mod:supports("hooks","save.new_game")end);if ok and v==false then yes=false end end
    if yes then ready=pcall(function()mod.hooks:wrap("save.new_game",onNew);mod.events:on("save.created",created)end) end
  end
  return api
end

return function(mod)
 local raw=mod;local selected
 mod,selected=cpProfileAttach(raw,"exploration",{
  circle_map=false,local_size=25,local_alpha=85,local_corner=3,local_x=5,local_y=5,
  world_size=15,world_alpha=75,world_corner=2,radar_hud=false,start_radar_hud=true,
  radar_size=50,radar_alpha=85,radar_corner=4,search_enabled=true,
  fog_radius=3,fog_alpha=90,fog_complete=false,show_items=false,hidden_item_count=false,
  show_trade_markers=false,show_gift_markers=false,local_trail_color=5,local_trail_length=30,
  local_trail_alpha=55,local_trail_size=80,start_preview_mode=1
 },{navigationSettings=true,mapMode=true,minimap=true,cpAreaBannerV1=true})
 if selected=="original" then return end
 cpViola=selected=="viola"
 if cpViola then
  menuTheme.band={.20,.14,.33};menuTheme.border={.15,.10,.22}
  menuTheme.body={.96,.94,.99};menuTheme.ink={.22,.15,.33};menuTheme.selected={.84,.76,.94};menuTheme.secondary={.86,.82,.92}
 end
 local pref,settings,setPref,advanced=navigation(mod)
 swapRodRewards21(mod)
 Search21.install(mod,pref)
 local portrait=radar(mod,pref,settings,setPref)
 companionPanels(mod,pref,portrait)
 local openRelearn=relearn21(mod,pref)
 R35.install(mod,pref)
 R37.install(mod,pref)
 eventInspector(mod,pref,openRelearn)
 Field22.install(mod,pref)
 -- Runtime checklist uses the installed edition's own map and save records.
 local cpHelp={
  dex="View the species register. A opens Pokedex.",
  radar="Open encounter radar for this area. Shows species and encounter conditions.",
  map="Open the World Map.",
  pc="Access Pokemon or item storage.", box_pc="Manage Pokemon in storage.",item_pc="Deposit or withdraw items.",
  mods="Open settings for installed Classic Plus modules.",exploration="Open map, HUD and navigation settings.",
  items="Open item, pocket, travel and support settings.",battle="Open battle rules and rematch settings.",
  checklist="Review collected and remaining items by map. + means collected; - means remaining.",
  legend="Open the explanation of map symbols.",area_banner="Toggle the map entry name above the player view.",
  bag_guide="LEFT/RIGHT: pockets. SELECT item, move UP/DOWN, SELECT or A to swap. B cancels swap. Hold SELECT + LEFT/RIGHT to reorder pockets. START/Y: details. START menu ITEM + SELECT: passives.",
  unlock_guide="DEXNAV > MOD SETTINGS > EXPLORATION. On MAP SETTINGS press UP UP DOWN DOWN SELECT. Repeat to lock. SELECT opens help.",
  custom_rewards="Use the custom map pickups, NPC gifts and initial PC contents. Restart required; already collected sources stay collected.",
  custom_corner_coins="Hidden Game Corner coins: Ohgrimm 10000; Viola 650. Native cap; restart.",
  custom_prices="Enable CP prices for ordinary items. Restart required. Permanent key/TM item rules stay on.",
  custom_markets="Enable CP mart stock. Restart required. OFF keeps native mart lists.",
  chansey_healer="Trainer win only; live Chansey in slot 4-6. Ohgrimm full HP/status/PP heal; Viola living party +25% HP/status. No stacking.",
  party_repel="Live Gastly/Haunter/Gengar in slot 4-6 act like Repel/Super/Max passive items indefinitely. Only strongest effect; owned species odds.",
  party_escape="Live Abra/Kadabra/Alakazam in slot 4-6 stop wild escape moves and Safari flight. Does not stop player's escape.",
  party_sleep="Live Drowzee/Hypno in slot 4-6 start normal wild battles with enemy asleep (once). Does not overwrite existing status.",
  party_treasure="Slots 4-6, live: Meowth/Persian outdoors; Diglett/Dugtrio in caves; Paras/Parasect in forests; Rattata/Raticate in other dungeons. +25% each (Viola +10%); one common item max after success.",
  party_aquatic="Live Psyduck/Golduck in slots 4-6: per slot +25% / +15% failed-bite rescue and Surf speed (max 2x); +25% / +10% aquatic treasure chance, one item max.",
  party_rare="Live Ditto in slots 4-6: rarest native encounter weight +100% per slot (Viola +50%). No new species; Rare Candy takes precedence.",

  bag_encounters="First six slots of each pocket: stones, Rare Candy and Repels adjust encounter weights.",
  auto_repel="After a Repel ends, offers reuse. Strongest available Repel is prioritized.",
  catch_assist="Active Poke Doll: catch benefit depends on Items profile. START in Bag shows details.",
  escape_prevention="An active Escape Rope prevents wild opponents from escaping.",
  trainer_payout="Coin Case: Ohgrimm 10x, Viola 2x payout.",
  ball_factor="Strongest active ball only. Ohgrimm 10/20/30/40/50%; Viola 5/10/15/20/25%.",
  rod_bite="Strongest rod only. Ohgrimm 33/66/100%; Viola 15/30/50%. Bonus applies to failed bites.",
  flute_wake="An active Poke Flute wakes your sleeping Pokemon.",
  running_mode="AUTO runs without holding B. PRESS B requires holding B while walking.",
  running_speed="Choose walking speed, including indoor areas: 1x, 1.5x, 2x.",
  bike_speed="Choose bicycle speed independently: 1x, 1.5x, 2x.",
  surf_speed="Choose Surf speed independently: 1x, 1.5x, 2x.",
  dark_caves="Additional cave and mountain interiors require Flash. Restart after changing.",
  wild_dvs="Active Bottle Caps improve wild DVs. Gold applies maximum DVs.",
  exp_share="EXP.ALL grants shared full experience to eligible party members.",
  exp_share_boost="EXP.ALL adds a 1.5x experience bonus. Lucky Egg does not stack with it.",
  preset="Classic: full badge boosts. Balanced: half. No Badge Boost: Balanced rules with no stat bonus. Competitive: stricter rules. Custom: configure each rule.",
  custom_badges="Choose badge bonuses under Custom rules.",
  custom_items="Choose allowed battle items under Custom rules.",
  custom_style="Choose SET or SHIFT battle style under Custom rules.",
  custom_stats="Choose opponent stat training under Custom rules.",
  custom_ai="Choose opponent AI behavior under Custom rules.",
  custom_rematch="Enable repeat trainer battles under Custom rules.",
  rematch_cooldown="Time after first battle or last rematch until a trainer is available again.",
  custom_fair_pp="Choose finite or classic opponent move PP under Custom rules.",
  catch_heal="Fully heal a caught Pokemon before Party or PC storage.",
  catch_exp="Grant experience for a successful wild capture.",
  caught_marker="Display whether the encountered species has already been caught.",
  xp_bar="Display current experience progression below battle HP.",
  diagnostics="Enable Classic Plus Battle diagnostic reporting."
 }
 local function cpItemChecklist(game)
  local ok,List=pcall(require,"src.ui.ListMenu")
  if not ok or not List or not List.new or not game.save then return end
  local save,data=game.save,game.data
  local flags=save.flags or {}
  local buckets={}
  local function add(map,kind,id,done,qty)
   if not id then return end
   if type(id)=="table" then id=id.id or id.item; if not id then return end end
   local def=data.items and data.items[id]
   if kind~="COINS" and not def then return end
   buckets[map]=buckets[map] or {}
   buckets[map][#buckets[map]+1]={kind=kind,id=id,label=(def and def.name or tostring(id))..(qty and qty>1 and (" x"..qty) or ""),done=done}
  end
  for map,def in pairs(data.maps or {}) do
   for i,obj in ipairs(def.objects or {}) do
    if obj.item and not obj.pokemon then
     local key=map.."_obj_"..tostring(obj.index or i)
     add(map,"GROUND",obj.item,save.itemsTaken and not not save.itemsTaken[key],obj.cpRewardQty)
    end
   end
  end
  for kind,field in pairs({HIDDEN="hiddenItems",COINS="hiddenCoins"}) do
   for map,rows in pairs(data.field and data.field[field] or {}) do
    for _,it in ipairs(rows) do
     local key=map.."_"..tostring(it.x).."_"..tostring(it.y)
     local id=kind=="COINS" and ("COINS "..tostring(it.cpRewardQty or it.coins or it.amount or it.count or "")) or it.item
     add(map,kind,id,save.hiddenTaken and not not save.hiddenTaken[key],kind~="COINS" and it.cpRewardQty or nil)
    end
   end
  end
  local provider=game.cpEditionBridgeV1 and game.cpEditionBridgeV1.items
  local custom=provider and provider.get("custom_rewards")=="on"
  local viola=provider and provider.profile=="viola"
  local inferred={TEXT_BLUESHOUSE_DAISY_SITTING="TOWN_MAP",TEXT_BILLSHOUSE_BILL_SS_TICKET="SS_TICKET",
   TEXT_SILPHCO11F_SILPH_PRESIDENT="MASTER_BALL",TEXT_ROUTE24_COOLTRAINER_M1="NUGGET",TEXT_ROUTE1_YOUNGSTER1=custom and not viola and "BOTTLE_CAP" or "POTION"}
  local seen={}
  for k,r in pairs(questSpecs) do
   local id=r[3] or inferred[k]
   if id and not seen[r[1]..":"..id] then
    seen[r[1]..":"..id]=true
    local def=data.items and data.items[id]
    local done=def and def.keyItem and nativeItemOwned(save,id) or false
    for _,f in ipairs(r[2]) do if flags[f] then done=true end end
    add(r[1],"GIFT",id,done,custom and (viola and ({TEXT_ROUTE1_YOUNGSTER1=2,TEXT_ROUTE24_COOLTRAINER_M1=1,TEXT_SILPHCO11F_SILPH_PRESIDENT=1})[k] or ({TEXT_ROUTE1_YOUNGSTER1=5,TEXT_ROUTE24_COOLTRAINER_M1=5,TEXT_SILPHCO11F_SILPH_PRESIDENT=6})[k]) or nil)
   end
  end
  add("SAFARI_ZONE_SECRET_HOUSE","GIFT","SUPER_ROD",flags.EVENT_GOT_SUPER_ROD or nativeItemOwned(save,"SUPER_ROD"))
  add("REDS_HOUSE_1F","GIFT","POKE_DOLL",nativeItemOwned(save,"POKE_DOLL") or (mod.world.getFlag and mod.world:getFlag("mod:cp_items_doll_gift")))
  add("MT_MOON_POKECENTER","GIFT","ESCAPE_ROPE",nativeItemOwned(save,"ESCAPE_ROPE") or (mod.world.getFlag and mod.world:getFlag("mod:cp_items_rope_gift")))
  local maps={};for id in pairs(buckets) do maps[#maps+1]=id end;table.sort(maps)
  local function display(id)return tostring(id):gsub("_"," ") end
  local function submenu(id)
   local entries={}
   table.sort(buckets[id],function(a,b)if a.kind~=b.kind then return a.kind<b.kind end;return a.label<b.label end)
   for _,r in ipairs(buckets[id]) do
    local prefix=r.done and "+" or "-"
    local typ=r.kind=="GROUND" and "G" or r.kind=="HIDDEN" and "H" or r.kind=="COINS" and "C" or "R"
    entries[#entries+1]={label=prefix..typ.." "..r.label}
   end
   entries[#entries+1]={label=cpLabel("BACK"),cancel=true}
   game.stack:push(List.new(game,cpLabel("+ DONE / - LEFT"),entries,{onChoose=function(row,list)if row.cancel then list:close() end end}))
  end
  local rows={}
  for _,id in ipairs(maps) do
   local left=0;for _,r in ipairs(buckets[id]) do if not r.done then left=left+1 end end
   rows[#rows+1]={label=display(id).." "..left.."/"..#buckets[id],value=id}
  end
  rows[#rows+1]={label=cpLabel("BACK"),cancel=true}
  game.stack:push(List.new(game,cpLabel("ITEM CHECKLIST"),rows,{onChoose=function(row,list)if row.cancel then list:close() else submenu(row.value) end end}))
 end

 local areaBanner={map=nil,remaining=0,save=nil}
 mod.hooks:wrap("input.step",function(next,game,dt)
   local result=next(game,dt)
   local ow=game and game.overworld;local map=ow and ow.map
   if game and game.save and map and game.stack and game.stack:top()==ow then
    if areaBanner.save~=game.save or areaBanner.map~=map.id then
     areaBanner.save=game.save;areaBanner.map=map.id;areaBanner.remaining=2.4
    else areaBanner.remaining=math.max(0,areaBanner.remaining-math.max(0,tonumber(dt) or 0)) end
   end
   return result
 end)
 mod.hooks:wrap("render.hud",function(next,game,vp)
   next(game,vp)
   local ow=game and game.overworld
   if not ow or not game.stack or game.stack:top()~=ow or areaBanner.remaining<=0 then return end
   local settings=mod.save:get("cpAreaBannerV1",true)
   if settings==false then return end
   local g=love and love.graphics;if not g then return end
   local W,H=vp.width or vp.gameWidth,vp.height or vp.gameHeight
   if not W or not H then return end
   local d=ow.map and ow.map.def
   local name=d and (d.displayName or d.name) or areaBanner.map
   if type(name)~="string" then name=areaBanner.map end
   name=tostring(name):gsub("_"," "):upper()
   local br=game.cpEditionBridgeV1 and game.cpEditionBridgeV1.battle
   local n=br and br.nuzlocke and br.nuzlocke.status(game)
   if n and n.mode~="off" then name=name.." | N: "..n.areaStatus end
   local f=g.getFont();local scale=math.min(H*.035/f:getHeight(),W*.72/math.max(1,f:getWidth(name)))
   local width=f:getWidth(name)*scale+H*.035;local height=f:getHeight()*scale+H*.018
   local x,y=(W-width)/2,H*.035
   g.push("all");g.setColor(.08,.11,.14,math.min(.9,areaBanner.remaining*2));g.rectangle("fill",x,y,width,height,H*.008)
   g.setColor(1,1,1,math.min(1,areaBanner.remaining*2));g.print(name,x+H*.0175,y+H*.009,0,scale,scale);g.pop()
 end)
 local avatar=cpPlayerProfile(mod)
 local ngplus=cpNGPlus(mod)
 if mod.exports then mod.exports.playerProfile=avatar;mod.exports.ngplus=ngplus end
 mod.events:on("save.loaded",function()avatar.cancelNew();avatar.reset()end)
 mod.hooks:wrap("ui.title_menu.items",avatar.newGameMenu)
 mod.events:on("save.created",function()avatar.reset();avatar.seed()end)
 mod.events:on("game.ready",function(ev)avatar.attach(ev and ev.game)end)
 mod.hooks:wrap("input.step",function(next,game,dt)avatar.attach(game);ngplus.attach(game,advanced());ngplus.deliver(game);return next(game,dt)end)
 local panel
 local function providers(game)
   local bridge=game.cpEditionBridgeV1 or {}
   return {items=bridge.items,bag_profiles=bridge.items and bridge.items.bagProfiles,battle=bridge.battle,nuzlocke=bridge.battle and bridge.battle.nuzlocke,avatar=avatar,ngplus=ngplus.available() and ngplus or nil}
 end
 -- A discoverable, short, bilingual manual. It remains visible before
 -- the secret settings unlock and each topic fits its own help panel.
 local function guide(game)
   local pt=game.cpEditionBridgeV1 and game.cpEditionBridgeV1.language=="pt"
   if pt then
     return {title="AJUDA E ATALHOS",intro="A: abra o guia de controles. As dicas ficam disponiveis mesmo com o menu avancado bloqueado.",topics={
       {key="unlock_guide",label="CONFIG. AVANCADAS",text="Em DEXNAV > CONFIG. DO MOD: CIMA, CIMA, BAIXO, BAIXO, SELECT. Abra AVANCADO / SPOILERS. Repita para bloquear. Vale para todos os modulos."},
       {key="bag_guide",label="ORGANIZAR ITENS",text="Na BAG, SELECT no item, mova o cursor com CIMA/BAIXO, SELECT novamente para trocar. A tambem confirma. B cancela."},
       {key="pocket_guide",label="ORDEM DOS BOLSOS",text="Na BAG, CIMA no primeiro item seleciona o cabecalho. Segure SELECT + ESQUERDA/DIREITA para mover o bolso. BAIXO volta aos itens. Organize perfis em EDICAO ITENS > ORGANIZAR MOCHILA."},
       {key="finder_guide",label="ITEMFINDER",text="Use o ITEMFINDER na Bag ou pelo atalho registrado: VISIVEL > OCULTO > DESLIGADO. A posicao na mochila nao ativa mais o recurso."},
       {key="escape_guide",label="DIG / TELEPORT",text="Em EXPLORACAO > ATALHOS DE CAMPO, escolha CLASSIC, EXIGE TM ou LIVRE. Registre DIG ou TELEPORT por contexto. Nao gasta TM nem PP; exige destino de retorno valido."},
       {key="map_pad",label="ATALHOS DO MAPA",text="L1/R1/L3/R3: atalhos registraveis. ESTILO DO MAPA alterna Classic/Dragon; AFASTAR/APROXIMAR ZOOM muda apenas a visao dos tiles. SELECT + START/L1/R1/L2/R2/L3/R3/X/Y: atalhos independentes. L2/R2 usam zoom se ligado. Velocidade pelo menu."},
       {key="passive_guide",label="PASSIVOS E DETALHES",text="No menu START, cursor em ITEM e SELECT abre PASSIVOS. Na BAG, START ou Y mostra detalhes do item. A/SELECT fecha a ajuda."}
     },missing="Requer a CP Items Edition instalada ou Complete Edition."}
   end
   return {title="CONTROLS / SHORTCUTS",intro="A: open the control guide. All tips are available even when advanced settings are locked.",topics={
     {key="unlock_guide",label="UNLOCK ADVANCED",text="DEXNAV > MOD SETTINGS: press UP, UP, DOWN, DOWN, SELECT. Open ADVANCED / SPOILERS. Repeat to lock. Applies to all modules."},
     {key="bag_guide",label="SORT BAG ITEMS",text="In BAG: SELECT an item, move cursor UP/DOWN, press SELECT again to swap. A also confirms. B cancels."},
     {key="pocket_guide",label="REORDER POCKETS",text="In BAG, press UP from the first item to select its header. Hold SELECT + LEFT/RIGHT to reorder the pocket. DOWN returns to items. Profiles: ITEMS > BAG ORGANIZATION."},
     {key="finder_guide",label="ITEMFINDER",text="Use ITEMFINDER in the Bag or via its registered shortcut: GROUND > HIDDEN > OFF. Bag position no longer activates it."},
     {key="escape_guide",label="DIG / TELEPORT",text="In EXPLORATION > FIELD SHORTCUTS, choose CLASSIC, TM REQUIRED or FREE. Register either move by context. No TM or PP consumed; requires a valid return destination."},
     {key="map_pad",label="MAP GAMEPAD",text="L1/R1/L3/R3: registered shortcuts. MAP STYLE toggles Classic/Dragon; ZOOM OUT/IN changes tile view only. SELECT + START/L1/R1/L2/R2/L3/R3/X/Y: independent shortcuts. Bare L2/R2 zoom when enabled. Speed only in the game menu."},
     {key="passive_guide",label="PASSIVES / ITEM INFO",text="START menu: highlight ITEM + SELECT to view Passives. In BAG use START or Y for item details. A/SELECT closes help."}
   },missing="Requires CP Items Edition or Complete Edition."}
 end
 local function guideHelp(game,row)
   if not row then return nil end
   local spec=guide(game)
   if row.key=="controls" then return spec.intro end
   for _,topic in ipairs(spec.topics) do
     if topic.key==row.key then
       if row.key~="unlock_guide" and row.key~="map_pad" and row.key~="escape_guide" and row.key~="finder_guide" and not providers(game).items then return spec.missing.." "..topic.text end
       return topic.text
     end
   end
 end
 local function choices(game,state)
   if state.page=="root" then
     local out={{label="POKEDEX",key="dex"},{label="POKE RADAR",key="radar"},{label="TOWN MAP",key="map"}}
     if not (game.save and game.save.safari) then out[#out+1]={label="PC",key="pc"} end
     out[#out+1]={label="MOD SETTINGS",key="mods"};return out
   elseif state.page=="pc" then
     if game.save and not game.save.safari then return {{label="POKEMON STORAGE",key="box_pc"},{label="ITEM STORAGE",key="item_pc"}} end
     return {}
   elseif state.page=="mods" then
     local b=providers(game);local out={{label="EXPLORATION EDITION",key="exploration"}}
     if b.items then out[#out+1]={label="ITEMS EDITION",key="items"} end
     if b.battle then out[#out+1]={label="BATTLE EDITION",key="battle"} end
     if b.nuzlocke then out[#out+1]={label="NUZLOCKE",key="nuzlocke"} end
     out[#out+1]={label="PLAYER PROFILE",key="avatar"}
     if b.ngplus and not advanced() then out[#out+1]={label="NEW GAME PLUS",key="ngplus"} end
     out[#out+1]={label=guide(game).title,key="controls"}
     out[#out+1]={label="MAP LEGEND",key="legend"}
     out[#out+1]={label="ADVANCED / SPOILERS",key="advanced_hub",help=guide(game).topics[1].text}
     return out
   elseif state.page=="advanced_hub" then
     if not advanced() then return {} end
     local b=providers(game);local out={{label="EXPLORATION EDITION",key="exploration_full"}}
     if b.items then out[#out+1]={label="ITEMS EDITION",key="items_full"} end
     if b.battle then out[#out+1]={label="BATTLE EDITION",key="battle_full"} end
     if b.nuzlocke then out[#out+1]={label="NUZLOCKE",key="nuzlocke_full"} end
     if b.ngplus then out[#out+1]={label="NEW GAME PLUS",key="ngplus"} end
     out[#out+1]={label="ITEM CHECKLIST",key="checklist"}
     out[#out+1]={label="AREA BANNER: "..(mod.save:get("cpAreaBannerV1",true)~=false and "ON" or "OFF"),key="area_banner"}
     return out
   elseif state.page=="controls" then
     return guide(game).topics
   end
   local base=state.page:gsub("_full$","");local full=base~=state.page
   if full and not advanced() then return {} end
   local b=providers(game)[base]
   if not b then return {} end
   local rows={}
   local basic={
     items={auto_repel=true,running_mode=true,running_speed=true,bike_speed=true,surf_speed=true,exp_share=true},
     battle={preset=true,rematch_cooldown=true,catch_heal=true,catch_exp=true,caught_marker=true,xp_bar=true},
     nuzlocke={mode=true,status=true,area=true,memorial=true,violations=true}
   }
   if base=="items" and b.bagProfiles then rows[#rows+1]={key="bag_profiles",label="BAG ORGANIZATION",submenu=true,help="Configure per-context Bag profiles, pocket order, sorting and passive slots."} end
   for _,r in ipairs(b.rows()) do
     if (full or not basic[base] or basic[base][r.key]) and (not r.visible_if or b.get(r.visible_if.key)==r.visible_if.equals) then rows[#rows+1]=r end
   end
   return rows,b
 end
 local function stepChoice(provider,row,delta)
   if not provider or not row or not row.choices or #row.choices==0 then return end
   local old=provider.get(row.key);local idx=1
   for i,c in ipairs(row.choices) do if c[2]==old then idx=i;break end end
   provider.set(row.key,row.choices[(idx-1+delta)%#row.choices+1][2])
 end
 dexOpen=function(game,original,initial)
   if panel then return end
   local state={isMenu=true,isOpaque=false,index=1,page=initial=="pc" and "pc" or "root",parents={}}
   local function enter(page) state.parents[#state.parents+1]={page=state.page,index=state.index};state.page=page;state.index=1 end
   function state:draw() end
   function state:exit() if panel==self then panel=nil end end
   function state:update(dt)
     local i=game.input
     local entries,provider=choices(game,self)
     self.index=math.max(1,math.min(self.index,#entries))
     if self.confirmBag then
       if i:wasPressed("a") then provider.apply();self.confirmBag=nil elseif i:wasPressed("b") or i:wasPressed("select") then self.confirmBag=nil end;return
     end
     if self.confirmNG then
       if i:wasPressed("a") then ngplus.arm(true);self.confirmNG=nil
       elseif i:wasPressed("b") or i:wasPressed("select") then self.confirmNG=nil end;return
     end
     if self.confirmName then
       if i:wasPressed("a") then avatar.apply();self.confirmName=nil
       elseif i:wasPressed("b") or i:wasPressed("select") then self.confirmName=nil end;return
     end
     if self.help then
       if i:wasPressed("b") or i:wasPressed("a") or i:wasPressed("select") then self.help=nil end;return
     end
     if self.page=="mods" then
       local seq={"up","up","down","down","select"}
       local pressed
       for _,key in ipairs({"up","down","select","a","b","left","right"}) do if i:wasPressed(key) then pressed=key;break end end
       if pressed then
         local n=self.unlockProgress or 0
         self.unlockProgress=pressed==seq[n+1] and n+1 or (pressed=="up" and 1 or 0)
         if self.unlockProgress==5 then
           local enabled=advanced(not advanced());self.unlockProgress=0;self.index=1
           local pt=game.cpEditionBridgeV1 and game.cpEditionBridgeV1.language=="pt"
           self.help={title="ADVANCED / SPOILERS",text=pt and (enabled and "DESBLOQUEADO. ABRA AVANCADO / SPOILERS." or "BLOQUEADO.") or (enabled and "UNLOCKED. OPEN ADVANCED / SPOILERS." or "LOCKED.")}
           return
         end
       end
     else self.unlockProgress=0 end
     if i:wasPressed("select") and entries[self.index] then
       local row=entries[self.index];self.help={title=row.label,text=guideHelp(game,row) or row.help or cpHelp[row.key] or ("Change "..row.label..". LEFT / RIGHT selects a value; B returns.")};return
     end
     if i:wasPressed("b") then
       local parent=table.remove(self.parents)
       if parent then self.page,self.index=parent.page,parent.index else game.stack:pop() end
       return
     end

     if #entries==0 then return end
     if i:wasPressed("up") then self.index=(self.index-2)%#entries+1 end
     if i:wasPressed("down") then self.index=self.index%#entries+1 end
     if provider then
       local row=entries[self.index]
       if row and row.submenu then if i:wasPressed("a") then enter(row.key) end;return end
       if row and row.action then
         if i:wasPressed("a") then
           if self.page=="bag_profiles" then self.confirmBag=true;return end
           if self.page=="ngplus" then if ngplus.get("arm")=="ARMED" then ngplus.arm(false) else self.confirmNG=true end
           elseif self.page=="avatar" and avatar.get("name")~="keep" then self.confirmName=true end
         end;return
       end
       if i:wasPressed("left") then stepChoice(provider,entries[self.index],-1)
       elseif i:wasPressed("right") or i:wasPressed("a") then stepChoice(provider,entries[self.index],1) end
       return
     end
     if i:wasPressed("a") then
       local key=entries[self.index].key
       if key=="dex" then mod.ui.push(game,"PokedexMenu")
       elseif key=="radar" then radarOpen(game,true)
       elseif key=="map" then openTownMap(game,mod)
       elseif key=="box_pc" then mod.ui.push(game,"BoxMenu")
       elseif key=="item_pc" then mod.ui.push(game,"PlayerPC",{direct=true})
       elseif key=="exploration" then settings(game,nil,true,false)
       elseif key=="exploration_full" and advanced() then settings(game,nil,true,true)
       elseif key=="advanced_hub" and not advanced() then self.help={title="ADVANCED / SPOILERS",text=guide(game).topics[1].text}
       elseif key=="checklist" and advanced() then cpItemChecklist(game)
       elseif self.page=="controls" then
         local row=entries[self.index];self.help={title=row.label,text=guideHelp(game,row)}
       elseif key=="legend" then settings(game,"legendpage")
       elseif key=="area_banner" then mod.save:set("cpAreaBannerV1",mod.save:get("cpAreaBannerV1",true)==false)
       else enter(key) end
     end
   end
   panel=state; game.stack:push(state)
 end
 mod.hooks:wrap("render.hud",function(next,game,vp)
   next(game,vp)
   if not panel or game.stack:top()~=panel then return end
   local g=love.graphics; g.push("all")
   local ok,err=pcall(function()
     local entries,provider=choices(game,panel)
     local title=panel.page=="controls" and guide(game).title or ({root="DEXNAV",pc="PC",mods="MOD SETTINGS",advanced_hub="ADVANCED / SPOILERS",items="ITEMS EDITION",items_full="ITEMS EDITION",bag_profiles="BAG ORGANIZATION",battle="BATTLE EDITION",battle_full="BATTLE EDITION",nuzlocke="NUZLOCKE",nuzlocke_full="NUZLOCKE",avatar="PLAYER PROFILE",ngplus="NEW GAME PLUS"})[panel.page] or "MOD SETTINGS"
     local footer=provider and "LEFT/RIGHT/A: CHANGE  SELECT: HELP  B: BACK" or "A: OPEN  B: BACK  SELECT: INFO"
     local x,y,mw,mh,s=menuViewport(vp,pref(game,"menu_layout"),provider and 8 or 5);g.translate(x,y);g.scale(s,s)
     if panel.confirmBag then
       menuChrome(g,mw,mh,"APPLY SORT?","A: CONFIRM   B: CANCEL",panelBorder(game,pref))
       menuText(g,cpLabel("VIRTUAL BAG ORDER ONLY"),12,48,mw-24,16,menuTheme.ink)
       menuText(g,cpLabel("ITEM QUANTITIES NEVER CHANGE"),12,72,mw-24,16,menuTheme.ink);return
     end
     if panel.confirmNG then
       menuChrome(g,mw,mh,"BACKUP MADE?","A: I HAVE BACKUP   B: CANCEL",panelBorder(game,pref))
       menuText(g,cpLabel("PREPARES NEXT NATIVE NEW GAME"),12,48,mw-24,16,menuTheme.ink)
       menuText(g,cpLabel("CURRENT SAVE MAY BE OVERWRITTEN"),12,72,mw-24,16,menuTheme.ink)
       menuText(g,cpLabel("BACK UP OUTSIDE THE APP FIRST"),12,96,mw-24,16,menuTheme.ink);return
     end
     if panel.confirmName then
       menuChrome(g,mw,mh,"APPLY PLAYER NAME?","A: CONFIRM   B: CANCEL",panelBorder(game,pref))
       menuText(g,avatar.get("name"),12,48,mw-24,22,menuTheme.ink);return
     end
     if panel.help then
       menuChrome(g,mw,mh,panel.help.title,"A/B/SELECT: CLOSE",panelBorder(game,pref))
       local words={};local line="";local yy=40
       local helpText=panel.help.text or ""
       if cpPortuguese and panel.page~="controls" and not guideHelp(game,{key=panel.page}) then helpText="CONFIGURACAO: "..cpLabel(panel.help.title)..". USE ESQ/DIR OU A PARA SELECIONAR. B VOLTA. AS OPCOES SAO SALVAS NO PERFIL ATUAL." end
       for w in helpText:gmatch("%S+") do
         if #line+#w>38 and #line>0 then words[#words+1]=line;line=w else line=line=="" and w or line.." "..w end
       end
       if #line>0 then words[#words+1]=line end
       local step=math.min(22,(mh-70)/math.max(1,#words));for _,v in ipairs(words) do menuText(g,v,12,yy,mw-24,math.max(1,step-3),menuTheme.ink);yy=yy+step end
       return
     end
     menuChrome(g,mw,mh,title,footer,panelBorder(game,pref))
     local first=provider and math.max(1,panel.index-6) or math.max(1,panel.index-4)
     local last=math.min(#entries,first+(provider and 6 or 4))
     for j=first,last do
       local row=entries[j];local y=panel.page=="root" and 30+(j-first)*20 or 38+(j-first)*(provider and 21 or 23)
       if j==panel.index then menuColor(g,menuTheme.selected);g.rectangle("fill",8,y-2,mw-16,20) end
       menuText(g,cpLabel(row.label),12,y,provider and mw*.57-16 or mw-24,18,menuTheme.ink)
       if provider then
         local v=provider.get(row.key);local label=row.submenu and ">" or row.action and "A" or tostring(v or "")
         for _,c in ipairs(row.choices or {}) do if c[2]==v then label=c[1];break end end
         if not (row.key=="name" or row.key:match("^slot_%d$")) then label=cpLabel(label) end
         menuText(g,label,mw*.59,y,mw*.41-12,18,menuTheme.ink)
       end
     end
     if panel.page=="root" then
       menuBand(g,5,138,mw-10,15,"MAP LEGEND")
       local legends={"MAP %","C ITEMS","T TRAINERS","? HIDDEN","E EVENTS"}
       local width=(mw-16)/3
       for i,c in ipairs(legends) do menuText(g,cpLabel(c),8+((i-1)%3)*width,156+math.floor((i-1)/3)*17,width-3,14,menuTheme.ink,.78) end
     elseif provider and #entries>7 then menuText(g,tostring(panel.index).."/"..#entries,12,185,mw-24,10,menuTheme.ink,.7) end
   end);g.pop();if not ok then mod.log:warn("DexNav: %s",tostring(err));game.stack:pop() end
 end)
end
