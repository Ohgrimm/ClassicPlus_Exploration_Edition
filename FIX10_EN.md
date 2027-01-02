# Classic Plus — Fix 10 (public test pre-release)

Incremental controller update based on Fix 9. Existing saves, profiles, items and unrelated features retained. Back up before importing.

| Button | Without SELECT | Holding SELECT |
|---|---|---|
| L1 | Classic map | Independent registered shortcut |
| R1 | Dragon map | Independent registered shortcut |
| L2 | Zoom out | Independent registered shortcut |
| R2 | Zoom in | Independent registered shortcut |

- Configure all four under DexNav > Mod Settings > Exploration > Field Shortcuts > Registered Shortcuts. If full settings are hidden, unlock Advanced / Spoilers (UP UP DOWN DOWN SELECT in Mod Settings).
- Hold SELECT before pressing each control. The registered action runs only when both are released, in either order, with context, item ownership and native permission checks. Unassigned combinations never change map, zoom, speed or invoke the SELECT-only inspector. Register separately for overworld, cave, forest, surf and dungeon, with inheritance or explicit disable in specific contexts.
- Map style and zoom toggles/unlocks remain; with zoom disabled, existing bare L2/R2 assignments are preserved. Battle still uses its existing direction shortcuts. Speed adjustment stays in the native game menu.
- Itemfinder remains manual-only (actual Bag use or registered shortcut). Owned items and supported field menus/actions remain available.
- Exploration and Complete updated; Items Fix 9 and Battle Fix 7 Preview 1 remain compatible and unchanged.

Validation: 414 synthetic assertions per runtime, 828 runs across standalone Exploration and integrated Complete; Lua syntax and ZIP integrity checked. Android/physical Bluetooth testing pending. The former Fix 9 control fixture assumed now-superseded bindings and is replaced for Fix 10; not every historical suite was re-run.

Import the installable ZIP, not the automatic source archive. Use Complete OR standalone editions, never both.
