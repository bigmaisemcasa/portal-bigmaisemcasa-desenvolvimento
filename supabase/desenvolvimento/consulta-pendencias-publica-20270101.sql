-- DEV: consulta independente, exclusivamente decisões de produtos.
-- Reutiliza o limitador existente, com chaves próprias; nenhuma leitura pública direta.
CREATE FUNCTION bigmais_consulta_privada.consultar_pendencias_dev_v1(p_pedido text,p_origem text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' SET statement_timeout='8s' AS $fn$
DECLARE janela_atual timestamptz:=date_trunc('minute',clock_timestamp()); v_n integer; v_ids bigint[]; v_r bigmais_exp.pendencias_teste_v1%ROWTYPE; v_itens jsonb; v_hoje date:=(now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
 IF p_pedido IS NULL OR p_pedido !~ '^[0-9]{4,20}$' OR p_origem IS NULL OR p_origem !~ '^[a-f0-9]{64}$' THEN RETURN jsonb_build_object('erro','entrada'); END IF;
 DELETE FROM bigmais_consulta_privada.separacao_limites_v1 WHERE janela<janela_atual-interval '10 minutes';
 INSERT INTO bigmais_consulta_privada.separacao_limites_v1 AS l(chave,janela) VALUES('pendencias-dev:global',janela_atual)
 ON CONFLICT(chave,janela) DO UPDATE SET tentativas=least(l.tentativas+1,121) RETURNING tentativas INTO v_n;
 IF v_n>120 THEN RETURN jsonb_build_object('erro','limite'); END IF;
 INSERT INTO bigmais_consulta_privada.separacao_limites_v1 AS l(chave,janela) VALUES('pendencias-dev:'||p_origem,janela_atual)
 ON CONFLICT(chave,janela) DO UPDATE SET tentativas=least(l.tentativas+1,21) RETURNING tentativas INTO v_n;
 IF v_n>20 THEN RETURN jsonb_build_object('erro','limite'); END IF;
 -- Número exato e inequívoco. Janela operacional: hoje/amanhã ou solicitação recente (24h).
 SELECT array_agg(p.id) INTO v_ids FROM bigmais_exp.pedidos p
 WHERE p.pedido_id=p_pedido AND p.arquivado_em IS NULL AND p.arquivo_id IS NULL AND coalesce(p.status_origem,'') NOT ILIKE 'CANCEL%'
 AND (coalesce(p.data_prevista,p.data_pedido) BETWEEN v_hoje AND v_hoje+1
      OR EXISTS(SELECT 1 FROM bigmais_exp.pendencias_teste_v1 t WHERE t.pedido_pk=p.id AND t.loja=p.loja_id AND greatest(t.criado_em,t.respondido_em)>=now()-interval '24 hours'));
 IF coalesce(cardinality(v_ids),0)<>1 THEN RETURN jsonb_build_object('erro','nao_encontrado'); END IF;
 SELECT t.* INTO v_r FROM bigmais_exp.pendencias_teste_v1 t JOIN bigmais_exp.pedidos p ON p.id=t.pedido_pk AND p.loja_id=t.loja
 WHERE t.pedido_pk=v_ids[1] ORDER BY t.criado_em DESC,t.id DESC LIMIT 1;
 IF NOT FOUND THEN RETURN jsonb_build_object('erro','nao_encontrado'); END IF;
 IF v_r.estado NOT IN ('respondido','processado') THEN
  RETURN jsonb_build_object('pedido',p_pedido,'estado',CASE WHEN v_r.estado='aguardando' AND v_r.expira_em>now() THEN 'aguardando' ELSE 'sem_resposta' END,'itens','[]'::jsonb);
 END IF;
 -- Projeção explícita. Nunca retornar escolhas cruas, observações, preços, quantidades,
 -- telefone, nome, token ou conteúdo livre da solicitação de outra opção.
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'sku',left(i->>'sku',40),'descricao',left(i->>'descricao',240),
   'estado',CASE WHEN a.sug IS NOT NULL THEN 'aceito' WHEN e.escolha='retirar' THEN 'recusado' WHEN left(e.escolha,6)='outro:' THEN 'outra_opcao' ELSE 'sem_resposta' END,
   'substituto',CASE WHEN a.sug IS NULL THEN NULL ELSE jsonb_build_object('sku',left(a.sug->>'sku',40),'descricao',left(a.sug->>'descricao',240)) END
 ) ORDER BY ord),'[]'::jsonb) INTO v_itens
 FROM jsonb_array_elements(v_r.itens) WITH ORDINALITY j(i,ord)
 CROSS JOIN LATERAL (SELECT v_r.escolhas->>(i->>'id') escolha) e
 LEFT JOIN LATERAL (
  SELECT x.sug FROM jsonb_array_elements(CASE WHEN jsonb_typeof(i->'sugestoes')='array' THEN i->'sugestoes' WHEN jsonb_typeof(i->'sugestao')='object' THEN jsonb_build_array(i->'sugestao') ELSE '[]'::jsonb END) WITH ORDINALITY x(sug,seq)
  WHERE (e.escolha='aceitar' AND x.seq=1) OR e.escolha='alternativa:'||(x.sug->>'sku') ORDER BY x.seq LIMIT 1
 ) a ON true;
 RETURN jsonb_build_object('pedido',p_pedido,'estado','respondido','itens',v_itens);
END $fn$;
REVOKE ALL ON FUNCTION bigmais_consulta_privada.consultar_pendencias_dev_v1(text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION bigmais_consulta_privada.consultar_pendencias_dev_v1(text,text) TO service_role;
CREATE FUNCTION public.bigmais_dev_consultar_pendencias_v1(p_pedido text,p_origem text)
RETURNS jsonb LANGUAGE sql SET search_path='' AS $fn$ SELECT bigmais_consulta_privada.consultar_pendencias_dev_v1(p_pedido,p_origem); $fn$;
REVOKE ALL ON FUNCTION public.bigmais_dev_consultar_pendencias_v1(text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_dev_consultar_pendencias_v1(text,text) TO service_role;
-- Ensaio isolado: verifica projeção, recusa, outra opção, privacidade, expiração e rate limit.
DO $test$
DECLARE v_p bigint; v_loja text; v_num text; u uuid; v_id uuid; r jsonb; h text:=encode(extensions.gen_random_bytes(32),'hex'); v_hash text:=encode(extensions.gen_random_bytes(32),'hex'); antes bigint;
BEGIN
 IF has_function_privilege('anon','public.bigmais_dev_consultar_pendencias_v1(text,text)','EXECUTE') OR has_function_privilege('authenticated','public.bigmais_dev_consultar_pendencias_v1(text,text)','EXECUTE') THEN RAISE EXCEPTION 'RPC exposta diretamente'; END IF;
 SELECT count(*) INTO antes FROM bigmais_exp.pendencias_teste_v1;
 BEGIN
  SELECT p.id,p.loja_id,p.pedido_id INTO STRICT v_p,v_loja,v_num FROM bigmais_exp.pedidos p
  WHERE p.pedido_id ~ '^[0-9]{4,20}$' AND p.arquivo_id IS NULL AND p.arquivado_em IS NULL AND coalesce(p.status_origem,'') NOT ILIKE 'CANCEL%'
  AND (SELECT count(*) FROM bigmais_exp.pedidos q WHERE q.pedido_id=p.pedido_id AND q.arquivo_id IS NULL AND q.arquivado_em IS NULL)=1
  AND NOT EXISTS(SELECT 1 FROM bigmais_exp.pendencias_teste_v1 t WHERE t.pedido_pk=p.id AND t.estado IN ('aguardando','respondido')) LIMIT 1;
  SELECT auth_id INTO STRICT u FROM bigmais_exp.acessos_auth_exp WHERE ativo AND perfil='admin' LIMIT 1;
  INSERT INTO bigmais_exp.pendencias_teste_v1(pedido_pk,loja,pedido,token_hash,itens,criado_por,expira_em,estado,escolhas,respondido_em)
  VALUES(v_p,v_loja,v_num,v_hash,'[{"id":"1","sku":"101","descricao":"Produto A","qtd":2,"preco":10,"sugestoes":[{"sku":"102","descricao":"Produto B","qtd":2,"preco":11}]},{"id":"2","sku":"103","descricao":"Produto C"},{"id":"3","sku":"104","descricao":"Produto D"}]'::jsonb,u,now()+interval '20 minutes','respondido',
  '{"1":"alternativa:102","2":"retirar","3":"outro:SEGREDO_TESTE","_observacoes":{"1":"SEGREDO_TESTE"}}'::jsonb,now()) RETURNING id INTO v_id;
  r:=public.bigmais_dev_consultar_pendencias_v1(v_num,h);
  IF r->>'estado' IS DISTINCT FROM 'respondido' OR jsonb_array_length(r->'itens')<>3 OR r->'itens'->0->>'estado'<>'aceito' OR r->'itens'->0->'substituto'->>'sku'<>'102' OR r->'itens'->1->>'estado'<>'recusado' OR r->'itens'->2->>'estado'<>'outra_opcao' OR r::text LIKE '%SEGREDO_TESTE%' OR r::text LIKE '%preco%' OR r::text LIKE '%qtd%' OR r::text LIKE '%'||v_hash||'%' THEN RAISE EXCEPTION 'Projeção de decisões inválida'; END IF;
  UPDATE bigmais_exp.pendencias_teste_v1 SET estado='aguardando',escolhas=NULL,respondido_em=NULL WHERE id=v_id;
  r:=public.bigmais_dev_consultar_pendencias_v1(v_num,h);
  IF r->>'estado'<>'aguardando' OR jsonb_array_length(r->'itens')<>0 THEN RAISE EXCEPTION 'Resposta pendente exposta'; END IF;
  UPDATE bigmais_exp.pendencias_teste_v1 SET expira_em=now()-interval '1 second' WHERE id=v_id;
  IF public.bigmais_dev_consultar_pendencias_v1(v_num,h)->>'estado'<>'sem_resposta' THEN RAISE EXCEPTION 'Prazo inválido'; END IF;
  INSERT INTO bigmais_consulta_privada.separacao_limites_v1(chave,janela,tentativas) VALUES('pendencias-dev:'||h,date_trunc('minute',clock_timestamp()),20)
  ON CONFLICT(chave,janela) DO UPDATE SET tentativas=20;
  IF public.bigmais_dev_consultar_pendencias_v1(v_num,h)->>'erro'<>'limite' THEN RAISE EXCEPTION 'Limite não aplicado'; END IF;
  RAISE EXCEPTION USING ERRCODE='PZ009',MESSAGE='Reverter ensaio';
 EXCEPTION WHEN SQLSTATE 'PZ009' THEN NULL; END;
 IF (SELECT count(*) FROM bigmais_exp.pendencias_teste_v1)<>antes THEN RAISE EXCEPTION 'Ensaio persistiu'; END IF;
END $test$;
