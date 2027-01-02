# Fix 8 Preview 2 — SELECT hotfix

Repairs the Preview 1 regression when opening Pokémon stats with SELECT on the party or native Stats page: a missing horizontal header coordinate caused a rendering exception and immediately closed the panel. The five-column base/current stats, DV and Stat EXP grid now renders again.

- SELECT on Party/Stats: opens the actual stats inspector.
- A on the inspector: opens current moves; SELECT: rename; B: return.
- SELECT on the native Moves page: existing MOVE7 route unchanged.
- All other Preview 1 features and bidirectional move navigation remain intact.
- Items and Battle versions remain unchanged. No save, battle-rule, or Pokémon-data changes.

The exception was reproduced on Preview 1 with the real HUD renderer and mocked graphics. The fix passed 87 assertions per variant (Exploration, integrated Complete runtime and bundled Exploration source). 232 earlier assertions were rerun. Real Android validation remains pending.
