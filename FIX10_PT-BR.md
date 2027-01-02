# Classic Plus — Fix 10 (pré-release de testes)

Revisão incremental de controles, sobre a Fix 9. Save, perfis, itens e demais funções existentes permanecem. Faça backup antes de importar.

| Botão | Sem SELECT | Segurando SELECT |
|---|---|---|
| L1 | Mapa Classic | Atalho registrado independente |
| R1 | Mapa Dragon | Atalho registrado independente |
| L2 | Afastar zoom | Atalho registrado independente |
| R2 | Aproximar zoom | Atalho registrado independente |

- Configure os quatro atalhos em DexNav > Config. do Mod > Exploração > Atalhos de Campo > Atalhos Registrados. Se as configurações completas estiverem ocultas, abra Avançado / Spoilers (CIMA CIMA BAIXO BAIXO SELECT em Config. do Mod).
- Segure SELECT antes do respectivo botão. A ação registrada é executada apenas quando ambos forem soltos, em qualquer ordem, validando contexto, aquisição do item e permissões nativas. Se não houver registro, a combinação não executa zoom, estilo de mapa, alteração de velocidade ou SELECT isolado. Os quatro atalhos são independentes em campo externo, caverna, floresta, água e dungeon; contextos específicos podem herdar ou desativar o padrão externo.
- Os controles de estilo e zoom conservam os seus toggles e desbloqueios da Fix 9; com zoom desligado, os registros antigos de L2/R2 sem SELECT continuam disponíveis. Batalha mantém seus quatro atalhos de direção e comportamento anterior. O controle de velocidade continua no menu nativo.
- Itemfinder continua exclusivamente manual (uso real via Bag ou atalho registrado). Os itens são escolhidos entre os possuídos; menus/ações de campo já suportados continuam disponíveis.
- Exploration e Complete foram atualizadas. Items Fix 9 e Battle Fix 7 Preview 1 são compatíveis e não receberam mudança de runtime.

Validação: 414 verificações sintéticas por runtime, 828 execuções em Exploration e Complete; Lua e integridade dos ZIPs verificadas. Não houve teste em Android ou controle Bluetooth físico. A suíte histórica de controles da Fix 9 pressupõe os comandos substituídos e foi sucedida pela suíte Fix 10; nem todas as suítes históricas foram repetidas.

Importe somente o ZIP instalável. Use Complete OU as edições individuais, nunca ambas.
