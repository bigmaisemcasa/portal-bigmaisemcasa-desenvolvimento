-- DEV apenas. Sincronização pontual do conteúdo com o ativo, preservando IDs.
-- A autoria histórica permanece; a alteração administrativa está registrada no GitHub.
DO $sync$
DECLARE c_id uuid; n int;
BEGIN
 SELECT c.id INTO STRICT c_id FROM bigmais_exp.cestas_composicoes_v1 c JOIN bigmais_exp.produtos p ON p.id=c.produto_id WHERE p.sku='43870' AND c.versao=3 FOR UPDATE OF c;
 UPDATE bigmais_exp.cestas_composicao_itens_v1 SET descricao_generica='Biscoito Cream Cracker' WHERE cesta_id=c_id AND ordem=10 AND descricao_generica='Biscoito Cream Cracker ou Água e Sal 345g' AND quantidade=1 AND peso_individual_kg=0.350 AND volumes_por_unidade=1;
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>1 THEN RAISE EXCEPTION 'Composição alterada ou não encontrada'; END IF;
 UPDATE bigmais_exp.cestas_composicoes_v1 SET versao=versao+1,atualizado_em=clock_timestamp() WHERE id=c_id;
END $sync$;
