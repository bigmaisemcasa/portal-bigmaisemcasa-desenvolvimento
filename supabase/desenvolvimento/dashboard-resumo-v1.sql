-- Dashboard DEV: consulta agregada, sem gravação de pedidos.
-- A função interna exige sessão ativa, perfil e permissões existentes, além de escopo por loja.
CREATE OR REPLACE FUNCTION bigmais_exp.dashboard_resumo_v1(p_inicio date,p_fim date,p_loja text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE c jsonb; ini date; fim date; max_data date; min_data date; resultado jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Acesso negado'; END IF;
  PERFORM bigmais_exp.cargo_exigir_sessao_v1();
  c:=public.bigmais_exp_contexto_acesso();
  IF c->>'perfil' IS DISTINCT FROM 'admin' OR NOT (coalesce(c->'acoes','[]'::jsonb) ?& ARRAY['consultar_pedidos_producao','consultar_entregas','consultar']) THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Dashboard não autorizado';
  END IF;
  IF p_loja IS NOT NULL AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(c->'lojas') l WHERE l->>'id'=p_loja) THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Loja não autorizada';
  END IF;
  SELECT min(p.data_pedido),max(greatest(p.data_pedido,p.data_nota_fiscal)) INTO min_data,max_data
    FROM bigmais_exp.pedidos p WHERE p.arquivado_em IS NULL AND (p_loja IS NULL OR p.loja_id=p_loja) AND EXISTS(SELECT 1 FROM jsonb_array_elements(c->'lojas') l WHERE l->>'id'=p.loja_id);
  fim:=coalesce(p_fim,max_data,(now() AT TIME ZONE 'America/Sao_Paulo')::date);
  ini:=coalesce(p_inicio,date_trunc('month',fim)::date);
  IF ini>fim OR fim-ini>92 THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Selecione até 93 dias'; END IF;
  WITH lojas AS MATERIALIZED (
    SELECT l->>'id' id,l->>'rotulo' rotulo FROM jsonb_array_elements(c->'lojas') l WHERE p_loja IS NULL OR l->>'id'=p_loja
  ), pedidos AS MATERIALIZED (
    SELECT p.*,l.rotulo FROM bigmais_exp.pedidos p JOIN lojas l ON l.id=p.loja_id
    WHERE p.arquivado_em IS NULL AND p.data_pedido BETWEEN ini AND fim
  ), validos AS MATERIALIZED (
    SELECT p.*,l.rotulo FROM bigmais_exp.pedidos p JOIN lojas l ON l.id=p.loja_id
    WHERE p.arquivado_em IS NULL AND p.status_origem IN ('ENTREGUE','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA') AND btrim(p.nota_fiscal) ~ '^[0-9]+
  ), itens AS MATERIALIZED (
    SELECT i.*,v.data_pedido FROM bigmais_exp.pedidos_itens i JOIN validos v ON v.id=i.pedido_pk
  ), tot_itens AS (
    SELECT pedido_pk,count(*) n,count(*) FILTER(WHERE valor_origem IS NULL) faltam,sum(valor_origem) total FROM itens GROUP BY 1
  ), conc AS MATERIALIZED (
    SELECT v.id,v.pedido_id,v.rotulo,v.valor_origem informado,
      CASE WHEN t.n>0 AND t.faltam=0 THEN t.total+v.taxa_origem-v.desconto_total_produtos-v.cashback END calculado
    FROM validos v LEFT JOIN tot_itens t ON t.pedido_pk=v.id
  ), base AS (
    SELECT count(*) pedidos,count(*) FILTER(WHERE modalidade='ENTREGA') entregas,count(*) FILTER(WHERE modalidade='RETIRADA') retiradas,
      sum(valor_origem) valor_faturado,
      count(*) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) comparaveis,
      sum(valor_original) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) inicial,
      sum(valor_origem) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) final,
      sum(taxa_origem) FILTER(WHERE modalidade='ENTREGA') taxa_entrega,sum(taxa_origem) FILTER(WHERE modalidade='RETIRADA') taxa_retirada,
      sum(valor_origem) FILTER(WHERE modalidade='ENTREGA') valor_entrega,sum(valor_origem) FILTER(WHERE modalidade='RETIRADA') valor_retirada,
      count(*) FILTER(WHERE data_pedido=data_prevista) mesmo_dia,count(*) FILTER(WHERE data_prevista IS NOT NULL) com_previsao,
      count(*) FILTER(WHERE nullif(btrim(nota_fiscal),'') IS NOT NULL AND data_nota_fiscal IS NOT NULL) com_nf,
      count(*) FILTER(WHERE valor_origem IS NULL) sem_final,count(*) FILTER(WHERE taxa_origem IS NULL) sem_taxa
    FROM validos
  ), itens_base AS (
    SELECT count(*) FILTER(WHERE NOT coalesce(item_incluido,false)) linhas_originais,count(*) FILTER(WHERE qtd_origem>0) linhas_atendidas,
      count(*) FILTER(WHERE item_incluido) incluidos,count(*) FILTER(WHERE item_cortado) cortados,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas,
      sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_kg,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('UN','UNIDADE')) un,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO')) kg
    FROM itens
  ), prod AS (
    SELECT sku,max(descricao) descricao,upper(unidade) unidade,sum(qtd_origem) quantidade,sum(valor_origem) valor,
      count(*) FILTER(WHERE item_cortado) cortes,sum(qtd_original) FILTER(WHERE item_cortado) qtd_cortada,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      count(*) FILTER(WHERE item_incluido) inclusoes,sum(qtd_origem) FILTER(WHERE item_incluido) qtd_incluida,sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,
      sum(qtd_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_inicial,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_final,
      sum(valor_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_inicial,
      sum(valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_final,
      sum(qtd_original-qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_qtd,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_valor,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas
    FROM itens GROUP BY sku,upper(unidade)
  ), cli AS (
    SELECT v.id,v.valor_origem, nullif(upper(btrim(c.dados->>'bairro')),'') bairro,
      CASE WHEN c.dados->>'cpf' ~ '^[0-9]{11}$' THEN c.dados->>'cpf' END cpf,
      nullif(btrim(c.dados->>'nome'),'') nome,d.forma_pagamento,d.status_pagamento
    FROM validos v LEFT JOIN bigmais_exp.pedidos_clientes_posvenda_v1 c ON c.pedido_pk=v.id
    LEFT JOIN bigmais_exp.pedidos_detalhes d ON d.pedido_pk=v.id
  ), agenda AS (
    SELECT l.rotulo loja,p.data_prevista data,count(*) previstos,count(*) FILTER(WHERE p.status_origem='ENTREGUE') concluidos
    FROM bigmais_exp.pedidos p JOIN lojas l ON l.id=p.loja_id WHERE p.arquivado_em IS NULL AND p.modalidade='ENTREGA' AND p.status_origem<>'CANCELADO' AND p.data_prevista BETWEEN ini AND fim GROUP BY 1,2
  ), lanc AS (
    SELECT l.rotulo loja,e.data,sum(e.quantidade) lancados FROM bigmais_exp.lancamentos_entregas e JOIN lojas l ON l.rotulo=e.loja
    WHERE e.data BETWEEN ini AND fim AND upper(btrim(e.funcao))='MOTORISTA' GROUP BY 1,2
  ), entregas AS (
    SELECT coalesce(a.loja,e.loja) loja,coalesce(a.data,e.data) data,coalesce(a.previstos,0) previstos,coalesce(a.concluidos,0) concluidos,coalesce(e.lancados,0) lancados,coalesce(e.lancados,0)-coalesce(a.concluidos,0) diferenca
    FROM agenda a FULL JOIN lanc e USING(loja,data)
  ), sol_origem AS MATERIALIZED (
    SELECT s.*,l.id loja_id,
      count(*) OVER (PARTITION BY s.loja,s.tipo,s.protocolo) repeticoes,
      CASE WHEN btrim(s.json_completo->>'valorEstorno') ~ '^R\$[[:space:]]*([0-9]+|[0-9]{1,3}(\.[0-9]{3})+),[0-9]{2}$'
        THEN replace(replace(regexp_replace(s.json_completo->>'valorEstorno','[^0-9,.]','','g'),'.',''),',','.')::numeric END estorno_valor,
      CASE WHEN btrim(s.json_completo->>'valorDevolvido') ~ '^R\$[[:space:]]*([0-9]+|[0-9]{1,3}(\.[0-9]{3})+),[0-9]{2}$'
        THEN replace(replace(regexp_replace(s.json_completo->>'valorDevolvido','[^0-9,.]','','g'),'.',''),',','.')::numeric END devolvido_valor
    FROM bigmais_exp.solicitacoes s JOIN lojas l ON l.rotulo=s.loja
  ), sol_periodo AS MATERIALIZED (
    SELECT s.*,
      EXISTS(SELECT 1 FROM bigmais_exp.pedidos p WHERE p.loja_id=s.loja_id AND p.pedido_id=btrim(s.pedido)) pedido_localizado,
      EXISTS(SELECT 1 FROM sol_origem d WHERE d.loja=s.loja AND d.tipo='DEV' AND d.protocolo=s.protocolo_devolucao AND d.pedido=s.pedido AND d.repeticoes=1) dev_localizada
    FROM sol_origem s
    WHERE s.data_solicitacao ~ '^[0-9]{2}/[0-9]{2}/[0-9]{4}' AND (substr(s.data_solicitacao,7,4)||'-'||substr(s.data_solicitacao,4,2)||'-'||substr(s.data_solicitacao,1,2)) BETWEEN ini::text AND fim::text
  ), sol AS (
    SELECT tipo,status,count(*) quantidade,
      sum(estorno_valor) FILTER(WHERE tipo='EST' AND repeticoes=1 AND nullif(btrim(protocolo),'') IS NOT NULL AND json_completo->>'pedidoNaoPago' IS DISTINCT FROM 'true') valor_estorno,
      sum(devolvido_valor) FILTER(WHERE tipo='EST' AND repeticoes=1 AND nullif(btrim(protocolo),'') IS NOT NULL) valor_devolvido_registrado,
      count(*) FILTER(WHERE tipo='EST' AND (estorno_valor IS NULL OR repeticoes<>1 OR nullif(btrim(protocolo),'') IS NULL)) sem_valor,
      count(*) FILTER(WHERE tipo='EST' AND json_completo->>'pedidoNaoPago'='true') nao_pago,
      count(*) FILTER(WHERE pedido_localizado) pedidos_localizados,
      count(*) FILTER(WHERE tipo='EST' AND dev_localizada) dev_vinculadas
    FROM sol_periodo GROUP BY 1,2
  ), motivos AS (
    SELECT tipo,
      CASE WHEN lower(btrim(motivo)) IN ('produto avariado','produto vencido','produto errado / trocado','desistência do cliente','quis devolver','comprou errado','comprou produto errado','não gostou do produto','solicitado pelo cliente','produto não foi entregue','produto mandado errado','produto danificado no transporte','produto avariado no transporte','produto com qualidade comprometida','produto não enviado','item não foi entregue','cancelou compra') THEN lower(btrim(motivo))
      WHEN nullif(btrim(motivo),'') IS NULL THEN 'não informado' ELSE 'outros motivos' END motivo,
      count(*) quantidade FROM sol_periodo GROUP BY 1,2
  )
  SELECT jsonb_build_object(
    'inicio',ini,'fim',fim,'base_inicio',min_data,'base_fim',max_data,
    'ultima_importacao',(SELECT max(v.atualizado_em) FROM bigmais_exp.pedidos v JOIN lojas l ON l.id=v.loja_id),
    'operacional',(SELECT jsonb_build_object('recebidos',count(*),'cancelados',count(*) FILTER(WHERE status_origem='CANCELADO'),'sem_criterio_fiscal',count(*) FILTER(WHERE status_origem IS DISTINCT FROM 'CANCELADO' AND NOT coalesce(status_origem IN ('ENTREGUE','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA') AND btrim(nota_fiscal) ~ '^[0-9]+,'itens',(SELECT to_jsonb(i) FROM itens_base i),
    'status',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_origem,'NÃO INFORMADO') nome,count(*) quantidade FROM pedidos GROUP BY 1) s),'[]'::jsonb),
    'diario',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.data) FROM (SELECT data_nota_fiscal data,count(*) pedidos,sum(valor_origem) valor,count(*) FILTER(WHERE valor_origem IS NULL) pendentes FROM validos GROUP BY 1) s),'[]'::jsonb),
    'rotas',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(nullif(btrim(rota),''),'SEM ROTA') nome,count(*) pedidos,sum(valor_origem) valor FROM validos WHERE modalidade='ENTREGA' GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'bairros',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT bairro nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE bairro IS NOT NULL GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'clientes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(max(nome),'Cliente identificado') nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE cpf IS NOT NULL GROUP BY cpf ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cobertura',(SELECT jsonb_build_object('bairro',count(bairro),'cliente',count(cpf),'pagamento',count(forma_pagamento)) FROM cli),
    'pagamentos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(forma_pagamento,'NÃO INFORMADO') nome,count(*) quantidade,sum(valor_origem) valor FROM cli GROUP BY 1) s),'[]'::jsonb),
    'status_pagamento',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_pagamento,'NÃO INFORMADO') nome,count(*) quantidade FROM cli GROUP BY 1) s),'[]'::jsonb),
    'vendidos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT * FROM prod WHERE quantidade>0 ORDER BY valor DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cortes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_cortado DESC NULLS LAST) FROM (SELECT * FROM prod WHERE cortes>0 ORDER BY valor_cortado DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'inclusoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_incluido DESC NULLS LAST) FROM (SELECT * FROM prod WHERE inclusoes>0 ORDER BY valor_incluido DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'peso',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.variacao_valor) DESC NULLS LAST) FROM (SELECT * FROM prod WHERE variacao_valor<>0 ORDER BY abs(variacao_valor) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'entregas',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.data,e.loja) FROM entregas e),'[]'::jsonb),
    'solicitacoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.tipo,s.status) FROM sol s),'[]'::jsonb),
    'posvenda',(SELECT jsonb_build_object(
      'devolucoes_concluidas',coalesce(sum(quantidade) FILTER(WHERE tipo='DEV' AND status='Concluída'),0),
      'trocas_concluidas',coalesce(sum(quantidade) FILTER(WHERE tipo='TRC' AND status='Concluída'),0),
      'estornos_concluidos',coalesce(sum(quantidade) FILTER(WHERE tipo='EST' AND status='Concluída'),0),
      'valor_estornos_concluidos',sum(valor_estorno) FILTER(WHERE tipo='EST' AND status='Concluída'),
      'valor_estornos_pendentes',sum(valor_estorno) FILTER(WHERE tipo='EST' AND status='Aguardando Financeiro'),
      'estornos_sem_valor',coalesce(sum(sem_valor) FILTER(WHERE tipo='EST' AND status='Concluída'),0),
      'estornos_pendentes_sem_valor',coalesce(sum(sem_valor) FILTER(WHERE tipo='EST' AND status='Aguardando Financeiro'),0),
      'estornos_vinculados',coalesce(sum(dev_vinculadas) FILTER(WHERE tipo='EST'),0)) FROM sol),
    'motivos_posvenda',coalesce((SELECT jsonb_agg(to_jsonb(m) ORDER BY m.quantidade DESC,m.tipo,m.motivo) FROM motivos m),'[]'::jsonb),
    'conciliacao',(SELECT jsonb_build_object('corretos',count(*) FILTER(WHERE informado=calculado),'divergentes',count(*) FILTER(WHERE informado<>calculado),'pendentes',count(*) FILTER(WHERE informado IS NULL OR calculado IS NULL)) FROM conc),
    'divergencias',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.diferenca) DESC NULLS LAST) FROM (SELECT rotulo loja,pedido_id pedido,informado,calculado,informado-calculado diferenca FROM conc WHERE informado IS DISTINCT FROM calculado OR informado IS NULL ORDER BY abs(informado-calculado) DESC NULLS LAST LIMIT 100) s),'[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$$;
REVOKE ALL ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.bigmais_exp_dashboard_resumo_v1(p_inicio date DEFAULT NULL,p_fim date DEFAULT NULL,p_loja text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT bigmais_exp.dashboard_resumo_v1(p_inicio,p_fim,p_loja);
$$;
REVOKE ALL ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) TO authenticated;
 AND btrim(p.nota_fiscal) !~ '^0+
  ), itens AS MATERIALIZED (
    SELECT i.*,v.data_pedido FROM bigmais_exp.pedidos_itens i JOIN validos v ON v.id=i.pedido_pk
  ), tot_itens AS (
    SELECT pedido_pk,count(*) n,count(*) FILTER(WHERE valor_origem IS NULL) faltam,sum(valor_origem) total FROM itens GROUP BY 1
  ), conc AS MATERIALIZED (
    SELECT v.id,v.pedido_id,v.rotulo,v.valor_origem informado,
      CASE WHEN t.n>0 AND t.faltam=0 THEN t.total+v.taxa_origem-v.desconto_total_produtos-v.cashback END calculado
    FROM validos v LEFT JOIN tot_itens t ON t.pedido_pk=v.id
  ), base AS (
    SELECT count(*) pedidos,count(*) FILTER(WHERE modalidade='ENTREGA') entregas,count(*) FILTER(WHERE modalidade='RETIRADA') retiradas,
      count(*) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) comparaveis,
      sum(valor_original) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) inicial,
      sum(valor_origem) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) final,
      sum(taxa_origem) FILTER(WHERE modalidade='ENTREGA') taxa_entrega,sum(taxa_origem) FILTER(WHERE modalidade='RETIRADA') taxa_retirada,
      sum(valor_origem) FILTER(WHERE modalidade='ENTREGA') valor_entrega,sum(valor_origem) FILTER(WHERE modalidade='RETIRADA') valor_retirada,
      count(*) FILTER(WHERE data_pedido=data_prevista) mesmo_dia,count(*) FILTER(WHERE data_prevista IS NOT NULL) com_previsao,
      count(*) FILTER(WHERE nullif(btrim(nota_fiscal),'') IS NOT NULL AND data_nota_fiscal IS NOT NULL) com_nf,
      count(*) FILTER(WHERE valor_origem IS NULL) sem_final,count(*) FILTER(WHERE taxa_origem IS NULL) sem_taxa
    FROM validos
  ), itens_base AS (
    SELECT count(*) FILTER(WHERE NOT coalesce(item_incluido,false)) linhas_originais,count(*) FILTER(WHERE qtd_origem>0) linhas_atendidas,
      count(*) FILTER(WHERE item_incluido) incluidos,count(*) FILTER(WHERE item_cortado) cortados,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas,
      sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_kg,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('UN','UNIDADE')) un,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO')) kg
    FROM itens
  ), prod AS (
    SELECT sku,max(descricao) descricao,upper(unidade) unidade,sum(qtd_origem) quantidade,sum(valor_origem) valor,
      count(*) FILTER(WHERE item_cortado) cortes,sum(qtd_original) FILTER(WHERE item_cortado) qtd_cortada,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      count(*) FILTER(WHERE item_incluido) inclusoes,sum(qtd_origem) FILTER(WHERE item_incluido) qtd_incluida,sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,
      sum(qtd_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_inicial,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_final,
      sum(valor_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_inicial,
      sum(valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_final,
      sum(qtd_original-qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_qtd,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_valor,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas
    FROM itens GROUP BY sku,upper(unidade)
  ), cli AS (
    SELECT v.id,v.valor_origem, nullif(upper(btrim(c.dados->>'bairro')),'') bairro,
      CASE WHEN c.dados->>'cpf' ~ '^[0-9]{11}$' THEN c.dados->>'cpf' END cpf,
      nullif(btrim(c.dados->>'nome'),'') nome,d.forma_pagamento,d.status_pagamento
    FROM validos v LEFT JOIN bigmais_exp.pedidos_clientes_posvenda_v1 c ON c.pedido_pk=v.id
    LEFT JOIN bigmais_exp.pedidos_detalhes d ON d.pedido_pk=v.id
  ), agenda AS (
    SELECT l.rotulo loja,p.data_prevista data,count(*) previstos,count(*) FILTER(WHERE p.status_origem='ENTREGUE') concluidos
    FROM bigmais_exp.pedidos p JOIN lojas l ON l.id=p.loja_id WHERE p.arquivado_em IS NULL AND p.modalidade='ENTREGA' AND p.status_origem<>'CANCELADO' AND p.data_prevista BETWEEN ini AND fim GROUP BY 1,2
  ), lanc AS (
    SELECT l.rotulo loja,e.data,sum(e.quantidade) lancados FROM bigmais_exp.lancamentos_entregas e JOIN lojas l ON l.rotulo=e.loja
    WHERE e.data BETWEEN ini AND fim AND upper(btrim(e.funcao))='MOTORISTA' GROUP BY 1,2
  ), entregas AS (
    SELECT coalesce(a.loja,e.loja) loja,coalesce(a.data,e.data) data,coalesce(a.previstos,0) previstos,coalesce(a.concluidos,0) concluidos,coalesce(e.lancados,0) lancados,coalesce(e.lancados,0)-coalesce(a.concluidos,0) diferenca
    FROM agenda a FULL JOIN lanc e USING(loja,data)
  ), sol AS (
    SELECT s.tipo,s.status,count(*) quantidade FROM bigmais_exp.solicitacoes s JOIN lojas l ON l.rotulo=s.loja
    WHERE s.data_solicitacao ~ '^[0-9]{2}/[0-9]{2}/[0-9]{4}' AND (substr(s.data_solicitacao,7,4)||'-'||substr(s.data_solicitacao,4,2)||'-'||substr(s.data_solicitacao,1,2)) BETWEEN ini::text AND fim::text GROUP BY 1,2
  )
  SELECT jsonb_build_object(
    'inicio',ini,'fim',fim,'base_inicio',min_data,'base_fim',max_data,
    'ultima_importacao',(SELECT max(v.atualizado_em) FROM bigmais_exp.pedidos v JOIN lojas l ON l.id=v.loja_id),
    'resumo',(SELECT to_jsonb(b) FROM base b),'itens',(SELECT to_jsonb(i) FROM itens_base i),
    'status',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_origem,'NÃO INFORMADO') nome,count(*) quantidade FROM pedidos GROUP BY 1) s),'[]'::jsonb),
    'diario',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.data) FROM (SELECT data_pedido data,count(*) pedidos,sum(valor_origem) valor,count(*) FILTER(WHERE valor_origem IS NULL) pendentes FROM validos GROUP BY 1) s),'[]'::jsonb),
    'rotas',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(nullif(btrim(rota),''),'SEM ROTA') nome,count(*) pedidos,sum(valor_origem) valor FROM validos WHERE modalidade='ENTREGA' GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'bairros',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT bairro nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE bairro IS NOT NULL GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'clientes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(max(nome),'Cliente identificado') nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE cpf IS NOT NULL GROUP BY cpf ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cobertura',(SELECT jsonb_build_object('bairro',count(bairro),'cliente',count(cpf),'pagamento',count(forma_pagamento)) FROM cli),
    'pagamentos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(forma_pagamento,'NÃO INFORMADO') nome,count(*) quantidade,sum(valor_origem) valor FROM cli GROUP BY 1) s),'[]'::jsonb),
    'status_pagamento',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_pagamento,'NÃO INFORMADO') nome,count(*) quantidade FROM cli GROUP BY 1) s),'[]'::jsonb),
    'vendidos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT * FROM prod WHERE quantidade>0 ORDER BY valor DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cortes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_cortado DESC NULLS LAST) FROM (SELECT * FROM prod WHERE cortes>0 ORDER BY valor_cortado DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'inclusoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_incluido DESC NULLS LAST) FROM (SELECT * FROM prod WHERE inclusoes>0 ORDER BY valor_incluido DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'peso',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.variacao_valor) DESC NULLS LAST) FROM (SELECT * FROM prod WHERE variacao_valor<>0 ORDER BY abs(variacao_valor) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'entregas',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.data,e.loja) FROM entregas e),'[]'::jsonb),
    'solicitacoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.tipo,s.status) FROM sol s),'[]'::jsonb),
    'conciliacao',(SELECT jsonb_build_object('corretos',count(*) FILTER(WHERE informado=calculado),'divergentes',count(*) FILTER(WHERE informado<>calculado),'pendentes',count(*) FILTER(WHERE informado IS NULL OR calculado IS NULL)) FROM conc),
    'divergencias',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.diferenca) DESC NULLS LAST) FROM (SELECT rotulo loja,pedido_id pedido,informado,calculado,informado-calculado diferenca FROM conc WHERE informado IS DISTINCT FROM calculado OR informado IS NULL ORDER BY abs(informado-calculado) DESC NULLS LAST LIMIT 100) s),'[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$$;
REVOKE ALL ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.bigmais_exp_dashboard_resumo_v1(p_inicio date DEFAULT NULL,p_fim date DEFAULT NULL,p_loja text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT bigmais_exp.dashboard_resumo_v1(p_inicio,p_fim,p_loja);
$$;
REVOKE ALL ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) TO authenticated;
 AND p.data_nota_fiscal IS NOT NULL
      AND p.data_nota_fiscal BETWEEN ini AND fim
  ), itens AS MATERIALIZED (
    SELECT i.*,v.data_pedido FROM bigmais_exp.pedidos_itens i JOIN validos v ON v.id=i.pedido_pk
  ), tot_itens AS (
    SELECT pedido_pk,count(*) n,count(*) FILTER(WHERE valor_origem IS NULL) faltam,sum(valor_origem) total FROM itens GROUP BY 1
  ), conc AS MATERIALIZED (
    SELECT v.id,v.pedido_id,v.rotulo,v.valor_origem informado,
      CASE WHEN t.n>0 AND t.faltam=0 THEN t.total+v.taxa_origem-v.desconto_total_produtos-v.cashback END calculado
    FROM validos v LEFT JOIN tot_itens t ON t.pedido_pk=v.id
  ), base AS (
    SELECT count(*) pedidos,count(*) FILTER(WHERE modalidade='ENTREGA') entregas,count(*) FILTER(WHERE modalidade='RETIRADA') retiradas,
      count(*) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) comparaveis,
      sum(valor_original) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) inicial,
      sum(valor_origem) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) final,
      sum(taxa_origem) FILTER(WHERE modalidade='ENTREGA') taxa_entrega,sum(taxa_origem) FILTER(WHERE modalidade='RETIRADA') taxa_retirada,
      sum(valor_origem) FILTER(WHERE modalidade='ENTREGA') valor_entrega,sum(valor_origem) FILTER(WHERE modalidade='RETIRADA') valor_retirada,
      count(*) FILTER(WHERE data_pedido=data_prevista) mesmo_dia,count(*) FILTER(WHERE data_prevista IS NOT NULL) com_previsao,
      count(*) FILTER(WHERE nullif(btrim(nota_fiscal),'') IS NOT NULL AND data_nota_fiscal IS NOT NULL) com_nf,
      count(*) FILTER(WHERE valor_origem IS NULL) sem_final,count(*) FILTER(WHERE taxa_origem IS NULL) sem_taxa
    FROM validos
  ), itens_base AS (
    SELECT count(*) FILTER(WHERE NOT coalesce(item_incluido,false)) linhas_originais,count(*) FILTER(WHERE qtd_origem>0) linhas_atendidas,
      count(*) FILTER(WHERE item_incluido) incluidos,count(*) FILTER(WHERE item_cortado) cortados,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas,
      sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_kg,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('UN','UNIDADE')) un,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO')) kg
    FROM itens
  ), prod AS (
    SELECT sku,max(descricao) descricao,upper(unidade) unidade,sum(qtd_origem) quantidade,sum(valor_origem) valor,
      count(*) FILTER(WHERE item_cortado) cortes,sum(qtd_original) FILTER(WHERE item_cortado) qtd_cortada,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      count(*) FILTER(WHERE item_incluido) inclusoes,sum(qtd_origem) FILTER(WHERE item_incluido) qtd_incluida,sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,
      sum(qtd_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_inicial,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_final,
      sum(valor_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_inicial,
      sum(valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_final,
      sum(qtd_original-qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_qtd,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_valor,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas
    FROM itens GROUP BY sku,upper(unidade)
  ), cli AS (
    SELECT v.id,v.valor_origem, nullif(upper(btrim(c.dados->>'bairro')),'') bairro,
      CASE WHEN c.dados->>'cpf' ~ '^[0-9]{11}$' THEN c.dados->>'cpf' END cpf,
      nullif(btrim(c.dados->>'nome'),'') nome,d.forma_pagamento,d.status_pagamento
    FROM validos v LEFT JOIN bigmais_exp.pedidos_clientes_posvenda_v1 c ON c.pedido_pk=v.id
    LEFT JOIN bigmais_exp.pedidos_detalhes d ON d.pedido_pk=v.id
  ), agenda AS (
    SELECT l.rotulo loja,p.data_prevista data,count(*) previstos,count(*) FILTER(WHERE p.status_origem='ENTREGUE') concluidos
    FROM bigmais_exp.pedidos p JOIN lojas l ON l.id=p.loja_id WHERE p.arquivado_em IS NULL AND p.modalidade='ENTREGA' AND p.status_origem<>'CANCELADO' AND p.data_prevista BETWEEN ini AND fim GROUP BY 1,2
  ), lanc AS (
    SELECT l.rotulo loja,e.data,sum(e.quantidade) lancados FROM bigmais_exp.lancamentos_entregas e JOIN lojas l ON l.rotulo=e.loja
    WHERE e.data BETWEEN ini AND fim AND upper(btrim(e.funcao))='MOTORISTA' GROUP BY 1,2
  ), entregas AS (
    SELECT coalesce(a.loja,e.loja) loja,coalesce(a.data,e.data) data,coalesce(a.previstos,0) previstos,coalesce(a.concluidos,0) concluidos,coalesce(e.lancados,0) lancados,coalesce(e.lancados,0)-coalesce(a.concluidos,0) diferenca
    FROM agenda a FULL JOIN lanc e USING(loja,data)
  ), sol AS (
    SELECT s.tipo,s.status,count(*) quantidade FROM bigmais_exp.solicitacoes s JOIN lojas l ON l.rotulo=s.loja
    WHERE s.data_solicitacao ~ '^[0-9]{2}/[0-9]{2}/[0-9]{4}' AND (substr(s.data_solicitacao,7,4)||'-'||substr(s.data_solicitacao,4,2)||'-'||substr(s.data_solicitacao,1,2)) BETWEEN ini::text AND fim::text GROUP BY 1,2
  )
  SELECT jsonb_build_object(
    'inicio',ini,'fim',fim,'base_inicio',min_data,'base_fim',max_data,
    'ultima_importacao',(SELECT max(v.atualizado_em) FROM bigmais_exp.pedidos v JOIN lojas l ON l.id=v.loja_id),
    'resumo',(SELECT to_jsonb(b) FROM base b),'itens',(SELECT to_jsonb(i) FROM itens_base i),
    'status',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_origem,'NÃO INFORMADO') nome,count(*) quantidade FROM pedidos GROUP BY 1) s),'[]'::jsonb),
    'diario',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.data) FROM (SELECT data_pedido data,count(*) pedidos,sum(valor_origem) valor,count(*) FILTER(WHERE valor_origem IS NULL) pendentes FROM validos GROUP BY 1) s),'[]'::jsonb),
    'rotas',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(nullif(btrim(rota),''),'SEM ROTA') nome,count(*) pedidos,sum(valor_origem) valor FROM validos WHERE modalidade='ENTREGA' GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'bairros',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT bairro nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE bairro IS NOT NULL GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'clientes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(max(nome),'Cliente identificado') nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE cpf IS NOT NULL GROUP BY cpf ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cobertura',(SELECT jsonb_build_object('bairro',count(bairro),'cliente',count(cpf),'pagamento',count(forma_pagamento)) FROM cli),
    'pagamentos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(forma_pagamento,'NÃO INFORMADO') nome,count(*) quantidade,sum(valor_origem) valor FROM cli GROUP BY 1) s),'[]'::jsonb),
    'status_pagamento',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_pagamento,'NÃO INFORMADO') nome,count(*) quantidade FROM cli GROUP BY 1) s),'[]'::jsonb),
    'vendidos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT * FROM prod WHERE quantidade>0 ORDER BY valor DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cortes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_cortado DESC NULLS LAST) FROM (SELECT * FROM prod WHERE cortes>0 ORDER BY valor_cortado DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'inclusoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_incluido DESC NULLS LAST) FROM (SELECT * FROM prod WHERE inclusoes>0 ORDER BY valor_incluido DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'peso',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.variacao_valor) DESC NULLS LAST) FROM (SELECT * FROM prod WHERE variacao_valor<>0 ORDER BY abs(variacao_valor) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'entregas',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.data,e.loja) FROM entregas e),'[]'::jsonb),
    'solicitacoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.tipo,s.status) FROM sol s),'[]'::jsonb),
    'conciliacao',(SELECT jsonb_build_object('corretos',count(*) FILTER(WHERE informado=calculado),'divergentes',count(*) FILTER(WHERE informado<>calculado),'pendentes',count(*) FILTER(WHERE informado IS NULL OR calculado IS NULL)) FROM conc),
    'divergencias',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.diferenca) DESC NULLS LAST) FROM (SELECT rotulo loja,pedido_id pedido,informado,calculado,informado-calculado diferenca FROM conc WHERE informado IS DISTINCT FROM calculado OR informado IS NULL ORDER BY abs(informado-calculado) DESC NULLS LAST LIMIT 100) s),'[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$$;
REVOKE ALL ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.bigmais_exp_dashboard_resumo_v1(p_inicio date DEFAULT NULL,p_fim date DEFAULT NULL,p_loja text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT bigmais_exp.dashboard_resumo_v1(p_inicio,p_fim,p_loja);
$$;
REVOKE ALL ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) TO authenticated;
 AND btrim(nota_fiscal) !~ '^0+,'itens',(SELECT to_jsonb(i) FROM itens_base i),
    'status',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_origem,'NÃO INFORMADO') nome,count(*) quantidade FROM pedidos GROUP BY 1) s),'[]'::jsonb),
    'diario',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.data) FROM (SELECT data_nota_fiscal data,count(*) pedidos,sum(valor_origem) valor,count(*) FILTER(WHERE valor_origem IS NULL) pendentes FROM validos GROUP BY 1) s),'[]'::jsonb),
    'rotas',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(nullif(btrim(rota),''),'SEM ROTA') nome,count(*) pedidos,sum(valor_origem) valor FROM validos WHERE modalidade='ENTREGA' GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'bairros',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT bairro nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE bairro IS NOT NULL GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'clientes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(max(nome),'Cliente identificado') nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE cpf IS NOT NULL GROUP BY cpf ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cobertura',(SELECT jsonb_build_object('bairro',count(bairro),'cliente',count(cpf),'pagamento',count(forma_pagamento)) FROM cli),
    'pagamentos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(forma_pagamento,'NÃO INFORMADO') nome,count(*) quantidade,sum(valor_origem) valor FROM cli GROUP BY 1) s),'[]'::jsonb),
    'status_pagamento',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_pagamento,'NÃO INFORMADO') nome,count(*) quantidade FROM cli GROUP BY 1) s),'[]'::jsonb),
    'vendidos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT * FROM prod WHERE quantidade>0 ORDER BY valor DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cortes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_cortado DESC NULLS LAST) FROM (SELECT * FROM prod WHERE cortes>0 ORDER BY valor_cortado DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'inclusoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_incluido DESC NULLS LAST) FROM (SELECT * FROM prod WHERE inclusoes>0 ORDER BY valor_incluido DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'peso',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.variacao_valor) DESC NULLS LAST) FROM (SELECT * FROM prod WHERE variacao_valor<>0 ORDER BY abs(variacao_valor) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'entregas',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.data,e.loja) FROM entregas e),'[]'::jsonb),
    'solicitacoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.tipo,s.status) FROM sol s),'[]'::jsonb),
    'conciliacao',(SELECT jsonb_build_object('corretos',count(*) FILTER(WHERE informado=calculado),'divergentes',count(*) FILTER(WHERE informado<>calculado),'pendentes',count(*) FILTER(WHERE informado IS NULL OR calculado IS NULL)) FROM conc),
    'divergencias',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.diferenca) DESC NULLS LAST) FROM (SELECT rotulo loja,pedido_id pedido,informado,calculado,informado-calculado diferenca FROM conc WHERE informado IS DISTINCT FROM calculado OR informado IS NULL ORDER BY abs(informado-calculado) DESC NULLS LAST LIMIT 100) s),'[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$$;
REVOKE ALL ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.bigmais_exp_dashboard_resumo_v1(p_inicio date DEFAULT NULL,p_fim date DEFAULT NULL,p_loja text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT bigmais_exp.dashboard_resumo_v1(p_inicio,p_fim,p_loja);
$$;
REVOKE ALL ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) TO authenticated;
 AND btrim(p.nota_fiscal) !~ '^0+
  ), itens AS MATERIALIZED (
    SELECT i.*,v.data_pedido FROM bigmais_exp.pedidos_itens i JOIN validos v ON v.id=i.pedido_pk
  ), tot_itens AS (
    SELECT pedido_pk,count(*) n,count(*) FILTER(WHERE valor_origem IS NULL) faltam,sum(valor_origem) total FROM itens GROUP BY 1
  ), conc AS MATERIALIZED (
    SELECT v.id,v.pedido_id,v.rotulo,v.valor_origem informado,
      CASE WHEN t.n>0 AND t.faltam=0 THEN t.total+v.taxa_origem-v.desconto_total_produtos-v.cashback END calculado
    FROM validos v LEFT JOIN tot_itens t ON t.pedido_pk=v.id
  ), base AS (
    SELECT count(*) pedidos,count(*) FILTER(WHERE modalidade='ENTREGA') entregas,count(*) FILTER(WHERE modalidade='RETIRADA') retiradas,
      count(*) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) comparaveis,
      sum(valor_original) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) inicial,
      sum(valor_origem) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) final,
      sum(taxa_origem) FILTER(WHERE modalidade='ENTREGA') taxa_entrega,sum(taxa_origem) FILTER(WHERE modalidade='RETIRADA') taxa_retirada,
      sum(valor_origem) FILTER(WHERE modalidade='ENTREGA') valor_entrega,sum(valor_origem) FILTER(WHERE modalidade='RETIRADA') valor_retirada,
      count(*) FILTER(WHERE data_pedido=data_prevista) mesmo_dia,count(*) FILTER(WHERE data_prevista IS NOT NULL) com_previsao,
      count(*) FILTER(WHERE nullif(btrim(nota_fiscal),'') IS NOT NULL AND data_nota_fiscal IS NOT NULL) com_nf,
      count(*) FILTER(WHERE valor_origem IS NULL) sem_final,count(*) FILTER(WHERE taxa_origem IS NULL) sem_taxa
    FROM validos
  ), itens_base AS (
    SELECT count(*) FILTER(WHERE NOT coalesce(item_incluido,false)) linhas_originais,count(*) FILTER(WHERE qtd_origem>0) linhas_atendidas,
      count(*) FILTER(WHERE item_incluido) incluidos,count(*) FILTER(WHERE item_cortado) cortados,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas,
      sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_kg,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('UN','UNIDADE')) un,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO')) kg
    FROM itens
  ), prod AS (
    SELECT sku,max(descricao) descricao,upper(unidade) unidade,sum(qtd_origem) quantidade,sum(valor_origem) valor,
      count(*) FILTER(WHERE item_cortado) cortes,sum(qtd_original) FILTER(WHERE item_cortado) qtd_cortada,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      count(*) FILTER(WHERE item_incluido) inclusoes,sum(qtd_origem) FILTER(WHERE item_incluido) qtd_incluida,sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,
      sum(qtd_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_inicial,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_final,
      sum(valor_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_inicial,
      sum(valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_final,
      sum(qtd_original-qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_qtd,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_valor,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas
    FROM itens GROUP BY sku,upper(unidade)
  ), cli AS (
    SELECT v.id,v.valor_origem, nullif(upper(btrim(c.dados->>'bairro')),'') bairro,
      CASE WHEN c.dados->>'cpf' ~ '^[0-9]{11}$' THEN c.dados->>'cpf' END cpf,
      nullif(btrim(c.dados->>'nome'),'') nome,d.forma_pagamento,d.status_pagamento
    FROM validos v LEFT JOIN bigmais_exp.pedidos_clientes_posvenda_v1 c ON c.pedido_pk=v.id
    LEFT JOIN bigmais_exp.pedidos_detalhes d ON d.pedido_pk=v.id
  ), agenda AS (
    SELECT l.rotulo loja,p.data_prevista data,count(*) previstos,count(*) FILTER(WHERE p.status_origem='ENTREGUE') concluidos
    FROM bigmais_exp.pedidos p JOIN lojas l ON l.id=p.loja_id WHERE p.arquivado_em IS NULL AND p.modalidade='ENTREGA' AND p.status_origem<>'CANCELADO' AND p.data_prevista BETWEEN ini AND fim GROUP BY 1,2
  ), lanc AS (
    SELECT l.rotulo loja,e.data,sum(e.quantidade) lancados FROM bigmais_exp.lancamentos_entregas e JOIN lojas l ON l.rotulo=e.loja
    WHERE e.data BETWEEN ini AND fim AND upper(btrim(e.funcao))='MOTORISTA' GROUP BY 1,2
  ), entregas AS (
    SELECT coalesce(a.loja,e.loja) loja,coalesce(a.data,e.data) data,coalesce(a.previstos,0) previstos,coalesce(a.concluidos,0) concluidos,coalesce(e.lancados,0) lancados,coalesce(e.lancados,0)-coalesce(a.concluidos,0) diferenca
    FROM agenda a FULL JOIN lanc e USING(loja,data)
  ), sol AS (
    SELECT s.tipo,s.status,count(*) quantidade FROM bigmais_exp.solicitacoes s JOIN lojas l ON l.rotulo=s.loja
    WHERE s.data_solicitacao ~ '^[0-9]{2}/[0-9]{2}/[0-9]{4}' AND (substr(s.data_solicitacao,7,4)||'-'||substr(s.data_solicitacao,4,2)||'-'||substr(s.data_solicitacao,1,2)) BETWEEN ini::text AND fim::text GROUP BY 1,2
  )
  SELECT jsonb_build_object(
    'inicio',ini,'fim',fim,'base_inicio',min_data,'base_fim',max_data,
    'ultima_importacao',(SELECT max(v.atualizado_em) FROM bigmais_exp.pedidos v JOIN lojas l ON l.id=v.loja_id),
    'resumo',(SELECT to_jsonb(b) FROM base b),'itens',(SELECT to_jsonb(i) FROM itens_base i),
    'status',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_origem,'NÃO INFORMADO') nome,count(*) quantidade FROM pedidos GROUP BY 1) s),'[]'::jsonb),
    'diario',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.data) FROM (SELECT data_pedido data,count(*) pedidos,sum(valor_origem) valor,count(*) FILTER(WHERE valor_origem IS NULL) pendentes FROM validos GROUP BY 1) s),'[]'::jsonb),
    'rotas',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(nullif(btrim(rota),''),'SEM ROTA') nome,count(*) pedidos,sum(valor_origem) valor FROM validos WHERE modalidade='ENTREGA' GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'bairros',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT bairro nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE bairro IS NOT NULL GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'clientes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(max(nome),'Cliente identificado') nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE cpf IS NOT NULL GROUP BY cpf ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cobertura',(SELECT jsonb_build_object('bairro',count(bairro),'cliente',count(cpf),'pagamento',count(forma_pagamento)) FROM cli),
    'pagamentos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(forma_pagamento,'NÃO INFORMADO') nome,count(*) quantidade,sum(valor_origem) valor FROM cli GROUP BY 1) s),'[]'::jsonb),
    'status_pagamento',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_pagamento,'NÃO INFORMADO') nome,count(*) quantidade FROM cli GROUP BY 1) s),'[]'::jsonb),
    'vendidos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT * FROM prod WHERE quantidade>0 ORDER BY valor DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cortes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_cortado DESC NULLS LAST) FROM (SELECT * FROM prod WHERE cortes>0 ORDER BY valor_cortado DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'inclusoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_incluido DESC NULLS LAST) FROM (SELECT * FROM prod WHERE inclusoes>0 ORDER BY valor_incluido DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'peso',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.variacao_valor) DESC NULLS LAST) FROM (SELECT * FROM prod WHERE variacao_valor<>0 ORDER BY abs(variacao_valor) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'entregas',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.data,e.loja) FROM entregas e),'[]'::jsonb),
    'solicitacoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.tipo,s.status) FROM sol s),'[]'::jsonb),
    'conciliacao',(SELECT jsonb_build_object('corretos',count(*) FILTER(WHERE informado=calculado),'divergentes',count(*) FILTER(WHERE informado<>calculado),'pendentes',count(*) FILTER(WHERE informado IS NULL OR calculado IS NULL)) FROM conc),
    'divergencias',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.diferenca) DESC NULLS LAST) FROM (SELECT rotulo loja,pedido_id pedido,informado,calculado,informado-calculado diferenca FROM conc WHERE informado IS DISTINCT FROM calculado OR informado IS NULL ORDER BY abs(informado-calculado) DESC NULLS LAST LIMIT 100) s),'[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$$;
REVOKE ALL ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.bigmais_exp_dashboard_resumo_v1(p_inicio date DEFAULT NULL,p_fim date DEFAULT NULL,p_loja text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT bigmais_exp.dashboard_resumo_v1(p_inicio,p_fim,p_loja);
$$;
REVOKE ALL ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) TO authenticated;
 AND p.data_nota_fiscal IS NOT NULL
      AND p.data_nota_fiscal BETWEEN ini AND fim
  ), itens AS MATERIALIZED (
    SELECT i.*,v.data_pedido FROM bigmais_exp.pedidos_itens i JOIN validos v ON v.id=i.pedido_pk
  ), tot_itens AS (
    SELECT pedido_pk,count(*) n,count(*) FILTER(WHERE valor_origem IS NULL) faltam,sum(valor_origem) total FROM itens GROUP BY 1
  ), conc AS MATERIALIZED (
    SELECT v.id,v.pedido_id,v.rotulo,v.valor_origem informado,
      CASE WHEN t.n>0 AND t.faltam=0 THEN t.total+v.taxa_origem-v.desconto_total_produtos-v.cashback END calculado
    FROM validos v LEFT JOIN tot_itens t ON t.pedido_pk=v.id
  ), base AS (
    SELECT count(*) pedidos,count(*) FILTER(WHERE modalidade='ENTREGA') entregas,count(*) FILTER(WHERE modalidade='RETIRADA') retiradas,
      count(*) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) comparaveis,
      sum(valor_original) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) inicial,
      sum(valor_origem) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) final,
      sum(taxa_origem) FILTER(WHERE modalidade='ENTREGA') taxa_entrega,sum(taxa_origem) FILTER(WHERE modalidade='RETIRADA') taxa_retirada,
      sum(valor_origem) FILTER(WHERE modalidade='ENTREGA') valor_entrega,sum(valor_origem) FILTER(WHERE modalidade='RETIRADA') valor_retirada,
      count(*) FILTER(WHERE data_pedido=data_prevista) mesmo_dia,count(*) FILTER(WHERE data_prevista IS NOT NULL) com_previsao,
      count(*) FILTER(WHERE nullif(btrim(nota_fiscal),'') IS NOT NULL AND data_nota_fiscal IS NOT NULL) com_nf,
      count(*) FILTER(WHERE valor_origem IS NULL) sem_final,count(*) FILTER(WHERE taxa_origem IS NULL) sem_taxa
    FROM validos
  ), itens_base AS (
    SELECT count(*) FILTER(WHERE NOT coalesce(item_incluido,false)) linhas_originais,count(*) FILTER(WHERE qtd_origem>0) linhas_atendidas,
      count(*) FILTER(WHERE item_incluido) incluidos,count(*) FILTER(WHERE item_cortado) cortados,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas,
      sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_kg,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('UN','UNIDADE')) un,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO')) kg
    FROM itens
  ), prod AS (
    SELECT sku,max(descricao) descricao,upper(unidade) unidade,sum(qtd_origem) quantidade,sum(valor_origem) valor,
      count(*) FILTER(WHERE item_cortado) cortes,sum(qtd_original) FILTER(WHERE item_cortado) qtd_cortada,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      count(*) FILTER(WHERE item_incluido) inclusoes,sum(qtd_origem) FILTER(WHERE item_incluido) qtd_incluida,sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,
      sum(qtd_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_inicial,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_final,
      sum(valor_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_inicial,
      sum(valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_final,
      sum(qtd_original-qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_qtd,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_valor,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas
    FROM itens GROUP BY sku,upper(unidade)
  ), cli AS (
    SELECT v.id,v.valor_origem, nullif(upper(btrim(c.dados->>'bairro')),'') bairro,
      CASE WHEN c.dados->>'cpf' ~ '^[0-9]{11}$' THEN c.dados->>'cpf' END cpf,
      nullif(btrim(c.dados->>'nome'),'') nome,d.forma_pagamento,d.status_pagamento
    FROM validos v LEFT JOIN bigmais_exp.pedidos_clientes_posvenda_v1 c ON c.pedido_pk=v.id
    LEFT JOIN bigmais_exp.pedidos_detalhes d ON d.pedido_pk=v.id
  ), agenda AS (
    SELECT l.rotulo loja,p.data_prevista data,count(*) previstos,count(*) FILTER(WHERE p.status_origem='ENTREGUE') concluidos
    FROM bigmais_exp.pedidos p JOIN lojas l ON l.id=p.loja_id WHERE p.arquivado_em IS NULL AND p.modalidade='ENTREGA' AND p.status_origem<>'CANCELADO' AND p.data_prevista BETWEEN ini AND fim GROUP BY 1,2
  ), lanc AS (
    SELECT l.rotulo loja,e.data,sum(e.quantidade) lancados FROM bigmais_exp.lancamentos_entregas e JOIN lojas l ON l.rotulo=e.loja
    WHERE e.data BETWEEN ini AND fim AND upper(btrim(e.funcao))='MOTORISTA' GROUP BY 1,2
  ), entregas AS (
    SELECT coalesce(a.loja,e.loja) loja,coalesce(a.data,e.data) data,coalesce(a.previstos,0) previstos,coalesce(a.concluidos,0) concluidos,coalesce(e.lancados,0) lancados,coalesce(e.lancados,0)-coalesce(a.concluidos,0) diferenca
    FROM agenda a FULL JOIN lanc e USING(loja,data)
  ), sol AS (
    SELECT s.tipo,s.status,count(*) quantidade FROM bigmais_exp.solicitacoes s JOIN lojas l ON l.rotulo=s.loja
    WHERE s.data_solicitacao ~ '^[0-9]{2}/[0-9]{2}/[0-9]{4}' AND (substr(s.data_solicitacao,7,4)||'-'||substr(s.data_solicitacao,4,2)||'-'||substr(s.data_solicitacao,1,2)) BETWEEN ini::text AND fim::text GROUP BY 1,2
  )
  SELECT jsonb_build_object(
    'inicio',ini,'fim',fim,'base_inicio',min_data,'base_fim',max_data,
    'ultima_importacao',(SELECT max(v.atualizado_em) FROM bigmais_exp.pedidos v JOIN lojas l ON l.id=v.loja_id),
    'resumo',(SELECT to_jsonb(b) FROM base b),'itens',(SELECT to_jsonb(i) FROM itens_base i),
    'status',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_origem,'NÃO INFORMADO') nome,count(*) quantidade FROM pedidos GROUP BY 1) s),'[]'::jsonb),
    'diario',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.data) FROM (SELECT data_pedido data,count(*) pedidos,sum(valor_origem) valor,count(*) FILTER(WHERE valor_origem IS NULL) pendentes FROM validos GROUP BY 1) s),'[]'::jsonb),
    'rotas',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(nullif(btrim(rota),''),'SEM ROTA') nome,count(*) pedidos,sum(valor_origem) valor FROM validos WHERE modalidade='ENTREGA' GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'bairros',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT bairro nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE bairro IS NOT NULL GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'clientes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(max(nome),'Cliente identificado') nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE cpf IS NOT NULL GROUP BY cpf ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cobertura',(SELECT jsonb_build_object('bairro',count(bairro),'cliente',count(cpf),'pagamento',count(forma_pagamento)) FROM cli),
    'pagamentos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(forma_pagamento,'NÃO INFORMADO') nome,count(*) quantidade,sum(valor_origem) valor FROM cli GROUP BY 1) s),'[]'::jsonb),
    'status_pagamento',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_pagamento,'NÃO INFORMADO') nome,count(*) quantidade FROM cli GROUP BY 1) s),'[]'::jsonb),
    'vendidos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT * FROM prod WHERE quantidade>0 ORDER BY valor DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cortes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_cortado DESC NULLS LAST) FROM (SELECT * FROM prod WHERE cortes>0 ORDER BY valor_cortado DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'inclusoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_incluido DESC NULLS LAST) FROM (SELECT * FROM prod WHERE inclusoes>0 ORDER BY valor_incluido DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'peso',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.variacao_valor) DESC NULLS LAST) FROM (SELECT * FROM prod WHERE variacao_valor<>0 ORDER BY abs(variacao_valor) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'entregas',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.data,e.loja) FROM entregas e),'[]'::jsonb),
    'solicitacoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.tipo,s.status) FROM sol s),'[]'::jsonb),
    'conciliacao',(SELECT jsonb_build_object('corretos',count(*) FILTER(WHERE informado=calculado),'divergentes',count(*) FILTER(WHERE informado<>calculado),'pendentes',count(*) FILTER(WHERE informado IS NULL OR calculado IS NULL)) FROM conc),
    'divergencias',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.diferenca) DESC NULLS LAST) FROM (SELECT rotulo loja,pedido_id pedido,informado,calculado,informado-calculado diferenca FROM conc WHERE informado IS DISTINCT FROM calculado OR informado IS NULL ORDER BY abs(informado-calculado) DESC NULLS LAST LIMIT 100) s),'[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$$;
REVOKE ALL ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.bigmais_exp_dashboard_resumo_v1(p_inicio date DEFAULT NULL,p_fim date DEFAULT NULL,p_loja text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT bigmais_exp.dashboard_resumo_v1(p_inicio,p_fim,p_loja);
$$;
REVOKE ALL ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) TO authenticated;
 AND data_nota_fiscal IS NOT NULL,false))) FROM pedidos),
    'resumo',(SELECT to_jsonb(b) FROM base b),'itens',(SELECT to_jsonb(i) FROM itens_base i),
    'status',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_origem,'NÃO INFORMADO') nome,count(*) quantidade FROM pedidos GROUP BY 1) s),'[]'::jsonb),
    'diario',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.data) FROM (SELECT data_nota_fiscal data,count(*) pedidos,sum(valor_origem) valor,count(*) FILTER(WHERE valor_origem IS NULL) pendentes FROM validos GROUP BY 1) s),'[]'::jsonb),
    'rotas',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(nullif(btrim(rota),''),'SEM ROTA') nome,count(*) pedidos,sum(valor_origem) valor FROM validos WHERE modalidade='ENTREGA' GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'bairros',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT bairro nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE bairro IS NOT NULL GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'clientes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(max(nome),'Cliente identificado') nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE cpf IS NOT NULL GROUP BY cpf ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cobertura',(SELECT jsonb_build_object('bairro',count(bairro),'cliente',count(cpf),'pagamento',count(forma_pagamento)) FROM cli),
    'pagamentos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(forma_pagamento,'NÃO INFORMADO') nome,count(*) quantidade,sum(valor_origem) valor FROM cli GROUP BY 1) s),'[]'::jsonb),
    'status_pagamento',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_pagamento,'NÃO INFORMADO') nome,count(*) quantidade FROM cli GROUP BY 1) s),'[]'::jsonb),
    'vendidos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT * FROM prod WHERE quantidade>0 ORDER BY valor DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cortes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_cortado DESC NULLS LAST) FROM (SELECT * FROM prod WHERE cortes>0 ORDER BY valor_cortado DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'inclusoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_incluido DESC NULLS LAST) FROM (SELECT * FROM prod WHERE inclusoes>0 ORDER BY valor_incluido DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'peso',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.variacao_valor) DESC NULLS LAST) FROM (SELECT * FROM prod WHERE variacao_valor<>0 ORDER BY abs(variacao_valor) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'entregas',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.data,e.loja) FROM entregas e),'[]'::jsonb),
    'solicitacoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.tipo,s.status) FROM sol s),'[]'::jsonb),
    'conciliacao',(SELECT jsonb_build_object('corretos',count(*) FILTER(WHERE informado=calculado),'divergentes',count(*) FILTER(WHERE informado<>calculado),'pendentes',count(*) FILTER(WHERE informado IS NULL OR calculado IS NULL)) FROM conc),
    'divergencias',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.diferenca) DESC NULLS LAST) FROM (SELECT rotulo loja,pedido_id pedido,informado,calculado,informado-calculado diferenca FROM conc WHERE informado IS DISTINCT FROM calculado OR informado IS NULL ORDER BY abs(informado-calculado) DESC NULLS LAST LIMIT 100) s),'[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$$;
REVOKE ALL ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.bigmais_exp_dashboard_resumo_v1(p_inicio date DEFAULT NULL,p_fim date DEFAULT NULL,p_loja text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT bigmais_exp.dashboard_resumo_v1(p_inicio,p_fim,p_loja);
$$;
REVOKE ALL ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) TO authenticated;
 AND btrim(p.nota_fiscal) !~ '^0+
  ), itens AS MATERIALIZED (
    SELECT i.*,v.data_pedido FROM bigmais_exp.pedidos_itens i JOIN validos v ON v.id=i.pedido_pk
  ), tot_itens AS (
    SELECT pedido_pk,count(*) n,count(*) FILTER(WHERE valor_origem IS NULL) faltam,sum(valor_origem) total FROM itens GROUP BY 1
  ), conc AS MATERIALIZED (
    SELECT v.id,v.pedido_id,v.rotulo,v.valor_origem informado,
      CASE WHEN t.n>0 AND t.faltam=0 THEN t.total+v.taxa_origem-v.desconto_total_produtos-v.cashback END calculado
    FROM validos v LEFT JOIN tot_itens t ON t.pedido_pk=v.id
  ), base AS (
    SELECT count(*) pedidos,count(*) FILTER(WHERE modalidade='ENTREGA') entregas,count(*) FILTER(WHERE modalidade='RETIRADA') retiradas,
      count(*) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) comparaveis,
      sum(valor_original) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) inicial,
      sum(valor_origem) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) final,
      sum(taxa_origem) FILTER(WHERE modalidade='ENTREGA') taxa_entrega,sum(taxa_origem) FILTER(WHERE modalidade='RETIRADA') taxa_retirada,
      sum(valor_origem) FILTER(WHERE modalidade='ENTREGA') valor_entrega,sum(valor_origem) FILTER(WHERE modalidade='RETIRADA') valor_retirada,
      count(*) FILTER(WHERE data_pedido=data_prevista) mesmo_dia,count(*) FILTER(WHERE data_prevista IS NOT NULL) com_previsao,
      count(*) FILTER(WHERE nullif(btrim(nota_fiscal),'') IS NOT NULL AND data_nota_fiscal IS NOT NULL) com_nf,
      count(*) FILTER(WHERE valor_origem IS NULL) sem_final,count(*) FILTER(WHERE taxa_origem IS NULL) sem_taxa
    FROM validos
  ), itens_base AS (
    SELECT count(*) FILTER(WHERE NOT coalesce(item_incluido,false)) linhas_originais,count(*) FILTER(WHERE qtd_origem>0) linhas_atendidas,
      count(*) FILTER(WHERE item_incluido) incluidos,count(*) FILTER(WHERE item_cortado) cortados,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas,
      sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_kg,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('UN','UNIDADE')) un,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO')) kg
    FROM itens
  ), prod AS (
    SELECT sku,max(descricao) descricao,upper(unidade) unidade,sum(qtd_origem) quantidade,sum(valor_origem) valor,
      count(*) FILTER(WHERE item_cortado) cortes,sum(qtd_original) FILTER(WHERE item_cortado) qtd_cortada,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      count(*) FILTER(WHERE item_incluido) inclusoes,sum(qtd_origem) FILTER(WHERE item_incluido) qtd_incluida,sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,
      sum(qtd_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_inicial,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_final,
      sum(valor_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_inicial,
      sum(valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_final,
      sum(qtd_original-qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_qtd,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_valor,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas
    FROM itens GROUP BY sku,upper(unidade)
  ), cli AS (
    SELECT v.id,v.valor_origem, nullif(upper(btrim(c.dados->>'bairro')),'') bairro,
      CASE WHEN c.dados->>'cpf' ~ '^[0-9]{11}$' THEN c.dados->>'cpf' END cpf,
      nullif(btrim(c.dados->>'nome'),'') nome,d.forma_pagamento,d.status_pagamento
    FROM validos v LEFT JOIN bigmais_exp.pedidos_clientes_posvenda_v1 c ON c.pedido_pk=v.id
    LEFT JOIN bigmais_exp.pedidos_detalhes d ON d.pedido_pk=v.id
  ), agenda AS (
    SELECT l.rotulo loja,p.data_prevista data,count(*) previstos,count(*) FILTER(WHERE p.status_origem='ENTREGUE') concluidos
    FROM bigmais_exp.pedidos p JOIN lojas l ON l.id=p.loja_id WHERE p.arquivado_em IS NULL AND p.modalidade='ENTREGA' AND p.status_origem<>'CANCELADO' AND p.data_prevista BETWEEN ini AND fim GROUP BY 1,2
  ), lanc AS (
    SELECT l.rotulo loja,e.data,sum(e.quantidade) lancados FROM bigmais_exp.lancamentos_entregas e JOIN lojas l ON l.rotulo=e.loja
    WHERE e.data BETWEEN ini AND fim AND upper(btrim(e.funcao))='MOTORISTA' GROUP BY 1,2
  ), entregas AS (
    SELECT coalesce(a.loja,e.loja) loja,coalesce(a.data,e.data) data,coalesce(a.previstos,0) previstos,coalesce(a.concluidos,0) concluidos,coalesce(e.lancados,0) lancados,coalesce(e.lancados,0)-coalesce(a.concluidos,0) diferenca
    FROM agenda a FULL JOIN lanc e USING(loja,data)
  ), sol AS (
    SELECT s.tipo,s.status,count(*) quantidade FROM bigmais_exp.solicitacoes s JOIN lojas l ON l.rotulo=s.loja
    WHERE s.data_solicitacao ~ '^[0-9]{2}/[0-9]{2}/[0-9]{4}' AND (substr(s.data_solicitacao,7,4)||'-'||substr(s.data_solicitacao,4,2)||'-'||substr(s.data_solicitacao,1,2)) BETWEEN ini::text AND fim::text GROUP BY 1,2
  )
  SELECT jsonb_build_object(
    'inicio',ini,'fim',fim,'base_inicio',min_data,'base_fim',max_data,
    'ultima_importacao',(SELECT max(v.atualizado_em) FROM bigmais_exp.pedidos v JOIN lojas l ON l.id=v.loja_id),
    'resumo',(SELECT to_jsonb(b) FROM base b),'itens',(SELECT to_jsonb(i) FROM itens_base i),
    'status',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_origem,'NÃO INFORMADO') nome,count(*) quantidade FROM pedidos GROUP BY 1) s),'[]'::jsonb),
    'diario',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.data) FROM (SELECT data_pedido data,count(*) pedidos,sum(valor_origem) valor,count(*) FILTER(WHERE valor_origem IS NULL) pendentes FROM validos GROUP BY 1) s),'[]'::jsonb),
    'rotas',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(nullif(btrim(rota),''),'SEM ROTA') nome,count(*) pedidos,sum(valor_origem) valor FROM validos WHERE modalidade='ENTREGA' GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'bairros',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT bairro nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE bairro IS NOT NULL GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'clientes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(max(nome),'Cliente identificado') nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE cpf IS NOT NULL GROUP BY cpf ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cobertura',(SELECT jsonb_build_object('bairro',count(bairro),'cliente',count(cpf),'pagamento',count(forma_pagamento)) FROM cli),
    'pagamentos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(forma_pagamento,'NÃO INFORMADO') nome,count(*) quantidade,sum(valor_origem) valor FROM cli GROUP BY 1) s),'[]'::jsonb),
    'status_pagamento',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_pagamento,'NÃO INFORMADO') nome,count(*) quantidade FROM cli GROUP BY 1) s),'[]'::jsonb),
    'vendidos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT * FROM prod WHERE quantidade>0 ORDER BY valor DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cortes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_cortado DESC NULLS LAST) FROM (SELECT * FROM prod WHERE cortes>0 ORDER BY valor_cortado DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'inclusoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_incluido DESC NULLS LAST) FROM (SELECT * FROM prod WHERE inclusoes>0 ORDER BY valor_incluido DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'peso',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.variacao_valor) DESC NULLS LAST) FROM (SELECT * FROM prod WHERE variacao_valor<>0 ORDER BY abs(variacao_valor) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'entregas',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.data,e.loja) FROM entregas e),'[]'::jsonb),
    'solicitacoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.tipo,s.status) FROM sol s),'[]'::jsonb),
    'conciliacao',(SELECT jsonb_build_object('corretos',count(*) FILTER(WHERE informado=calculado),'divergentes',count(*) FILTER(WHERE informado<>calculado),'pendentes',count(*) FILTER(WHERE informado IS NULL OR calculado IS NULL)) FROM conc),
    'divergencias',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.diferenca) DESC NULLS LAST) FROM (SELECT rotulo loja,pedido_id pedido,informado,calculado,informado-calculado diferenca FROM conc WHERE informado IS DISTINCT FROM calculado OR informado IS NULL ORDER BY abs(informado-calculado) DESC NULLS LAST LIMIT 100) s),'[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$$;
REVOKE ALL ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.bigmais_exp_dashboard_resumo_v1(p_inicio date DEFAULT NULL,p_fim date DEFAULT NULL,p_loja text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT bigmais_exp.dashboard_resumo_v1(p_inicio,p_fim,p_loja);
$$;
REVOKE ALL ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) TO authenticated;
 AND p.data_nota_fiscal IS NOT NULL
      AND p.data_nota_fiscal BETWEEN ini AND fim
  ), itens AS MATERIALIZED (
    SELECT i.*,v.data_pedido FROM bigmais_exp.pedidos_itens i JOIN validos v ON v.id=i.pedido_pk
  ), tot_itens AS (
    SELECT pedido_pk,count(*) n,count(*) FILTER(WHERE valor_origem IS NULL) faltam,sum(valor_origem) total FROM itens GROUP BY 1
  ), conc AS MATERIALIZED (
    SELECT v.id,v.pedido_id,v.rotulo,v.valor_origem informado,
      CASE WHEN t.n>0 AND t.faltam=0 THEN t.total+v.taxa_origem-v.desconto_total_produtos-v.cashback END calculado
    FROM validos v LEFT JOIN tot_itens t ON t.pedido_pk=v.id
  ), base AS (
    SELECT count(*) pedidos,count(*) FILTER(WHERE modalidade='ENTREGA') entregas,count(*) FILTER(WHERE modalidade='RETIRADA') retiradas,
      count(*) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) comparaveis,
      sum(valor_original) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) inicial,
      sum(valor_origem) FILTER(WHERE valor_original IS NOT NULL AND valor_origem IS NOT NULL) final,
      sum(taxa_origem) FILTER(WHERE modalidade='ENTREGA') taxa_entrega,sum(taxa_origem) FILTER(WHERE modalidade='RETIRADA') taxa_retirada,
      sum(valor_origem) FILTER(WHERE modalidade='ENTREGA') valor_entrega,sum(valor_origem) FILTER(WHERE modalidade='RETIRADA') valor_retirada,
      count(*) FILTER(WHERE data_pedido=data_prevista) mesmo_dia,count(*) FILTER(WHERE data_prevista IS NOT NULL) com_previsao,
      count(*) FILTER(WHERE nullif(btrim(nota_fiscal),'') IS NOT NULL AND data_nota_fiscal IS NOT NULL) com_nf,
      count(*) FILTER(WHERE valor_origem IS NULL) sem_final,count(*) FILTER(WHERE taxa_origem IS NULL) sem_taxa
    FROM validos
  ), itens_base AS (
    SELECT count(*) FILTER(WHERE NOT coalesce(item_incluido,false)) linhas_originais,count(*) FILTER(WHERE qtd_origem>0) linhas_atendidas,
      count(*) FILTER(WHERE item_incluido) incluidos,count(*) FILTER(WHERE item_cortado) cortados,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas,
      sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_kg,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('UN','UNIDADE')) un,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO')) kg
    FROM itens
  ), prod AS (
    SELECT sku,max(descricao) descricao,upper(unidade) unidade,sum(qtd_origem) quantidade,sum(valor_origem) valor,
      count(*) FILTER(WHERE item_cortado) cortes,sum(qtd_original) FILTER(WHERE item_cortado) qtd_cortada,sum(valor_original) FILTER(WHERE item_cortado) valor_cortado,
      count(*) FILTER(WHERE item_incluido) inclusoes,sum(qtd_origem) FILTER(WHERE item_incluido) qtd_incluida,sum(valor_origem) FILTER(WHERE item_incluido) valor_incluido,
      sum(qtd_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_inicial,
      sum(qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND qtd_original IS NOT NULL AND qtd_origem IS NOT NULL) peso_final,
      sum(valor_original) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_inicial,
      sum(valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false) AND valor_original IS NOT NULL AND valor_origem IS NOT NULL) peso_valor_final,
      sum(qtd_original-qtd_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_qtd,
      sum(valor_original-valor_origem) FILTER(WHERE upper(unidade) IN ('KG','PESO') AND NOT coalesce(item_cortado,false) AND NOT coalesce(item_incluido,false)) variacao_valor,
      count(*) FILTER(WHERE item_cortado AND lower(btrim(motivo_corte))='nao encontrado') rupturas
    FROM itens GROUP BY sku,upper(unidade)
  ), cli AS (
    SELECT v.id,v.valor_origem, nullif(upper(btrim(c.dados->>'bairro')),'') bairro,
      CASE WHEN c.dados->>'cpf' ~ '^[0-9]{11}$' THEN c.dados->>'cpf' END cpf,
      nullif(btrim(c.dados->>'nome'),'') nome,d.forma_pagamento,d.status_pagamento
    FROM validos v LEFT JOIN bigmais_exp.pedidos_clientes_posvenda_v1 c ON c.pedido_pk=v.id
    LEFT JOIN bigmais_exp.pedidos_detalhes d ON d.pedido_pk=v.id
  ), agenda AS (
    SELECT l.rotulo loja,p.data_prevista data,count(*) previstos,count(*) FILTER(WHERE p.status_origem='ENTREGUE') concluidos
    FROM bigmais_exp.pedidos p JOIN lojas l ON l.id=p.loja_id WHERE p.arquivado_em IS NULL AND p.modalidade='ENTREGA' AND p.status_origem<>'CANCELADO' AND p.data_prevista BETWEEN ini AND fim GROUP BY 1,2
  ), lanc AS (
    SELECT l.rotulo loja,e.data,sum(e.quantidade) lancados FROM bigmais_exp.lancamentos_entregas e JOIN lojas l ON l.rotulo=e.loja
    WHERE e.data BETWEEN ini AND fim AND upper(btrim(e.funcao))='MOTORISTA' GROUP BY 1,2
  ), entregas AS (
    SELECT coalesce(a.loja,e.loja) loja,coalesce(a.data,e.data) data,coalesce(a.previstos,0) previstos,coalesce(a.concluidos,0) concluidos,coalesce(e.lancados,0) lancados,coalesce(e.lancados,0)-coalesce(a.concluidos,0) diferenca
    FROM agenda a FULL JOIN lanc e USING(loja,data)
  ), sol AS (
    SELECT s.tipo,s.status,count(*) quantidade FROM bigmais_exp.solicitacoes s JOIN lojas l ON l.rotulo=s.loja
    WHERE s.data_solicitacao ~ '^[0-9]{2}/[0-9]{2}/[0-9]{4}' AND (substr(s.data_solicitacao,7,4)||'-'||substr(s.data_solicitacao,4,2)||'-'||substr(s.data_solicitacao,1,2)) BETWEEN ini::text AND fim::text GROUP BY 1,2
  )
  SELECT jsonb_build_object(
    'inicio',ini,'fim',fim,'base_inicio',min_data,'base_fim',max_data,
    'ultima_importacao',(SELECT max(v.atualizado_em) FROM bigmais_exp.pedidos v JOIN lojas l ON l.id=v.loja_id),
    'resumo',(SELECT to_jsonb(b) FROM base b),'itens',(SELECT to_jsonb(i) FROM itens_base i),
    'status',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_origem,'NÃO INFORMADO') nome,count(*) quantidade FROM pedidos GROUP BY 1) s),'[]'::jsonb),
    'diario',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.data) FROM (SELECT data_pedido data,count(*) pedidos,sum(valor_origem) valor,count(*) FILTER(WHERE valor_origem IS NULL) pendentes FROM validos GROUP BY 1) s),'[]'::jsonb),
    'rotas',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(nullif(btrim(rota),''),'SEM ROTA') nome,count(*) pedidos,sum(valor_origem) valor FROM validos WHERE modalidade='ENTREGA' GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'bairros',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT bairro nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE bairro IS NOT NULL GROUP BY 1 ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'clientes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT coalesce(max(nome),'Cliente identificado') nome,count(*) pedidos,sum(valor_origem) valor FROM cli WHERE cpf IS NOT NULL GROUP BY cpf ORDER BY sum(valor_origem) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cobertura',(SELECT jsonb_build_object('bairro',count(bairro),'cliente',count(cpf),'pagamento',count(forma_pagamento)) FROM cli),
    'pagamentos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(forma_pagamento,'NÃO INFORMADO') nome,count(*) quantidade,sum(valor_origem) valor FROM cli GROUP BY 1) s),'[]'::jsonb),
    'status_pagamento',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.quantidade DESC) FROM (SELECT coalesce(status_pagamento,'NÃO INFORMADO') nome,count(*) quantidade FROM cli GROUP BY 1) s),'[]'::jsonb),
    'vendidos',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor DESC NULLS LAST) FROM (SELECT * FROM prod WHERE quantidade>0 ORDER BY valor DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'cortes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_cortado DESC NULLS LAST) FROM (SELECT * FROM prod WHERE cortes>0 ORDER BY valor_cortado DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'inclusoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.valor_incluido DESC NULLS LAST) FROM (SELECT * FROM prod WHERE inclusoes>0 ORDER BY valor_incluido DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'peso',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.variacao_valor) DESC NULLS LAST) FROM (SELECT * FROM prod WHERE variacao_valor<>0 ORDER BY abs(variacao_valor) DESC NULLS LAST LIMIT 20) s),'[]'::jsonb),
    'entregas',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.data,e.loja) FROM entregas e),'[]'::jsonb),
    'solicitacoes',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.tipo,s.status) FROM sol s),'[]'::jsonb),
    'conciliacao',(SELECT jsonb_build_object('corretos',count(*) FILTER(WHERE informado=calculado),'divergentes',count(*) FILTER(WHERE informado<>calculado),'pendentes',count(*) FILTER(WHERE informado IS NULL OR calculado IS NULL)) FROM conc),
    'divergencias',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY abs(s.diferenca) DESC NULLS LAST) FROM (SELECT rotulo loja,pedido_id pedido,informado,calculado,informado-calculado diferenca FROM conc WHERE informado IS DISTINCT FROM calculado OR informado IS NULL ORDER BY abs(informado-calculado) DESC NULLS LAST LIMIT 100) s),'[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$$;
REVOKE ALL ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION bigmais_exp.dashboard_resumo_v1(date,date,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.bigmais_exp_dashboard_resumo_v1(p_inicio date DEFAULT NULL,p_fim date DEFAULT NULL,p_loja text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT bigmais_exp.dashboard_resumo_v1(p_inicio,p_fim,p_loja);
$$;
REVOKE ALL ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.bigmais_exp_dashboard_resumo_v1(date,date,text) TO authenticated;
