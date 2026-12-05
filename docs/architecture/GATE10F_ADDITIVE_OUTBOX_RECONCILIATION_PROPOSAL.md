# GTI SESA — Gate 10F: proposta de evolução aditiva da reconciliação Outbox

- **Data:** 2026-12-05
- **Estado:** proposta técnica preliminar; não é migration executável nem autorização de alteração de banco.
- **Branch documental:** `docs/gti-outbox-sql-origin-reconciliation-gate10b-20261122`
- **PR:** #99 (draft; sem merge).
- **Escopo:** reconciliação da Outbox de fotos Google Sheets e visibilidade dos eventos terminais `dead_letter`.

## 1. Objetivo e decisão de escopo

O Gate 10F transforma o achado de reconciliação em uma proposta controlada. O problema registrado é que a view `public.patrimonio_fotos_sheets_reconciliation` não contabiliza `dead_letter` em suas métricas atuais: `eventos_pendentes` considera `pending/processing/failed`, enquanto `eventos_falhos` considera `failed`. Com isso, eventos terminais podem ficar fora dos dois indicadores.

**Proposta preliminar:** corrigir exclusivamente a observabilidade da reconciliação de fotos Sheets, sem alterar a máquina de estados da fila, os workers, o claim, os retries, os triggers ou os contratos de escrita.

A proposta não recupera, substitui ou declara equivalentes os cinco SQLs históricos pendentes no Gate 10B. A recuperação dos originais permanece uma linha de trabalho independente.

## 2. Evidências e limites da inspeção

1. A documentação SIGS/Gate 10B registra quatro outboxes existentes, funções de claim/finalização, triggers, políticas RLS e grants. Esses objetos devem ser preservados e reutilizados.
2. O inventário da branch `main` consultado em 2026-12-05 contém migrations para a outbox de patrimônio Sheets e hardening de acesso; a árvore `main` examinada não contém a migration/definição completa da view de reconciliação de fotos. Portanto, não é fonte suficiente para reconstruir a definição implantada.
3. O estado de catálogo previamente registrado no SIGS informa que a view de fotos usa `security_invoker=true`, com leitura operacional restrita a `service_role`; `anon` e `authenticated` não devem receber acesso.
4. A inspeção do código atual de `workers/local_drive_mirror_worker.py` confirma que essa fila local tem estados e fluxo próprios, incluindo `drive_delete_pending` e `completed`. Ela não é alvo desta proposta.
5. A busca de código no índice GitHub por `patrimonio_fotos_sheets_reconciliation` e `reconcile_patrimonio_fotos_sheets_outbox` não encontrou definição versionada pesquisável. Ausência no índice não prova ausência em todos os refs ou backups.

**Pré-condição parcialmente atendida em 2026-12-05:** a definição exata da view implantada e suas opções/grants foram recuperados por consulta somente leitura ao catálogo. A auditoria integral dos consumidores ainda está pendente. Não gerar SQL executável até fechar os demais pré-requisitos.

## 3. Contrato semântico proposto

A view deve distinguir backlog recuperável de falha terminal:

- `eventos_pendentes`: manter a semântica vigente documentada para estados `pending`, `processing` e `failed`; `dead_letter` não deve ser contado como trabalho automaticamente elegível.
- `eventos_falhos`: a semântica atual documentada considera `failed`. A proposta é **não alterar silenciosamente** essa métrica até verificar consumidores e painéis.
- Métrica terminal de `dead_letter`: avaliar uma coluna explícita e separada, por exemplo `eventos_dead_letter`, para expor eventos que exigem intervenção. A inclusão só será aprovada após verificar compatibilidade de consumidores, ordem/tipos das colunas e uso de `SELECT *`.
- Se a compatibilidade impedir a adição de coluna, apresentar alternativa de view auxiliar de diagnóstico com grants restritos, sem mudar a view existente.

Não reclassificar `dead_letter` como `pending`, não reabrir eventos automaticamente e não alterar contadores/tentativas.

## 4. Escopo permitido para uma futura migration

Após as pré-condições e aprovação da especificação:

1. Alteração aditiva e estreita da camada de leitura/diagnóstico da view de reconciliação.
2. Preservação de nome, colunas, ordem e tipos existentes; qualquer coluna adicional deve ser anexada ao final e ter consumidores auditados.
3. Preservação explícita de `security_invoker=true`.
4. Preservação de ownership, grants e ausência de acesso para `PUBLIC`, `anon` e `authenticated`; validar permissões de leitura das tabelas base para o papel operacional.
5. Nenhuma alteração em tabelas, enums/check constraints, status, triggers, RLS de filas, funções SECURITY DEFINER, leases, workers ou integrações externas.
6. Não usar `DROP VIEW`, não recriar objetos por suposição e não alterar migrations históricas.

## 5. Pré-flight obrigatório

Antes de produzir SQL executável, registrar evidência para cada item:

- definição exata atual da view e seus metadados (`pg_get_viewdef`, opções, owner e grants);
- colunas, tipos, ordem e dependências da view;
- políticas RLS e grants das tabelas base;
- versão PostgreSQL/Supabase suportando `security_invoker`;
- consumidores no repositório que consultam a view, inclusive acesso por posição, serialização e `SELECT *`;
- volumes atuais por status e casos conhecidos de `dead_letter`, sem expor dados pessoais;
- correspondência entre migrations versionadas e histórico de migrations remoto;
- ausência de alteração concorrente da definição entre pre-flight e validação.

Se a definição implantada divergir do contrato descrito no SIGS, interromper e atualizar a proposta; não adaptar SQL no escuro.

## 6. Plano de testes em PostgreSQL descartável

A futura PR de implementação deverá testar, em banco efêmero isolado e sem DSN remoto:

1. Fixture com um registro em cada estado relevante: `pending`, `processing`, `failed`, `synced` e `dead_letter`.
2. Contagens da reconciliação para cada estado, incluindo ausência de dupla contagem e distinção entre backlog e falha terminal.
3. View com `security_invoker=true` após substituição, verificando opção no catálogo.
4. Grants: papel operacional autorizado consegue consultar; `anon` e `authenticated` não obtêm acesso à view nem às tabelas base.
5. Preservação de ownership e grants após `CREATE OR REPLACE VIEW` ou alternativa escolhida.
6. Compatibilidade dos consumidores e do formato de resposta anterior.
7. Idempotência da aplicação em ambiente efêmero e ausência de efeitos sobre tabelas/filas.
8. Testes de regressão para a reconciliação existente.

A guarda de testes PostgreSQL descartáveis registrada no SIGS deve ser reutilizada; não criar um segundo harness sem necessidade.

## 7. Rollback e operação

- O rollback deve restaurar a definição anterior da view a partir de uma cópia versionada e validada obtida no pre-flight.
- Não apagar eventos, não atualizar status, não reiniciar workers e não executar sincronização durante rollback.
- Se uma coluna adicional for consumida por clientes, coordenar primeiro o rollback dos consumidores; não presumir reversão isolada.
- Nenhum rollout remoto está incluído nesta proposta. Aplicação no Supabase exige autorização operacional específica, janela, backup/registro da definição anterior e plano de verificação.

## 8. Riscos e bloqueios

| Item | Estado |
|---|---|
| Definição exata implantada da view recuperada nesta etapa | Pendente |
| Consumidores/contrato da view auditados integralmente | Pendente |
| Compatibilidade de coluna adicional aprovada | Pendente |
| Cinco SQLs históricos recuperados | Não |
| Migration executável criada | Não |
| PostgreSQL descartável executado para esta proposta | Não |
| Supabase remoto alterado | Não |
| Workers, Sheets ou Drive executados | Não |

**Gate 10F não autoriza migration, DDL/DML, escrita Supabase, ativação de worker, sincronização, merge ou deploy.**

## 9. Critério de saída do Gate 10F

O Gate 10F só pode ser considerado concluído quando a definição implantada e seus consumidores estiverem documentados, a semântica de `dead_letter` estiver aprovada e os testes de segurança/compatibilidade estiverem especificados. Até lá, este arquivo permanece proposta documental preliminar.

## 10. Próximo passo seguro

Recuperar, por canal autorizado e somente leitura, a definição exata da view implantada e inventariar todos os consumidores. Depois, submeter a semântica e o contrato de compatibilidade para revisão antes de criar uma migration aditiva em PR isolada.


## 11. Evidência adicional do catálogo remoto — leitura somente (2026-12-05)

A conexão foi usada exclusivamente para consultas `SELECT` ao catálogo e à contagem agregada por status. Nenhum DDL/DML foi executado.

### 11.1 Definição exata observada

A view `public.patrimonio_fotos_sheets_reconciliation` existe, pertence a `postgres` e possui `reloptions = {security_invoker=true}`.

Colunas, ordem e tipos observados:

| Ordem | Coluna | Tipo |
|---:|---|---|
| 1 | `patrimonio_id` | bigint |
| 2 | `numero_patrimonio` | character varying |
| 3 | `fotos_postgres` | integer |
| 4 | `fotos_com_fonte` | integer |
| 5 | `eventos_pendentes` | integer |
| 6 | `eventos_falhos` | integer |

A definição atual conta em `eventos_pendentes` os estados `pending`, `processing` e `failed`; `eventos_falhos` conta apenas `failed`. Nenhuma das expressões inclui `dead_letter`.

### 11.2 Privilégios e RLS observados

As relações `public.patrimonios`, `public.patrimonio_fotos` e `public.patrimonio_fotos_sheets_outbox` estão com RLS habilitado. A consulta de privilégios confirmou:

- `service_role`: SELECT permitido nas três tabelas-base e na view.
- `anon`: SELECT negado nas três tabelas-base e na view.
- `authenticated`: SELECT negado nas três tabelas-base e na view.

A view mantém `security_invoker=true`; qualquer evolução deve preservar essa opção e o conjunto de grants observado. A consulta não alterou policies, ownership ou permissões.

### 11.3 Contagem operacional agregada observada

A fila `public.patrimonio_fotos_sheets_outbox` retornou somente:

- `synced`: 54 eventos.
- `dead_letter`: 2 eventos.

Não foram retornados outros estados nessa consulta. A contagem é um retrato do instante da leitura, não uma garantia de estado futuro.

### 11.4 Ajuste da proposta

A evidência sustenta a opção técnica mais estreita: manter as seis colunas existentes, seus nomes, ordem, tipos e semântica; avaliar a inclusão de `eventos_dead_letter integer` como sétima coluna, anexada ao final, com contagem exclusiva de `dead_letter`. Não somar `dead_letter` em `eventos_pendentes` e não alterar `eventos_falhos`.

A inclusão da sétima coluna continua condicionada à auditoria de consumidores e à validação de compatibilidade. Se algum consumidor depender de aridade fixa/posição ou falhar com coluna extra, preferir uma view auxiliar restrita, sem alterar o contrato atual.

### 11.5 Consumidores e pendências

A busca de código GitHub por `eventos_pendentes`, `eventos_falhos` e `patrimonio_fotos_sheets_outbox` não retornou arquivos indexados; os arquivos `app.py` e `sistema_inventario.py` da branch `main` também não contêm referências literais à view ou a essas colunas. Isso não prova que não existam consumidores externos, consultas operacionais, dashboards ou código em branches não indexadas. A auditoria de consumidores permanece pendente.

**Estado atualizado:** definição e permissões da view recuperadas; compatibilidade dos consumidores ainda não aprovada. Nenhuma migration foi criada/aplicada; nenhuma escrita no Supabase foi feita.


## 12. Gate 10G — auditoria de compatibilidade dos consumidores (2026-12-05)

### 12.1 Consumidor interno identificado

A árvore Git completa da branch `main` foi enumerada (118 arquivos no total; 118 blobs retornados, sem truncamento). A busca de código pelo nome da view e pelas colunas retornou zero resultados no índice GitHub; a inspeção direta dos arquivos de aplicação identificou um consumidor explícito:

- `painel_integracao.py::_reconciliacao()` consulta as colunas `patrimonio_id, numero_patrimonio, fotos_postgres, eventos_pendentes, eventos_falhos` por nomes explícitos.
- O painel consome os cinco valores por posições `r[0]` a `r[4]` e não usa `SELECT *` para esta view.
- Portanto, acrescentar uma sétima coluna **ao final** não altera a aridade nem a posição das cinco colunas retornadas por essa consulta específica.
- O painel filtra `eventos_pendentes > 0`; um patrimônio cujo único evento seja `dead_letter` não aparecerá nessa tabela de reconciliação. Isso é coerente com não classificar falha terminal como backlog elegível.
- O painel consulta separadamente `patrimonio_fotos_sheets_outbox` para estados `failed` e `dead_letter`, e oferece reprocessamento manual explícito desses eventos, alterando-os para `pending`. Essa ação operacional preexistente não é acionada pela view e não foi executada nesta auditoria.

### 12.2 Outras referências encontradas e distinções

- `painel_integracao.py::_health()` usa `SELECT *` na view distinta `patrimonio_fotos_sheets_outbox_health`. Ela não é a view alvo do Gate 10F; seus índices/contrato não devem ser confundidos com a reconciliação de fotos.
- `sheets_outbox_worker.py` consulta a fila diretamente e chama `reconcile_patrimonio_fotos_sheets_outbox`; não consulta a view de reconciliação.
- `sincronizador_google_sheets.py` e `inventario_sheets_outbox_worker.py` operam diretamente nas tabelas Outbox; não foram encontrados usos da view alvo nesses arquivos.
- Os arquivos `app.py` e `sistema_inventario.py` não contêm referências à view alvo.
- As workflows de sincronização executam workers, mas não consultam diretamente a view alvo.
- A consulta ao catálogo remoto de dependências retornou zero views dependentes e zero funções públicas com referência textual à view. Isso não abrange consumidores externos, SQL manual, BI, notebooks, serviços não registrados no catálogo nem branches fora da inspeção.

### 12.3 Conclusão de compatibilidade

**Compatibilidade interna do consumidor versionado identificado: favorável para uma coluna anexada ao final**, pois a consulta seleciona explicitamente cinco colunas existentes e usa somente esses cinco valores.

A conclusão é parcial, não uma garantia global. A ausência de dependências catalogadas e a busca no repositório não excluem consumidores externos ou não versionados. Antes de alterar o contrato da view em produção, ainda é necessário obter confirmação do responsável operacional de que não há integrações externas que dependam de exatamente seis colunas, de `SELECT *` ou de serialização posicional.

### 12.4 Recomendação ajustada

A proposta de uma sétima coluna `eventos_dead_letter integer` permanece tecnicamente viável no consumidor interno identificado, desde que seja anexada após as seis colunas existentes e não altere tipos, nomes, ordem ou semântica das colunas atuais.

Não é necessário modificar `painel_integracao.py` para manter compatibilidade. Se o objetivo for exibir a nova métrica no painel, isso deve ser tratado como mudança separada e explícita de interface, com teste dedicado; a consulta atual não seleciona nem apresenta a sétima coluna.

### 12.5 Testes exigidos antes da migration

- Teste de contrato que verifica as seis colunas antigas preservadas em nome, ordem e tipo.
- Teste de consulta do painel mantendo exatamente os cinco campos selecionados e seus índices.
- Teste da métrica terminal com fixture de `dead_letter`, sem somá-la a `eventos_pendentes` ou `eventos_falhos`.
- Teste de permissões e `security_invoker=true`, conforme Gate 10F.
- Revisão de consumidor externo e validação de que não há dependência de aridade fixa.

### 12.6 Estado

- Consumidor interno identificado e inspecionado: `painel_integracao.py`.
- Compatibilidade com coluna adicional ao final para esse consumidor: favorável.
- Dependências de views/funções no catálogo remoto: nenhuma encontrada.
- Consumidores externos/não versionados: não verificados; confirmação ainda pendente.
- Migration executável: não criada.
- Testes de PostgreSQL para a futura alteração: não executados.
- Supabase: somente consultas SELECT; sem escrita/DDL/DML.
- Nenhum worker, reprocessamento, Sheets, Drive, merge ou deploy executado.
