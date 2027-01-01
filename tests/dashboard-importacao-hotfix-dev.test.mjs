import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('adaptador entrega o objeto data ao Dashboard',async()=>{const fonte=ler('global/js/portal-supabase.js');const corpo=fonte.match(/consultar: async filtros => \{([\s\S]*?)\n\s+\},/)[1];const exemplo={resumo:{pedidos:3},itens:{},conciliacao:{},status:[]};const post=async(...a)=>{assert.equal(a[0],'/rest/v1/rpc/bigmais_exp_dashboard_resumo_v1');assert.equal(a[2],true);return {data:exemplo,ms:20};};const fn=new Function('post','return async filtros => {'+corpo+'}')(post);assert.deepEqual(await fn({}),exemplo);});
test('importador reconhece status e preserva histórico das linhas ausentes',()=>{const sql=ler('supabase/desenvolvimento/importador-paridade-20261228.sql');assert.match(sql,/'PAGAMENTO PENDENTE','EM ANALISE'/);assert.match(sql,/REMOVIDO_NA_ORIGEM/);assert.match(sql,/SET qtd_origem=0,valor_origem=0,item_cortado=true/);assert.match(sql,/Identidade ou situação final divergente/);assert.doesNotMatch(sql,/DELETE FROM bigmais_exp\.pedidos_itens/i);});
