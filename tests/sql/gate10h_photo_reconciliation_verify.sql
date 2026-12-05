\set ON_ERROR_STOP on

DO $$
DECLARE
    v_columns text[];
    v_types text[];
    v_owner text;
    v_options text[];
    v_patrimonio_id bigint;
    v_numero varchar;
    v_fotos integer;
    v_fotos_fonte integer;
    v_pendentes integer;
    v_falhos integer;
    v_dead_letter integer;
BEGIN
    SELECT array_agg(column_name ORDER BY ordinal_position),
           array_agg(data_type ORDER BY ordinal_position)
      INTO v_columns, v_types
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'patrimonio_fotos_sheets_reconciliation';

    IF v_columns IS DISTINCT FROM ARRAY[
        'patrimonio_id','numero_patrimonio','fotos_postgres',
        'fotos_com_fonte','eventos_pendentes','eventos_falhos',
        'eventos_dead_letter'
    ]::text[] THEN
        RAISE EXCEPTION 'unexpected view columns: %', v_columns;
    END IF;

    IF v_types IS DISTINCT FROM ARRAY[
        'bigint','character varying','integer','integer','integer','integer','integer'
    ]::text[] THEN
        RAISE EXCEPTION 'unexpected view column types: %', v_types;
    END IF;

    SELECT pg_get_userbyid(c.relowner), c.reloptions
      INTO v_owner, v_options
      FROM pg_class c
     WHERE c.oid = 'public.patrimonio_fotos_sheets_reconciliation'::regclass;

    IF v_owner <> 'postgres' THEN
        RAISE EXCEPTION 'view owner changed: %', v_owner;
    END IF;
    IF NOT ('security_invoker=true' = ANY(v_options)) THEN
        RAISE EXCEPTION 'security_invoker option missing: %', v_options;
    END IF;

    IF NOT has_table_privilege('service_role',
        'public.patrimonio_fotos_sheets_reconciliation', 'SELECT') THEN
        RAISE EXCEPTION 'service_role lost SELECT on reconciliation view';
    END IF;
    IF has_table_privilege('anon',
        'public.patrimonio_fotos_sheets_reconciliation', 'SELECT')
       OR has_table_privilege('authenticated',
        'public.patrimonio_fotos_sheets_reconciliation', 'SELECT')
       OR EXISTS (
          SELECT 1
          FROM pg_class c,
               LATERAL aclexplode(COALESCE(c.relacl, acldefault('r', c.relowner))) a
          WHERE c.oid = 'public.patrimonio_fotos_sheets_reconciliation'::regclass
            AND a.grantee = 0
            AND a.privilege_type = 'SELECT'
       ) THEN
        RAISE EXCEPTION 'public-facing role unexpectedly has SELECT on view';
    END IF;

    IF has_table_privilege('anon', 'public.patrimonios', 'SELECT')
       OR has_table_privilege('authenticated', 'public.patrimonios', 'SELECT')
       OR has_table_privilege('anon', 'public.patrimonio_fotos', 'SELECT')
       OR has_table_privilege('authenticated', 'public.patrimonio_fotos', 'SELECT')
       OR has_table_privilege('anon', 'public.patrimonio_fotos_sheets_outbox', 'SELECT')
       OR has_table_privilege('authenticated', 'public.patrimonio_fotos_sheets_outbox', 'SELECT') THEN
        RAISE EXCEPTION 'public-facing role unexpectedly has SELECT on base tables';
    END IF;

    SELECT patrimonio_id, numero_patrimonio, fotos_postgres, fotos_com_fonte,
           eventos_pendentes, eventos_falhos, eventos_dead_letter
      INTO v_patrimonio_id, v_numero, v_fotos, v_fotos_fonte,
           v_pendentes, v_falhos, v_dead_letter
      FROM public.patrimonio_fotos_sheets_reconciliation
     WHERE patrimonio_id = 1;

    IF (v_patrimonio_id, v_numero, v_fotos, v_fotos_fonte,
        v_pendentes, v_falhos, v_dead_letter)
       IS DISTINCT FROM (1, 'GTI-TEST-001', 2, 1, 3, 1, 1) THEN
        RAISE EXCEPTION 'unexpected reconciliation row: %, %, %, %, %, %, %',
            v_patrimonio_id, v_numero, v_fotos, v_fotos_fonte,
            v_pendentes, v_falhos, v_dead_letter;
    END IF;
END
$$;

SET ROLE service_role;
SELECT patrimonio_id, eventos_pendentes, eventos_falhos, eventos_dead_letter
FROM public.patrimonio_fotos_sheets_reconciliation;
RESET ROLE;
