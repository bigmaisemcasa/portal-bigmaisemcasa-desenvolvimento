import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const sql=ler('supabase/desenvolvimento/dashboard-resumo-v1.sql');
const ui=ler('global/js/dashboard/painel.js');
const portal=ler('global/js/portal-supabase.js');
test('dashboard consulta o servidor com autenticação e sem demonstração',()=>{
  assert.match(portal,/post\('\/rest\/v1\/rpc\/bigmais_exp_dashboard_resumo_v1', filtros, true\)/);
  assert.doesNotMatch(ui,/import\('\.\/demonstracao|dados fictícios/);
  assert.match(ui,/graficoLinha/);
  assert.match(ui,/graficoModalidade/);
});
test('consulta limita período e lojas e exige sessão e permissões',()=>{
  assert.match(sql,/cargo_exigir_sessao_v1/);
  assert.match(sql,/IF NOT \(coalesce\(c->'acoes','\[\]'::jsonb\) \? 'consultar_dashboard'\) THEN/);
  assert.doesNotMatch(sql,/consultar_pedidos_producao/);
  assert.match(sql,/Loja não autorizada/);
  assert.match(sql,/fim-ini>92/);
  assert.match(sql,/REVOKE ALL ON FUNCTION public\.bigmais_exp_dashboard_resumo_v1\(date,date,text\) FROM PUBLIC,anon,authenticated/);
  assert.match(sql,/SECURITY INVOKER/);
});
