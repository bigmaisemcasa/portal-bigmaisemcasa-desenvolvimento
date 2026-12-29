import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const sql=ler('supabase/desenvolvimento/dashboard-resumo-v1.sql'),ui=ler('global/js/dashboard/painel.js');
test('pedidos com cesta separados, sem alterar itens financeiros',()=>{
  assert.match(sql,/composicoes_candidatas AS MATERIALIZED/);
  assert.match(sql,/i\.qtd_origem=0/);
  assert.match(sql,/item_cortado AND NOT composicao_pendente/);
  assert.match(sql,/item_incluido AND NOT inclusao_pendente/);
  assert.match(sql,/sum\(valor_origem\) total FROM itens GROUP BY 1/);
  assert.match(sql,/SELECT DISTINCT i\.pedido_pk FROM itens i JOIN skus_composicao/);assert.match(sql,/item_cortado AND NOT composicao_pendente AND NOT pedido_com_cesta/);assert.match(ui,/Rankings de cortes, inclusões e variações de peso excluem todos os pedidos com cesta/);
});
