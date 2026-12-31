Synthetic test suite: unpack the three new ZIPs in sibling folders named
exp, items and battle. Run from their parent directory:
  texlua exp/tests/test_integration.lua
  texlua exp/tests/test_menu.lua
  (cd battle && texlua tests/test_battle.lua)
These tests run original synthetic fixtures, not the Gen1recomp engine.

(cd exp && texlua tests/test_rematch_bridge.lua ../battle/main.lua)
R27 combined results: 112 integration + 22 menu + 233 Battle + 64 rematch assertions.

R28 additional suites (from exp folder):
  texlua tests/test_move7_tm.lua
  texlua tests/test_itemfinder_gate.lua
The Bag API and graphics are simulated, not a running game.

R29: (from exp folder) texlua tests/test_itemfinder_views.lua
Updated Itemfinder gate suite for separate views, and retained all MOVE7 and integration tests. Total 717 synthetic assertions.

R30: expanded test_itemfinder_gate.lua (120 assertions) for Bag-use mode cycling, auto/manual separation and profile compatibility. Total 759 synthetic assertions.

R31: from the parent containing exp, items and battle folders:
  texlua exp/tests/test_r31_cross.lua
Use Items Alpha 2 Fix 1 and Battle Alpha 3 Fix 2. The actual three entrypoints
are initialized in every permutation and both nesting orders; market stock,
native input forwarding, field and START shortcuts, event fallback, DexNav
providers and item.use passthrough / Battle restrictions tested. 9,084 new
synthetic assertions; combined total 9,900. No Android engine.

R32: (from exp folder) texlua tests/test_r32_grass_badges.lua
1,875 new assertions for native grass classification, fallback from actual
tileset metadata, live changes, zoom/clipping, palette fills and badge
geometry. Expanded test_r31_cross.lua also verifies one full registry
override per changed map and sanitization of an oversized merchant list.
Use Items Alpha 2 Fix 2 and Battle Alpha 3 Fix 2. From items folder:
  texlua tests/test_hiker_collision.lua
Total: 12,443 synthetic assertions, no real Android rendering.

R33: (from exp folder) texlua tests/test_r33_dexnav_switch.lua
31 assertions for actual settings navigation, quick list, reset and
recovery. With Battle Alpha 3 Fix 3, test integration expecting its ten
option rows; run (cd battle && texlua tests/test_rematch_cooldown.lua
../exp/main.lua) for the real marker bridge. Total 12,708 synthetic
assertions with Items Alpha 2 Fix 2; Android pending.

R35: from the exp directory, run texlua tests/test_r35_catalog.lua.
Exercises the actual R35 catalog block, the 30 trade records, champion
persistent gate, full version catalogs, exact item and TM prices, native-
shaped menu handlers, cancel/full/insufficient funds/no duplicate TM,
repeat fossils, safe placement and collision. Uses original mock grids and
native-shaped stubs only. No real Android engine or ROM.
