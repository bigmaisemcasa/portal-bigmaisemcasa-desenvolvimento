-- Somente DEV: validação de sessão, vínculo do pedido e resposta idempotente.
DO $migracao$
BEGIN
 IF md5(pg_get_functiondef('public.bigmais_dev_pendencias_staff_v1(text,bigint,jsonb)'::regprocedure)) <> '733feee691f94a30d844a5472f4573c3' OR md5(pg_get_functiondef('public.bigmais_dev_pendencias_cliente_v1(text,text,jsonb)'::regprocedure)) <> '5a9525cf07b234871a5baf9853b23ef1' THEN RAISE EXCEPTION 'Definição divergiu'; END IF;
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
  PERFORM bigmais_exp.cargo_exigir_sessao_v1();
  IF auth.uid() IS NULL OR NOT EXISTS (SELECT 1 FROM bigmais_exp.acessos_auth_exp a WHERE a.auth_id=auth.uid() AND a.ativo AND a.perfil='admin' AND a.tipo_acesso='admin') THEN
    RAISE EXCEPTION 'Acesso restrito ao Admin de desenvolvimento' USING ERRCODE='42501';
  END IF;
  SELECT * INTO p FROM bigmais_exp.pedidos WHERE id=p_pedido AND arquivado_em IS NULL AND arquivo_id IS NULL;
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
    IF escolha IS NULL OR escolha NOT IN ('aceitar','retirar') OR (escolha='aceitar' AND i->'sugestao'='null'::jsonb) THEN RAISE EXCEPTION 'Escolha inválida'; END IF;
  END LOOP;
  UPDATE bigmais_exp.pendencias_teste_v1 SET estado='respondido',escolhas=p_escolhas,respondido_em=now() WHERE id=r.id;
  RETURN jsonb_build_object('estado','respondido');
END $function$
$cliente$;
END $migracao$;
-- Teste transacional com pedido experimental real; todos os registros de teste são revertidos.
DO $teste$
DECLARE
 v_user uuid; v_sess uuid; v_pedido bigint; v_item bigint; v_qtd numeric; v_preco numeric;
 v_sku text; v_dados jsonb; v_link jsonb; v_codigo text; v_id uuid; v_res jsonb;
 v_escolhas jsonb; v_n bigint; v_outro bigint; v_cancelado bigint; v_erro boolean; v_antes bigint;
BEGIN
 SELECT count(*) INTO v_antes FROM bigmais_exp.pendencias_teste_v1;
 IF has_function_privilege('anon','public.bigmais_dev_pendencias_staff_v1(text,bigint,jsonb)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.bigmais_dev_pendencias_staff_v1(text,bigint,jsonb)','EXECUTE')
 OR NOT has_function_privilege('anon','public.bigmais_dev_pendencias_cliente_v1(text,text,jsonb)','EXECUTE')
 OR has_table_privilege('anon','bigmais_exp.pendencias_teste_v1','SELECT')
 OR has_table_privilege('authenticated','bigmais_exp.pendencias_teste_v1','SELECT') THEN
   RAISE EXCEPTION 'Privilégios de pendências incorretos';
 END IF;
 BEGIN
   SELECT a.auth_id,t.id INTO STRICT v_user,v_sess FROM bigmais_exp.acessos_auth_exp a
   JOIN auth.sessions t ON t.user_id=a.auth_id
   WHERE a.ativo AND a.perfil='admin' AND a.tipo_acesso='admin'
     AND 'consultar_pedidos_producao'=ANY(a.acoes) AND (t.not_after IS NULL OR t.not_after>now())
   ORDER BY t.created_at DESC LIMIT 1;
   PERFORM set_config('request.jwt.claim.sub',v_user::text,true);
   PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_user,'session_id',v_sess,'role','authenticated')::text,true);
   SELECT p.id,i.id,1,round(i.preco_venda,2),i.sku INTO STRICT v_pedido,v_item,v_qtd,v_preco,v_sku
   FROM bigmais_exp.pedidos p JOIN bigmais_exp.pedidos_itens i ON i.pedido_pk=p.id
   WHERE p.arquivado_em IS NULL AND p.arquivo_id IS NULL AND upper(coalesce(p.status_origem,''))<>'CANCELADO'
     AND i.qtd_original>=1 AND i.preco_venda BETWEEN 0 AND 100000
     AND bigmais_exp.pode_exp('consultar_pedidos_producao',p.loja_id)
     AND NOT EXISTS(SELECT 1 FROM bigmais_exp.pendencias_teste_v1 h WHERE h.pedido_pk=p.id AND h.estado='aguardando')
   ORDER BY p.id DESC,i.id LIMIT 1;
   -- O mesmo catálogo usado pela interface, com SKU de unidade distinto.
   SELECT sku INTO STRICT v_sku FROM bigmais_exp.produtos
   WHERE sku<>v_sku AND upper(coalesce(unidade,'')) IN ('UN','UNIDADE','UNIDADES') AND length(sku) BETWEEN 1 AND 40
   GROUP BY sku HAVING count(*)=1 ORDER BY sku LIMIT 1;
   v_res:=public.bigmais_dev_pendencias_staff_v1('consulta',v_pedido,'{}');
   IF jsonb_array_length(v_res->'itens')=0 THEN RAISE EXCEPTION 'Consulta vazia'; END IF;
   v_res:=public.bigmais_dev_pendencias_staff_v1('sku',v_pedido,jsonb_build_object('sku',v_sku));
   IF v_res->>'sku' IS DISTINCT FROM v_sku THEN RAISE EXCEPTION 'SKU divergente'; END IF;
   v_dados:=jsonb_build_object('minutos',20,'itens',jsonb_build_array(jsonb_build_object('id',v_item::text,'qtd',v_qtd,'preco',v_preco,'sku_sug',v_sku,'qtd_sug',1,'preco_sug',v_preco)));
   -- Sessão revogada/inexistente deve falhar.
   PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_user,'session_id',gen_random_uuid(),'role','authenticated')::text,true);
   v_erro:=false; BEGIN PERFORM public.bigmais_dev_pendencias_staff_v1('consulta',v_pedido,'{}'); EXCEPTION WHEN insufficient_privilege THEN v_erro:=true; END;
   IF NOT v_erro THEN RAISE EXCEPTION 'Sessão inexistente aceita'; END IF;
   PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_user,'session_id',v_sess,'role','authenticated')::text,true);
   v_link:=public.bigmais_dev_pendencias_staff_v1('criar',v_pedido,v_dados);
   v_codigo:=v_link->>'codigo'; v_id:=(v_link->>'id')::uuid;
   IF v_codigo !~ '^[0-9a-f]{32}$' THEN RAISE EXCEPTION 'Token inválido'; END IF;
   IF NOT EXISTS(SELECT 1 FROM bigmais_exp.pendencias_teste_v1 WHERE id=v_id AND token_hash=encode(sha256(convert_to(v_codigo,'UTF8')),'hex') AND token_hash<>v_codigo) THEN RAISE EXCEPTION 'Token não protegido'; END IF;
   v_erro:=false; BEGIN PERFORM public.bigmais_dev_pendencias_staff_v1('criar',v_pedido,v_dados); EXCEPTION WHEN OTHERS THEN v_erro:=true; END;
   IF NOT v_erro THEN RAISE EXCEPTION 'Duplicidade aceita'; END IF;
   -- A página pública não exige sessão.
   PERFORM set_config('request.jwt.claim.sub','',true);
   PERFORM set_config('request.jwt.claims','{"role":"anon"}',true);
   v_res:=public.bigmais_dev_pendencias_cliente_v1('consulta',v_codigo,'{}');
   IF v_res->>'estado' IS DISTINCT FROM 'aguardando' OR jsonb_array_length(v_res->'itens')<>1 OR v_res ? 'token_hash' THEN RAISE EXCEPTION 'Consulta pública incorreta'; END IF;
   IF public.bigmais_dev_pendencias_cliente_v1('consulta',repeat('0',32),'{}')->>'estado' IS DISTINCT FROM 'indisponivel' THEN RAISE EXCEPTION 'Token falso aceito'; END IF;
   v_erro:=false; BEGIN PERFORM public.bigmais_dev_pendencias_cliente_v1('responder',v_codigo,'{}'); EXCEPTION WHEN OTHERS THEN v_erro:=true; END;
   IF NOT v_erro THEN RAISE EXCEPTION 'Resposta incompleta aceita'; END IF;
   v_escolhas:=jsonb_build_object(v_item::text,'aceitar');
   IF public.bigmais_dev_pendencias_cliente_v1('responder',v_codigo,v_escolhas)->>'estado' IS DISTINCT FROM 'respondido' THEN RAISE EXCEPTION 'Aceite falhou'; END IF;
   IF public.bigmais_dev_pendencias_cliente_v1('responder',v_codigo,v_escolhas)->>'estado' IS DISTINCT FROM 'respondido' THEN RAISE EXCEPTION 'Reenvio não idempotente'; END IF;
   IF public.bigmais_dev_pendencias_cliente_v1('responder',v_codigo,jsonb_build_object(v_item::text,'retirar'))->>'estado' IS DISTINCT FROM 'ja_respondido' THEN RAISE EXCEPTION 'Conflito de resposta não detectado'; END IF;
   IF NOT EXISTS(SELECT 1 FROM bigmais_exp.pendencias_teste_v1 WHERE id=v_id AND escolhas=v_escolhas) THEN RAISE EXCEPTION 'Resposta original alterada'; END IF;
   PERFORM set_config('request.jwt.claim.sub',v_user::text,true);
   PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_user,'session_id',v_sess,'role','authenticated')::text,true);
   v_res:=public.bigmais_dev_pendencias_staff_v1('processar',v_pedido,jsonb_build_object('id',v_id));
   IF v_res->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Conferência falhou'; END IF;
   -- Sem sugestão: só retirada. Testa também cancelamento e expiração.
   v_dados:=jsonb_build_object('minutos',20,'itens',jsonb_build_array(jsonb_build_object('id',v_item::text,'qtd',v_qtd,'preco',v_preco)));
   v_link:=public.bigmais_dev_pendencias_staff_v1('criar',v_pedido,v_dados);
   v_codigo:=v_link->>'codigo'; v_id:=(v_link->>'id')::uuid;
   v_erro:=false; BEGIN PERFORM public.bigmais_dev_pendencias_cliente_v1('responder',v_codigo,jsonb_build_object(v_item::text,'aceitar')); EXCEPTION WHEN OTHERS THEN v_erro:=true; END;
   IF NOT v_erro THEN RAISE EXCEPTION 'Aceite sem sugestão'; END IF;
   IF public.bigmais_dev_pendencias_cliente_v1('responder',v_codigo,jsonb_build_object(v_item::text,'retirar'))->>'estado' IS DISTINCT FROM 'respondido' THEN RAISE EXCEPTION 'Retirada falhou'; END IF;
   PERFORM public.bigmais_dev_pendencias_staff_v1('processar',v_pedido,jsonb_build_object('id',v_id));
   v_link:=public.bigmais_dev_pendencias_staff_v1('criar',v_pedido,v_dados);
   v_codigo:=v_link->>'codigo'; v_id:=(v_link->>'id')::uuid;
   PERFORM public.bigmais_dev_pendencias_staff_v1('cancelar',v_pedido,jsonb_build_object('id',v_id));
   IF public.bigmais_dev_pendencias_cliente_v1('consulta',v_codigo,'{}')->>'estado' IS DISTINCT FROM 'indisponivel' THEN RAISE EXCEPTION 'Link cancelado acessível'; END IF;
   v_link:=public.bigmais_dev_pendencias_staff_v1('criar',v_pedido,v_dados);
   v_codigo:=v_link->>'codigo'; v_id:=(v_link->>'id')::uuid;
   UPDATE bigmais_exp.pendencias_teste_v1 SET expira_em=now()-interval '1 second' WHERE id=v_id;
   IF public.bigmais_dev_pendencias_cliente_v1('responder',v_codigo,jsonb_build_object(v_item::text,'retirar'))->>'estado' IS DISTINCT FROM 'indisponivel' THEN RAISE EXCEPTION 'Link vencido aceito'; END IF;
   -- Simula perda de vínculo/escopo apenas na linha de teste, sem tocar no pedido.
   UPDATE bigmais_exp.pendencias_teste_v1 SET expira_em=now()+interval '20 minutes',loja='__teste_sem_escopo__' WHERE id=v_id;
   IF public.bigmais_dev_pendencias_cliente_v1('consulta',v_codigo,'{}')->>'estado' IS DISTINCT FROM 'indisponivel' THEN RAISE EXCEPTION 'Escopo incorreto aceito'; END IF;
   SELECT id INTO v_cancelado FROM bigmais_exp.pedidos WHERE upper(coalesce(status_origem,''))='CANCELADO' AND arquivo_id IS NULL AND arquivado_em IS NULL LIMIT 1;
   IF v_cancelado IS NOT NULL THEN
     UPDATE bigmais_exp.pendencias_teste_v1 h SET pedido_pk=p.id,loja=p.loja_id FROM bigmais_exp.pedidos p WHERE h.id=v_id AND p.id=v_cancelado;
     IF public.bigmais_dev_pendencias_cliente_v1('responder',v_codigo,jsonb_build_object(v_item::text,'retirar'))->>'estado' IS DISTINCT FROM 'indisponivel' THEN RAISE EXCEPTION 'Pedido cancelado aceito'; END IF;
   END IF;
   RAISE EXCEPTION USING ERRCODE='PZ001',MESSAGE='Teste concluído; reverter amostras';
 EXCEPTION WHEN SQLSTATE 'PZ001' THEN NULL;
 END;
 SELECT count(*) INTO v_n FROM bigmais_exp.pendencias_teste_v1;
 IF v_n<>v_antes THEN RAISE EXCEPTION 'Registros de teste persistiram'; END IF;
END $teste$;
