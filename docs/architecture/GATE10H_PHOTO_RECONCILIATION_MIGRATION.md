# GTI SESA — Gate 10H: migration candidata de reconciliação de fotos

- Data: 2026-12-05
- Branch: `fix/gti-photo-reconciliation-dead-letter-20261205`
- Estado: candidata em PR draft; validação PostgreSQL isolada concluída com sucesso nos heads `2d5149236e845efac97c5b8a401ae89854204018` e `a7d1749ae8d4c4439d1130645a765da1de71912b`.
- Escopo: acrescentar `eventos_dead_letter integer` ao final de `public.patrimonio_fotos_sheets_reconciliation`.

## 1. Evidência de origem

A definição da view foi recuperada do catálogo Supabase por SELECT somente leitura em 2026-12-05. A definição implantada possui seis colunas e opção `security_invoker=true`. As seis colunas e seus tipos são mantidos, na mesma ordem:

1. `patrimonio_id bigint`
2. `numero_patrimonio character varying`
3. `fotos_postgres integer`
4. `fotos_com_fonte integer`
5. `eventos_pendentes integer`
6. `eventos_falhos integer`

A candidata acrescenta somente a sétima coluna `eventos_dead_letter integer`, contando exclusivamente status `dead_letter`. Não altera a semântica de pendentes/falhos, tabelas, filas, workers, triggers, policies ou funções.

## 2. Implementação

Migration: `supabase/migrations/20261205120000_add_dead_letter_metric_to_photo_reconciliation.sql`.

A migration usa `CREATE OR REPLACE VIEW`, sem `DROP VIEW`, mantém a opção `security_invoker=true`, preserva as seis expressões existentes e anexa a métrica terminal. A estratégia de substituição preserva owner e ACL existentes; os testes verificam isso no PostgreSQL descartável.

Não há GRANT novo nem mudança de owner. O objetivo é manter os privilégios atuais: SELECT operacional por `service_role`; sem SELECT para `PUBLIC`, `anon` ou `authenticated`.

## 3. Testes isolados

Arquivos:
- `tests/sql/gate10h_photo_reconciliation_setup.sql`
- `tests/sql/gate10h_photo_reconciliation_verify.sql`
- `.github/workflows/gti-photo-reconciliation-migration.yml` (pull requests com base em `main` ou `fix/**`)

O workflow inicia PostgreSQL 16 efêmero, cria fixtures para os cinco estados, instala a view legada de seis colunas, aplica a migration e verifica:
- ordem, nomes e tipos das sete colunas;
- contagens esperadas: 3 pendentes (pending/processing/failed), 1 failed, 1 dead_letter;
- duas fotos, uma com fonte;
- owner `postgres` e `security_invoker=true`;
- grants preservados, SELECT operacional e negação para roles públicas;
- repetição da migration sem falha e sem alteração de resultados.

A fixture é sintética e não usa DSN/segredo Supabase. A execução CI ocorreu e foi inspecionada: workflow `GTI SESA - Photo Reconciliation Migration`, run `47520352658`, job `145675117138`, conclusão `success`. As oito etapas relevantes (PostgreSQL service, fixture, migration, verificação de contrato/segurança e reaplicação idempotente) concluíram com sucesso. Isso valida a migration no fixture descartável, não a aplicação no Supabase remoto.

## 4. Compatibilidade e limites

A auditoria Gate 10G encontrou um consumidor interno versionado (`painel_integracao.py::_reconciliacao()`) que seleciona cinco colunas por nome, não usa `SELECT *` na view alvo e consome apenas as posições correspondentes. A coluna anexada ao final não altera essa consulta.

Consumidores externos, BI, SQL manual ou sistemas não versionados não foram confirmados. A migration não deve ser aplicada em produção antes dessa confirmação operacional e de revisão independente.

## 5. Rollback

O rollback exige restaurar a definição anterior de seis colunas, previamente capturada e revisada, usando `CREATE OR REPLACE VIEW` com a opção de segurança preservada. Não usar `DROP VIEW`; não tocar em dados, filas, status ou permissões. Como a sétima coluna é aditiva, o rollback só deve ocorrer após confirmar que nenhum consumidor passou a depender dela.

## 6. Estado de execução

- Migration candidata criada em branch isolada.
- Nenhuma aplicação no Supabase remoto.
- Nenhum DDL/DML remoto.
- Nenhum worker, reprocessamento, Google Sheets ou Drive executado.
- Nenhum merge ou deploy.
- Workflow PostgreSQL específico: success no SHA exato. Os workflows gerais no head `a7d1749ae8d4c4439d1130645a765da1de71912b` concluíram, mas CI e System Audit falharam por auditar dependências antigas herdadas de `main` (oauthlib 4.0.0, pyasn1 0.6.4 e tornado 6.5.9). A PR #107 foi retargeted para a branch de dependências da PR #90 (`fix/security-dependencies-codeql-20261115`), cujo head `0842177e4b62357eacf6555bc20310da0f50982b` tem CI, Security, System Audit, Testes Python e Event wake-up contract em sucesso. O workflow desta migration foi ajustado para disparar também em PRs com base `fix/**`. Nova validação no merge ref da PR #107 ainda precisa concluir.
- Cinco migrations históricas do Gate 10B continuam não recuperadas; esta migration não as substitui.


## 7. Gate 10I — validação integral e bloqueios encontrados (2026-12-05)

### 7.1 Resultado dos workflows no head anterior

No head `a7d1749ae8d4c4439d1130645a765da1de71912b`:
- PostgreSQL migration: success.
- Testes Python: success.
- Security: success.
- CI geral: failure no passo pip-audit.
- System Audit: failure no passo pip-audit.

Os logs apontaram nove advisories em três pins herdados de `main`: oauthlib 4.0.0 (corrigir para 4.0.1), pyasn1 0.6.4 (0.6.5) e tornado 6.5.9 (6.6.1). A migration SQL não foi a causa identificada.

### 7.2 Correção da cadeia de dependências

A PR #107 foi retargeted para `fix/security-dependencies-codeql-20261115`, base da PR #90, que já tinha todos os workflows consultados em success no head `0842177e4b62357eacf6555bc20310da0f50982b`. O workflow PostgreSQL foi ajustado para aceitar pull requests com base `main` ou `fix/**`.

No novo head `9e75862ed988d7202788b4252bb237c3f93fa22d`, a consulta encontrou cinco workflows iniciados: CI, Security, System Audit, Testes Python e PostgreSQL migration. Na última inspeção, todos ainda estavam em execução; Source hardening e Dependency review já estavam success, enquanto CodeQL, pytest e os demais jobs ainda estavam em andamento.

### 7.3 Revisão humana e cadeia de PRs

A PR #107 continua draft, aberta e sem merge. Não existem reviews ou threads de revisão registrados. A PR depende da PR #90 porque sua base é a branch de correções de dependências; a PR #90 permanece aberta/draft. Merge da #107 isoladamente não é o caminho pretendido.

### 7.4 Bloqueio adicional de fidelidade SQL

A fixture PostgreSQL comprova que a migration candidata funciona contra uma view legada sintética com seis colunas e as expressões reproduzidas na fixture. Contudo, a consulta Supabase somente leitura tentada durante esta rodada falhou internamente; não foi possível recuperar novamente o texto integral atual de `pg_get_viewdef` para comparação linha a linha nesta etapa.

Assim, o CI comprova o comportamento do SQL candidato sobre a fixture construída, mas **não comprova por si só que cada expressão das seis colunas antigas é byte/semanticamente idêntica à definição remota atualmente implantada**. Antes de merge ou aplicação, recuperar novamente a definição completa e comparar cada expressão, joins, filtros, casts e referências de coluna. Se houver divergência, corrigir a candidata e repetir o CI.

### 7.5 Estado do Gate 10I

Gate 10I permanece aberto. Não declarar aprovação integral até:
1. workflows do head atual terminarem e todos os checks obrigatórios passarem;
2. comparar integralmente a migration com o `pg_get_viewdef` remoto;
3. obter revisão independente;
4. confirmar consumidores externos;
5. revisar rollback e dependência com PR #90.

Nenhuma escrita Supabase, DDL/DML remoto, execução de worker, reprocessamento, Sheets/Drive, merge ou deploy foi realizada.


## 8. Gate 10J — recuperação da definição remota e diagnóstico CI (2026-12-05)

### 8.1 Comparação da definição implantada

A consulta read-only a `pg_get_viewdef('public.patrimonio_fotos_sheets_reconciliation'::regclass, true)` foi concluída com sucesso. A definição remota tem seis colunas e as seis expressões correspondem à candidata: `id AS patrimonio_id` e `numero_patrimonio`; contagem de fotos por patrimônio; contagem de fotos com `storage_path IS NOT NULL`; contagem de outbox com status `pending/processing/failed`; e contagem de outbox com status `failed`. A candidata mantém a ordem e a semântica dessas seis expressões e acrescenta apenas a contagem `dead_letter`. Owner remoto: `postgres`; opção: `security_invoker=true`.

Consulta de privilégios efetivos confirmou SELECT para `service_role` e `postgres`, negado para `anon` e `authenticated`. Nenhuma escrita foi executada.

### 8.2 Falha System Audit

No head `9671c4a094b81e1b9f0a4850bd4ab14e50de50e7`, quatro workflows passaram e System Audit falhou exclusivamente em `Dependency vulnerability audit`. O log identificou nove advisories nos pins `oauthlib 4.0.0`, `pyasn1 0.6.4` e `tornado 6.5.9`. O workflow fazia checkout de `github.event.pull_request.head.sha`, ignorando a base empilhada corrigida da PR #90, e seus gatilhos cobriam apenas base `main`.

Correção aplicada na branch da PR #107, commit `3377406e4efd52b3de48ee3864f42ece81264389`: System Audit passa a disparar para bases `main` e `fix/**` e faz checkout de `github.sha` (merge result do evento PR), para auditar a combinação real da PR com sua base. É necessário aguardar a nova execução e confirmar o resultado; a correção ainda não está validada por CI.

### 8.3 Revisão e estado

A PR #107 continua draft e sem merge. A consulta de reviews e threads retornou vazia. Consumidores externos/BI/SQL manual continuam sem confirmação. O rollback documentado restaura a definição antiga de seis colunas por `CREATE OR REPLACE VIEW`, sem `DROP VIEW` ou alteração de dados.

Nenhuma migration foi aplicada no Supabase remoto; nenhuma escrita, DDL/DML, execução de worker, reprocessamento, operação Sheets/Drive, merge ou deploy ocorreu. O Gate 10J permanece aberto até a nova execução do System Audit, revisão independente, confirmação de consumidores externos e revisão final da cadeia PR #90 → PR #107.


## 9. Gate 10J — fechamento da validação automatizada (atualização 2026-12-05)

Esta seção supersede os estados provisórios descritos nas seções 7.4, 7.5 e 8.2 quanto à recuperação de `pg_get_viewdef` e à execução dos workflows.

- A definição remota completa foi recuperada por consulta read-only; as seis expressões antigas foram comparadas e confirmadas em mesma ordem e semântica com a migration candidata.
- No head `0ae9bfb06a0a4553d8862a974426800922c33950`, os cinco workflows terminaram com conclusão `success`: Inventário GTI SESA - Security (run 47531664711), Testes Python (47531664718), System Audit (47531664743), Photo Reconciliation Migration (47531664794) e Inventário GTI SESA - CI (47531664654).
- A alteração de System Audit que audita o merge result foi validada pelo run 47531664743 em sucesso.
- PR #90 continua aberta e draft, head `0842177e4b62357eacf6555bc20310da0f50982b`, com os cinco workflows consultados em sucesso; não há review humano registrado. PR #107 também continua draft e sem reviews ou threads.
- A inspeção do diff da PR #107 encontrou seis arquivos: workflow de migration, workflow System Audit, documento Gate 10H, migration SQL e duas fixtures SQL. Nenhuma alteração de aplicação/workers foi incluída.

**Resultado:** validação automatizada e paridade SQL do Gate 10J concluídas. O gate de preparação para merge/aplicação permanece bloqueado por revisão independente, confirmação de consumidores externos e resolução ordenada da dependência PR #90 → PR #107. Não mesclar PR #107 isoladamente. Nenhuma operação de escrita no Supabase ou deploy foi executada.


## 10. Gate 10K — CI no head atual e revisão técnica do diff (2026-12-05)

A consulta à PR #107 confirmou o head `bcf2d07d8e706bed6af725f0a3c19fdd4fad6cb5`. Os cinco workflows associados a esse SHA concluíram `success`: Testes Python (run 990), GTI SESA - Photo Reconciliation Migration (run 11), Inventário GTI SESA - Security (run 602), Inventário GTI SESA - CI (run 646) e System Audit (run 1141).

A inspeção do diff completo confirmou seis arquivos alterados: migration, fixtures SQL de setup/verificação, workflow PostgreSQL, workflow System Audit e este documento. A migration usa `CREATE OR REPLACE VIEW`, mantém as seis expressões anteriores e acrescenta `eventos_dead_letter` no final; não altera tabelas, filas, workers, triggers ou policies. A fixture verifica nomes/tipos/ordem, contagens, owner, `security_invoker`, privilégios efetivos relevantes e reaplicação da migration. A revisão feita nesta etapa é uma inspeção técnica interna do diff, não uma aprovação independente/humana.

Estado das PRs: #107 aberta, draft, mergeable, sem reviews ou threads; #90 aberta, draft, sem merge, e continua sendo a base/dependência de #107. Não mesclar #107 isoladamente. Consumidores externos, BI, SQL manual e sistemas não versionados ainda não foram confirmados.

**Resultado Gate 10K:** validação automatizada no head atual concluída; inspeção interna do diff sem bloqueio técnico identificado nesta rodada. Permanecem bloqueios para merge/aplicação: revisão independente, confirmação de consumidores externos e integração ordenada da PR #90 antes da #107. Nenhuma migration foi aplicada no Supabase remoto; nenhum DDL/DML, worker, reprocessamento, Sheets/Drive, merge ou deploy foi executado.


## Gate 10N — limite estrutural do rollback no PostgreSQL

A definição legada de seis colunas foi preservada em `docs/architecture/GATE10M_ROLLBACK_VIEW_DEFINITION_20261205.sql`, mas há uma limitação importante: PostgreSQL não permite remover uma coluna existente de uma view por `CREATE OR REPLACE VIEW`. Como a migration acrescenta `eventos_dead_letter` ao final, reaplicar a definição de seis colunas com `CREATE OR REPLACE VIEW` não é um rollback válido; a operação deve ser rejeitada com erro de definição de tabela/view.

Foi acrescentado o teste isolado `tests/sql/gate10n_view_column_rollback_constraint.sql`, executado no workflow PostgreSQL 16 após a migration. O teste espera que a tentativa de reduzir a view seja rejeitada e confirma que a view permanece com sete colunas. O teste não executa `DROP VIEW`, não usa `CASCADE` e não altera o Supabase remoto.

**Implicação operacional:** esta migration não possui rollback simples por substituição da view. Qualquer reversão que remova a sétima coluna exigirá um plano explícito de reconstrução que considere dependências, identidade do objeto, owner, ACL, opções de segurança e consumidores. Não executar `DROP VIEW`/recriação ou `CASCADE` sem inventário de dependências e aprovação específica. Alternativamente, considerar a migration forward-only e corrigir/adicionar uma view de compatibilidade, caso o contrato externo exija seis colunas.

**Estado:** teste adicionado ao CI, execução ainda não confirmada no head atual. A aprovação de rollback permanece bloqueada até que uma estratégia de reversão segura seja desenhada e testada. A preservação do SQL legado é evidência de referência, não garantia de reversibilidade.


## 8. Gate 10O/10P — validação final e revisão da estratégia de compatibilidade (2026-12-05)

### Gate 10O — CI do head com a proposta documental

No head `c44fbd52d1718b7f4e8d250c3b224a969d4f36f1`, os cinco workflows concluíram `success`: CI (run 652), Photo Reconciliation Migration (run 18), Testes Python (run 1002), System Audit (run 1153) e Security (run 614). O job PostgreSQL executou também o teste Gate 10N; o CI geral concluiu auditoria de dependências, análise estática e verificação de vazamento de secrets.

### Gate 10P — correção explícita da orientação de rollback

A seção 5 acima preserva o procedimento originalmente proposto, mas sua orientação de restaurar a view de seis colunas por `CREATE OR REPLACE VIEW` não é executável depois que a sétima coluna foi anexada. O Gate 10N provou a restrição PostgreSQL (`invalid_table_definition`).

Portanto, a seção 5 deve ser lida como registro histórico da proposta inicial, **não como procedimento aprovado ou executável de rollback**. Não tentar reduzir a view existente com `CREATE OR REPLACE VIEW`; não usar `DROP VIEW` ou `CASCADE` para contornar a restrição.

A proposta atual é avaliar uma view versionada nova e manter intacta a view original de seis colunas. Ver `docs/architecture/GATE10P_COMPATIBILITY_VIEW_STRATEGY.md`. Essa abordagem não foi implementada nem aprovada; requer revisão independente/DBA, inventário de consumidores externos/BI/SQL manual e testes próprios de criação, privilégios, segurança e remoção com `RESTRICT`.

**Estado:** CI da candidata atual aprovado em fixture isolada. A migration que altera a view existente não está aprovada para produção. PR #107 permanece draft. Nenhuma DDL/DML remota, migration, escrita Supabase, worker, sincronização, merge ou deploy foi executado.
