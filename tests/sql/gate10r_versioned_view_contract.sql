\set ON_ERROR_STOP on

-- Gate 10R prototype only: isolated schema, no production objects.
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        CREATE ROLE anon NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        CREATE ROLE authenticated NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        CREATE ROLE service_role NOLOGIN BYPASSRLS;
    END IF;
END
$$;

CREATE SCHEMA gate10r AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA gate10r FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA gate10r TO service_role;

CREATE TABLE gate10r.patrimonios (
    id bigint PRIMARY KEY,
    numero_patrimonio varchar(150) NOT NULL
);
CREATE TABLE gate10r.patrimonio_fotos (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    patrimonio_id bigint NOT NULL REFERENCES gate10r.patrimonios(id),
    storage_path text
);
CREATE TABLE gate10r.patrimonio_fotos_sheets_outbox (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    patrimonio_id bigint NOT NULL REFERENCES gate10r.patrimonios(id),
    status text NOT NULL CHECK (status IN ('pending','processing','failed','synced','dead_letter'))
);

ALTER TABLE gate10r.patrimonios ENABLE ROW LEVEL SECURITY;
ALTER TABLE gate10r.patrimonio_fotos ENABLE ROW LEVEL SECURITY;
ALTER TABLE gate10r.patrimonio_fotos_sheets_outbox ENABLE ROW LEVEL SECURITY;

CREATE POLICY deny_public_roles ON gate10r.patrimonios
    FOR ALL TO anon, authenticated USING (false) WITH CHECK (false);
CREATE POLICY deny_public_roles ON gate10r.patrimonio_fotos
    FOR ALL TO anon, authenticated USING (false) WITH CHECK (false);
CREATE POLICY deny_public_roles ON gate10r.patrimonio_fotos_sheets_outbox
    FOR ALL TO anon, authenticated USING (false) WITH CHECK (false);

GRANT SELECT ON gate10r.patrimonios, gate10r.patrimonio_fotos,
    gate10r.patrimonio_fotos_sheets_outbox TO service_role;
REVOKE ALL ON gate10r.patrimonios, gate10r.patrimonio_fotos,
    gate10r.patrimonio_fotos_sheets_outbox FROM PUBLIC, anon, authenticated;

INSERT INTO gate10r.patrimonios (id, numero_patrimonio)
VALUES (1, 'GTI-TEST-001');
INSERT INTO gate10r.patrimonio_fotos (patrimonio_id, storage_path)
VALUES (1, 'private/test/photo-1.jpg'), (1, NULL);
INSERT INTO gate10r.patrimonio_fotos_sheets_outbox (patrimonio_id, status)
VALUES
    (1, 'pending'),
    (1, 'processing'),
    (1, 'failed'),
    (1, 'synced'),
    (1, 'dead_letter');

-- Six-column compatibility contract, analogous to the remote legacy view.
CREATE VIEW gate10r.reconciliation_legacy
WITH (security_invoker = true)
AS
SELECT
    p.id AS patrimonio_id,
    p.numero_patrimonio,
    COALESCE((
        SELECT count(*) FROM gate10r.patrimonio_fotos pf
        WHERE pf.patrimonio_id = p.id
    ), 0::bigint)::integer AS fotos_postgres,
    COALESCE((
        SELECT count(*) FROM gate10r.patrimonio_fotos pf
        WHERE pf.patrimonio_id = p.id
          AND pf.storage_path IS NOT NULL
    ), 0::bigint)::integer AS fotos_com_fonte,
    COALESCE((
        SELECT count(*) FROM gate10r.patrimonio_fotos_sheets_outbox o
        WHERE o.patrimonio_id = p.id
          AND o.status = ANY (ARRAY['pending'::text, 'processing'::text, 'failed'::text])
    ), 0::bigint)::integer AS eventos_pendentes,
    COALESCE((
        SELECT count(*) FROM gate10r.patrimonio_fotos_sheets_outbox o
        WHERE o.patrimonio_id = p.id
          AND o.status = 'failed'::text
    ), 0::bigint)::integer AS eventos_falhos
FROM gate10r.patrimonios p;

ALTER VIEW gate10r.reconciliation_legacy OWNER TO postgres;
GRANT SELECT ON gate10r.reconciliation_legacy TO service_role;
REVOKE ALL ON gate10r.reconciliation_legacy FROM PUBLIC, anon, authenticated;

-- Snapshot the legacy contract before creating the new version.
CREATE TEMP TABLE gate10r_legacy_snapshot AS
SELECT
    pg_get_viewdef('gate10r.reconciliation_legacy'::regclass, true) AS definition,
    pg_get_userbyid(c.relowner) AS owner,
    c.reloptions,
    c.relacl
FROM pg_class c
WHERE c.oid = 'gate10r.reconciliation_legacy'::regclass;

-- New interface: preserve the six legacy metrics and append dead_letter.
CREATE OR REPLACE VIEW gate10r.reconciliation_v2
WITH (security_invoker = true)
AS
SELECT
    legacy.patrimonio_id,
    legacy.numero_patrimonio,
    legacy.fotos_postgres,
    legacy.fotos_com_fonte,
    legacy.eventos_pendentes,
    legacy.eventos_falhos,
    COALESCE((
        SELECT count(*)
        FROM gate10r.patrimonio_fotos_sheets_outbox o
        WHERE o.patrimonio_id = legacy.patrimonio_id
          AND o.status = 'dead_letter'
    ), 0::bigint)::integer AS eventos_dead_letter
FROM gate10r.reconciliation_legacy legacy;

ALTER VIEW gate10r.reconciliation_v2 OWNER TO postgres;
GRANT SELECT ON gate10r.reconciliation_v2 TO service_role;
REVOKE ALL ON gate10r.reconciliation_v2 FROM PUBLIC, anon, authenticated;

-- Idempotency: repeating the same definition must preserve the contract.
CREATE OR REPLACE VIEW gate10r.reconciliation_v2
WITH (security_invoker = true)
AS
SELECT
    legacy.patrimonio_id,
    legacy.numero_patrimonio,
    legacy.fotos_postgres,
    legacy.fotos_com_fonte,
    legacy.eventos_pendentes,
    legacy.eventos_falhos,
    COALESCE((
        SELECT count(*)
        FROM gate10r.patrimonio_fotos_sheets_outbox o
        WHERE o.patrimonio_id = legacy.patrimonio_id
          AND o.status = 'dead_letter'
    ), 0::bigint)::integer AS eventos_dead_letter
FROM gate10r.reconciliation_legacy legacy;

DO $$
DECLARE
    v_columns text[];
    v_types text[];
    v_owner text;
    v_options text[];
    v_legacy_definition text;
    v_legacy_owner text;
    v_legacy_options text[];
    v_legacy_acl aclitem[];
    v_row record;
BEGIN
    SELECT array_agg(column_name ORDER BY ordinal_position),
           array_agg(data_type ORDER BY ordinal_position)
      INTO v_columns, v_types
      FROM information_schema.columns
     WHERE table_schema = 'gate10r'
       AND table_name = 'reconciliation_v2';

    IF v_columns IS DISTINCT FROM ARRAY[
        'patrimonio_id','numero_patrimonio','fotos_postgres',
        'fotos_com_fonte','eventos_pendentes','eventos_falhos',
        'eventos_dead_letter'
    ]::text[] THEN
        RAISE EXCEPTION 'unexpected v2 columns: %', v_columns;
    END IF;

    IF v_types IS DISTINCT FROM ARRAY[
        'bigint','character varying','integer','integer','integer','integer','integer'
    ]::text[] THEN
        RAISE EXCEPTION 'unexpected v2 types: %', v_types;
    END IF;

    SELECT pg_get_userbyid(c.relowner), c.reloptions
      INTO v_owner, v_options
      FROM pg_class c
     WHERE c.oid = 'gate10r.reconciliation_v2'::regclass;

    IF v_owner <> 'postgres' OR NOT ('security_invoker=true' = ANY(v_options)) THEN
        RAISE EXCEPTION 'v2 owner/security option mismatch: %, %', v_owner, v_options;
    END IF;

    IF NOT has_table_privilege('service_role','gate10r.reconciliation_v2','SELECT')
       OR has_table_privilege('anon','gate10r.reconciliation_v2','SELECT')
       OR has_table_privilege('authenticated','gate10r.reconciliation_v2','SELECT')
       OR EXISTS (
          SELECT 1
          FROM pg_class c,
               LATERAL aclexplode(COALESCE(c.relacl, acldefault('r', c.relowner))) a
          WHERE c.oid = 'gate10r.reconciliation_v2'::regclass
            AND a.grantee = 0
            AND a.privilege_type = 'SELECT'
       ) THEN
        RAISE EXCEPTION 'v2 SELECT privilege contract failed';
    END IF;

    IF has_table_privilege('service_role','gate10r.reconciliation_v2','INSERT')
       OR has_table_privilege('service_role','gate10r.reconciliation_v2','UPDATE')
       OR has_table_privilege('service_role','gate10r.reconciliation_v2','DELETE') THEN
        RAISE EXCEPTION 'v2 grants more than SELECT to service_role';
    END IF;

    IF NOT has_table_privilege('service_role','gate10r.reconciliation_legacy','SELECT')
       OR NOT has_table_privilege('service_role','gate10r.patrimonios','SELECT')
       OR NOT has_table_privilege('service_role','gate10r.patrimonio_fotos','SELECT')
       OR NOT has_table_privilege('service_role','gate10r.patrimonio_fotos_sheets_outbox','SELECT') THEN
        RAISE EXCEPTION 'service_role lacks SELECT on a v2 dependency';
    END IF;

    SELECT definition, owner, reloptions, relacl
      INTO v_legacy_definition, v_legacy_owner, v_legacy_options, v_legacy_acl
      FROM gate10r_legacy_snapshot;

    IF v_legacy_definition IS DISTINCT FROM
       pg_get_viewdef('gate10r.reconciliation_legacy'::regclass, true)
       OR v_legacy_owner IS DISTINCT FROM
       (SELECT pg_get_userbyid(relowner) FROM pg_class WHERE oid='gate10r.reconciliation_legacy'::regclass)
       OR v_legacy_options IS DISTINCT FROM
       (SELECT reloptions FROM pg_class WHERE oid='gate10r.reconciliation_legacy'::regclass)
       OR v_legacy_acl IS DISTINCT FROM
       (SELECT relacl FROM pg_class WHERE oid='gate10r.reconciliation_legacy'::regclass) THEN
        RAISE EXCEPTION 'legacy view changed while creating v2';
    END IF;
END
$$;

-- Execute through the actual invoker role to exercise nested view/base grants.
SET ROLE service_role;
DO $$
DECLARE
    v_row record;
BEGIN
    SELECT * INTO v_row FROM gate10r.reconciliation_v2 WHERE patrimonio_id = 1;
    IF (v_row.patrimonio_id, v_row.numero_patrimonio, v_row.fotos_postgres,
        v_row.fotos_com_fonte, v_row.eventos_pendentes, v_row.eventos_falhos,
        v_row.eventos_dead_letter)
       IS DISTINCT FROM (1, 'GTI-TEST-001', 2, 1, 3, 1, 1) THEN
        RAISE EXCEPTION 'unexpected v2 result: %', row_to_json(v_row);
    END IF;
END
$$;
RESET ROLE;

-- RESTRICT must refuse removal while a database dependent exists.
CREATE VIEW gate10r.reconciliation_v2_dependent AS
SELECT * FROM gate10r.reconciliation_v2;

DO $$
DECLARE
    v_rejected boolean := false;
BEGIN
    BEGIN
        EXECUTE 'DROP VIEW gate10r.reconciliation_v2 RESTRICT';
    EXCEPTION
        WHEN dependent_objects_still_exist THEN
            v_rejected := true;
    END;
    IF NOT v_rejected THEN
        RAISE EXCEPTION 'DROP VIEW RESTRICT did not reject a dependent view';
    END IF;
END
$$;

DROP VIEW gate10r.reconciliation_v2_dependent;
DROP VIEW gate10r.reconciliation_v2 RESTRICT;

DO $$
BEGIN
    IF to_regclass('gate10r.reconciliation_v2') IS NOT NULL THEN
        RAISE EXCEPTION 'v2 view still exists after RESTRICT drop without dependents';
    END IF;
    IF to_regclass('gate10r.reconciliation_legacy') IS NULL THEN
        RAISE EXCEPTION 'legacy view was removed with v2';
    END IF;
    IF (SELECT count(*) FROM information_schema.columns
        WHERE table_schema='gate10r' AND table_name='reconciliation_legacy') <> 6 THEN
        RAISE EXCEPTION 'legacy six-column contract changed';
    END IF;
END
$$;
