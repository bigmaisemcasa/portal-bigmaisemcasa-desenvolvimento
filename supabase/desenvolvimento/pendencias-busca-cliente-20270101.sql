-- DEV: consulta de descrições somente por link vigente e item pertencente ao pedido.
DO $patch$
BEGIN
 IF md5(pg_get_functiondef('public.bigmais_dev_pendencias_cliente_v1(text,text,jsonb)'::regprocedure))<>'f76eae9d2c0f8e635d088ac5aa193d25' THEN RAISE EXCEPTION 'Definição divergiu'; END IF;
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
$rpc$;
END $patch$;
-- Homologação sem persistir registros; não usa nem modifica links existentes.
DO $teste$
DECLARE v_p bigint; v_loja text; v_num text; v_item bigint; v_sku text; v_dep text; v_termo text; v_user uuid; v_code text; v_id uuid; r jsonb; antes bigint;
BEGIN
 SELECT count(*) INTO antes FROM bigmais_exp.pendencias_teste_v1;
 BEGIN
  SELECT p.id,p.loja_id,p.pedido_id,i.id,i.sku,i.departamento INTO STRICT v_p,v_loja,v_num,v_item,v_sku,v_dep
  FROM bigmais_exp.pedidos p JOIN bigmais_exp.pedidos_itens i ON i.pedido_pk=p.id
  WHERE p.arquivo_id IS NULL AND p.arquivado_em IS NULL AND upper(coalesce(p.status_origem,''))<>'CANCELADO'
   AND EXISTS(SELECT 1 FROM bigmais_exp.produtos c WHERE c.departamento=i.departamento AND c.sku<>i.sku AND length(c.sku)>=3 AND c.descricao IS NOT NULL GROUP BY c.sku HAVING count(*)=1)
   AND NOT EXISTS(SELECT 1 FROM bigmais_exp.pendencias_teste_v1 h WHERE h.pedido_pk=p.id AND h.estado='aguardando')
  ORDER BY p.id DESC,i.id LIMIT 1;
  SELECT c.sku INTO STRICT v_termo FROM bigmais_exp.produtos c WHERE c.departamento=v_dep AND c.sku<>v_sku AND length(c.sku)>=3 AND c.descricao IS NOT NULL GROUP BY c.sku HAVING count(*)=1 ORDER BY c.sku LIMIT 1;
  SELECT auth_id INTO STRICT v_user FROM bigmais_exp.acessos_auth_exp WHERE ativo AND perfil='admin' LIMIT 1;
  v_code:=replace(gen_random_uuid()::text,'-','');
  INSERT INTO bigmais_exp.pendencias_teste_v1(pedido_pk,loja,pedido,token_hash,itens,criado_por,expira_em)
  VALUES(v_p,v_loja,v_num,encode(sha256(convert_to(v_code,'UTF8')),'hex'),jsonb_build_array(jsonb_build_object('id',v_item::text,'sku',v_sku,'qtd',1,'preco',10,'sugestao',null,'sugestoes','[]'::jsonb)),v_user,now()+interval '20 minutes') RETURNING id INTO v_id;
  r:=public.bigmais_dev_pendencias_cliente_v1('buscar_produtos',v_code,jsonb_build_object('item_id',v_item::text,'termo',v_termo));
  IF r->>'estado'<>'ok' OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'produtos') x WHERE x->>'sku'=v_termo) OR jsonb_array_length(r->'produtos')>8 OR EXISTS(SELECT 1 FROM jsonb_array_elements(r->'produtos') x WHERE x ? 'preco' OR x ? 'estoque') THEN RAISE EXCEPTION 'Busca inválida'; END IF;
  IF public.bigmais_dev_pendencias_cliente_v1('buscar_produtos',repeat('0',32),jsonb_build_object('item_id',v_item::text,'termo',v_termo))->>'estado'<>'indisponivel' THEN RAISE EXCEPTION 'Token inválido aceito'; END IF;
  IF public.bigmais_dev_pendencias_cliente_v1('buscar_produtos',v_code,jsonb_build_object('item_id','0','termo',v_termo))->>'estado'<>'indisponivel' THEN RAISE EXCEPTION 'Item fora do link aceito'; END IF;
  IF public.bigmais_dev_pendencias_cliente_v1('buscar_produtos',v_code,jsonb_build_object('item_id',v_item::text,'termo','%'))->>'estado'<>'busca_invalida' THEN RAISE EXCEPTION 'Busca ampla aceita'; END IF;
  IF public.bigmais_dev_pendencias_cliente_v1('responder',v_code,jsonb_build_object(v_item::text,'outro:SKU '||v_termo))->>'estado'<>'respondido' THEN RAISE EXCEPTION 'Solicitação de outro falhou'; END IF;
  IF public.bigmais_dev_pendencias_cliente_v1('buscar_produtos',v_code,jsonb_build_object('item_id',v_item::text,'termo',v_termo))->>'estado'<>'respondido' THEN RAISE EXCEPTION 'Busca após resposta'; END IF;
  UPDATE bigmais_exp.pendencias_teste_v1 SET expira_em=now()-interval '1 second' WHERE id=v_id;
  IF public.bigmais_dev_pendencias_cliente_v1('buscar_produtos',v_code,jsonb_build_object('item_id',v_item::text,'termo',v_termo))->>'estado'<>'indisponivel' THEN RAISE EXCEPTION 'Token vencido aceito'; END IF;
  RAISE EXCEPTION USING ERRCODE='PZ004',MESSAGE='Reverter teste';
 EXCEPTION WHEN SQLSTATE 'PZ004' THEN NULL; END;
 IF (SELECT count(*) FROM bigmais_exp.pendencias_teste_v1)<>antes THEN RAISE EXCEPTION 'Teste persistiu'; END IF;
END $teste$;
