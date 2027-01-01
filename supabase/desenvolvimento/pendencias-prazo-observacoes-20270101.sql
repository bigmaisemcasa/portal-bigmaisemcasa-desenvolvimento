-- DEV: relógio do servidor e observações opcionais por item, sem nova tabela.
DO $patch$ BEGIN
 IF md5(pg_get_functiondef('public.bigmais_dev_pendencias_cliente_v1(text,text,jsonb)'::regprocedure))<>'0b0ed24972d2275b18828a1d869ab709' THEN RAISE EXCEPTION 'Definição divergiu'; END IF;
 EXECUTE $rpc$CREATE OR REPLACE FUNCTION public.bigmais_dev_pendencias_cliente_v1(p_acao text, p_codigo text, p_escolhas jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE r bigmais_exp.pendencias_teste_v1%ROWTYPE; i jsonb; escolha text; v_termo text; v_item text; v_dep text; v_sku text; v_result jsonb;
BEGIN
  IF p_codigo IS NULL OR p_codigo !~ '^[0-9a-f]{32}$' OR p_acao IS NULL OR p_acao NOT IN ('consulta','responder','buscar_produtos') THEN RETURN jsonb_build_object('estado','indisponivel'); END IF;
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
  IF p_acao='buscar_produtos' THEN
    -- O token vigente só autoriza consulta de descrição no departamento do item pendente.
    IF r.estado<>'aguardando' OR jsonb_typeof(p_escolhas) IS DISTINCT FROM 'object' THEN RETURN jsonb_build_object('estado','indisponivel'); END IF;
    v_termo:=btrim(coalesce(p_escolhas->>'termo','')); v_item:=p_escolhas->>'item_id';
    IF length(v_termo) NOT BETWEEN 3 AND 80 OR v_termo !~ '[[:alnum:]]{3}' OR v_item IS NULL
      THEN RETURN jsonb_build_object('estado','busca_invalida'); END IF;
    IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r.itens) j WHERE j->>'id'=v_item)
      THEN RETURN jsonb_build_object('estado','indisponivel'); END IF;
    SELECT b.departamento,b.sku INTO v_dep,v_sku FROM bigmais_exp.pedidos_itens b
      WHERE b.pedido_pk=r.pedido_pk AND b.id::text=v_item;
    IF NOT FOUND OR nullif(btrim(v_dep),'') IS NULL THEN RETURN jsonb_build_object('estado','ok','produtos','[]'::jsonb); END IF;
    SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.descricao,q.sku),'[]'::jsonb) INTO v_result
    FROM (
      SELECT c.sku,left(min(c.descricao),200) descricao,min(c.unidade) unidade
      FROM bigmais_exp.produtos c
      WHERE c.departamento=v_dep AND c.sku<>v_sku AND c.sku IS NOT NULL
        AND c.descricao IS NOT NULL AND btrim(c.descricao)<>''
        AND (c.sku=v_termo OR strpos(lower(c.descricao),lower(v_termo))>0)
      GROUP BY c.sku HAVING count(*)=1
      ORDER BY min(c.descricao),c.sku LIMIT 8
    ) q;
    RETURN jsonb_build_object('estado','ok','produtos',v_result);
  END IF;
  IF p_acao='consulta' THEN RETURN jsonb_build_object('estado','aguardando','pedido',r.pedido,'expira_em',r.expira_em,'agora_servidor',clock_timestamp(),'itens',r.itens); END IF;
  IF jsonb_typeof(p_escolhas) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Escolhas inválidas'; END IF;
  IF p_escolhas ? '_observacoes' THEN
    IF jsonb_typeof(p_escolhas->'_observacoes') IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Observações inválidas'; END IF;
    IF EXISTS(SELECT 1 FROM jsonb_each(p_escolhas->'_observacoes') o
      WHERE jsonb_typeof(o.value)<>'string' OR length(btrim(o.value #>> '{}')) NOT BETWEEN 1 AND 240
      OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r.itens) j WHERE j->>'id'=o.key))
    THEN RAISE EXCEPTION 'Observações inválidas'; END IF;
  END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(p_escolhas-'_observacoes'))<>jsonb_array_length(r.itens) THEN RAISE EXCEPTION 'Responda todos os itens'; END IF;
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
$rpc$;
END $patch$;
DO $teste$
DECLARE p_id bigint; l text; num text; item_id bigint; u uuid; code text; resp jsonb; antes bigint; negado boolean;
BEGIN
 SELECT count(*) INTO antes FROM bigmais_exp.pendencias_teste_v1;
 BEGIN
 SELECT p.id,p.loja_id,p.pedido_id,i.id INTO STRICT p_id,l,num,item_id FROM bigmais_exp.pedidos p JOIN bigmais_exp.pedidos_itens i ON i.pedido_pk=p.id
 WHERE p.arquivo_id IS NULL AND p.arquivado_em IS NULL AND upper(coalesce(p.status_origem,''))<>'CANCELADO'
 AND NOT EXISTS(SELECT 1 FROM bigmais_exp.pendencias_teste_v1 h WHERE h.pedido_pk=p.id AND h.estado='aguardando') LIMIT 1;
 SELECT auth_id INTO STRICT u FROM bigmais_exp.acessos_auth_exp WHERE ativo AND perfil='admin' LIMIT 1;
 code:=replace(gen_random_uuid()::text,'-','');
 INSERT INTO bigmais_exp.pendencias_teste_v1(pedido_pk,loja,pedido,token_hash,itens,criado_por,expira_em)
 VALUES(p_id,l,num,encode(sha256(convert_to(code,'UTF8')),'hex'),jsonb_build_array(jsonb_build_object('id',item_id::text,'sugestao',null)),u,now()+interval '20 minutes');
 resp:=public.bigmais_dev_pendencias_cliente_v1('consulta',code,'{}');
 IF (resp->>'agora_servidor')::timestamptz IS NULL OR (resp->>'expira_em')::timestamptz <= (resp->>'agora_servidor')::timestamptz THEN RAISE EXCEPTION 'Relógio inválido'; END IF;
 negado:=false; BEGIN PERFORM public.bigmais_dev_pendencias_cliente_v1('responder',code,jsonb_build_object(item_id::text,'retirar','_observacoes',jsonb_build_object('0','fora do pedido'))); EXCEPTION WHEN OTHERS THEN negado:=true; END;
 IF NOT negado THEN RAISE EXCEPTION 'Observação fora do pedido aceita'; END IF;
 negado:=false; BEGIN PERFORM public.bigmais_dev_pendencias_cliente_v1('responder',code,jsonb_build_object(item_id::text,'retirar','_observacoes',jsonb_build_object(item_id::text,repeat('x',241)))); EXCEPTION WHEN OTHERS THEN negado:=true; END;
 IF NOT negado THEN RAISE EXCEPTION 'Observação longa aceita'; END IF;
 resp:=jsonb_build_object(item_id::text,'outro:SKU 123 — Outra marca','_observacoes',jsonb_build_object(item_id::text,'Preferência de embalagem'));
 IF public.bigmais_dev_pendencias_cliente_v1('responder',code,resp)->>'estado'<>'respondido' THEN RAISE EXCEPTION 'Resposta falhou'; END IF;
 IF NOT EXISTS(SELECT 1 FROM bigmais_exp.pendencias_teste_v1 WHERE token_hash=encode(sha256(convert_to(code,'UTF8')),'hex') AND escolhas=resp) THEN RAISE EXCEPTION 'Observação não persistiu'; END IF;
 IF public.bigmais_dev_pendencias_cliente_v1('responder',code,resp)->>'estado'<>'respondido' THEN RAISE EXCEPTION 'Idempotência falhou'; END IF;
 IF public.bigmais_dev_pendencias_cliente_v1('responder',code,resp-'_observacoes')->>'estado'<>'ja_respondido' THEN RAISE EXCEPTION 'Resposta anterior alterável'; END IF;
 RAISE EXCEPTION USING ERRCODE='PZ005',MESSAGE='Reverter ensaio';
 EXCEPTION WHEN SQLSTATE 'PZ005' THEN NULL; END;
 IF (SELECT count(*) FROM bigmais_exp.pendencias_teste_v1)<>antes THEN RAISE EXCEPTION 'Ensaio persistiu'; END IF;
END $teste$;
