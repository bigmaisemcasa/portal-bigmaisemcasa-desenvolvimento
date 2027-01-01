DO $patch$ BEGIN IF strpos(pg_get_functiondef('public.bigmais_dev_pendencias_cliente_v1(text,text,jsonb)'::regprocedure),'buscar_produtos')=0 THEN RAISE EXCEPTION 'Definição inesperada'; END IF; EXECUTE $rpc$CREATE OR REPLACE FUNCTION public.bigmais_dev_pendencias_cliente_v1(p_acao text, p_codigo text, p_escolhas jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE r bigmais_exp.pendencias_teste_v1%ROWTYPE; i jsonb; escolha text;
BEGIN
  IF p_codigo IS NULL OR p_codigo !~ '^[0-9a-f]{32}$' OR p_acao IS NULL OR p_acao NOT IN ('consulta','responder') THEN RETURN jsonb_build_object('estado','indisponivel'); END IF;
  IF p_acao='responder' THEN
    SELECT * INTO r FROM bigmais_exp.pendencias_teste_v1 WHERE token_hash=encode(sha256(convert_to(p_codigo,'UTF8')),'hex') FOR UPDATE;
  ELSE
    SELECT * INTO r FROM bigmais_exp.pendencias_teste_v1 WHERE token_hash=encode(sha256(convert_to(p_codigo,'UTF8')),'hex');
  END IF;
  IF NOT FOUND OR r.estado='cancelado' OR r.expira_em<=now() THEN RETURN jsonb_build_object('estado','indisponivel'); END IF;
  -- Um link não autoriza operar sobre pedido cancelado, arquivado ou transferido.
  IF NOT EXISTS (
    SELECT 1 FROM bigmais_exp.pedidos p
    WHERE p.id=r.pedido_pk AND p.loja_id=r.loja
      AND p.arquivado_em IS NULL AND p.arquivo_id IS NULL
      AND upper(coalesce(p.status_origem,''))<>'CANCELADO'
  ) THEN RETURN jsonb_build_object('estado','indisponivel'); END IF;
  IF r.estado IN ('respondido','processado') THEN
    IF p_acao='responder' AND p_escolhas IS DISTINCT FROM r.escolhas THEN
      RETURN jsonb_build_object('estado','ja_respondido','respondido_em',r.respondido_em);
    END IF;
    RETURN jsonb_build_object('estado','respondido','respondido_em',r.respondido_em);
  END IF;
  IF p_acao='consulta' THEN RETURN jsonb_build_object('estado','aguardando','pedido',r.pedido,'expira_em',r.expira_em,'itens',r.itens); END IF;
  IF jsonb_typeof(p_escolhas) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Escolhas inválidas'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(p_escolhas))<>jsonb_array_length(r.itens) THEN RAISE EXCEPTION 'Responda todos os itens'; END IF;
  FOR i IN SELECT value FROM jsonb_array_elements(r.itens) LOOP
    escolha:=p_escolhas->>(i->>'id');
    IF jsonb_typeof(p_escolhas->(i->>'id')) IS DISTINCT FROM 'string' OR escolha IS NULL THEN RAISE EXCEPTION 'Escolha inválida'; END IF;
    IF escolha='retirar' THEN NULL;
    ELSIF escolha='aceitar' AND i->'sugestao' IS NOT NULL AND i->'sugestao'<>'null'::jsonb THEN NULL;
    ELSIF left(escolha,12)='alternativa:' AND EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(i->'sugestoes','[]'::jsonb)) a WHERE a->>'sku'=substring(escolha from 13)) THEN NULL;
    ELSIF left(escolha,6)='outro:' AND length(btrim(substring(escolha from 7))) BETWEEN 3 AND 240 THEN NULL;
    ELSE RAISE EXCEPTION 'Escolha inválida'; END IF;
  END LOOP;
  UPDATE bigmais_exp.pendencias_teste_v1 SET estado='respondido',escolhas=p_escolhas,respondido_em=now() WHERE id=r.id;
  RETURN jsonb_build_object('estado','respondido');
END $function$
$rpc$; END $patch$;