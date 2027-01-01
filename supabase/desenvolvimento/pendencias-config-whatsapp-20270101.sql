-- DEV: configura o mesmo contato já utilizado pelo retorno público, sem depender de pedido.
DO $patch$ BEGIN
 IF md5(pg_get_functiondef('public.bigmais_dev_pendencias_central_v1(text,jsonb)'::regprocedure))<>'dc789d4e9403bf7e586b93526d90c555' THEN RAISE EXCEPTION 'Definição divergiu'; END IF;
 EXECUTE $rpc$CREATE OR REPLACE FUNCTION public.bigmais_dev_pendencias_central_v1(p_acao text, p_dados jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_dia date; v_loja text; v_estado text; v_pagina integer; v_busca text;
  v_pedido bigint; v_item bigint; v_original bigmais_exp.pedidos_itens%ROWTYPE; v_result jsonb;
  v_termo text; v_grupo text;
BEGIN
  PERFORM bigmais_exp.pendencias_dev_exigir_gestao_v1();
  IF jsonb_typeof(p_dados) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Filtros inválidos'; END IF;

  IF p_acao IN ('contatos_setor','salvar_contato_setor') THEN
    IF NOT EXISTS(SELECT 1 FROM bigmais_exp.acessos_auth_exp a WHERE a.auth_id=auth.uid() AND a.ativo AND a.perfil='admin' AND a.tipo_acesso='admin')
      THEN RAISE EXCEPTION 'Configuração restrita ao Admin' USING ERRCODE='42501'; END IF;
    IF p_acao='contatos_setor' THEN
      SELECT coalesce(jsonb_agg(jsonb_build_object('id',l.id,'rotulo','Loja '||l.numero||' - '||l.nome,'telefone',c.telefone) ORDER BY l.numero,l.nome),'[]'::jsonb)
      INTO v_result FROM bigmais_exp.lojas l LEFT JOIN bigmais_exp.pendencias_dev_contatos_v1 c ON c.loja_id=l.id
      WHERE bigmais_exp.pendencias_dev_loja_autorizada_v1(l.id);
      RETURN v_result;
    END IF;
    v_loja:=p_dados->>'loja';
    IF v_loja IS NULL OR NOT bigmais_exp.pendencias_dev_loja_autorizada_v1(v_loja) THEN RAISE EXCEPTION 'Loja não autorizada' USING ERRCODE='42501'; END IF;
    IF coalesce(p_dados->>'telefone','') !~ '^55[1-9][0-9]{9,10}$' THEN RAISE EXCEPTION 'Informe DDD e número brasileiro válido'; END IF;
    INSERT INTO bigmais_exp.pendencias_dev_contatos_v1(loja_id,telefone,atualizado_por)
      VALUES(v_loja,p_dados->>'telefone',auth.uid()) ON CONFLICT(loja_id) DO UPDATE SET telefone=excluded.telefone,atualizado_por=excluded.atualizado_por,atualizado_em=clock_timestamp();
    RETURN jsonb_build_object('ok',true);
  ELSIF p_acao='fila' THEN
    v_dia:=coalesce(nullif(p_dados->>'dia','')::date,(now() AT TIME ZONE 'America/Sao_Paulo')::date);
    v_loja:=nullif(btrim(p_dados->>'loja'),'');
    v_estado:=coalesce(nullif(p_dados->>'estado',''),'todos');
    v_pagina:=coalesce((p_dados->>'pagina')::integer,0);
    IF v_pagina NOT BETWEEN 0 AND 1000 OR v_estado NOT IN ('todos','a_tratar','aguardando','respondido','processado','expirado','cancelado') OR length(coalesce(v_loja,''))>150
      THEN RAISE EXCEPTION 'Filtros inválidos'; END IF;
    WITH base AS MATERIALIZED (
      SELECT p.id,p.pedido_id,p.loja_id,p.data_prevista,p.status_origem,
        coalesce((SELECT 'Loja '||l.numero||' - '||l.nome FROM bigmais_exp.lojas l WHERE l.id=p.loja_id),p.loja_id) loja_rotulo
      FROM bigmais_exp.pedidos p
      WHERE p.data_prevista=v_dia AND p.arquivo_id IS NULL AND p.arquivado_em IS NULL
        AND (v_loja IS NULL OR p.loja_id=v_loja)
        AND bigmais_exp.pendencias_dev_loja_autorizada_v1(p.loja_id)
    ), situacoes AS MATERIALIZED (
      SELECT b.id::text pedido_pk,b.pedido_id pedido,b.loja_id,b.loja_rotulo loja,b.data_prevista dia,b.status_origem status,
        CASE
          WHEN h.estado IN ('aguardando','respondido') THEN h.estado
          WHEN c.n>0 THEN 'a_tratar'
          ELSE h.estado
        END estado,
        CASE WHEN h.estado IN ('aguardando','respondido') THEN h.n WHEN c.n>0 THEN c.n ELSE h.n END itens,
        c.n candidatos,h.expira_em,h.criado_em,h.escolhas
      FROM base b
      LEFT JOIN LATERAL (
        SELECT CASE WHEN t.estado='aguardando' AND t.expira_em<=now() THEN 'expirado'
          WHEN t.estado='aguardando' AND upper(coalesce(b.status_origem,''))='CANCELADO' THEN 'cancelado'
          ELSE t.estado END estado,
          jsonb_array_length(t.itens) n,t.expira_em,t.criado_em,t.escolhas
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
      'registros',coalesce((SELECT jsonb_agg((to_jsonb(x)-'prioridade'-'escolhas')||jsonb_build_object('respostas',coalesce((
       SELECT jsonb_build_object('aceitos',count(*) FILTER(WHERE e.value='aceitar' OR left(e.value,12)='alternativa:'),
         'retirar',count(*) FILTER(WHERE e.value='retirar'),'outros',count(*) FILTER(WHERE left(e.value,6)='outro:'))
       FROM jsonb_each_text(coalesce(x.escolhas,'{}'::jsonb)) e WHERE e.key<>'_observacoes'
     ),'{}'::jsonb)) ORDER BY prioridade,criado_em DESC NULLS LAST,pedido_pk DESC) FROM pagina x),'[]'::jsonb))
    INTO v_result;
    RETURN v_result;
  ELSIF p_acao='buscar' THEN
    v_busca:=btrim(coalesce(p_dados->>'pedido',''));
    IF length(v_busca) NOT BETWEEN 1 AND 40 OR v_busca !~ '^[0-9A-Za-z._-]+$' THEN RAISE EXCEPTION 'Informe o número exato do pedido'; END IF;
    SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.dia DESC,x.loja),'[]'::jsonb) INTO v_result
    FROM (
      SELECT p.id::text pedido_pk,p.pedido_id pedido,p.loja_id,coalesce((SELECT 'Loja '||l.numero||' - '||l.nome FROM bigmais_exp.lojas l WHERE l.id=p.loja_id),p.loja_id) loja,p.data_prevista dia,p.status_origem status
      FROM bigmais_exp.pedidos p WHERE p.pedido_id=v_busca AND p.arquivo_id IS NULL AND p.arquivado_em IS NULL
        AND bigmais_exp.pendencias_dev_loja_autorizada_v1(p.loja_id)
      ORDER BY p.data_prevista DESC,p.loja_id LIMIT 30
    ) x;
    RETURN v_result;
  ELSIF p_acao IN ('preparar','sugestoes') THEN
    IF coalesce(p_dados->>'pedido_pk','') !~ '^[1-9][0-9]{0,17}$' THEN RAISE EXCEPTION 'Pedido inválido'; END IF;
    v_pedido:=(p_dados->>'pedido_pk')::bigint;
    IF NOT EXISTS (SELECT 1 FROM bigmais_exp.pedidos p WHERE p.id=v_pedido AND p.arquivo_id IS NULL AND p.arquivado_em IS NULL
      AND bigmais_exp.pendencias_dev_loja_autorizada_v1(p.loja_id))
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
END $function$
$rpc$;
END $patch$;
DO $teste$
DECLARE u uuid; sess uuid; l text; r jsonb; negado boolean; antes jsonb;
BEGIN
 SELECT coalesce(jsonb_agg(to_jsonb(c) ORDER BY loja_id),'[]') INTO antes FROM bigmais_exp.pendencias_dev_contatos_v1 c;
 BEGIN
  SELECT a.auth_id,s.id INTO STRICT u,sess FROM bigmais_exp.acessos_auth_exp a JOIN auth.sessions s ON s.user_id=a.auth_id WHERE a.ativo AND a.perfil='admin' AND a.tipo_acesso='admin' AND 'consultar_pedidos_producao'=ANY(a.acoes) AND (s.not_after IS NULL OR s.not_after>now()) ORDER BY s.created_at DESC LIMIT 1;
  PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u,'session_id',sess,'role','authenticated')::text,true);
  r:=public.bigmais_dev_pendencias_central_v1('contatos_setor','{}');
  l:=r->0->>'id';IF l IS NULL THEN RAISE EXCEPTION 'Lojas indisponíveis';END IF;
  r:=public.bigmais_dev_pendencias_central_v1('salvar_contato_setor',jsonb_build_object('loja',l,'telefone','5533000000000'));
  IF r->>'ok'<>'true' OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(public.bigmais_dev_pendencias_central_v1('contatos_setor','{}')) x WHERE x->>'id'=l AND x->>'telefone'='5533000000000') THEN RAISE EXCEPTION 'Contato não retornado';END IF;
  negado:=false;BEGIN PERFORM public.bigmais_dev_pendencias_central_v1('salvar_contato_setor',jsonb_build_object('loja',l,'telefone','123'));EXCEPTION WHEN OTHERS THEN negado:=true;END;
  IF NOT negado THEN RAISE EXCEPTION 'Telefone inválido aceito'; END IF;
  UPDATE bigmais_exp.acessos_auth_exp SET perfil='atendimento',tipo_acesso='operacional',acoes=ARRAY['consultar_pedidos_producao','gerenciar_pendencias_producao']::text[] WHERE auth_id=u;
  negado:=false;BEGIN PERFORM public.bigmais_dev_pendencias_central_v1('contatos_setor','{}');EXCEPTION WHEN insufficient_privilege THEN negado:=true;END;
  IF NOT negado THEN RAISE EXCEPTION 'Operacional acessou configuração'; END IF;
  negado:=false;BEGIN PERFORM public.bigmais_dev_pendencias_central_v1('salvar_contato_setor',jsonb_build_object('loja',l,'telefone','5533000000000'));EXCEPTION WHEN insufficient_privilege THEN negado:=true;END;
  IF NOT negado THEN RAISE EXCEPTION 'Operacional alterou contato'; END IF;
  RAISE EXCEPTION USING ERRCODE='PZ010',MESSAGE='Reverter teste';
 EXCEPTION WHEN SQLSTATE 'PZ010' THEN NULL;END;
 IF (SELECT coalesce(jsonb_agg(to_jsonb(c) ORDER BY loja_id),'[]') FROM bigmais_exp.pendencias_dev_contatos_v1 c) IS DISTINCT FROM antes THEN RAISE EXCEPTION 'Teste persistiu'; END IF;
END $teste$;