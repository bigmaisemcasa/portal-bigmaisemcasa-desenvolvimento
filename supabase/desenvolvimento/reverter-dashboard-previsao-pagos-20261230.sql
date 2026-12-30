-- Reversão exclusiva da regra paga para a definição original oficial.
DO $reverter$
DECLARE
  assinatura constant text := 'bigmais_exp.dashboard_previsao_diaria_v1(date,text)';
  original text;
  restaurado text;
  novo constant text := $pago$AND p.status_origem IN ('PAGAMENTO AUTORIZADO','AGUARDANDO LIBERACAO','EM SEPARACAO','EM FATURAMENTO','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA','ENTREGUE')
      AND (p.status_origem=ANY(bigmais_exp.producao_status_elegiveis_v1())
        OR p.status_origem IN ('EM FATURAMENTO','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA','ENTREGUE'))
      AND EXISTS (
        SELECT 1 FROM bigmais_exp.pedidos_detalhes d
        WHERE d.pedido_pk=p.id AND d.status_pagamento='PAGO'
      )$pago$;
  antigo constant text := 'AND p.status_origem IN (''PAGAMENTO AUTORIZADO'',''EM SEPARACAO'',''EM FATURAMENTO'',''PRONTO PARA ENTREGA'',''DISPONIVEL PARA RETIRADA'',''ENTREGUE'')';
BEGIN
  SELECT pg_get_functiondef(to_regprocedure(assinatura)) INTO original;
  IF original IS NULL OR md5(original)<>'94d22110bcae5c2c4efce23ebaf735ee' THEN
    RAISE EXCEPTION 'Definição mudou; revisar reversão';
  END IF;
  restaurado:=replace(original,novo,antigo);
  IF md5(restaurado)<>'a5fab011284477904988a6eedc750c55' THEN
    RAISE EXCEPTION 'Reversão não corresponde ao original';
  END IF;
  EXECUTE restaurado;
END $reverter$;
