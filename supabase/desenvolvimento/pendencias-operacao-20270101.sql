-- Exclusivo DEV. O código recuperável é cifrado no banco; a chave aleatória fica no Vault.
ALTER TABLE bigmais_exp.pendencias_teste_v1 ADD COLUMN codigo_cifrado bytea;
CREATE TABLE bigmais_exp.pendencias_dev_contatos_v1(
 loja_id text PRIMARY KEY REFERENCES bigmais_exp.lojas(id),
 telefone text NOT NULL CHECK(telefone ~ '^55[1-9][0-9]{9,10}$'),
 atualizado_por uuid NOT NULL, atualizado_em timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE bigmais_exp.pendencias_dev_contatos_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON bigmais_exp.pendencias_dev_contatos_v1 FROM PUBLIC,anon,authenticated;
DO $key$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM vault.secrets WHERE name='pendencias_dev_recuperacao_v1') THEN
  PERFORM vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'pendencias_dev_recuperacao_v1','Chave de recuperação de links DEV');
 END IF;
END $key$;
CREATE FUNCTION bigmais_exp.pendencias_dev_chave_v1() RETURNS text LANGUAGE sql STABLE SET search_path='' AS $fn$
 SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name='pendencias_dev_recuperacao_v1';
$fn$;
REVOKE ALL ON FUNCTION bigmais_exp.pendencias_dev_chave_v1() FROM PUBLIC,anon,authenticated;
DO $patch$ BEGIN
 IF md5(pg_get_functiondef('public.bigmais_dev_pendencias_staff_v1(text,bigint,jsonb)'::regprocedure))<>'cb30668b813ea087b8443162c6786fd5' OR md5(pg_get_functiondef('public.bigmais_dev_pendencias_cliente_v1(text,text,jsonb)'::regprocedure))<>'ba40cd689d45fc84d789b6f88352dbdc' THEN RAISE EXCEPTION 'Contrato divergiu'; END IF;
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
  IF p_acao='contatos' THEN
    RETURN jsonb_build_object('telefone_cliente',(SELECT nullif(btrim(c.dados->>'telefone'),'') FROM bigmais_exp.pedidos_clientes_posvenda_v1 c WHERE c.pedido_pk=p.id AND c.importacao_id=p.ultima_importacao_id),
      'telefone_setor',(SELECT telefone FROM bigmais_exp.pendencias_dev_contatos_v1 WHERE loja_id=p.loja_id),
      'pode_configurar',EXISTS(SELECT 1 FROM bigmais_exp.acessos_auth_exp a WHERE a.auth_id=auth.uid() AND a.ativo AND a.perfil='admin' AND a.tipo_acesso='admin'));
  ELSIF p_acao='configurar_setor' THEN
    IF NOT EXISTS(SELECT 1 FROM bigmais_exp.acessos_auth_exp a WHERE a.auth_id=auth.uid() AND a.ativo AND a.perfil='admin' AND a.tipo_acesso='admin') THEN RAISE EXCEPTION 'Configuração restrita ao Admin' USING ERRCODE='42501'; END IF;
    IF coalesce(p_dados->>'telefone','') !~ '^55[1-9][0-9]{9,10}$' THEN RAISE EXCEPTION 'Telefone inválido; informe DDD e número brasileiro'; END IF;
    INSERT INTO bigmais_exp.pendencias_dev_contatos_v1(loja_id,telefone,atualizado_por)
      VALUES(p.loja_id,p_dados->>'telefone',auth.uid()) ON CONFLICT(loja_id) DO UPDATE SET telefone=excluded.telefone,atualizado_por=excluded.atualizado_por,atualizado_em=clock_timestamp();
    RETURN jsonb_build_object('ok',true);
  ELSIF p_acao='recuperar' THEN
    IF upper(coalesce(p.status_origem,''))='CANCELADO' THEN RAISE EXCEPTION 'Pedido cancelado'; END IF;
    alvo:=(p_dados->>'id')::uuid;
    SELECT * INTO r FROM bigmais_exp.pendencias_teste_v1 WHERE id=alvo AND pedido_pk=p.id AND loja=p.loja_id AND estado='aguardando' AND expira_em>clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Link não está vigente'; END IF;
    IF r.codigo_cifrado IS NULL THEN
      IF p_dados->>'renovar_legado' IS DISTINCT FROM 'true' THEN RETURN jsonb_build_object('estado','legado'); END IF;
      codigo:=replace(gen_random_uuid()::text,'-','');
      UPDATE bigmais_exp.pendencias_teste_v1 SET token_hash=encode(sha256(convert_to(codigo,'UTF8')),'hex'),codigo_cifrado=extensions.pgp_sym_encrypt(codigo,bigmais_exp.pendencias_dev_chave_v1()) WHERE id=r.id;
    ELSE
      codigo:=extensions.pgp_sym_decrypt(r.codigo_cifrado,bigmais_exp.pendencias_dev_chave_v1());
      IF encode(sha256(convert_to(codigo,'UTF8')),'hex')<>r.token_hash THEN RAISE EXCEPTION 'Código inconsistente'; END IF;
    END IF;
    RETURN jsonb_build_object('codigo',codigo,'id',r.id,'expira_em',r.expira_em);
  ELSIF p_acao='consulta' THEN
    RETURN jsonb_build_object('pedido',p.pedido_id,'loja',coalesce((SELECT 'Loja '||l.numero||' - '||l.nome FROM bigmais_exp.lojas l WHERE l.id=p.loja_id),p.loja_id),'status',p.status_origem,'data',p.data_prevista,'preferencia',p.opcao_troca,
      'itens',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',a.id::text,'sku',a.sku,'descricao',a.descricao,'unidade',a.unidade,'qtd',a.qtd_original,'preco',a.preco_venda) ORDER BY a.descricao,a.id) FROM bigmais_exp.pedidos_itens a WHERE a.pedido_pk=p.id AND a.qtd_original>0),'[]'::jsonb),
      'historico',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',t.id,'estado',CASE WHEN t.estado='aguardando' AND t.expira_em<=now() THEN 'expirado' ELSE t.estado END,'criado_em',t.criado_em,'expira_em',t.expira_em,'itens',t.itens,'escolhas',t.escolhas,'respondido_em',t.respondido_em,'recuperavel',t.codigo_cifrado IS NOT NULL) ORDER BY t.criado_em DESC) FROM (SELECT * FROM bigmais_exp.pendencias_teste_v1 WHERE pedido_pk=p.id ORDER BY criado_em DESC LIMIT 20) t),'[]'::jsonb));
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
    INSERT INTO bigmais_exp.pendencias_teste_v1(pedido_pk,loja,pedido,token_hash,itens,criado_por,expira_em,codigo_cifrado)
      VALUES(p.id,p.loja_id,p.pedido_id,encode(sha256(convert_to(codigo,'UTF8')),'hex'),itens,auth.uid(),now()+make_interval(mins=>prazo),extensions.pgp_sym_encrypt(codigo,bigmais_exp.pendencias_dev_chave_v1())) RETURNING * INTO r;
    RETURN jsonb_build_object('codigo',codigo,'id',r.id,'expira_em',r.expira_em);
  ELSIF p_acao IN ('cancelar','processar') THEN
    alvo:=(p_dados->>'id')::uuid;
    UPDATE bigmais_exp.pendencias_teste_v1 SET estado=CASE p_acao WHEN 'cancelar' THEN 'cancelado' ELSE 'processado' END,codigo_cifrado=NULL,encerrado_em=now(),encerrado_por=auth.uid()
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
      RETURN jsonb_build_object('estado','ja_respondido','respondido_em',r.respondido_em,'pedido',r.pedido,'telefone_setor',(SELECT telefone FROM bigmais_exp.pendencias_dev_contatos_v1 WHERE loja_id=r.loja));
    END IF;
    RETURN jsonb_build_object('estado','respondido','respondido_em',r.respondido_em,'pedido',r.pedido,'telefone_setor',(SELECT telefone FROM bigmais_exp.pendencias_dev_contatos_v1 WHERE loja_id=r.loja));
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
  UPDATE bigmais_exp.pendencias_teste_v1 SET estado='respondido',escolhas=p_escolhas,respondido_em=now(),codigo_cifrado=NULL WHERE id=r.id;
  RETURN jsonb_build_object('estado','respondido','pedido',r.pedido,'telefone_setor',(SELECT telefone FROM bigmais_exp.pendencias_dev_contatos_v1 WHERE loja_id=r.loja));
END $function$
$cliente$;
END $patch$;
-- Leitura exclusiva para conferência. Não usa as RPCs de gestão e não expõe telefone ou token.
CREATE FUNCTION public.bigmais_dev_pendencias_conferencia_v1(p_acao text,p_dados jsonb DEFAULT '{}'::jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET statement_timeout='10s' AS $fn$
DECLARE a bigmais_exp.acessos_auth_exp%ROWTYPE; v_dia date; v_loja text; v_pagina integer; v_pedido text; v_pk bigint; v_result jsonb;
BEGIN
 PERFORM bigmais_exp.cargo_exigir_sessao_v1();
 SELECT * INTO a FROM bigmais_exp.acessos_auth_exp WHERE auth_id=auth.uid() AND ativo;
 IF NOT FOUND OR NOT ((a.perfil='admin' AND a.tipo_acesso='admin') OR
  (a.tipo_acesso='operacional' AND a.perfil IN ('atendimento','financeiro') AND 'consultar_designacoes_producao'=ANY(a.acoes) AND 'conferir_retiradas_producao'=ANY(a.acoes))) THEN RAISE EXCEPTION 'Conferência não autorizada' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(p_dados) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Filtros inválidos'; END IF;
 IF p_acao='fila' THEN
  v_dia:=coalesce(nullif(p_dados->>'dia','')::date,(now() AT TIME ZONE 'America/Sao_Paulo')::date);
  v_loja:=nullif(p_dados->>'loja','');v_pedido:=nullif(btrim(p_dados->>'pedido'),'');v_pagina:=coalesce((p_dados->>'pagina')::integer,0);
  IF v_pagina NOT BETWEEN 0 AND 1000 OR (v_pedido IS NOT NULL AND v_pedido !~ '^[0-9]{1,20}$') THEN RAISE EXCEPTION 'Filtros inválidos'; END IF;
  WITH base AS MATERIALIZED (
   SELECT p.id::text pedido_pk,p.pedido_id pedido,'Loja '||l.numero||' - '||l.nome loja,p.data_prevista dia,h.estado,h.respondido_em,jsonb_array_length(h.itens) itens
   FROM bigmais_exp.pedidos p JOIN bigmais_exp.lojas l ON l.id=p.loja_id
   JOIN LATERAL(SELECT t.estado,t.respondido_em,t.itens FROM bigmais_exp.pendencias_teste_v1 t WHERE t.pedido_pk=p.id AND t.loja=p.loja_id AND t.estado IN ('respondido','processado') ORDER BY (t.estado='respondido') DESC,t.respondido_em DESC NULLS LAST,t.id DESC LIMIT 1) h ON true
   WHERE p.arquivo_id IS NULL AND p.arquivado_em IS NULL AND upper(coalesce(p.status_origem,''))<>'CANCELADO'
    AND (CASE WHEN v_pedido IS NULL THEN p.data_prevista=v_dia ELSE p.pedido_id=v_pedido END)
    AND (v_loja IS NULL OR p.loja_id=v_loja)
    AND (a.perfil='admin' OR p.loja_id=a.loja_id OR p.loja_id=ANY(a.lojas_adicionais))
  ), pag AS (SELECT * FROM base ORDER BY (estado='respondido') DESC,respondido_em DESC NULLS LAST,pedido_pk DESC LIMIT 30 OFFSET v_pagina*30)
  SELECT jsonb_build_object('total',(SELECT count(*) FROM base),'registros',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY (estado='respondido') DESC,respondido_em DESC NULLS LAST,pedido_pk DESC) FROM pag x),'[]'::jsonb)) INTO v_result;
  RETURN v_result;
 ELSIF p_acao='detalhe' THEN
  IF coalesce(p_dados->>'pedido_pk','') !~ '^[1-9][0-9]{0,17}$' THEN RAISE EXCEPTION 'Pedido inválido'; END IF;
  v_pk:=(p_dados->>'pedido_pk')::bigint;
  SELECT jsonb_build_object('pedido',p.pedido_id,'loja','Loja '||l.numero||' - '||l.nome,'historico',coalesce((SELECT jsonb_agg(to_jsonb(h) ORDER BY (h.estado='respondido') DESC,h.respondido_em DESC NULLS LAST,h.id DESC) FROM (
   SELECT t.id,t.estado,t.itens,t.escolhas,t.respondido_em,t.expira_em FROM bigmais_exp.pendencias_teste_v1 t WHERE t.pedido_pk=p.id AND t.loja=p.loja_id AND t.estado IN ('respondido','processado') ORDER BY (t.estado='respondido') DESC,t.respondido_em DESC NULLS LAST,t.id DESC LIMIT 20
  ) h),'[]'::jsonb))
  INTO v_result FROM bigmais_exp.pedidos p JOIN bigmais_exp.lojas l ON l.id=p.loja_id
  WHERE p.id=v_pk AND p.arquivo_id IS NULL AND p.arquivado_em IS NULL AND upper(coalesce(p.status_origem,''))<>'CANCELADO' AND (a.perfil='admin' OR p.loja_id=a.loja_id OR p.loja_id=ANY(a.lojas_adicionais));
  IF v_result IS NULL THEN RAISE EXCEPTION 'Pedido não autorizado' USING ERRCODE='42501'; END IF;
  RETURN v_result;
 END IF;
 RAISE EXCEPTION 'Operação inválida';
END $fn$;
REVOKE ALL ON FUNCTION public.bigmais_dev_pendencias_conferencia_v1(text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_dev_pendencias_conferencia_v1(text,jsonb) TO authenticated;
-- Ensaio transacional: sem contatos reais, sem enviar mensagens, sem persistir registros.
DO $teste$
DECLARE u uuid; sess uuid; p bigint; l text; item_id bigint; code text; v_id uuid; r jsonb; res jsonb; antes bigint; negado boolean;
BEGIN
 SELECT count(*) INTO antes FROM bigmais_exp.pendencias_teste_v1;
 IF has_function_privilege('anon','public.bigmais_dev_pendencias_conferencia_v1(text,jsonb)','EXECUTE') OR has_function_privilege('authenticated','bigmais_exp.pendencias_dev_chave_v1()','EXECUTE') OR has_table_privilege('authenticated','bigmais_exp.pendencias_teste_v1','SELECT') THEN RAISE EXCEPTION 'Exposição indevida'; END IF;
 BEGIN
  SELECT a.auth_id,t.id INTO STRICT u,sess FROM bigmais_exp.acessos_auth_exp a JOIN auth.sessions t ON t.user_id=a.auth_id WHERE a.ativo AND a.perfil='admin' AND a.tipo_acesso='admin' AND 'consultar_pedidos_producao'=ANY(a.acoes) AND (t.not_after IS NULL OR t.not_after>now()) ORDER BY t.created_at DESC LIMIT 1;
  PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u,'session_id',sess,'role','authenticated')::text,true);
  SELECT p1.id,p1.loja_id,i.id INTO STRICT p,l,item_id FROM bigmais_exp.pedidos p1 JOIN bigmais_exp.pedidos_itens i ON i.pedido_pk=p1.id WHERE p1.arquivo_id IS NULL AND p1.arquivado_em IS NULL AND upper(coalesce(p1.status_origem,''))<>'CANCELADO' AND i.qtd_original>=1 AND NOT EXISTS(SELECT 1 FROM bigmais_exp.pendencias_teste_v1 h WHERE h.pedido_pk=p1.id AND h.estado IN ('aguardando','respondido')) LIMIT 1;
  r:=public.bigmais_dev_pendencias_staff_v1('criar',p,jsonb_build_object('minutos',20,'itens',jsonb_build_array(jsonb_build_object('id',item_id::text,'qtd',1,'preco',10))));
  code:=r->>'codigo';v_id:=(r->>'id')::uuid;
  res:=public.bigmais_dev_pendencias_staff_v1('recuperar',p,jsonb_build_object('id',v_id));
  IF res->>'codigo' IS DISTINCT FROM code OR res->>'expira_em' IS DISTINCT FROM r->>'expira_em' THEN RAISE EXCEPTION 'Recuperação divergiu'; END IF;
  res:=public.bigmais_dev_pendencias_staff_v1('consulta',p,'{}');
  IF res::text LIKE '%'||code||'%' THEN RAISE EXCEPTION 'Código exposto no histórico'; END IF;
  -- Simula link anterior sem código recuperável e verifica rotação sem aumentar prazo.
  UPDATE bigmais_exp.pendencias_teste_v1 SET codigo_cifrado=NULL WHERE pendencias_teste_v1.id=v_id;
  res:=public.bigmais_dev_pendencias_staff_v1('recuperar',p,jsonb_build_object('id',v_id));
  IF res->>'estado'<>'legado' THEN RAISE EXCEPTION 'Legado não detectado'; END IF;
  res:=public.bigmais_dev_pendencias_staff_v1('recuperar',p,jsonb_build_object('id',v_id,'renovar_legado',true));
  IF res->>'codigo'=code OR res->>'expira_em' IS DISTINCT FROM r->>'expira_em' THEN RAISE EXCEPTION 'Rotação inválida'; END IF;
  IF public.bigmais_dev_pendencias_cliente_v1('consulta',code,'{}')->>'estado'<>'indisponivel' THEN RAISE EXCEPTION 'Link anterior válido'; END IF;
  code:=res->>'codigo';
  IF public.bigmais_dev_pendencias_cliente_v1('responder',code,jsonb_build_object(item_id::text,'retirar'))->>'estado'<>'respondido' THEN RAISE EXCEPTION 'Resposta falhou'; END IF;
  res:=public.bigmais_dev_pendencias_conferencia_v1('detalhe',jsonb_build_object('pedido_pk',p::text));
  IF jsonb_array_length(res->'historico')<1 OR res::text LIKE '%'||code||'%' OR res::text LIKE '%telefone%' THEN RAISE EXCEPTION 'Conferência inválida'; END IF;
  negado:=false;BEGIN PERFORM public.bigmais_dev_pendencias_staff_v1('recuperar',p,jsonb_build_object('id',v_id));EXCEPTION WHEN OTHERS THEN negado:=true;END;
  IF NOT negado THEN RAISE EXCEPTION 'Recuperação após resposta'; END IF;
  RAISE EXCEPTION USING ERRCODE='PZ006',MESSAGE='Reverter ensaio';
 EXCEPTION WHEN SQLSTATE 'PZ006' THEN NULL; END;
 IF (SELECT count(*) FROM bigmais_exp.pendencias_teste_v1)<>antes THEN RAISE EXCEPTION 'Ensaio persistiu'; END IF;
END $teste$;
