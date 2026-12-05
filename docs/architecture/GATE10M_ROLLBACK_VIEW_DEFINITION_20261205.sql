-- GTI SESA — Gate 10M rollback artifact
-- Captured read-only from pg_get_viewdef(
--   'public.patrimonio_fotos_sheets_reconciliation'::regclass, true
-- ) on 2026-12-05.
--
-- IMPORTANT:
-- - This is a preservation artifact, NOT a migration and NOT an instruction
--   to execute automatically.
-- - Execute only after explicit operational approval and after confirming
--   that no consumer depends on the added eventos_dead_letter column.
-- - CREATE OR REPLACE VIEW is intentional. Do not DROP the view.
-- - The captured view owner was postgres.
-- - Captured reloptions: {security_invoker=true}.
-- - Captured raw relacl:
--     postgres=arwdDxtm/postgres
--     service_role=arwdDxtm/postgres
-- - The original six-column definition is preserved below as returned by
--   pg_get_viewdef(..., true). No table data, queue status, or worker state
--   is modified by this DDL.
--
-- Restore only the legacy six-column contract:

CREATE OR REPLACE VIEW public.patrimonio_fotos_sheets_reconciliation
WITH (security_invoker = true)
AS
 SELECT id AS patrimonio_id,
    numero_patrimonio,
    COALESCE(( SELECT count(*) AS count
           FROM patrimonio_fotos pf
          WHERE pf.patrimonio_id = p.id), 0::bigint)::integer AS fotos_postgres,
    COALESCE(( SELECT count(*) AS count
           FROM patrimonio_fotos pf
          WHERE pf.patrimonio_id = p.id AND pf.storage_path IS NOT NULL), 0::bigint)::integer AS fotos_com_fonte,
    COALESCE(( SELECT count(*) AS count
           FROM patrimonio_fotos_sheets_outbox o
          WHERE o.patrimonio_id = p.id AND (o.status = ANY (ARRAY['pending'::text, 'processing'::text, 'failed'::text]))), 0::bigint)::integer AS eventos_pendentes,
    COALESCE(( SELECT count(*) AS count
           FROM patrimonio_fotos_sheets_outbox o
          WHERE o.patrimonio_id = p.id AND o.status = 'failed'::text), 0::bigint)::integer AS eventos_falhos
   FROM patrimonios p;
