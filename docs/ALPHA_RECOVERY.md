# 1.1.0 alpha recovery and validation record

Recovered on 2026-12-20 from the maintainer's original ZIP archives. This is a reconstruction, not a claim that each historical version was released or tested on a device. The published main branch remains at v1.0.2 (base commit `3fab2d7a5cfbeaeb2f2e17b7aa046614bfce2b0d`). Development imports belong on `development/alpha10-r5`.

## Chronology

| Version/checkpoint | Changes reported by the accompanying version notes |
| --- | --- |
| 1.1.0-alpha.1 | Same Lua bytes as v1.0.2; manifest expanded to red, blue and yellow. |
| alpha.2 | Restore radar unlock on load; guarded Pokédex return to DexNav; map/label corner settings. |
| alpha.3 | Local statistics, START map preference, map switching, navigation hint and preview radar. |
| alpha.4 | MAP SYMBOLS guide. |
| alpha.5 | Optional customizable Quick Menu. |
| alpha.6 | Quick Settings fixes; START OFF/LOCAL/WORLD; larger map and independent radar layout. |
| alpha.7 RC1 | Reorganization, position presets, radar ranks and centered START map. |
| alpha.8 RC1 | Submenu cursor and layout/customization improvements; conditional rod data. |
| alpha.8 RC2 | Separate settings pages but shared underlying map options; reset/customization fixes. |
| alpha.8 RC3 | Independent START scale, reserved radar region and clearer navigation. |
| alpha.8 RC4 | World fixed-size controls; radar headers/footers; SURF terminology. |
| alpha.8 RC5 | Separate radar configuration namespaces; expanded START map settings and reset fixes. |
| alpha.8 RC6 | Compact DexNav legend, label controls and removal of duplicate WATER/SURF. |
| alpha.9 | Independent START top/bottom label controls; FIXED SIZE. |
| alpha.9 hotfix 1/2 | World frame controls and independent START map/marker menu changes. |
| alpha.10 preview fix 1 | Dragon START map, restored side arrows, centered preview, duplicate-label fix. |
| fix 2 stage 1 | Independent size and opacity of side arrows; manifest still identifies preview fix 1. |
| fix 2 | Shared decoration renderer, independent labels/frames, Classic and Dragon style profiles, START settings isolation. |
| fix 2 R2 | Frame mode selector, actual arrow geometry, dedicated START layout and radar column, label/marker refinements. |
| fix 2 R3 | Advanced settings, compact START radar, world name display modes, increased preview fit budget. |
| fix 2 R4 | Context-sensitive SELECT help, fit-to-text labels, radar group colors and local terrain palettes. |
| fix 2 R5 | Trail tracking with Local map off, radar margins/group gaps, dark-map navigation and manual/automatic Flash state, waypoints, optional available field actions and Escape Rope count. |

Intermediate alpha.2–alpha.9 information above was recovered from notes bundled with the later ZIP, not from separate source archives in this submission. Earlier CP03/CP04 and unified editions through v1.0.2 are retained in the maintainer's local CP03 archive; the prior CHANGELOG.md remains intact.

## Source recovery

All ten directly supplied alpha ZIPs passed CRC checks and their main.lua files compiled using the Lua 5.4 parser on 2026-12-20. All 41 nested ZIPs in CP03.zip also passed CRC checks. Two copies of stage 1 were byte-identical; two standard copies of R5 were byte-identical. The separately named “ClassicPlus_R5_Dynamic_Exploration_Verificada.zip” contains identical R5 Lua and documentation; only the manifest display name adds “R5”. The standard R5 manifest is preferred to preserve the regular project name.

| Snapshot | Git blob SHA-1 of main.lua |
| --- | --- |
| v1.0.2 / alpha.1 | `75ccd4f5491858fd8443c945114a90e6bd36e5f0` |
| stage 1 | `c3880fe374bc48096e5483a991ccdc7ef2d0fdbe` |
| fix 2 | `010f0ff00844c734986929e42a2f05ad833e0a64` |
| fix 2 R2 | `9be7e337e0b3fba79a798a3ecd3f975ea18e0015` |
| fix 2 R3 | `f1534dd3f3f8686a30795cc37e295bc5e6ad1930` |
| fix 2 R4 | `63aca125ac3f649f7258454e10f155463fde5229` |
| fix 2 R5 | `2b2de218cc8de1ce4fc667c9396f2cfc4d0f326c` |

Standard R5 ZIP SHA-256: `a4c5bdbeb23707ede860e16f5e48220fecd41bc52c34a4a170a1d621ff0ba006`.

R5 main.lua SHA-256: `ab248ffb7419ca4ec4c76c55025b3a282a3d896aa8c8a008ee5640ba2edc66c1`.

## Validation policy and next steps

- v1.0.2 is the existing published baseline; its prior documentation records Android playtesting, with complete restart persistence not explicitly confirmed.
- The maintainer reported successful early-game testing in three Gen I versions during alpha development. The exact ZIP hash for that report is not established here; do not assign it to R5 without confirmation.
- R5 archive notes report mocked runtime checks, not native Android validation. Current recovery independently reproduced ZIP integrity and Lua syntax checks only.
- The R5 manifest declares red, blue, yellow and API 3; declared targets are not certified compatibility. Keep the same mod ID and never enable multiple builds simultaneously.
- Test navigation, label/frame geometry, isolated Overworld and START preferences, PokéRadar encounter categories, trail with Local map disabled, Rock Tunnel before/after Flash (manual LIT fallback if AUTO is unavailable), waypoints and persistence on actual Android/Recompa. Fishing and field-action visibility depend on the engine data; exact obstacle readiness and route pathfinding are not implemented.
- Back up saves and preferences first. Record game, engine build, exact ZIP hash, expected/observed outcome and reproducibility in test reports. Only promote to stable after review.
- No releases or merges into main are part of this recovery. No game ROMs, screenshots of account settings, or original game assets are to be published.
