-- Revoga a nova interface sem apagar histórico nem alterar pedidos.
REVOKE EXECUTE ON FUNCTION public.bigmais_dev_pendencias_central_v1(text,jsonb) FROM authenticated;
DO $patch$
DECLARE v text; n text;
BEGIN
 v:=pg_get_functiondef('public.bigmais_dev_pendencias_staff_v1(text,bigint,jsonb)'::regprocedure);
 n:=replace(v,'    IF EXISTS (SELECT 1 FROM bigmais_exp.pendencias_teste_v1 WHERE pedido_pk=p.id AND estado=''respondido'') THEN RAISE EXCEPTION ''Confira as respostas anteriores antes de emitir outro link.''; END IF;'||chr(10),'');
 IF n=v THEN RAISE EXCEPTION 'Contrato de emissão divergiu'; END IF;
 EXECUTE n;
END $patch$;
