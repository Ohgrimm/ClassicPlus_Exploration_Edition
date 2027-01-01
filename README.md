# Classic Plus — Exploration Edition

**Nightly / experimental prerelease — v1.1.0-alpha.10-preview-fix.2-r42-fix.2**

[Download Android mod ZIP](dist/ClassicPlus_Exploration_Edition_v1.1.0-alpha.10-preview-fix.2-r42-fix.2.zip) · [Nightly notes](NIGHTLY.md)

Android validation pending; 28 adapted synthetic test suites passed on combined project. Backup save. Install Complete OR individual modules, never both. No base ROM included. 

---

## Prior documentation (historical)

# Classic Plus — Exploration Edition

**R38 · v1.1.0-alpha.10-preview-fix.2-r38 · Public testing preview / Versão de testes**

Independent, optional Classic Plus add-on for Gen1recomp (native API 3), targeting
American Red, Blue and Yellow. Interface reference: v0.4.17. Actual Android
validation of this exact build is still pending.

## Download

[Download the installable ZIP](dist/ClassicPlus_Exploration_Edition_v1.1.0-alpha.10-preview-fix.2-r38.zip) · [Releases](https://github.com/Ohgrimm/ClassicPlus_Exploration_Edition/releases) · [SHA-256](dist/SHA256SUMS.txt)

Import the named release ZIP, **not** GitHub's automatic source-code archive.
See [installation](INSTALLATION.md) and [changelog](CHANGELOG.md).

## Included features

- DexNav, Local Map and World Map; Classic and Dragon map styles, adaptive HUD, configurable borders, fog of war and PokéRadar.
- Live tall-grass highlighting, readable event/trade badges, and rematch R markers when the compatible Battle Edition is enabled.
- Itemfinder Ground/Hidden modes and first-three-slot auto-activation; six registered SELECT chords, plus the conditional bicycle shortcut.
- Party → Moves supports eligible owned TMs/HMs, confirmations and last-required-HM safety checks; Items makes TMs reusable.
- Old Rod Poliwag in Viridian City, Route 6 and Route 25; revised NPC trades by version and collision-enabled new traders.
- Expanded, paginated Game Corner catalog: Red/Blue 8 → 26, Yellow 9 → 29 when definitions are available, with post-League unlock, custom prizes and Celadon TM counters.
- R36 walking/cycling/Surf trails; R37 Safari 500/1000/2000-step passes ($500/$900/$1600, 30 balls per paid admission), live counters.
- R38 integration with Mt. Moon and Dojo one-time rematches from Battle Alpha 4; the secret refuge R39 remains deferred.

## Compatibility and testing

The compatible independent trio is **Exploration R38 + Items Alpha 2 Fix 4 +
Battle Alpha 4** (each optional for its own scope). Their runtime sources and
manifests are byte-for-byte the same as those bundled in Complete Beta 1.
Never enable Complete alongside any standalone editions or older CP01/CP02.
Keep the existing mod ID `classic_plus_cp03` when replacing an older revision.

18,610 synthetic assertions passed across the three standalone editions,
including cross-edition integration. The full Complete suites add 5,347
assertions (23,957 total). See [test results](docs/TEST_RESULTS.txt).
These are simulated API and behavior checks, not actual Android gameplay.

Android rendering and touch input, exact NPC collision and availability in all three cartridges, prize and trade availability, HM safeguards and save migration need on-device checks. Items is required for custom item prizes and reusable TM behavior. Battle supplies rematches.

## Português (Brasil)

**Versão independente atual: R38**. Importável separadamente, compatível
com as outras duas edições na combinação indicada acima. Faça backup dos
saves, desative versões antigas e não ative junto da Complete.

- DexNav, Local Map e World Map nos estilos Classic/Dragon, radar, névoa de exploração e HUD ajustável.
- Destaque de Tall Grass, marcadores !/? reforçados, R nas rematches disponíveis com Battle, Itemfinder Ground/Hidden.
- Atalhos SELECT registrados, bicicleta, Party → Moves com TMs/HMs e proteção contra esquecimento que deixe o jogador preso.
- Pesca de Poliwag com Old Rod em Viridian, Route 6 e Route 25, trocas por versão, Game Corner expandido e TMs de Celadon.
- Trilhas específicas para caminhada, bicicleta e Surf; passes Safari de 500/1.000/2.000 passos e contadores.
- Integração com rematches especiais da Battle Alpha 4; refúgio secreto R39 ainda pendente.

18.610 verificações sintéticas nas três edições separadas; 23.957 incluindo a
Complete. Testes reais em Android ainda pendentes. Em caso de problema, abra uma
[Issue](https://github.com/Ohgrimm/ClassicPlus_Exploration_Edition/issues) com versão, jogo, aparelho, módulos ativos, passos para
reproduzir e comportamento observado. Não envie ROMs ou dados privados.

## Other editions

- [Items Edition](https://github.com/Ohgrimm/ClassicPlus_Items_Edition)
- [Battle Edition](https://github.com/Ohgrimm/ClassicPlus_Battle_Edition)
- [Complete Edition](https://github.com/Ohgrimm/ClassicPlus_Complete_Edition)

## License / Licença

[Classic Plus Personal Use and Distribution License v1.0](LICENSE).
Free for personal non-commercial use, with private modifications and sharing of
official links permitted. New public redistribution and commercialization need
permission, subject to prior grants and third-party rights. Earlier Exploration
v1.0.2 GPL-3.0-only grants remain unaffected. See [NOTICE](NOTICE.md).
This source-available license is not open source in the OSI sense.

Maintained by [Ohgrimm](https://github.com/Ohgrimm) with AI-assisted development.
Independent fan project, no ROM or original game assets included.
