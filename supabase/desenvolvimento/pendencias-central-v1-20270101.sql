-- Central de Pendências: exclusivamente no banco experimental.
-- A fila é uma projeção de leitura; não cria pendências nem altera designações.
CREATE FUNCTION bigmais_exp.pendencias_dev_candidatos_v1(p_pedido bigint)
RETURNS TABLE(item_id bigint, qtd numeric, sugestao_sku text, designacao_id bigint)
LANGUAGE sql STABLE SET search_path='' AS $fn$
  SELECT i.id,
    least(i.qtd_original,round(di.quantidade-di.quantidade_separada,3)),
    nullif(btrim(di.sugestao_sku),''),di.designacao_id
  FROM bigmais_exp.pedidos p
  JOIN bigmais_exp.pedidos_itens i ON i.pedido_pk=p.id
  JOIN bigmais_exp.producao_designacao_itens di ON di.item_id=i.id AND di.ativo AND NOT di.origem_superada
  JOIN bigmais_exp.producao_designacoes d ON d.id=di.designacao_id
  WHERE p.id=p_pedido AND p.arquivo_id IS NULL AND p.arquivado_em IS NULL
    AND p.status_origem=ANY(bigmais_exp.producao_status_elegiveis_v1())
    AND d.situacao NOT IN ('CANCELADA','CANCELADO')
    AND d.canal_inicio IS DISTINCT FROM 'ACOUGUE'
    AND d.loja_id=p.loja_id
    AND di.concluido_em IS NOT NULL AND di.quantidade_separada>=0
    AND di.quantidade>di.quantidade_separada AND i.qtd_original>0
    AND upper(btrim(coalesce(i.unidade,'')))=upper(btrim(coalesce(di.unidade,'')))
    -- Uma pequena diferença de peso não equivale automaticamente à ruptura.
    AND (di.quantidade_separada=0 OR upper(btrim(di.unidade)) IN ('UN','UNIDADE','UNIDADES')
      OR lower(coalesce(di.motivo_divergencia,'')) LIKE '%indispon%')
    AND least(i.qtd_original,round(di.quantidade-di.quantidade_separada,3))>0
    AND NOT EXISTS (
      SELECT 1 FROM bigmais_exp.pendencias_teste_v1 h
      CROSS JOIN LATERAL jsonb_array_elements(h.itens) x
      WHERE h.pedido_pk=p.id AND x->>'id'=i.id::text
        AND (h.estado IN ('respondido','processado') OR (h.estado='aguardando' AND h.expira_em>now()))
    );
$fn$;
REVOKE ALL ON FUNCTION bigmais_exp.pendencias_dev_candidatos_v1(bigint) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.bigmais_dev_pendencias_central_v1(p_acao text,p_dados jsonb DEFAULT '{}'::jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE
  v_dia date; v_loja text; v_estado text; v_pagina integer; v_busca text;
  v_pedido bigint; v_item bigint; v_original bigmais_exp.pedidos_itens%ROWTYPE; v_result jsonb;
  v_termo text; v_grupo text;
BEGIN
  PERFORM bigmais_exp.cargo_exigir_sessao_v1();
  IF NOT EXISTS (
    SELECT 1 FROM bigmais_exp.acessos_auth_exp a WHERE a.auth_id=auth.uid()
      AND a.ativo AND a.perfil='admin' AND a.tipo_acesso='admin'
      AND 'consultar_pedidos_producao'=ANY(a.acoes)
  ) THEN RAISE EXCEPTION 'Acesso restrito ao Admin de desenvolvimento' USING ERRCODE='42501'; END IF;
  IF jsonb_typeof(p_dados) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Filtros inválidos'; END IF;

  IF p_acao='fila' THEN
    v_dia:=coalesce(nullif(p_dados->>'dia','')::date,(now() AT TIME ZONE 'America/Sao_Paulo')::date);
    v_loja:=nullif(btrim(p_dados->>'loja'),'');
    v_estado:=coalesce(nullif(p_dados->>'estado',''),'todos');
    v_pagina:=coalesce((p_dados->>'pagina')::integer,0);
    IF v_pagina NOT BETWEEN 0 AND 1000 OR v_estado NOT IN ('todos','a_tratar','aguardando','respondido','processado','expirado','cancelado') OR length(coalesce(v_loja,''))>150
      THEN RAISE EXCEPTION 'Filtros inválidos'; END IF;
    WITH base AS MATERIALIZED (
      SELECT p.id,p.pedido_id,p.loja_id,p.data_prevista,p.status_origem
      FROM bigmais_exp.pedidos p
      WHERE p.data_prevista=v_dia AND p.arquivo_id IS NULL AND p.arquivado_em IS NULL
        AND (v_loja IS NULL OR p.loja_id=v_loja)
        AND bigmais_exp.pode_exp('consultar_pedidos_producao',p.loja_id)
    ), situacoes AS MATERIALIZED (
      SELECT b.id::text pedido_pk,b.pedido_id pedido,b.loja_id loja,b.data_prevista dia,b.status_origem status,
        CASE
          WHEN h.estado IN ('aguardando','respondido') THEN h.estado
          WHEN c.n>0 THEN 'a_tratar'
          ELSE h.estado
        END estado,
        CASE WHEN h.estado IN ('aguardando','respondido') THEN h.n WHEN c.n>0 THEN c.n ELSE h.n END itens,
        c.n candidatos,h.expira_em,h.criado_em
      FROM base b
      LEFT JOIN LATERAL (
        SELECT CASE WHEN t.estado='aguardando' AND t.expira_em<=now() THEN 'expirado'
          WHEN t.estado='aguardando' AND upper(coalesce(b.status_origem,''))='CANCELADO' THEN 'cancelado'
          ELSE t.estado END estado,
          jsonb_array_length(t.itens) n,t.expira_em,t.criado_em
        FROM bigmais_exp.pendencias_teste_v1 t WHERE t.pedido_pk=b.id
        ORDER BY CASE WHEN t.estado='aguardando' AND t.expira_em>now() THEN 0 WHEN t.estado='respondido' THEN 1 ELSE 2 END,
          t.criado_em DESC,t.id DESC LIMIT 1
      ) h ON true
      LEFT JOIN LATERAL (SELECT count(*)::integer n FROM bigmais_exp.pendencias_dev_candidatos_v1(b.id)) c ON true
      WHERE h.estado IS NOT NULL OR c.n>0
    ), filtradas AS MATERIALIZED (
      SELECT *,CASE estado WHEN 'respondido' THEN 0 WHEN 'a_tratar' THEN 1 WHEN 'aguardando' THEN 2 WHEN 'expirado' THEN 3 ELSE 4 END prioridade
      FROM situacoes WHERE v_estado='todos' OR estado=v_estado
    ), pagina AS (
      SELECT * FROM filtradas ORDER BY prioridade,criado_em DESC NULLS LAST,pedido_pk DESC LIMIT 30 OFFSET v_pagina*30
    )
    SELECT jsonb_build_object('dia',v_dia,'pagina',v_pagina,'total',(SELECT count(*) FROM filtradas),
      'contagens',coalesce((SELECT jsonb_object_agg(estado,n) FROM (SELECT estado,count(*) n FROM situacoes GROUP BY estado) x),'{}'::jsonb),
      'registros',coalesce((SELECT jsonb_agg(to_jsonb(x)-'prioridade' ORDER BY prioridade,criado_em DESC NULLS LAST,pedido_pk DESC) FROM pagina x),'[]'::jsonb))
    INTO v_result;
    RETURN v_result;
  ELSIF p_acao='buscar' THEN
    v_busca:=btrim(coalesce(p_dados->>'pedido',''));
    IF length(v_busca) NOT BETWEEN 1 AND 40 OR v_busca !~ '^[0-9A-Za-z._-]+$' THEN RAISE EXCEPTION 'Informe o número exato do pedido'; END IF;
    SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.dia DESC,x.loja),'[]'::jsonb) INTO v_result
    FROM (
      SELECT p.id::text pedido_pk,p.pedido_id pedido,p.loja_id loja,p.data_prevista dia,p.status_origem status
      FROM bigmais_exp.pedidos p WHERE p.pedido_id=v_busca AND p.arquivo_id IS NULL AND p.arquivado_em IS NULL
        AND bigmais_exp.pode_exp('consultar_pedidos_producao',p.loja_id)
      ORDER BY p.data_prevista DESC,p.loja_id LIMIT 30
    ) x;
    RETURN v_result;
  ELSIF p_acao IN ('preparar','sugestoes') THEN
    IF coalesce(p_dados->>'pedido_pk','') !~ '^[1-9][0-9]{0,17}$' THEN RAISE EXCEPTION 'Pedido inválido'; END IF;
    v_pedido:=(p_dados->>'pedido_pk')::bigint;
    IF NOT EXISTS (SELECT 1 FROM bigmais_exp.pedidos p WHERE p.id=v_pedido AND p.arquivo_id IS NULL AND p.arquivado_em IS NULL
      AND bigmais_exp.pode_exp('consultar_pedidos_producao',p.loja_id))
      THEN RAISE EXCEPTION 'Pedido não autorizado' USING ERRCODE='42501'; END IF;
    IF p_acao='preparar' THEN
      v_result:=public.bigmais_dev_pendencias_staff_v1('consulta',v_pedido,'{}');
      RETURN v_result||jsonb_build_object('candidatos',coalesce((
        SELECT jsonb_agg(jsonb_build_object('id',c.item_id::text,'qtd',c.qtd,'sugestao_sku',c.sugestao_sku,'designacao_id',c.designacao_id::text))
        FROM bigmais_exp.pendencias_dev_candidatos_v1(v_pedido) c
      ),'[]'::jsonb));
    END IF;
    IF coalesce(p_dados->>'item_id','') !~ '^[1-9][0-9]{0,17}$' THEN RAISE EXCEPTION 'Item inválido'; END IF;
    v_item:=(p_dados->>'item_id')::bigint;
    SELECT * INTO v_original FROM bigmais_exp.pedidos_itens WHERE id=v_item AND pedido_pk=v_pedido AND qtd_original>0;
    IF NOT FOUND THEN RAISE EXCEPTION 'Item não autorizado' USING ERRCODE='42501'; END IF;
    v_termo:=nullif(btrim(p_dados->>'termo'),'');
    IF v_termo IS NOT NULL AND length(v_termo) NOT BETWEEN 3 AND 80 THEN RAISE EXCEPTION 'Busque por 3 a 80 caracteres'; END IF;
    SELECT e.grupo INTO v_grupo FROM bigmais_exp.composicao_equivalencias_v1 e
    WHERE e.tipo='SKU' AND e.chave=v_original.sku AND e.ativo LIMIT 1;
    IF v_termo IS NULL THEN
      SELECT lower(w) INTO v_termo FROM regexp_split_to_table(coalesce(v_original.descricao,''),'[^[:alnum:]]+') WITH ORDINALITY t(w,n)
      WHERE length(w)>=3 AND lower(w) NOT IN ('com','sem','para','tipo','unidade','produto') ORDER BY n LIMIT 1;
    END IF;
    -- Sugestões são candidatos de catálogo, nunca evidência de estoque ou preço atual.
    WITH candidatos AS (
      SELECT c.sku,c.descricao,c.unidade,c.departamento,
        CASE WHEN v_grupo IS NOT NULL AND e.grupo=v_grupo THEN 'equivalencia' ELSE 'catalogo' END origem,
        CASE WHEN c.sku=v_termo OR c.ean=v_termo THEN 0
          WHEN v_grupo IS NOT NULL AND e.grupo=v_grupo THEN 1
          WHEN c.departamento=v_original.departamento AND c.unidade=v_original.unidade THEN 2 ELSE 3 END prioridade
      FROM bigmais_exp.produtos c
      LEFT JOIN bigmais_exp.composicao_equivalencias_v1 e ON e.tipo='SKU' AND e.chave=c.sku AND e.ativo
      WHERE c.sku IS NOT NULL AND c.sku<>v_original.sku
        AND (c.sku=v_termo OR c.ean=v_termo
          OR (v_grupo IS NOT NULL AND e.grupo=v_grupo)
          OR (v_termo IS NOT NULL AND strpos(lower(coalesce(c.descricao,'')),lower(v_termo))>0
            AND (p_dados->>'termo' IS NOT NULL OR c.departamento=v_original.departamento)))
        AND (SELECT count(*) FROM bigmais_exp.produtos z WHERE z.sku=c.sku)=1
      ORDER BY prioridade,c.descricao,c.sku LIMIT 12
    )
    SELECT coalesce(jsonb_agg(to_jsonb(x)-'prioridade' ORDER BY prioridade,descricao,sku),'[]'::jsonb) INTO v_result FROM candidatos x;
    RETURN v_result;
  END IF;
  RAISE EXCEPTION 'Operação inválida';
END $fn$;
REVOKE ALL ON FUNCTION public.bigmais_dev_pendencias_central_v1(text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_dev_pendencias_central_v1(text,jsonb) TO authenticated;

-- Evita novo envio antes de conferir resposta anterior; permanece possível cancelar
-- ou emitir de novo após expiração/conferência. Preserva a RPC e os privilégios.
DO $patch$
DECLARE v text; n text;
BEGIN
 v:=pg_get_functiondef('public.bigmais_dev_pendencias_staff_v1(text,bigint,jsonb)'::regprocedure);
 n:=replace(v, '    codigo:=replace(gen_random_uuid()::text,''-'','''');',
 '    IF EXISTS (SELECT 1 FROM bigmais_exp.pendencias_teste_v1 WHERE pedido_pk=p.id AND estado=''respondido'') THEN RAISE EXCEPTION ''Confira as respostas anteriores antes de emitir outro link.''; END IF;
    codigo:=replace(gen_random_uuid()::text,''-'','''');');
 IF n=v THEN RAISE EXCEPTION 'Contrato de emissão divergiu'; END IF;
 EXECUTE n;
END $patch$;
-- Teste de leitura e controle de acesso; não grava pedidos nem designações.
DO $teste$
DECLARE a uuid; s uuid; v_pedido bigint; v_item bigint; v_num text; v_dia date; r jsonb; negado boolean:=false; v_count integer;
BEGIN
 IF has_function_privilege('anon','public.bigmais_dev_pendencias_central_v1(text,jsonb)','EXECUTE')
 OR has_function_privilege('authenticated','bigmais_exp.pendencias_dev_candidatos_v1(bigint)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.bigmais_dev_pendencias_central_v1(text,jsonb)','EXECUTE') THEN RAISE EXCEPTION 'Privilégios incorretos'; END IF;
 SELECT x.auth_id,t.id INTO STRICT a,s FROM bigmais_exp.acessos_auth_exp x JOIN auth.sessions t ON t.user_id=x.auth_id
 WHERE x.ativo AND x.perfil='admin' AND x.tipo_acesso='admin' AND 'consultar_pedidos_producao'=ANY(x.acoes)
 AND (t.not_after IS NULL OR t.not_after>now()) ORDER BY t.created_at DESC LIMIT 1;
 PERFORM set_config('request.jwt.claim.sub',a::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',a,'session_id',gen_random_uuid(),'role','authenticated')::text,true);
 BEGIN PERFORM public.bigmais_dev_pendencias_central_v1('fila','{}'); EXCEPTION WHEN insufficient_privilege THEN negado:=true; END;
 IF NOT negado THEN RAISE EXCEPTION 'Sessão inválida aceita'; END IF;
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',a,'session_id',s,'role','authenticated')::text,true);
 SELECT p.id,p.pedido_id,p.data_prevista,c.item_id INTO STRICT v_pedido,v_num,v_dia,v_item
 FROM bigmais_exp.pedidos p CROSS JOIN LATERAL bigmais_exp.pendencias_dev_candidatos_v1(p.id) c
 WHERE bigmais_exp.pode_exp('consultar_pedidos_producao',p.loja_id) ORDER BY p.id DESC LIMIT 1;
 r:=public.bigmais_dev_pendencias_central_v1('buscar',jsonb_build_object('pedido',v_num));
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r) x WHERE x->>'pedido_pk'=v_pedido::text) THEN RAISE EXCEPTION 'Busca não localizou pedido'; END IF;
 r:=public.bigmais_dev_pendencias_central_v1('preparar',jsonb_build_object('pedido_pk',v_pedido::text));
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'candidatos') x WHERE x->>'id'=v_item::text AND (x->>'qtd')::numeric>0) THEN RAISE EXCEPTION 'Candidato ausente'; END IF;
 r:=public.bigmais_dev_pendencias_central_v1('fila',jsonb_build_object('dia',v_dia,'estado','a_tratar','pagina',0));
 IF coalesce((r->>'total')::integer,0)<1 OR jsonb_array_length(r->'registros')>30 THEN RAISE EXCEPTION 'Fila inválida'; END IF;
 r:=public.bigmais_dev_pendencias_central_v1('sugestoes',jsonb_build_object('pedido_pk',v_pedido::text,'item_id',v_item::text));
 IF jsonb_typeof(r)<>'array' OR jsonb_array_length(r)>12 THEN RAISE EXCEPTION 'Busca de sugestões inválida'; END IF;
END $teste$;
