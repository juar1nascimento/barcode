-- GTI-SESA: expose terminal photo Sheets outbox events without changing
-- the meaning or order of the six existing reconciliation columns.
--
-- CREATE OR REPLACE VIEW appends the new column at the end. It preserves
-- ownership and existing grants; security_invoker remains explicit.
CREATE OR REPLACE VIEW public.patrimonio_fotos_sheets_reconciliation
WITH (security_invoker = true)
AS
SELECT
    p.id AS patrimonio_id,
    p.numero_patrimonio,
    COALESCE((
        SELECT count(*)
        FROM public.patrimonio_fotos pf
        WHERE pf.patrimonio_id = p.id
    ), 0::bigint)::integer AS fotos_postgres,
    COALESCE((
        SELECT count(*)
        FROM public.patrimonio_fotos pf
        WHERE pf.patrimonio_id = p.id
          AND pf.storage_path IS NOT NULL
    ), 0::bigint)::integer AS fotos_com_fonte,
    COALESCE((
        SELECT count(*)
        FROM public.patrimonio_fotos_sheets_outbox o
        WHERE o.patrimonio_id = p.id
          AND o.status = ANY (ARRAY['pending'::text, 'processing'::text, 'failed'::text])
    ), 0::bigint)::integer AS eventos_pendentes,
    COALESCE((
        SELECT count(*)
        FROM public.patrimonio_fotos_sheets_outbox o
        WHERE o.patrimonio_id = p.id
          AND o.status = 'failed'::text
    ), 0::bigint)::integer AS eventos_falhos,
    COALESCE((
        SELECT count(*)
        FROM public.patrimonio_fotos_sheets_outbox o
        WHERE o.patrimonio_id = p.id
          AND o.status = 'dead_letter'::text
    ), 0::bigint)::integer AS eventos_dead_letter
FROM public.patrimonios p;

COMMENT ON COLUMN public.patrimonio_fotos_sheets_reconciliation.eventos_dead_letter
IS 'Eventos terminais que exigem intervenção; não integram o backlog elegível nem eventos_falhos.';
