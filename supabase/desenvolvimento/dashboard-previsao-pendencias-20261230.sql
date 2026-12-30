-- Amplia somente a população da mensagem de abertura.
-- Mantém o critério fiscal, permissões, data prevista e escopo por loja.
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
  j int;
  acl_antes aclitem[];
  dono_antes oid;
  config_antes text[];
BEGIN
  SELECT pg_get_functiondef(p.oid),p.proacl,p.proowner,p.proconfig INTO f,acl_antes,dono_antes,config_antes
  FROM pg_proc p WHERE p.oid=to_regprocedure(assinatura);
  IF f IS NULL OR md5(f)<>'a5fab011284477904988a6eedc750c55' THEN
    RAISE EXCEPTION 'Definição da previsão divergente';
  END IF;
  FOR j IN 1..array_length(a,1) LOOP
    IF length(f)-length(replace(f,a[j],''))<>length(a[j]) THEN
      RAISE EXCEPTION 'Âncora divergente: %',j;
    END IF;
    f:=replace(f,a[j],b[j]);
  END LOOP;
  EXECUTE f;
  IF EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=to_regprocedure(assinatura)
    AND (p.proacl IS DISTINCT FROM acl_antes OR p.proowner IS DISTINCT FROM dono_antes
      OR p.proconfig IS DISTINCT FROM config_antes OR NOT p.prosecdef OR p.provolatile<>'s'))
  THEN RAISE EXCEPTION 'Contrato de segurança divergente'; END IF;
END $patch$;
