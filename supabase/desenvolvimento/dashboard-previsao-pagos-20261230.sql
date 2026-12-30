-- Substitui a candidata de pendências, que não foi publicada.
-- Somente pagamento PAGO e situação operacional elegível, ou etapa posterior
-- de atendimento já iniciada/concluída. Não alterar o fechamento fiscal.
DO $patch$
DECLARE
  assinatura constant text := 'bigmais_exp.dashboard_previsao_diaria_v1(date,text)';
  f text;
  a constant text[] := ARRAY[
    $a$SELECT p.id,p.modalidade,p.valor_origem,$a$,
    $a$AND p.status_origem IN ('PAGAMENTO AUTORIZADO','EM SEPARACAO','EM FATURAMENTO','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA','ENTREGUE')$a$,
    $a$'faturados',count(*) FILTER(WHERE faturado),'a_faturar',count(*) FILTER(WHERE NOT faturado)$a$
  ];
  b constant text[] := ARRAY[
    $b$SELECT p.id,p.modalidade,p.valor_origem,p.status_origem,$b$,
    $b$AND p.status_origem IN ('PAGAMENTO AUTORIZADO','AGUARDANDO LIBERACAO','PAGAMENTO PENDENTE','EM SEPARACAO','EM FATURAMENTO','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA','ENTREGUE')$b$,
    $b$'faturados',count(*) FILTER(WHERE faturado),'a_faturar',count(*) FILTER(WHERE NOT faturado),
    'aguardando_liberacao',count(*) FILTER(WHERE status_origem='AGUARDANDO LIBERACAO'),
    'valor_aguardando_liberacao',sum(valor_origem) FILTER(WHERE status_origem='AGUARDANDO LIBERACAO'),
    'pagamento_pendente',count(*) FILTER(WHERE status_origem='PAGAMENTO PENDENTE'),
    'valor_pagamento_pendente',sum(valor_origem) FILTER(WHERE status_origem='PAGAMENTO PENDENTE')$b$
  ];
  filtro constant text := a[2];
  filtro_pago constant text := $pago$AND p.status_origem IN ('PAGAMENTO AUTORIZADO','AGUARDANDO LIBERACAO','EM SEPARACAO','EM FATURAMENTO','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA','ENTREGUE')
      AND (p.status_origem=ANY(bigmais_exp.producao_status_elegiveis_v1())
        OR p.status_origem IN ('EM FATURAMENTO','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA','ENTREGUE'))
      AND EXISTS (
        SELECT 1 FROM bigmais_exp.pedidos_detalhes d
        WHERE d.pedido_pk=p.id AND d.status_pagamento='PAGO'
      )$pago$;
  j int;
  acl_antes aclitem[];
  dono_antes oid;
  config_antes text[];
BEGIN
  SELECT pg_get_functiondef(p.oid),p.proacl,p.proowner,p.proconfig INTO f,acl_antes,dono_antes,config_antes
  FROM pg_proc p WHERE p.oid=to_regprocedure(assinatura);
  IF f IS NULL OR md5(f) NOT IN ('a5fab011284477904988a6eedc750c55','83404571ae8073ca94c54325a7841ca8') THEN
    RAISE EXCEPTION 'Definição da previsão divergente';
  END IF;
  IF md5(f)='83404571ae8073ca94c54325a7841ca8' THEN
    FOR j IN 1..array_length(b,1) LOOP
      IF length(f)-length(replace(f,b[j],''))<>length(b[j]) THEN
        RAISE EXCEPTION 'Âncora de reversão divergente: %',j;
      END IF;
      f:=replace(f,b[j],a[j]);
    END LOOP;
  END IF;
  IF md5(f)<>'a5fab011284477904988a6eedc750c55' OR length(f)-length(replace(f,filtro,''))<>length(filtro) THEN
    RAISE EXCEPTION 'Definição base não restaurada';
  END IF;
  EXECUTE replace(f,filtro,filtro_pago);
  IF EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=to_regprocedure(assinatura)
    AND (p.proacl IS DISTINCT FROM acl_antes OR p.proowner IS DISTINCT FROM dono_antes
      OR p.proconfig IS DISTINCT FROM config_antes OR NOT p.prosecdef OR p.provolatile<>'s'))
    OR has_function_privilege('anon',assinatura,'EXECUTE')
  THEN RAISE EXCEPTION 'Contrato de segurança divergente'; END IF;
END $patch$;
