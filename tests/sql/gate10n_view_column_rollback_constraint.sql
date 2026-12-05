\set ON_ERROR_STOP on

-- Gate 10N: PostgreSQL cannot remove a trailing view column with
-- CREATE OR REPLACE VIEW. This test proves the candidate rollback form
-- is rejected while the seven-column view remains intact.
DO $$
DECLARE
    v_columns integer;
    v_rejected boolean := false;
BEGIN
    SELECT count(*) INTO v_columns
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'patrimonio_fotos_sheets_reconciliation';

    IF v_columns <> 7 THEN
        RAISE EXCEPTION 'precondition failed: expected seven columns, found %', v_columns;
    END IF;

    BEGIN
        EXECUTE $rollback$
            CREATE OR REPLACE VIEW public.patrimonio_fotos_sheets_reconciliation
            WITH (security_invoker = true)
            AS
            SELECT
                p.id AS patrimonio_id,
                p.numero_patrimonio,
                COALESCE((
                    SELECT count(*) FROM public.patrimonio_fotos pf
                    WHERE pf.patrimonio_id = p.id
                ), 0::bigint)::integer AS fotos_postgres,
                COALESCE((
                    SELECT count(*) FROM public.patrimonio_fotos pf
                    WHERE pf.patrimonio_id = p.id
                      AND pf.storage_path IS NOT NULL
                ), 0::bigint)::integer AS fotos_com_fonte,
                COALESCE((
                    SELECT count(*) FROM public.patrimonio_fotos_sheets_outbox o
                    WHERE o.patrimonio_id = p.id
                      AND o.status = ANY (ARRAY['pending'::text, 'processing'::text, 'failed'::text])
                ), 0::bigint)::integer AS eventos_pendentes,
                COALESCE((
                    SELECT count(*) FROM public.patrimonio_fotos_sheets_outbox o
                    WHERE o.patrimonio_id = p.id
                      AND o.status = 'failed'::text
                ), 0::bigint)::integer AS eventos_falhos
            FROM public.patrimonios p
        $rollback$;
    EXCEPTION
        WHEN invalid_table_definition THEN
            v_rejected := true;
    END;

    IF NOT v_rejected THEN
        RAISE EXCEPTION 'expected PostgreSQL to reject removal of the seventh view column';
    END IF;

    SELECT count(*) INTO v_columns
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'patrimonio_fotos_sheets_reconciliation';

    IF v_columns <> 7 THEN
        RAISE EXCEPTION 'view changed after rejected rollback attempt; columns=%', v_columns;
    END IF;
END
$$;
