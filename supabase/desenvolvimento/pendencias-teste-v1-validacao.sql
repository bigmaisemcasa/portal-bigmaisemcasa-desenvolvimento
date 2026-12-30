BEGIN;
DO $fix$
DECLARE def text; patched text;
BEGIN
  SELECT pg_get_functiondef('public.bigmais_dev_pendencias_staff_v1(text,bigint,jsonb)'::regprocedure) INTO def;
  patched:=replace(def,'e->>''id''=x->>''id''','e->>''id''=i.id::text');
  IF patched=def THEN RAISE EXCEPTION 'Âncora de identidade ausente'; END IF;
  EXECUTE patched;
  SELECT pg_get_functiondef('public.bigmais_dev_pendencias_cliente_v1(text,text,jsonb)'::regprocedure) INTO def;
  patched:=replace(def,'OR p_acao NOT IN','OR p_acao IS NULL OR p_acao NOT IN');
  IF patched=def THEN RAISE EXCEPTION 'Âncora de operação ausente'; END IF;
  EXECUTE patched;
END $fix$;
COMMIT;