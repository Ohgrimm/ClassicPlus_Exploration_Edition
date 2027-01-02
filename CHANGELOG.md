# 1.1.0-alpha.10-preview-fix.2-r42-fix.12-preview.1

- Register MAP STYLE on a single field shortcut to alternate Classic and Dragon. Each style keeps its settings. L1 and R1 no longer force separate styles; each is assignable.
- ZOOM OUT and ZOOM IN are separate field actions: adjust the outdoor or indoor tile-view range by two tiles (8–48). They switch to fixed manual range so zoom affects the visible tiles. The configured HUD size, HUD scale and radar size are preserved. Small/adaptive maps may change viewport shape when switching to fixed manual range.
- SELECT + X/Y, bare L1/R1, and L3/R3 with or without SELECT are separate slots. Stick clicks require controller/runtime support. Existing field shortcuts and contextual inherit/NONE are preserved. Battle registrations remain item-only.
- Optional bare L2/R2 map zoom remains enabled by default; disable L2/R2 MAP ZOOM to assign those triggers freely. Registered zoom actions work regardless of that toggle.
- Settings: DexNav > Mod Settings > Exploration > Field Shortcuts > Registered Shortcuts. MAP STYLE and tile zoom settings remain accessible in map settings. Speed remains in the native game menu.
- Compatible IDs preserved. Back up your save and install Complete OR standalone editions. Test preview: real Android/controller behavior is not yet verified.

# 1.1.0-alpha.10-preview-fix.2-r42-fix.11.1

- Fix 11.1 aligns in-game passive help with Items 11.1; FIELD MOVES, FISHING, size 50 radar and contextual controller shortcuts are unchanged. Items Edition is required for actual habitat support passives.
- 486 passing synthetic assertions. Android validation pending.

# Fix 11 — field moves, fishing, controller and radar

- FIELD MOVES replaces FIELD HMs, retaining saved registrations. Acquired (Bag/PC), learned or available HMs appear; unavailable moves are gray and cannot execute. DIG/TELEPORT retain their selected modes; FLY, CUT, SURF, STRENGTH and FLASH respect native requirements.
- FISHING: one registered shortcut opens OLD ROD, GOOD ROD and SUPER ROD. Unowned or unavailable rods are gray. Individual rod shortcuts remain available.
- SELECT + START, L1, R1, L2 and R2: independent contextual registered shortcuts. Bare L1/R1 switch Classic/Dragon; bare L2/R2 retain zoom. SELECT + START no longer opens the native START menu; bare START and native soft reset remain intact.
- Overworld PokéRadar: size 50 and AUTO SIZE off on upgrade. Scale is no longer limited by map width; reposition when necessary. Scale can decrease only when no non-overlapping screen position physically fits. Manual adjustments and START radar remain independent.

Settings: DexNav > Mod Settings > Exploration > Field Shortcuts > Registered Shortcuts. Unlock Advanced / Spoilers if needed.

Validation: 486 synthetic assertions in this edition; Lua syntax and ZIP integrity checked. Real Android/physical Bluetooth testing pending. Back up your save. Use Complete OR standalone editions, never both.

- [PT-BR](FIX11_PT-BR.md) / [EN](FIX11_EN.md) / [Test report](TEST_RESULTS_FIX11.json)

# Fix 10 — controller shortcuts

- Bare L1/R1 switch Classic/Dragon; SELECT + L1/R1/L2/R2 register independent contextual field shortcuts. Bare L2/R2 zoom; native speed controls remain blocked. Existing preferences and profiles preserved. 828 synthetic assertion executions; Android/Bluetooth validation pending.
- [PT-BR](FIX10_PT-BR.md) / [EN](FIX10_EN.md) / [Test report](TEST_RESULTS_FIX10.json)

# Fix 9 — main publication

- See bilingual FIX9 notes and synthetic test report. Field controls and shared advanced menu integration. Android validation pending.

# Fix 8 Preview 2 — SELECT hotfix

- Restore the missing stats header coordinate; verify actual HUD rendering and SELECT navigation in both languages. All other behavior unchanged. Android validation pending.

# Fix 8 Preview 1 — experimental

- Contextual Bag and passives (Items), DexNav PT-BR, field item/menu shortcuts, map controls, two-way MOVESET/MOVE7, new-game avatar selection and configurable NG+ (Exploration). Complete integrates both; Battle stays at Fix 7 Preview 1.
- See FIX8_EN.md / FIX8_PT-BR.md. Android validation pending.

# Fix 7 Preview 1 — experimental

- Configurable Nuzlocke, player profile, original avatar sheets, and developer NG+ preparation according to installed modules. See HOTFIX7_EN.md / HOTFIX7_PT-BR.md for scope and limitations.
- No Android validation; existing Fix 6 retains its published status.

# Hotfix 6 — 1.1.0-alpha.10-preview-fix.2-r42-fix.6

- Exploration: controle e atalhos em guia bilíngue, acessível antes do desbloqueio.
- Battle: No Badge Boost (Balanced sem bônus de atributos de insígnias).
- CP Items unchanged (Fix 5). 35/35 synthetic suites passed; Android pending.
- [PT-BR](HOTFIX6_PT-BR.md) / [EN](HOTFIX6_EN.md)

# Hotfix 5 — 1.1.0-alpha.10-preview-fix.2-r42-fix.5 (experimental)

- Correções de interface, atalhos, Bag e novos passivos configuráveis nas edições correspondentes.
- UI, contextual shortcuts, inventory fixes and configurable party support in the corresponding modules.
- [PT-BR](HOTFIX5_PT-BR.md) / [EN](HOTFIX5_EN.md)
- 35/35 synthetic suites passed; Android pending.

# Changelog — Exploration

## 1.1.0-alpha.10-preview-fix.2-r41 (experimental)

- MOVE7 identifica o efeito de Flash da Battle Alpha 11 pelos dados carregados e mostra "TARGET ACCURACY -2" e "USER EVASION +1". Com Battle antiga/desativada, mantém a leitura do efeito nativo.

Validação: fixtures sintéticas do efeito primário, limites de estágio e ficha MOVE7; teste real em Android ainda pendente. Sem novos golpes, tipos ou splits.

## 1.1.0-alpha.10-preview-fix.2-r40 (experimental)

- MOVE7 exibe ficha do golpe destacado: tipo elemental, categoria Physical/Special/Status, base power, precisão nominal, PP, efeito e chance nominal quando conhecida, incluindo high crit. Consulta a definição efetivamente carregada em vez de repetir a tabela original. As mecânicas sem base power mostram "--"; Swift mostra ALWAYS; efeitos personalizados não reconhecidos mostram o ID legível, sem inventar comportamento.
- A ficha aparece no catálogo, na seleção dos golpes atuais e na confirmação. A lista tem quatro linhas roláveis para reservar espaço para os detalhes. Aprender, apagar/substituir, TMs/HMs da Bag/PC, consumo, PP e proteção contra perda de HM mantêm a lógica anterior.

Os testes usam fixtures sintéticas da API; ainda falta validar a renderização e as saídas em jogo no Android. Não foi adicionada lógica para desviar de sessões especiais ou cutscenes, nem para alterar permissões da Liga/Safari.

## 1.1.0-alpha.10-preview-fix.2-r39

- Old Rod fisherman added near water on Route 22 using safe live map placement; Vermilion fisherman offers Good Rod.
- Super Rod follows the native HM Surf gift on a second conversation at Safari Zone Secret House; former Fuchsia giver points there.
- Route 12 fisherman gives one Gold Bottle Cap after both Old and Good Rods are obtained; Items Edition must supply the item.
- Old Rod pool includes Poliwag in Route 22 and Celadon water (as well as existing Viridian, Route 6 and Route 25 locations); Radar and encounters use the same pool.
- Oak aide moved from Route 2 Gate to Mt. Moon Pokémon Center. Native 10-species gate retained; original HM flag and previous acquisitions preserved. New NPC locations require real-device validation.
- DexNav PC submenu opens native Pokémon storage (BoxMenu) and item storage (PlayerPC); hidden during an active Safari session.
- Fog of War follows the engine's dark-map list and actual Flash status instead of assuming all maps with a similar name are dark.


## 1.1.0-alpha.10-preview-fix.2-r38-hotfix.2
- Six physical Bag slots for Itemfinder, Bicycle and standalone stone passives; all existing settings retained.
- SELECT+A/B physical chord fix and optional X/Y/L2/R2 registration from R38 Hotfix 1.
- Carried HM + badge + compatible teammate permits field actions without teaching the move; native Party submenu adds eligible field actions where space permits.
- Outdoor cut trees persist per campaign. Grass and Gym plants remain vanilla. Trainer Card shows existing coin balance.
- Gender display, secret Safari refuge and on-device validation remain pending.

Prior releases remain unchanged.
