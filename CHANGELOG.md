# Development history

v0.8.2 experimental. Local label ARC toggle (default on). POKEDEX + SELECT opens radar; SELECT again opens HUD settings. Fishing preview conditional on a valid fishing location; old/good rod defaults, super rod native data if available. Sprite rendering not implemented. Runtime untested. Keep v0.8.1 backup.

0.8.3: Local Map > Label Settings: external arc, full ring, ring gap and thickness. Existing settings retained. Experimental; not runtime tested.

0.8.4: Radar menu, grouped area view, per-method HUD toggles, anonymous discovery mode (question marks, not sprites). Fishing data unavailable unless exposed by game data; no guessed fallback. Runtime untested.

0.8.5: horizontal radar, separate settings, attachment fallback, square circular viewport, suppress duplicate indoor and unverified fishing. Pokedex and sprites pending. Runtime untested.

0.8.6: LOCAL MAP > CENTER PLAYER (default OFF). Centers the player in every zoom mode; outside-map space is dark.

0.9.0: MAP STYLE switches independent local profiles. Existing local settings migrate to active style. RESET PROFILE resets only local profile. World/radar/markers remain shared. Arc thickness and gap bounded relative to radius; tiny attached world map falls back to free position. Experimental; no in-game validation.

0.9.1: fixed footprint, contextual menus, live dex seen/owned lookup, [C] caught indicator, colored encounter groups, bottom-left default. Cave classification uses map names; fishing and sprites remain pending. FIXED/FOLLOW use selected tile span; AUTO adapts to map dimensions. Runtime not tested.

0.9.2: AUTO indoor span +20% (limited by selected tiles; map-name heuristic), world rounded label, partial arc rounded ends and adjustable length. Runtime not tested.

0.9.3: AUTO outdoor 24 / indoor 20 adjustable tiles; SIZE only; gray fog and shorter smaller trail. Existing view tiles reset to 24 once; radar unchanged.


0.9.4: landmark icons, explicit-coordinate connection arrows (experimental), optional facing arrow, explored cell percentage (all cells), fog persistence on game save (experimental), radar discovery counts. Fishing, sprites, hidden items and waypoints remain pending.


v0.9.5 - Hidden Item Counter
Local Map > Label Settings > HIDDEN ITEM COUNT (default ON). Counts active untaken hidden markers from mapOverview, refreshed with live markers every 30 draws. Appends (HI=N) to local area label; omitted at zero or if unavailable. No locations displayed. Requires engine support for hidden markers. Runtime testing pending.


0.9.6 - Zoom and labels
FIXED: exact indoor/outdoor reference. AUTO: map extent scales reference by 0.8-1.25 (8-48 tiles). FOLLOW: exact reference, always centered; center toggle hidden. Both tile settings available in all modes. New/reset Dragon defaults to AUTO; existing profiles retained. Exploration percentage in parentheses. Indoor detection remains map-ID heuristic. Runtime testing required.


0.9.7: Shared navigation controls in main menu. FOLLOW migrates to FIXED + CENTER PLAYER. FIXED MAP SIZE OFF crops viewport to map dimensions, retaining tile scale. Profile reset affects appearance only. Runtime testing pending.

0.9.8: World labels and rounded corners, radar rounded HUD, hidden count and completion labels, landmark pictograms and revised defaults. Existing preferences retained.

0.9.9: revised defaults, experimental live grass and rival markers, reordered local label, distinct species capture percentage (known encounter tables only; fishing unavailable). Existing preferences retained.


0.9.9.1: attachment layout, equal margins, fog defaults migration, directional connection indicators. Runtime testing required.

0.9.9.2: Linked map gap 0-10%, auto size (50% of local outer span), centered placement. FREE unchanged.

0.9.9.3: split local labels, ABOVE default, lower world label off, radar spacing.

EXPERIMENTAL 0.10.0-exp.1
Same mod ID: replace stable, never enable both. Both options OFF by default. Town Map SELECT > DEXNAV MENU / START MAP PREVIEW. Reopen START after toggling. DexNav only replaces a Pokedex row with callable onSelect; otherwise classic fallback. Preview widescreen only; labels may be omitted to avoid overlap. Classic menu option restores original on next START. Runtime compatibility untested.

EXP.2: reordered settings, direct radar area view, conditional radar settings, deduplicated preview labels, left/right preview selection. Experimental; runtime untested.

EXP.3: DexNav reordered; SETTINGS renamed; Classic Menu removed; radar settings in map menu gated by DexNav entry context and enabled state. Classic radar entry preserved. Lua syntax checked; runtime untested.


1.0.0 - Exploration Edition
Promotes the playtested exp.3 branch. New installations default to DexNav OFF, Start Menu Map OFF and Radar HUD OFF. Existing explicit preferences are retained. Automatic unlock is not implemented: the acquisition flags for both key items have not been verified, and older versions remove TOWN_MAP from inventory. After receiving the Pokedex from Oak and Town Map from the rival's sister, enable DexNav and Start Menu Map via Town Map SELECT; reopen START, then DexNav > SETTINGS > POKE RADAR HUD ON. Classic alternative: Pokedex SELECT > RADAR HUD ON. Existing minimap and Town Map shortcut behavior is unchanged. Same mod ID; replace earlier versions, do not run together. Lua syntax and archive integrity checked; in-game validation of this release pending.

1.0.1: Town Map inventory is retained; navigation requires the item. Radar HUD requires observed Pokedex START entry. Existing saves with previously removed Town Map may need recovery. Optional features remain manual by default.

1.0.2: On first START menu after acquisition, records Town Map in campaign flags, frees bag slot and enables DexNav, preview and radar HUD once when Pokedex is available. Custom flag serialization requires in-game verification.


## 1.1.0 alpha development

See [alpha development history and validation](docs/ALPHA_RECOVERY.md) and the original [R5 notes](docs/R5_NOTES.txt). R5 is an experimental checkpoint, not a release.

### alpha.10-preview-fix.2-r6

Shared menu palette and header/footer geometry; removal of recovery actions from submenus of up to three catalog entries (root exempt); old compact visibility/order overrides ignored, setting values preserved. Lua 5.4 and headless menu tests passed; Android/Recompa test pending. See [R6 notes](docs/R6_NOTES.txt).

### alpha.10-preview-fix.2-r7

Shared actual Local Map exploration percentage and native lighting status; consistent text across decoration styles. Independent World Map name categories, abbreviated text, three name styles, contrast and box controls; independent marker category switches. Existing R6 menu rules retained. Lua 5.4 and headless tests passed; Android/Recompa validation pending. See [R7 notes](docs/R7_NOTES.txt).
