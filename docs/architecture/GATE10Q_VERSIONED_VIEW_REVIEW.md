# GTI SESA — Gate 10Q: revisão da estratégia de view versionada

Data: 2026-12-05  
Branch de registro: `fix/gti-photo-reconciliation-dead-letter-20261205`  
Status: revisão técnica interna read-only concluída; proposta v2 recomendada para prototipação isolada, ainda sem aprovação independente/DBA e sem autorização de DDL remoto.

## 1. Escopo e método

Revisão da proposta Gate 10P para preservar o contrato da view legada de seis colunas e disponibilizar a métrica `eventos_dead_letter` por uma nova view versionada. Foram consultados:
- arquivos versionados da PR #107 e consumidor interno `painel_integracao.py::_reconciliacao()`;
- catálogo PostgreSQL/Supabase por consultas exclusivamente SELECT;
- histórico de migrations remoto;
- documentação atual do Supabase sobre views, `security_invoker`, RLS e permissões.

Projeto Supabase `gti-inventario`, PostgreSQL 17.6.1, estado `ACTIVE_HEALTHY`.

## 2. Estado remoto observado — somente leitura

A view `public.patrimonio_fotos_sheets_reconciliation`:
- existe com seis colunas na ordem original: `patrimonio_id bigint`, `numero_patrimonio character varying(150)`, `fotos_postgres integer`, `fotos_com_fonte integer`, `eventos_pendentes integer`, `eventos_falhos integer`;
- owner `postgres`;
- opção `security_invoker=true`;
- definição remota recuperada e coerente com a semântica documentada: pending/processing/failed em `eventos_pendentes`, apenas failed em `eventos_falhos`;
- ACL bruta observada: `{postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres}`. Não há entrada de PUBLIC, anon ou authenticated nessa ACL.

Privilégios efetivos consultados:
- SELECT na view: permitido para `service_role` e `postgres`; negado para `anon` e `authenticated`;
- SELECT nas três tabelas-base (`patrimonios`, `patrimonio_fotos`, `patrimonio_fotos_sheets_outbox`): permitido para `service_role`;
- RLS habilitado nas três tabelas-base; política observada nega explicitamente anon/authenticated (`USING false`, `WITH CHECK false`).

O catálogo não retornou dependentes PostgreSQL diretos da view na consulta `pg_depend`. Isso não detecta clientes HTTP/Data API, dashboards, BI, SQL manual, relatórios externos ou consumidores fora do banco. A view v2 ainda não existe.

O histórico remoto de migrations consultado não contém a migration candidata `20261205120000_add_dead_letter_metric_to_photo_reconciliation`; portanto, a candidata da PR #107 não consta como aplicada no projeto remoto.

## 3. Consumidor interno versionado

`painel_integracao.py::_reconciliacao()` consulta explicitamente as cinco colunas necessárias da view antiga e filtra `eventos_pendentes > 0`. Não usa `SELECT *` nesse consumidor.

Consequências:
- manter a view antiga intacta preserva o contrato atual do painel;
- a consulta atual não mostra patrimônios que tenham exclusivamente eventos `dead_letter`, pois esses eventos não entram em `eventos_pendentes`;
- uma futura exibição de dead-letter exigirá mudança separada e explícita no painel para consultar a view v2 ou a tabela de outbox; não alterar o consumidor automaticamente nesta etapa.

## 4. Avaliação técnica da view versionada

A estratégia v2 é preferível à alteração da view atual porque:
1. evita incompatibilidade de aridade para consumidores que esperam seis colunas;
2. evita o rollback estruturalmente inválido de tentar remover uma coluna com `CREATE OR REPLACE VIEW`;
3. permite que a nova interface seja removida com `DROP VIEW ... RESTRICT` apenas se não houver dependências de banco;
4. deixa a migração de consumidores explícita e gradual.

Requisitos para prototipação:
- criar apenas `public.patrimonio_fotos_sheets_reconciliation_v2`, sem alterar a view antiga;
- preservar as seis colunas antigas na mesma ordem, tipos e semântica, e acrescentar `eventos_dead_letter integer`;
- preferir reutilizar a view legada como fonte das seis métricas e acrescentar uma agregação de dead-letter, se os testes confirmarem que isso mantém a semântica e os privilégios; documentar a dependência entre views;
- definir `security_invoker=true` explicitamente;
- owner `postgres`, conforme decisão de governança;
- aplicar privilégio mínimo: avaliar `GRANT SELECT` somente a `service_role`; não copiar cegamente o ACL amplo `arwdDxtm` da view antiga;
- não conceder SELECT a PUBLIC, anon ou authenticated;
- confirmar que `service_role` tem SELECT sobre cada relação subjacente usada pela v2;
- testar RLS, privilégios efetivos, ordem/tipos, paridade das seis métricas antigas, contagem exclusiva de dead-letter, ausência de dupla contagem e idempotência;
- provar que a view antiga permanece inalterada em definição, owner, reloptions e ACL;
- testar remoção da v2 em fixture descartável com `DROP VIEW ... RESTRICT`, primeiro sem dependentes e depois com dependente sintético, demonstrando que a remoção é bloqueada quando há dependência;
- considerar também consumidores externos: `RESTRICT` não detecta chamadas HTTP, BI, scripts ou SQL manual.

A view v2 não deve receber grants amplos só para facilitar o Data API. A documentação atual do Supabase esclarece que views `security_invoker` usam privilégios do chamador e exigem os privilégios necessários nas relações subjacentes; RLS das tabelas-base continua relevante.

## 5. Bloqueios e limites

- Não há inventário confirmado de consumidores externos, BI, SQL manual ou serviços não versionados.
- Não há revisão independente/DBA registrada.
- O catálogo não identifica consumidores externos; ausência de dependentes em `pg_depend` não equivale a ausência de consumidores.
- A proposta Gate 10P ainda não é migration executável.
- A migration atual da PR #107, que altera a view existente, deve permanecer não aprovada e não ser aplicada.

## 6. Decisão do Gate 10Q

**Resultado:** estratégia de view versionada v2 aprovada apenas como direção para prototipação isolada; não aprovada para produção. Próximo gate recomendado: Gate 10R — criar fixture PostgreSQL 17 para a view v2 e seus testes de contrato, segurança, paridade, idempotência e remoção com RESTRICT. O trabalho deve ocorrer em branch/PR isolada e não tocar o Supabase remoto.

Nenhuma escrita Supabase, DDL/DML remoto, alteração de tabela/view/policy/grant, worker, reprocessamento, operação Sheets/Drive, merge ou deploy foi executado neste gate.
