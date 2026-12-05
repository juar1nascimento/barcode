\set ON_ERROR_STOP on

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

CREATE TABLE public.patrimonios (
    id bigint PRIMARY KEY,
    numero_patrimonio varchar NOT NULL
);
CREATE TABLE public.patrimonio_fotos (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    patrimonio_id bigint NOT NULL REFERENCES public.patrimonios(id),
    storage_path text
);
CREATE TABLE public.patrimonio_fotos_sheets_outbox (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    patrimonio_id bigint NOT NULL REFERENCES public.patrimonios(id),
    status text NOT NULL CHECK (status IN ('pending','processing','failed','synced','dead_letter'))
);

ALTER TABLE public.patrimonios ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.patrimonio_fotos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.patrimonio_fotos_sheets_outbox ENABLE ROW LEVEL SECURITY;

CREATE POLICY service_role_patrimonios_read ON public.patrimonios
    FOR SELECT TO service_role USING (true);
CREATE POLICY service_role_fotos_read ON public.patrimonio_fotos
    FOR SELECT TO service_role USING (true);
CREATE POLICY service_role_outbox_read ON public.patrimonio_fotos_sheets_outbox
    FOR SELECT TO service_role USING (true);

GRANT SELECT ON public.patrimonios, public.patrimonio_fotos,
    public.patrimonio_fotos_sheets_outbox TO service_role;
REVOKE ALL ON public.patrimonios, public.patrimonio_fotos,
    public.patrimonio_fotos_sheets_outbox FROM PUBLIC, anon, authenticated;

INSERT INTO public.patrimonios (id, numero_patrimonio)
VALUES (1, 'GTI-TEST-001');

INSERT INTO public.patrimonio_fotos (patrimonio_id, storage_path)
VALUES (1, 'private/test/photo-1.jpg'), (1, NULL);

INSERT INTO public.patrimonio_fotos_sheets_outbox (patrimonio_id, status)
VALUES
    (1, 'pending'),
    (1, 'processing'),
    (1, 'failed'),
    (1, 'synced'),
    (1, 'dead_letter');

CREATE VIEW public.patrimonio_fotos_sheets_reconciliation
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
        WHERE pf.patrimonio_id = p.id AND pf.storage_path IS NOT NULL
    ), 0::bigint)::integer AS fotos_com_fonte,
    COALESCE((
        SELECT count(*) FROM public.patrimonio_fotos_sheets_outbox o
        WHERE o.patrimonio_id = p.id
          AND o.status = ANY (ARRAY['pending'::text, 'processing'::text, 'failed'::text])
    ), 0::bigint)::integer AS eventos_pendentes,
    COALESCE((
        SELECT count(*) FROM public.patrimonio_fotos_sheets_outbox o
        WHERE o.patrimonio_id = p.id AND o.status = 'failed'::text
    ), 0::bigint)::integer AS eventos_falhos
FROM public.patrimonios p;

ALTER VIEW public.patrimonio_fotos_sheets_reconciliation OWNER TO postgres;
GRANT SELECT ON public.patrimonio_fotos_sheets_reconciliation TO service_role;
REVOKE ALL ON public.patrimonio_fotos_sheets_reconciliation FROM PUBLIC, anon, authenticated;
