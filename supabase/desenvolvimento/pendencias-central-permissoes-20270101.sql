-- Somente DEV. Não concede a permissão automaticamente a perfis operacionais.
CREATE FUNCTION bigmais_exp.pendencias_dev_exigir_gestao_v1()
RETURNS void LANGUAGE plpgsql STABLE SET search_path='' AS $fn$
BEGIN
  PERFORM bigmais_exp.cargo_exigir_sessao_v1();
  IF NOT EXISTS (
    SELECT 1 FROM bigmais_exp.acessos_auth_exp a
    WHERE a.auth_id=auth.uid() AND a.ativo
      AND 'consultar_pedidos_producao'=ANY(a.acoes)
      AND ((a.perfil='admin' AND a.tipo_acesso='admin')
        OR (a.perfil IN ('atendimento','financeiro') AND a.tipo_acesso='operacional'
          AND 'gerenciar_pendencias_producao'=ANY(a.acoes)))
  ) THEN RAISE EXCEPTION 'Gestão de pendências não autorizada' USING ERRCODE='42501'; END IF;
END $fn$;
REVOKE ALL ON FUNCTION bigmais_exp.pendencias_dev_exigir_gestao_v1() FROM PUBLIC,anon,authenticated;
-- Pedidos armazenam IDs internos, não o rótulo exigido pela política legada.
CREATE FUNCTION bigmais_exp.pendencias_dev_loja_autorizada_v1(p_loja_id text)
RETURNS boolean LANGUAGE sql STABLE SET search_path='' AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM bigmais_exp.lojas l
    JOIN bigmais_exp.acessos_auth_exp a ON a.auth_id=auth.uid() AND a.ativo
    WHERE l.id=p_loja_id AND 'consultar_pedidos_producao'=ANY(a.acoes)
      AND ((a.perfil='admin' AND a.tipo_acesso='admin')
        OR (a.perfil IN ('atendimento','financeiro') AND a.tipo_acesso='operacional'
          AND 'gerenciar_pendencias_producao'=ANY(a.acoes)
          AND (l.id=a.loja_id OR l.id=ANY(a.lojas_adicionais))))
  );
$fn$;
REVOKE ALL ON FUNCTION bigmais_exp.pendencias_dev_loja_autorizada_v1(text) FROM PUBLIC,anon,authenticated;
DO $patch$
BEGIN
 IF md5(pg_get_functiondef('bigmais_exp.acoes_perfil_base_exp(text)'::regprocedure)) <> 'a1e00106bca089b7c1b6a24a654457e8' THEN RAISE EXCEPTION 'Definição divergiu: acoes_perfil_base_exp'; END IF;
 IF md5(pg_get_functiondef('public.bigmais_exp_contexto_acesso()'::regprocedure)) <> '31745c9eb11986ad43ce05cb1423bfe9' THEN RAISE EXCEPTION 'Definição divergiu: bigmais_exp_contexto_acesso'; END IF;
 IF md5(pg_get_functiondef('public.bigmais_dev_pendencias_staff_v1(text,bigint,jsonb)'::regprocedure)) <> '9e36a5d9fcc449c46ba74b2f8fd4fb0d' THEN RAISE EXCEPTION 'Definição divergiu: bigmais_dev_pendencias_staff_v1'; END IF;
 IF md5(pg_get_functiondef('public.bigmais_dev_pendencias_central_v1(text,jsonb)'::regprocedure)) <> '178d4f7f9e0da92202d1f3c9ba02523c' THEN RAISE EXCEPTION 'Definição divergiu: bigmais_dev_pendencias_central_v1'; END IF;
 EXECUTE $base$CREATE OR REPLACE FUNCTION bigmais_exp.acoes_perfil_base_exp(p_perfil text)
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 SELECT CASE p_perfil
 WHEN 'admin' THEN ARRAY['consultar_produtos','cadastrar_produtos','editar_produtos','excluir_produtos','gerenciar_departamentos','gerenciar_cestas','imprimir_cestas']::text[] || ARRAY['consultar','criar_dev_trc','editar_dev_trc','criar_estorno','encaminhar_financeiro','concluir_estorno','consultar_entregas','criar_entregas','editar_entregas','excluir_entregas','fechar_competencias','gerenciar_usuarios']::text[] || ARRAY['consultar_lojas','cadastrar_lojas','editar_lojas','consultar_entregadores','cadastrar_entregadores','editar_entregadores','inativar_entregadores','alterar_tarifas']::text[] || ARRAY['concluir_dev_trc','cancelar_solicitacoes','reabrir_solicitacoes','cancelar_estorno_financeiro','emitir_relatorios']::text[] || ARRAY['consultar_usuarios','cadastrar_usuarios','editar_usuarios','inativar_usuarios','redefinir_senhas','gerenciar_perfis']::text[] || ARRAY['consultar_separacao_producao','consultar_designacoes_producao','emitir_mapas_producao','consultar_relatorios_producao','consultar_pedidos_producao','gerenciar_designacoes_producao','conferir_retiradas_producao','importar_pedidos_producao','gerenciar_pendencias_producao']::text[]
 || ARRAY['cadastrar_colaboradores','consultar_advertencias','consultar_agenda','consultar_atestados','consultar_auditoria_colaboradores','consultar_colaboradores','consultar_ferias_folgas','consultar_jornadas','consultar_registros_funcionais','editar_colaboradores','gerenciar_eventos','gerenciar_ferias_folgas','gerenciar_jornadas','gerenciar_registros_funcionais','inativar_vinculo_colaborador','registrar_advertencias','registrar_atestados','vincular_colaboradores']::text[]
 || ARRAY['consultar_dashboard','consultar_dashboard_comercial','consultar_dashboard_produtos','consultar_dashboard_produtividade','consultar_dashboard_entregas','consultar_dashboard_conciliacao','consultar_dashboard_composicoes','consultar_dashboard_acompanhamento','gerenciar_dashboard_grupos']::text[]
 WHEN 'atendimento' THEN ARRAY['consultar_produtos','imprimir_cestas']::text[] || ARRAY['consultar','criar_dev_trc','editar_dev_trc','criar_estorno','consultar_entregas','criar_entregas','editar_entregas','excluir_entregas']::text[]
 WHEN 'financeiro' THEN ARRAY['consultar','encaminhar_financeiro','concluir_estorno']::text[]
 ELSE NULL::text[] END;
$function$
$base$;
 EXECUTE $ctx$CREATE OR REPLACE FUNCTION public.bigmais_exp_contexto_acesso()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_acesso bigmais_exp.acessos_auth_exp%ROWTYPE;
BEGIN
 SELECT a.* INTO v_acesso FROM bigmais_exp.acessos_auth_exp a WHERE a.auth_id=auth.uid() AND a.ativo AND a.tipo_acesso IN ('operacional','admin');
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Acesso administrativo indisponivel'; END IF;
 RETURN jsonb_build_object('dashboard_catalogo','v1','producao_catalogo','completo-v2','pendencias_catalogo','v1','colaboradores_catalogo','unificado-v1','nome',(select u.nome from bigmais_exp.usuarios u where u.usuario_id=v_acesso.usuario_id),'perfil',v_acesso.perfil,'acoes',CASE WHEN v_acesso.perfil='admin' AND v_acesso.tipo_acesso='admin' THEN ARRAY(SELECT DISTINCT x FROM unnest(coalesce(v_acesso.acoes,ARRAY[]::text[]) || ARRAY(SELECT codigo FROM bigmais_exp.catalogo_permissoes_exp WHERE modulo='Dashboard' AND estado='existente')) x ORDER BY x) ELSE v_acesso.acoes END,'escopo_global',NOT EXISTS(SELECT 1 FROM bigmais_exp.lojas l WHERE NOT bigmais_exp.loja_no_escopo_exp(v_acesso.perfil,v_acesso.loja_id,v_acesso.lojas_adicionais,'Loja '||l.numero||' - '||l.nome)),'lojas',
 (SELECT coalesce(jsonb_agg(jsonb_build_object('id',l.id,'rotulo','Loja '||l.numero||' - '||l.nome) ORDER BY l.numero,l.id),'[]'::jsonb) FROM bigmais_exp.lojas l WHERE bigmais_exp.loja_no_escopo_exp(v_acesso.perfil,v_acesso.loja_id,v_acesso.lojas_adicionais,'Loja '||l.numero||' - '||l.nome)));
END $function$
$ctx$;
 EXECUTE $staff$CREATE OR REPLACE FUNCTION public.bigmais_dev_pendencias_staff_v1(p_acao text, p_pedido bigint, p_dados jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE p bigmais_exp.pedidos%ROWTYPE; i bigmais_exp.pedidos_itens%ROWTYPE; c bigmais_exp.produtos%ROWTYPE;
  r bigmais_exp.pendencias_teste_v1%ROWTYPE; x jsonb; itens jsonb:='[]'; sug jsonb; qtd numeric; preco numeric;
  q_sug numeric; preco_sug numeric; codigo text; prazo integer; sku_sug text; alvo uuid; n integer;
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
 EXECUTE $central$CREATE OR REPLACE FUNCTION public.bigmais_dev_pendencias_central_v1(p_acao text, p_dados jsonb DEFAULT '{}'::jsonb)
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

  IF p_acao='fila' THEN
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
$central$;
END $patch$;
INSERT INTO bigmais_exp.catalogo_permissoes_exp(codigo,modulo,descricao,escopo,estado,dependencias,sensivel)
VALUES('gerenciar_pendencias_producao','Producao','Gerenciar pendências de pedidos','loja','existente',ARRAY['consultar_pedidos_producao'],false);
-- Admin tem todas as permissões no modelo atual. Não altera permissões de operacionais.
UPDATE bigmais_exp.acessos_auth_exp SET acoes=array_append(acoes,'gerenciar_pendencias_producao')
WHERE perfil='admin' AND tipo_acesso='admin' AND NOT ('gerenciar_pendencias_producao'=ANY(acoes));

-- Homologação: concessão temporária, escopo, revogação e rollback.
DO $teste$
DECLARE u uuid;s uuid; dentro bigint; fora bigint; numero text; v_loja_id text; v_dia date; v_loja_pedido text; r jsonb; negado boolean; antes text[]; atual text[];
BEGIN
  SELECT a.auth_id,t.id,a.loja_id,a.acoes INTO STRICT u,s,v_loja_id,antes
  FROM bigmais_exp.acessos_auth_exp a JOIN auth.sessions t ON t.user_id=a.auth_id
  WHERE a.ativo AND a.tipo_acesso='operacional' AND a.perfil IN ('atendimento','financeiro')
    AND NOT ('gerenciar_pendencias_producao'=ANY(a.acoes)) AND (t.not_after IS NULL OR t.not_after>now())
    AND EXISTS (SELECT 1 FROM bigmais_exp.pedidos p WHERE p.arquivo_id IS NULL AND p.arquivado_em IS NULL AND (p.loja_id=a.loja_id OR p.loja_id=ANY(a.lojas_adicionais)))
    AND EXISTS (SELECT 1 FROM bigmais_exp.pedidos p WHERE p.arquivo_id IS NULL AND p.arquivado_em IS NULL AND NOT (p.loja_id=a.loja_id OR p.loja_id=ANY(a.lojas_adicionais)))
  ORDER BY t.created_at DESC LIMIT 1;
  BEGIN
    PERFORM set_config('request.jwt.claim.sub',u::text,true);
    PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u,'session_id',s,'role','authenticated')::text,true);
    negado:=false; BEGIN PERFORM public.bigmais_dev_pendencias_central_v1('fila','{}'); EXCEPTION WHEN insufficient_privilege THEN negado:=true; END;
    IF NOT negado THEN RAISE EXCEPTION 'Operacional sem permissão teve acesso'; END IF;
    UPDATE bigmais_exp.acessos_auth_exp SET acoes=ARRAY(SELECT DISTINCT x FROM unnest(acoes||ARRAY['consultar_pedidos_producao','gerenciar_pendencias_producao']) x ORDER BY x) WHERE auth_id=u;
    SELECT a.acoes INTO atual FROM bigmais_exp.acessos_auth_exp a WHERE auth_id=u;
    PERFORM bigmais_exp.validar_acoes_admin_exp((SELECT perfil FROM bigmais_exp.acessos_auth_exp WHERE auth_id=u),v_loja_id,atual);
    SELECT p.id,p.pedido_id,p.data_prevista,p.loja_id INTO STRICT dentro,numero,v_dia,v_loja_pedido FROM bigmais_exp.pedidos p
    WHERE p.arquivo_id IS NULL AND p.arquivado_em IS NULL AND bigmais_exp.pendencias_dev_loja_autorizada_v1(p.loja_id) ORDER BY p.id DESC LIMIT 1;
    SELECT p.id INTO STRICT fora FROM bigmais_exp.pedidos p WHERE p.arquivo_id IS NULL AND p.arquivado_em IS NULL
    AND NOT bigmais_exp.pendencias_dev_loja_autorizada_v1(p.loja_id) ORDER BY p.id DESC LIMIT 1;
    r:=public.bigmais_dev_pendencias_central_v1('buscar',jsonb_build_object('pedido',numero));
    IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r) x WHERE x->>'pedido_pk'=dentro::text) THEN RAISE EXCEPTION 'Busca autorizada falhou'; END IF;
    r:=public.bigmais_dev_pendencias_central_v1('preparar',jsonb_build_object('pedido_pk',dentro::text));
    IF NOT r ? 'itens' THEN RAISE EXCEPTION 'Consulta autorizada falhou'; END IF;
    r:=public.bigmais_dev_pendencias_central_v1('fila',jsonb_build_object('dia',v_dia,'loja',v_loja_pedido));
    IF EXISTS(SELECT 1 FROM jsonb_array_elements(r->'registros') x WHERE x->>'loja_id'<>v_loja_pedido) THEN RAISE EXCEPTION 'Filtro de loja inválido'; END IF;
    negado:=false; BEGIN PERFORM public.bigmais_dev_pendencias_central_v1('preparar',jsonb_build_object('pedido_pk',fora::text)); EXCEPTION WHEN insufficient_privilege THEN negado:=true; END;
    IF NOT negado THEN RAISE EXCEPTION 'Central permitiu pedido fora da loja'; END IF;
    negado:=false; BEGIN PERFORM public.bigmais_dev_pendencias_staff_v1('consulta',fora,'{}'); EXCEPTION WHEN insufficient_privilege THEN negado:=true; END;
    IF NOT negado THEN RAISE EXCEPTION 'Editor permitiu pedido fora da loja'; END IF;
    UPDATE bigmais_exp.acessos_auth_exp SET acoes=array_remove(acoes,'gerenciar_pendencias_producao') WHERE auth_id=u;
    negado:=false; BEGIN PERFORM public.bigmais_dev_pendencias_staff_v1('consulta',dentro,'{}'); EXCEPTION WHEN insufficient_privilege THEN negado:=true; END;
    IF NOT negado THEN RAISE EXCEPTION 'Revogação não respeitada'; END IF;
    RAISE EXCEPTION USING ERRCODE='PZ002',MESSAGE='Teste concluído; reverter concessões temporárias';
  EXCEPTION WHEN SQLSTATE 'PZ002' THEN NULL; END;
  IF (SELECT acoes FROM bigmais_exp.acessos_auth_exp WHERE auth_id=u) IS DISTINCT FROM antes THEN RAISE EXCEPTION 'Concessão temporária persistiu'; END IF;
  IF has_function_privilege('anon','public.bigmais_dev_pendencias_central_v1(text,jsonb)','EXECUTE') OR has_function_privilege('anon','public.bigmais_dev_pendencias_staff_v1(text,bigint,jsonb)','EXECUTE') THEN RAISE EXCEPTION 'Acesso anônimo indevido'; END IF;
END $teste$;
