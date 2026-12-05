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
