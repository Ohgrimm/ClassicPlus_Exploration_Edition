# Fix 8 Preview 2 — Hotfix SELECT

Corrige a regressão da Preview 1 ao abrir atributos do Pokémon com SELECT na equipe ou na página de Stats: faltava a coordenada horizontal do cabeçalho, causando erro de renderização e fechamento imediato do painel. O cabeçalho volta a usar cinco colunas (atributo, base, atual, DV, Stat EXP).

- SELECT na Party/Stats: abre o painel de atributos reais, atributos base, DVs e Stat EXP.
- A no painel: abre o moveset; SELECT no painel: permite renomear; B: retorna.
- SELECT na página nativa Moves: mantém a rota existente para MOVE7.
- Mantém os demais recursos da Preview 1, incluindo os controles de navegação.
- Items e Battle permanecem nas mesmas versões. Não alteramos saves, regras de batalha ou dados de Pokémon.

O erro foi reproduzido na Preview 1 em teste do código real de renderização com gráficos simulados. A correção passou em 87 asserções por variante (Exploration, runtime Complete e módulo Exploration incluído). 232 verificações anteriores foram repetidas. Teste real no Android ainda pendente.
