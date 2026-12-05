# Gate 10P — Estratégia de compatibilidade para métrica dead_letter

Data: 2026-12-05  
Status: proposta arquitetural; não é migration executável.

## Contexto

A migration candidata da PR #107 acrescenta `eventos_dead_letter` como sétima coluna à view existente `public.patrimonio_fotos_sheets_reconciliation`.

O teste Gate 10N confirmou em PostgreSQL 16 que `CREATE OR REPLACE VIEW` não remove uma coluna já existente. Portanto, a definição legada de seis colunas não pode ser restaurada por simples substituição. Remover a sétima coluna exigiria reconstrução do objeto, com risco para dependências, identidade, owner, ACL e opções de segurança.

## Alternativa preferencial para preservar compatibilidade

Em vez de alterar a view existente, avaliar uma view nova e versionada, por exemplo:

`public.patrimonio_fotos_sheets_reconciliation_v2`

A view original permaneceria com as seis colunas e sem alteração de contrato. A nova view forneceria as mesmas seis colunas, na mesma ordem e com a mesma semântica, acrescentando `eventos_dead_letter integer` ao final.

### Requisitos para uma futura migration

1. Recuperar novamente a definição implantada da view original e comparar as seis expressões.
2. Criar a nova view sem `DROP`, `CASCADE` ou alteração da view original.
3. Configurar explicitamente `security_invoker=true`.
4. Definir owner e ACL conforme política validada do objeto original, sem conceder acesso a `anon` ou `authenticated`.
5. Validar tipo, ordem e semântica de todas as sete colunas em PostgreSQL descartável.
6. Verificar que a view original permanece idêntica em definição, owner, opções e ACL.
7. Testar que o papel `service_role` consegue consultar a nova view e que `anon`/`authenticated` não conseguem.
8. Confirmar que os consumidores internos que necessitam da nova métrica migram explicitamente para a view versionada. Não substituir automaticamente consumidores externos.
9. Para eventual reversão, remover somente a view nova com `DROP VIEW ... RESTRICT`, após confirmar que não há dependências; nunca usar `CASCADE`. Se houver dependências, interromper e reavaliar.
10. Documentar que a remoção da view nova não altera tabelas, outbox, status de eventos ou workers.

## Benefícios e limites

- Preserva o contrato de seis colunas para consumidores existentes.
- Evita exigir remoção de coluna de uma view já implantada.
- Permite rollback mais simples da nova interface, desde que não existam dependências.
- Não resolve automaticamente consumidores externos desconhecidos; eles ainda precisam ser inventariados.
- Não autoriza aplicar migration nem migrar painel ou integrações.

## Decisão e próximos critérios

Esta é uma recomendação para revisão, não uma decisão de implementação. Antes de substituir a migration candidata:
- revisar a proposta com responsável técnico/DBA;
- confirmar consumidores externos, BI e SQL manual;
- testar a criação e eventual remoção da view v2 em PostgreSQL descartável;
- conferir grants, owner, RLS/security-invoker e dependências;
- decidir se a PR #107 deve ser adaptada para criar a view versionada.

Até essa aprovação, manter a PR #107 draft e não aplicar DDL no Supabase remoto. A migration atual deve ser tratada como não aprovada para produção.
