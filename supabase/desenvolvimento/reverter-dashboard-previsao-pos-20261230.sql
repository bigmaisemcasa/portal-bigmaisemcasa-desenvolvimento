-- Reverte somente a exceção POS para a candidata anterior (somente PAGO).
DO $reverter$
DECLARE
  assinatura constant text := 'bigmais_exp.dashboard_previsao_diaria_v1(date,text)';
  f text;
  restaurado text;
  antigo constant text := $old$AND p.status_origem IN ('PAGAMENTO AUTORIZADO','AGUARDANDO LIBERACAO','EM SEPARACAO','EM FATURAMENTO','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA','ENTREGUE')
      AND (p.status_origem=ANY(bigmais_exp.producao_status_elegiveis_v1())
        OR p.status_origem IN ('EM FATURAMENTO','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA','ENTREGUE'))
      AND EXISTS (
        SELECT 1 FROM bigmais_exp.pedidos_detalhes d
        WHERE d.pedido_pk=p.id AND d.status_pagamento='PAGO'
      )$old$;
  novo constant text := $new$AND p.status_origem IN ('PAGAMENTO AUTORIZADO','AGUARDANDO LIBERACAO','EM SEPARACAO','EM FATURAMENTO','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA','ENTREGUE')
      AND (p.status_origem=ANY(bigmais_exp.producao_status_elegiveis_v1())
        OR p.status_origem IN ('EM FATURAMENTO','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA','ENTREGUE'))
      AND EXISTS (
        SELECT 1 FROM bigmais_exp.pedidos_detalhes d
        WHERE d.pedido_pk=p.id AND (d.status_pagamento='PAGO'
          OR (d.forma_pagamento='POS' AND d.status_pagamento='AGUARDANDO_PAGAMENTO'))
      )$new$;
BEGIN
  SELECT pg_get_functiondef(to_regprocedure(assinatura)) INTO f;
  IF f IS NULL OR md5(f)<>'94a112f78798067a73746cf121008d43' THEN
    RAISE EXCEPTION 'Definição mudou; revisar reversão';
  END IF;
  restaurado:=replace(f,novo,antigo);
  IF md5(restaurado)<>'94d22110bcae5c2c4efce23ebaf735ee' THEN
    RAISE EXCEPTION 'Reversão divergente';
  END IF;
  EXECUTE restaurado;
END $reverter$;
