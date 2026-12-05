# GTI SESA — Gate 10R: protótipo isolado da view versionada

Data: 2026-12-05  
Status: protótipo SQL e teste automatizado adicionados à PR draft; execução CI pendente na última consulta. Não é migration de produção.

## 1. Objetivo

Validar a direção Gate 10Q sem alterar a view remota nem criar migration executável. O protótipo cria objetos apenas no schema isolado `gate10r` do PostgreSQL efêmero do GitHub Actions.

## 2. Artefato de teste

Arquivo: `tests/sql/gate10r_versioned_view_contract.sql`.

O script:
- cria tabelas sintéticas e uma view legada de seis colunas no schema `gate10r`;
- habilita RLS e políticas de negação para `anon`/`authenticated`;
- concede ao `service_role` somente os privilégios necessários à leitura;
- captura definição, owner, opções e ACL da view legada;
- cria `gate10r.reconciliation_v2` com `security_invoker=true`, reutilizando as seis métricas legadas e acrescentando a contagem `dead_letter`;
- limita o acesso da nova view a SELECT para `service_role`, sem grants a PUBLIC, anon ou authenticated;
- repete `CREATE OR REPLACE VIEW` para verificar idempotência;
- verifica ordem/tipos, owner, segurança, privilégios mínimos, dependências, resultado funcional e imutabilidade da view legada;
- executa a consulta como `service_role`;
- comprova que `DROP VIEW ... RESTRICT` falha quando existe uma view dependente e funciona depois que a dependência é removida, sem remover a view legada.

## 3. Workflow

O workflow `.github/workflows/gti-photo-reconciliation-migration.yml` foi atualizado para PostgreSQL 17, alinhado à versão major do projeto remoto, e inclui a execução do teste Gate 10R.

O workflow ainda mantém os testes da migration candidata antiga da PR #107. Essa migration continua não aprovada e não deve ser aplicada no Supabase. O teste Gate 10R é um protótipo separado em schema isolado; não cria arquivo de migration nem executa DDL remoto.

## 4. Limitações e critérios de aprovação

- O teste é sintético; não prova ausência de consumidores externos.
- O uso de uma view legada como fonte cria dependência PostgreSQL explícita; a remoção da v2 deve respeitar essa dependência.
- `DROP VIEW ... RESTRICT` só detecta dependências do catálogo, não chamadas externas, dashboards, BI ou SQL manual.
- A escolha final de ACL/owner exige revisão independente/DBA.
- O script precisa passar no PostgreSQL 17 do CI antes de ser considerado validado.
- A migration de produção só deve ser criada após a aprovação do desenho e a geração pelo fluxo oficial do Supabase CLI, conforme governança do projeto.

## 5. Estado operacional

Nenhuma alteração foi executada no Supabase remoto. Nenhuma migration foi criada/aplicada, nenhum DDL/DML remoto, worker, reprocessamento, sincronização Sheets/Drive, merge ou deploy ocorreu.

Próximo gate: revisar o resultado do workflow PostgreSQL 17, corrigir eventuais falhas e então preparar uma migration versionada somente após aprovação independente do desenho.
