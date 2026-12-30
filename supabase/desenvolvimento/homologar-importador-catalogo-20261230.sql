-- Somente no banco experimental. A migração candidata deve substituir o marcador.
-- Os pedidos fictícios são revertidos por subtransação; sequências podem ter lacunas.
BEGIN;
SET LOCAL lock_timeout = '3s';
CREATE TEMP TABLE teste_catalogo_importacao (resposta jsonb) ON COMMIT DROP;
CREATE FUNCTION pg_temp.testar_importador_catalogo() RETURNS jsonb LANGUAGE plpgsql AS $teste$
DECLARE
  loja text;
  sku text;
  ausente constant text := '99999888887777666655554444333322';
  p1 constant text := '999998123456789012340001';
  p2 constant text := '999998123456789012340002';
  item jsonb;
  item_ausente jsonb;
  lote jsonb;
  alterado jsonb;
  rev bigint;
  r jsonb;
  respostas jsonb := '[]'::jsonb;
  estado jsonb;
  resultado jsonb;
  h1 text;
  h2 text;
  etapa int;
  erro text;
BEGIN
  SELECT id INTO loja FROM bigmais_exp.lojas ORDER BY id LIMIT 1;
  SELECT p.sku INTO sku FROM bigmais_exp.produtos p
    WHERE p.sku ~ '^[0-9]{1,32}$' GROUP BY p.sku HAVING count(*)=1 ORDER BY p.sku LIMIT 1;
  IF loja IS NULL OR sku IS NULL OR EXISTS(SELECT 1 FROM bigmais_exp.produtos p WHERE p.sku=ausente)
    OR EXISTS(SELECT 1 FROM bigmais_exp.pedidos p WHERE p.pedido_id IN (p1,p2))
  THEN RAISE EXCEPTION 'Dados fictícios de homologação indisponíveis'; END IF;
  item := jsonb_build_object('chave_item','sku:'||sku,'sku',sku,'descricao','Produto de homologação',
    'unidade','UN','qtd_original','1','qtd_origem','1','preco_venda','1.00',
    'valor_original','1.00','valor_origem','1.00','desconto','0.00',
    'item_cortado',false,'item_ajustado',false,'item_incluido',false);
  item_ausente := item || jsonb_build_object('chave_item','sku:'||ausente,'sku',ausente);
  lote := jsonb_build_array(
    jsonb_build_object('pedido',jsonb_build_object('loja_id',loja,'pedido_id',p1,'data_pedido',current_date,
      'data_prevista',current_date,'status_origem','PAGAMENTO AUTORIZADO','modalidade','ENTREGA','rota','HOMOLOGACAO'),
      'detalhes',jsonb_build_object('separadores','Teste'), 'itens',jsonb_build_array(item,item_ausente)),
    jsonb_build_object('pedido',jsonb_build_object('loja_id',loja,'pedido_id',p2,'data_pedido',current_date,
      'data_prevista',current_date,'status_origem','PAGAMENTO AUTORIZADO','modalidade','ENTREGA','rota','HOMOLOGACAO'),
      'detalhes','{}'::jsonb,'itens',jsonb_build_array(item)));
  alterado := jsonb_set(lote,'{0,itens}',jsonb_build_array(item||jsonb_build_object('qtd_origem','2','valor_origem','2.00','item_ajustado',true)));
  alterado := jsonb_set(alterado,'{0,detalhes,separadores}','"Teste atualizado"'::jsonb);
  alterado := jsonb_set(alterado,'{1,pedido,status_origem}','"CANCELADO"'::jsonb);
  alterado := jsonb_set(alterado,'{1,detalhes,motivo_cancelamento}','"Homologação"'::jsonb,true);
  BEGIN
    FOR etapa IN 1..4 LOOP
      SELECT coalesce(max(id),0) INTO rev FROM bigmais_exp.importacoes_pedidos WHERE status='CONCLUIDA';
      h1 := encode(sha256(convert_to('teste-catalogo-completo-'||CASE WHEN etapa=2 THEN 1 ELSE etapa END,'UTF8')),'hex');
      h2 := encode(sha256(convert_to('teste-catalogo-rotas-'||CASE WHEN etapa=2 THEN 1 ELSE etapa END,'UTF8')),'hex');
      IF etapa<>2 AND EXISTS(SELECT 1 FROM bigmais_exp.importacoes_pedidos WHERE hash_completo=h1 OR hash_rotas=h2)
      THEN RAISE EXCEPTION 'Hash fictício já registrado'; END IF;
      r := bigmais_exp.importar_pedidos_lote_v1(h1,h2,rev,'HOMOLOGACAO CATALOGO',CASE WHEN etapa=4 THEN alterado ELSE lote END);
      IF etapa=1 AND (r->>'novos'<>'2' OR r->>'itens_sem_catalogo'<>'1' OR r->>'itens'<>'3')
      THEN RAISE EXCEPTION 'Contagem inicial divergente'; END IF;
      IF etapa=2 AND r->>'reenvio'<>'true' THEN RAISE EXCEPTION 'Reenvio não reconhecido'; END IF;
      IF etapa=3 AND (r->>'inalterados'<>'2' OR r->>'itens_sem_catalogo'<>'1')
      THEN RAISE EXCEPTION 'Pedidos inalterados divergentes'; END IF;
      IF etapa=4 AND (r->>'alterados'<>'2' OR r->>'itens_sem_catalogo'<>'0')
      THEN RAISE EXCEPTION 'Atualização/cancelamento divergente'; END IF;
      respostas := respostas || jsonb_build_array(r-'importacao_id');
    END LOOP;
    -- Validação de SKU repetido deve continuar bloqueando o lote.
    BEGIN
      SELECT coalesce(max(id),0) INTO rev FROM bigmais_exp.importacoes_pedidos WHERE status='CONCLUIDA';
      PERFORM bigmais_exp.importar_pedidos_lote_v1(
        encode(sha256(convert_to('teste-catalogo-invalido-C','UTF8')),'hex'),
        encode(sha256(convert_to('teste-catalogo-invalido-R','UTF8')),'hex'),rev,'HOMOLOGACAO CATALOGO',
        jsonb_set(lote,'{0,itens}',jsonb_build_array(item,item)));
      RAISE EXCEPTION USING ERRCODE='ZX002',MESSAGE='Lote inválido aceito';
    EXCEPTION WHEN raise_exception THEN
      GET STACKED DIAGNOSTICS erro=MESSAGE_TEXT;
      IF erro<>'SKU repetido no pedido; revisão necessária' THEN RAISE; END IF;
      respostas := respostas || jsonb_build_array(erro);
    END;
    SELECT jsonb_agg(jsonb_build_object(
      'pedido',to_jsonb(p)-ARRAY['id','criado_em','atualizado_em','ultima_importacao_id'],
      'lote',imp.hash_completo,
      'detalhes',to_jsonb(d)-'pedido_pk',
      'itens',(SELECT jsonb_agg(to_jsonb(i)-ARRAY['id','pedido_pk','atualizado_em'] ORDER BY i.chave_item)
        FROM bigmais_exp.pedidos_itens i WHERE i.pedido_pk=p.id),
      'historico',(SELECT jsonb_agg(jsonb_build_object('tipo',h.tipo,'alteracoes',h.alteracoes,'lote',hi.hash_completo) ORDER BY h.importacao_id)
        FROM bigmais_exp.pedidos_historico h JOIN bigmais_exp.importacoes_pedidos hi ON hi.id=h.importacao_id WHERE h.pedido_pk=p.id)
    ) ORDER BY p.pedido_id) INTO estado
    FROM bigmais_exp.pedidos p JOIN bigmais_exp.pedidos_detalhes d ON d.pedido_pk=p.id
    JOIN bigmais_exp.importacoes_pedidos imp ON imp.id=p.ultima_importacao_id
    WHERE p.pedido_id IN (p1,p2);
    IF NOT EXISTS(SELECT 1 FROM bigmais_exp.pedidos_itens i JOIN bigmais_exp.pedidos p ON p.id=i.pedido_pk
      WHERE p.pedido_id=p1 AND i.sku=ausente AND i.produto_id IS NULL AND i.item_cortado AND i.qtd_origem=0)
    THEN RAISE EXCEPTION 'Item ausente/removido não preservado'; END IF;
    resultado := jsonb_build_object('respostas',respostas,'estado',estado);
    RAISE EXCEPTION USING ERRCODE='ZX001',MESSAGE='Reverter dados de homologação';
  EXCEPTION WHEN SQLSTATE 'ZX001' THEN NULL;
  END;
  IF EXISTS(SELECT 1 FROM bigmais_exp.pedidos p WHERE p.pedido_id IN (p1,p2))
  THEN RAISE EXCEPTION 'Dados fictícios não revertidos'; END IF;
  RETURN resultado;
END $teste$;
INSERT INTO teste_catalogo_importacao VALUES (pg_temp.testar_importador_catalogo());

-- APLICAR_CANDIDATA_AQUI

DO $comparar$
DECLARE antes jsonb; depois jsonb;
BEGIN
  IF md5(pg_get_functiondef('bigmais_exp.importar_pedidos_lote_v1(text,text,bigint,text,jsonb)'::regprocedure))<>'7ed84657431a29e902ad7bc51f134dfa'
  THEN RAISE EXCEPTION 'Candidata não aplicada no marcador de homologação'; END IF;
  SELECT resposta INTO antes FROM teste_catalogo_importacao;
  depois := pg_temp.testar_importador_catalogo();
  IF antes IS NULL OR antes IS DISTINCT FROM depois THEN
    RAISE EXCEPTION 'Resultado ou estado final divergente do importador original';
  END IF;
  RAISE NOTICE 'Homologação: respostas e estado final equivalentes';
END $comparar$;
ROLLBACK;
