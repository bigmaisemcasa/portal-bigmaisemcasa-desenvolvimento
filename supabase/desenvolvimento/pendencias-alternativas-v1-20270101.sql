-- DEV apenas: alternativas por item, solicitação de outro produto e resolução de SKUs em lote.
DO $patch$
BEGIN
 IF md5(pg_get_functiondef('public.bigmais_dev_pendencias_staff_v1(text,bigint,jsonb)'::regprocedure)) <> 'faf96e399ecbec7df07685ac603ebba0' OR md5(pg_get_functiondef('public.bigmais_dev_pendencias_cliente_v1(text,text,jsonb)'::regprocedure)) <> '0f0a56c34e36e32e47d95a7638b38015' THEN RAISE EXCEPTION 'Definição divergiu'; END IF;
 EXECUTE $staff$CREATE OR REPLACE FUNCTION public.bigmais_dev_pendencias_staff_v1(p_acao text, p_pedido bigint, p_dados jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE p bigmais_exp.pedidos%ROWTYPE; i bigmais_exp.pedidos_itens%ROWTYPE; c bigmais_exp.produtos%ROWTYPE;
  r bigmais_exp.pendencias_teste_v1%ROWTYPE; x jsonb; itens jsonb:='[]'; sug jsonb; qtd numeric; preco numeric;
  alternativas jsonb; alt jsonb; q_sug numeric; preco_sug numeric; codigo text; prazo integer; sku_sug text; alvo uuid; n integer;
BEGIN
  PERFORM bigmais_exp.pendencias_dev_exigir_gestao_v1();
  SELECT * INTO p FROM bigmais_exp.pedidos WHERE id=p_pedido AND arquivado_em IS NULL AND arquivo_id IS NULL;
  IF NOT FOUND OR NOT bigmais_exp.pendencias_dev_loja_autorizada_v1(p.loja_id) THEN
    RAISE EXCEPTION 'Pedido não autorizado' USING ERRCODE='42501';
  END IF;
  IF p_acao='consulta' THEN
    RETURN jsonb_build_object('pedido',p.pedido_id,'loja',coalesce((SELECT 'Loja '||l.numero||' - '||l.nome FROM bigmais_exp.lojas l WHERE l.id=p.loja_id),p.loja_id),'status',p.status_origem,'data',p.data_prevista,'preferencia',p.opcao_troca,
      'itens',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',a.id::text,'sku',a.sku,'descricao',a.descricao,'unidade',a.unidade,'qtd',a.qtd_original,'preco',a.preco_venda) ORDER BY a.descricao,a.id) FROM bigmais_exp.pedidos_itens a WHERE a.pedido_pk=p.id AND a.qtd_original>0),'[]'::jsonb),
      'historico',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',t.id,'estado',CASE WHEN t.estado='aguardando' AND t.expira_em<=now() THEN 'expirado' ELSE t.estado END,'criado_em',t.criado_em,'expira_em',t.expira_em,'itens',t.itens,'escolhas',t.escolhas,'respondido_em',t.respondido_em) ORDER BY t.criado_em DESC) FROM (SELECT * FROM bigmais_exp.pendencias_teste_v1 WHERE pedido_pk=p.id ORDER BY criado_em DESC LIMIT 20) t),'[]'::jsonb));
  ELSIF p_acao='sku' THEN
    IF length(COALESCE(p_dados->>'sku','')) NOT BETWEEN 1 AND 40 THEN RAISE EXCEPTION 'SKU inválido'; END IF;
    SELECT count(*) INTO n FROM bigmais_exp.produtos WHERE sku=p_dados->>'sku';
    IF n<>1 THEN RAISE EXCEPTION 'SKU ausente ou ambíguo no catálogo'; END IF;
    SELECT * INTO c FROM bigmais_exp.produtos WHERE sku=p_dados->>'sku';
    RETURN jsonb_build_object('sku',c.sku,'descricao',c.descricao,'unidade',c.unidade);
  ELSIF p_acao='skus' THEN
    IF jsonb_typeof(p_dados->'skus') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Lista inválida'; END IF;
    IF jsonb_array_length(p_dados->'skus') NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Limite de 100 SKUs'; END IF;
    RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('sku',t.sku,'descricao',t.descricao,'unidade',t.unidade))
      FROM (SELECT cat.sku,min(cat.descricao) descricao,min(cat.unidade) unidade FROM bigmais_exp.produtos cat
        WHERE cat.sku IN (SELECT value FROM jsonb_array_elements_text(p_dados->'skus'))
        GROUP BY cat.sku HAVING count(*)=1) t),'[]'::jsonb);
  ELSIF p_acao='criar' THEN
    IF upper(coalesce(p.status_origem,''))='CANCELADO' THEN RAISE EXCEPTION 'Pedido cancelado'; END IF;
    IF jsonb_typeof(p_dados->'itens') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Selecione itens'; END IF;
    IF jsonb_array_length(p_dados->'itens') NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Selecione de 1 a 100 itens'; END IF;
    prazo:=(p_dados->>'minutos')::integer;
    IF prazo IS NULL OR prazo NOT BETWEEN 5 AND 1440 THEN RAISE EXCEPTION 'Prazo inválido'; END IF;
    FOR x IN SELECT value FROM jsonb_array_elements(p_dados->'itens') LOOP
      SELECT * INTO i FROM bigmais_exp.pedidos_itens WHERE pedido_pk=p.id AND id=(x->>'id')::bigint AND qtd_original>0;
      IF NOT FOUND OR EXISTS (SELECT 1 FROM jsonb_array_elements(itens) e WHERE e->>'id'=i.id::text) THEN RAISE EXCEPTION 'Item inválido ou repetido'; END IF;
      qtd:=(x->>'qtd')::numeric; preco:=(x->>'preco')::numeric;
      IF qtd IS NULL OR qtd<=0 OR qtd>i.qtd_original OR qtd<>round(qtd,3) OR preco IS NULL OR preco<0 OR preco>100000 OR preco<>round(preco,2) THEN RAISE EXCEPTION 'Confira quantidade e preço original'; END IF;
      IF upper(coalesce(i.unidade,'')) IN ('UN','UNIDADE','UNIDADES') AND qtd<>trunc(qtd) THEN RAISE EXCEPTION 'Quantidade por unidade deve ser inteira'; END IF;
      alternativas:='[]'::jsonb;
      IF x ? 'sugestoes' THEN
        IF jsonb_typeof(x->'sugestoes') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Alternativas inválidas'; END IF;
        IF jsonb_array_length(x->'sugestoes')>10 THEN RAISE EXCEPTION 'Máximo de dez alternativas por item'; END IF;
      END IF;
      FOR alt IN SELECT value FROM jsonb_array_elements(CASE WHEN x ? 'sugestoes' THEN x->'sugestoes'
        WHEN nullif(trim(x->>'sku_sug'),'') IS NOT NULL THEN jsonb_build_array(jsonb_build_object('sku',x->>'sku_sug','qtd',x->>'qtd_sug','preco',x->>'preco_sug')) ELSE '[]'::jsonb END) LOOP
        sku_sug:=nullif(trim(alt->>'sku'),'');
        SELECT count(*) INTO n FROM bigmais_exp.produtos WHERE sku=sku_sug;
        IF n<>1 OR sku_sug=i.sku OR EXISTS(SELECT 1 FROM jsonb_array_elements(alternativas) a WHERE a->>'sku'=sku_sug) THEN RAISE EXCEPTION 'Sugestão inválida, repetida ou ambígua'; END IF;
        SELECT * INTO c FROM bigmais_exp.produtos WHERE sku=sku_sug;
        q_sug:=(alt->>'qtd')::numeric; preco_sug:=(alt->>'preco')::numeric;
        IF q_sug IS NULL OR q_sug<=0 OR q_sug>10000 OR q_sug<>round(q_sug,3) OR preco_sug IS NULL OR preco_sug<0 OR preco_sug>100000 OR preco_sug<>round(preco_sug,2) THEN RAISE EXCEPTION 'Confira quantidade e preço da sugestão'; END IF;
        IF upper(coalesce(c.unidade,'')) IN ('UN','UNIDADE','UNIDADES') AND q_sug<>trunc(q_sug) THEN RAISE EXCEPTION 'Quantidade da sugestão deve ser inteira'; END IF;
        alternativas:=alternativas||jsonb_build_array(jsonb_build_object('sku',c.sku,'descricao',c.descricao,'unidade',c.unidade,'qtd',q_sug,'preco',preco_sug));
      END LOOP;
      sug:=alternativas->0;
      itens:=itens||jsonb_build_array(jsonb_build_object('id',i.id::text,'sku',i.sku,'descricao',i.descricao,'unidade',i.unidade,'qtd',qtd,'preco',preco,'sugestao',sug,'sugestoes',alternativas));
    END LOOP;
    PERFORM pg_advisory_xact_lock(84321,hashtext(p.id::text));
    UPDATE bigmais_exp.pendencias_teste_v1 SET estado='cancelado',encerrado_em=now(),encerrado_por=auth.uid()
      WHERE pedido_pk=p.id AND estado='aguardando' AND expira_em<=now();
    IF EXISTS (SELECT 1 FROM bigmais_exp.pendencias_teste_v1 WHERE pedido_pk=p.id AND estado='aguardando') THEN RAISE EXCEPTION 'Já existe um link aguardando resposta. Cancele-o antes de emitir outro.'; END IF;
    IF EXISTS (SELECT 1 FROM bigmais_exp.pendencias_teste_v1 WHERE pedido_pk=p.id AND estado='respondido') THEN RAISE EXCEPTION 'Confira as respostas anteriores antes de emitir outro link.'; END IF;
    codigo:=replace(gen_random_uuid()::text,'-','');
    INSERT INTO bigmais_exp.pendencias_teste_v1(pedido_pk,loja,pedido,token_hash,itens,criado_por,expira_em)
      VALUES(p.id,p.loja_id,p.pedido_id,encode(sha256(convert_to(codigo,'UTF8')),'hex'),itens,auth.uid(),now()+make_interval(mins=>prazo)) RETURNING * INTO r;
    RETURN jsonb_build_object('codigo',codigo,'id',r.id,'expira_em',r.expira_em);
  ELSIF p_acao IN ('cancelar','processar') THEN
    alvo:=(p_dados->>'id')::uuid;
    UPDATE bigmais_exp.pendencias_teste_v1 SET estado=CASE p_acao WHEN 'cancelar' THEN 'cancelado' ELSE 'processado' END,encerrado_em=now(),encerrado_por=auth.uid()
      WHERE id=alvo AND pedido_pk=p.id AND estado=CASE p_acao WHEN 'cancelar' THEN 'aguardando' ELSE 'respondido' END;
    IF NOT FOUND THEN RAISE EXCEPTION 'Estado alterado; atualize a consulta'; END IF;
    RETURN jsonb_build_object('ok',true);
  END IF;
  RAISE EXCEPTION 'Operação inválida';
END $function$
$staff$;
 EXECUTE $cliente$CREATE OR REPLACE FUNCTION public.bigmais_dev_pendencias_cliente_v1(p_acao text, p_codigo text, p_escolhas jsonb DEFAULT '{}'::jsonb)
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
$cliente$;
END $patch$;
-- Homologação com dados já existentes, sem persistir emissão nem resposta.
DO $teste$
DECLARE u uuid; sess uuid; p bigint; i bigint; sku_original text; sku2 text; sku3 text; r jsonb; code text; q jsonb; negado boolean; antes bigint;
BEGIN
 SELECT count(*) INTO antes FROM bigmais_exp.pendencias_teste_v1;
 BEGIN
 SELECT a.auth_id,t.id INTO STRICT u,sess FROM bigmais_exp.acessos_auth_exp a JOIN auth.sessions t ON t.user_id=a.auth_id
 WHERE a.ativo AND a.perfil='admin' AND a.tipo_acesso='admin' AND 'consultar_pedidos_producao'=ANY(a.acoes) AND (t.not_after IS NULL OR t.not_after>now()) ORDER BY t.created_at DESC LIMIT 1;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u,'session_id',sess,'role','authenticated')::text,true);
 SELECT a.id,b.id,b.sku INTO STRICT p,i,sku_original FROM bigmais_exp.pedidos a JOIN bigmais_exp.pedidos_itens b ON b.pedido_pk=a.id WHERE a.arquivo_id IS NULL AND a.arquivado_em IS NULL AND a.status_origem<>'CANCELADO' AND b.qtd_original>=1 AND NOT EXISTS(SELECT 1 FROM bigmais_exp.pendencias_teste_v1 h WHERE h.pedido_pk=a.id AND h.estado IN ('aguardando','respondido')) LIMIT 1;
 SELECT min(x.sku),max(x.sku) INTO sku2,sku3 FROM (SELECT c.sku FROM bigmais_exp.produtos c WHERE c.sku<>sku_original GROUP BY c.sku HAVING count(*)=1 ORDER BY c.sku LIMIT 2) x;
 IF sku2=sku3 OR sku2 IS NULL THEN RAISE EXCEPTION 'Catálogo insuficiente'; END IF;
 r:=public.bigmais_dev_pendencias_staff_v1('skus',p,jsonb_build_object('skus',jsonb_build_array(sku2,sku3)));
 IF jsonb_array_length(r)<>2 THEN RAISE EXCEPTION 'Lote não retornou dois produtos'; END IF;
 q:=jsonb_build_object('minutos',20,'itens',jsonb_build_array(jsonb_build_object('id',i::text,'qtd',1,'preco',10,'sugestoes',jsonb_build_array(jsonb_build_object('sku',sku2,'qtd',1,'preco',11),jsonb_build_object('sku',sku3,'qtd',1,'preco',12)))));
 r:=public.bigmais_dev_pendencias_staff_v1('criar',p,q);code:=r->>'codigo';
 r:=public.bigmais_dev_pendencias_cliente_v1('consulta',code,'{}');
 IF jsonb_array_length(r->'itens'->0->'sugestoes')<>2 THEN RAISE EXCEPTION 'Alternativas não persistiram'; END IF;
 negado:=false; BEGIN PERFORM public.bigmais_dev_pendencias_cliente_v1('responder',code,jsonb_build_object(i::text,'alternativa:nao_oferecida')); EXCEPTION WHEN OTHERS THEN negado:=true; END;
 IF NOT negado THEN RAISE EXCEPTION 'Alternativa não oferecida aceita'; END IF;
 IF public.bigmais_dev_pendencias_cliente_v1('responder',code,jsonb_build_object(i::text,'alternativa:'||sku3))->>'estado'<>'respondido' THEN RAISE EXCEPTION 'Resposta alternativa falhou'; END IF;
 r:=public.bigmais_dev_pendencias_staff_v1('consulta',p,'{}');
 PERFORM public.bigmais_dev_pendencias_staff_v1('processar',p,jsonb_build_object('id',r->'historico'->0->>'id'));
 r:=public.bigmais_dev_pendencias_staff_v1('criar',p,q);code:=r->>'codigo';
 IF public.bigmais_dev_pendencias_cliente_v1('responder',code,jsonb_build_object(i::text,'outro:Outra marca'))->>'estado'<>'respondido' THEN RAISE EXCEPTION 'Pedido de alternativa falhou'; END IF;
 RAISE EXCEPTION USING ERRCODE='PZ003',MESSAGE='Reverter ensaio';
 EXCEPTION WHEN SQLSTATE 'PZ003' THEN NULL; END;
 IF (SELECT count(*) FROM bigmais_exp.pendencias_teste_v1)<>antes THEN RAISE EXCEPTION 'Ensaio persistiu'; END IF;
END $teste$;