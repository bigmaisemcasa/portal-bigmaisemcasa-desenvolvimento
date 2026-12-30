-- Exclusivo do Supabase experimental. Não aplicar na produção.
BEGIN;
CREATE TABLE bigmais_exp.pendencias_teste_v1 (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  pedido_pk bigint NOT NULL,
  loja text NOT NULL,
  pedido text NOT NULL,
  token_hash text NOT NULL UNIQUE,
  itens jsonb NOT NULL CHECK (jsonb_typeof(itens) = 'array'),
  criado_por uuid NOT NULL,
  criado_em timestamptz NOT NULL DEFAULT now(),
  expira_em timestamptz NOT NULL,
  estado text NOT NULL DEFAULT 'aguardando' CHECK (estado IN ('aguardando','respondido','cancelado','processado')),
  escolhas jsonb,
  respondido_em timestamptz,
  encerrado_em timestamptz,
  encerrado_por uuid
);
ALTER TABLE bigmais_exp.pendencias_teste_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON bigmais_exp.pendencias_teste_v1 FROM PUBLIC, anon, authenticated;
CREATE UNIQUE INDEX pendencias_teste_aberta_v1 ON bigmais_exp.pendencias_teste_v1(pedido_pk) WHERE estado='aguardando';
CREATE INDEX pendencias_teste_pedido_v1 ON bigmais_exp.pendencias_teste_v1(pedido_pk, criado_em DESC);
CREATE FUNCTION public.bigmais_dev_pendencias_staff_v1(p_acao text,p_pedido bigint,p_dados jsonb DEFAULT '{}'::jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE p bigmais_exp.pedidos%ROWTYPE; i bigmais_exp.pedidos_itens%ROWTYPE; c bigmais_exp.produtos%ROWTYPE;
  r bigmais_exp.pendencias_teste_v1%ROWTYPE; x jsonb; itens jsonb:='[]'; sug jsonb; qtd numeric; preco numeric;
  q_sug numeric; preco_sug numeric; codigo text; prazo integer; sku_sug text; alvo uuid; n integer;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (SELECT 1 FROM bigmais_exp.acessos_auth_exp a WHERE a.auth_id=auth.uid() AND a.ativo AND a.perfil='admin') THEN
    RAISE EXCEPTION 'Acesso restrito ao Admin de desenvolvimento' USING ERRCODE='42501';
  END IF;
  SELECT * INTO p FROM bigmais_exp.pedidos WHERE id=p_pedido AND arquivado_em IS NULL;
  IF NOT FOUND OR NOT bigmais_exp.pode_exp('consultar_pedidos_producao',p.loja_id) THEN
    RAISE EXCEPTION 'Pedido não autorizado' USING ERRCODE='42501';
  END IF;
  IF p_acao='consulta' THEN
    RETURN jsonb_build_object('pedido',p.pedido_id,'loja',p.loja_id,'status',p.status_origem,'data',p.data_prevista,'preferencia',p.opcao_troca,
      'itens',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',a.id::text,'sku',a.sku,'descricao',a.descricao,'unidade',a.unidade,'qtd',a.qtd_original,'preco',a.preco_venda) ORDER BY a.descricao,a.id) FROM bigmais_exp.pedidos_itens a WHERE a.pedido_pk=p.id AND a.qtd_original>0),'[]'::jsonb),
      'historico',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',t.id,'estado',CASE WHEN t.estado='aguardando' AND t.expira_em<=now() THEN 'expirado' ELSE t.estado END,'criado_em',t.criado_em,'expira_em',t.expira_em,'itens',t.itens,'escolhas',t.escolhas,'respondido_em',t.respondido_em) ORDER BY t.criado_em DESC) FROM (SELECT * FROM bigmais_exp.pendencias_teste_v1 WHERE pedido_pk=p.id ORDER BY criado_em DESC LIMIT 20) t),'[]'::jsonb));
  ELSIF p_acao='sku' THEN
    IF length(COALESCE(p_dados->>'sku','')) NOT BETWEEN 1 AND 40 THEN RAISE EXCEPTION 'SKU inválido'; END IF;
    SELECT count(*) INTO n FROM bigmais_exp.produtos WHERE sku=p_dados->>'sku';
    IF n<>1 THEN RAISE EXCEPTION 'SKU ausente ou ambíguo no catálogo'; END IF;
    SELECT * INTO c FROM bigmais_exp.produtos WHERE sku=p_dados->>'sku';
    RETURN jsonb_build_object('sku',c.sku,'descricao',c.descricao,'unidade',c.unidade);
  ELSIF p_acao='criar' THEN
    IF upper(coalesce(p.status_origem,''))='CANCELADO' THEN RAISE EXCEPTION 'Pedido cancelado'; END IF;
    IF jsonb_typeof(p_dados->'itens') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Selecione itens'; END IF;
    IF jsonb_array_length(p_dados->'itens') NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Selecione de 1 a 100 itens'; END IF;
    prazo:=(p_dados->>'minutos')::integer;
    IF prazo IS NULL OR prazo NOT BETWEEN 5 AND 1440 THEN RAISE EXCEPTION 'Prazo inválido'; END IF;
    FOR x IN SELECT value FROM jsonb_array_elements(p_dados->'itens') LOOP
      SELECT * INTO i FROM bigmais_exp.pedidos_itens WHERE pedido_pk=p.id AND id=(x->>'id')::bigint AND qtd_original>0;
      IF NOT FOUND OR EXISTS (SELECT 1 FROM jsonb_array_elements(itens) e WHERE e->>'id'=x->>'id') THEN RAISE EXCEPTION 'Item inválido ou repetido'; END IF;
      qtd:=(x->>'qtd')::numeric; preco:=(x->>'preco')::numeric;
      IF qtd IS NULL OR qtd<=0 OR qtd>i.qtd_original OR qtd<>round(qtd,3) OR preco IS NULL OR preco<0 OR preco>100000 OR preco<>round(preco,2) THEN RAISE EXCEPTION 'Confira quantidade e preço original'; END IF;
      IF upper(coalesce(i.unidade,'')) IN ('UN','UNIDADE','UNIDADES') AND qtd<>trunc(qtd) THEN RAISE EXCEPTION 'Quantidade por unidade deve ser inteira'; END IF;
      sug:=NULL; sku_sug:=nullif(trim(x->>'sku_sug'),'');
      IF sku_sug IS NOT NULL THEN
        SELECT count(*) INTO n FROM bigmais_exp.produtos WHERE sku=sku_sug;
        IF n<>1 OR sku_sug=i.sku THEN RAISE EXCEPTION 'Sugestão inválida ou ambígua'; END IF;
        SELECT * INTO c FROM bigmais_exp.produtos WHERE sku=sku_sug;
        q_sug:=(x->>'qtd_sug')::numeric; preco_sug:=(x->>'preco_sug')::numeric;
        IF q_sug IS NULL OR q_sug<=0 OR q_sug>10000 OR q_sug<>round(q_sug,3) OR preco_sug IS NULL OR preco_sug<0 OR preco_sug>100000 OR preco_sug<>round(preco_sug,2) THEN RAISE EXCEPTION 'Confira quantidade e preço da sugestão'; END IF;
        IF upper(coalesce(c.unidade,'')) IN ('UN','UNIDADE','UNIDADES') AND q_sug<>trunc(q_sug) THEN RAISE EXCEPTION 'Quantidade da sugestão deve ser inteira'; END IF;
        sug:=jsonb_build_object('sku',c.sku,'descricao',c.descricao,'unidade',c.unidade,'qtd',q_sug,'preco',preco_sug);
      END IF;
      itens:=itens||jsonb_build_array(jsonb_build_object('id',i.id::text,'sku',i.sku,'descricao',i.descricao,'unidade',i.unidade,'qtd',qtd,'preco',preco,'sugestao',sug));
    END LOOP;
    PERFORM pg_advisory_xact_lock(84321,hashtext(p.id::text));
    UPDATE bigmais_exp.pendencias_teste_v1 SET estado='cancelado',encerrado_em=now(),encerrado_por=auth.uid()
      WHERE pedido_pk=p.id AND estado='aguardando' AND expira_em<=now();
    IF EXISTS (SELECT 1 FROM bigmais_exp.pendencias_teste_v1 WHERE pedido_pk=p.id AND estado='aguardando') THEN RAISE EXCEPTION 'Já existe um link aguardando resposta. Cancele-o antes de emitir outro.'; END IF;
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
END $$;
REVOKE ALL ON FUNCTION public.bigmais_dev_pendencias_staff_v1(text,bigint,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_dev_pendencias_staff_v1(text,bigint,jsonb) TO authenticated;
CREATE FUNCTION public.bigmais_dev_pendencias_cliente_v1(p_acao text,p_codigo text,p_escolhas jsonb DEFAULT '{}'::jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE r bigmais_exp.pendencias_teste_v1%ROWTYPE; i jsonb; escolha text;
BEGIN
  IF p_codigo IS NULL OR p_codigo !~ '^[0-9a-f]{32}$' OR p_acao NOT IN ('consulta','responder') THEN RETURN jsonb_build_object('estado','indisponivel'); END IF;
  IF p_acao='responder' THEN
    SELECT * INTO r FROM bigmais_exp.pendencias_teste_v1 WHERE token_hash=encode(sha256(convert_to(p_codigo,'UTF8')),'hex') FOR UPDATE;
  ELSE
    SELECT * INTO r FROM bigmais_exp.pendencias_teste_v1 WHERE token_hash=encode(sha256(convert_to(p_codigo,'UTF8')),'hex');
  END IF;
  IF NOT FOUND OR r.estado='cancelado' OR r.expira_em<=now() THEN RETURN jsonb_build_object('estado','indisponivel'); END IF;
  IF r.estado IN ('respondido','processado') THEN RETURN jsonb_build_object('estado','respondido','respondido_em',r.respondido_em); END IF;
  IF p_acao='consulta' THEN RETURN jsonb_build_object('estado','aguardando','pedido',r.pedido,'expira_em',r.expira_em,'itens',r.itens); END IF;
  IF jsonb_typeof(p_escolhas) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Escolhas inválidas'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(p_escolhas))<>jsonb_array_length(r.itens) THEN RAISE EXCEPTION 'Responda todos os itens'; END IF;
  FOR i IN SELECT value FROM jsonb_array_elements(r.itens) LOOP
    escolha:=p_escolhas->>(i->>'id');
    IF escolha IS NULL OR escolha NOT IN ('aceitar','retirar') OR (escolha='aceitar' AND i->'sugestao'='null'::jsonb) THEN RAISE EXCEPTION 'Escolha inválida'; END IF;
  END LOOP;
  UPDATE bigmais_exp.pendencias_teste_v1 SET estado='respondido',escolhas=p_escolhas,respondido_em=now() WHERE id=r.id;
  RETURN jsonb_build_object('estado','respondido');
END $$;
REVOKE ALL ON FUNCTION public.bigmais_dev_pendencias_cliente_v1(text,text,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_dev_pendencias_cliente_v1(text,text,jsonb) TO anon,authenticated;
COMMIT;