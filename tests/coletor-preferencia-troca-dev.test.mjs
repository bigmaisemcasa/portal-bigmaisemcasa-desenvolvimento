import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {preferenciaTroca,sugestaoPermitida,sugestaoParaBaixa} from '../producao/coletor-ui.mjs';
test('preferência do pedido é explícita e desconhecido não significa autorizado',()=>{
 assert.equal(preferenciaTroca({opcao_troca:'CANCELAR'}).rotulo,'Cancelar o item');
 assert.equal(preferenciaTroca({opcao_troca:'TROCAR'}).rotulo,'Autorizado');
 assert.equal(preferenciaTroca({opcao_troca:'LIGAR'}).rotulo,'Entre em contato');
 assert.equal(preferenciaTroca({}).codigo,'LIGAR');
 assert.equal(sugestaoPermitida({opcao_troca:'CANCELAR'}),false);
 assert.equal(sugestaoPermitida({opcao_troca:'LIGAR'}),true);
});
test('cancelar não cria sugestão e correção preserva anterior sem interferir na baixa integral',()=>{
 const i={opcao_troca:'CANCELAR',sugestao_sku:'123'};
 assert.equal(sugestaoParaBaixa(i,'FALTA',false,{sku:'456'}),'');
 assert.equal(sugestaoParaBaixa(i,'PARCIAL',true,{sku:'456'}),'123');
 assert.equal(sugestaoParaBaixa(i,'INTEGRAL',true,{sku:'456'}),'');
 assert.equal(sugestaoParaBaixa({opcao_troca:'TROCAR'},'FALTA',false,{sku:'456'}),'456');
});
test('lista e baixa mostram preferência e SQL preserva a cópia do envio',()=>{
 const ui=readFileSync(new URL('../producao/coletor-ui.mjs',import.meta.url),'utf8');
 const sql=readFileSync(new URL('../supabase/desenvolvimento/coletor-preferencia-troca-20261229.sql',import.meta.url),'utf8');
 assert.match(ui,/preferenciaTroca\(x\)/);assert.match(ui,/controlesSug.hidden = !i \|\| !sugestaoPermitida\(i\)/);
 assert.match(ui,/area.append\(controlesSug,sugestaoAnterior,label\('Motivo/);
 assert.match(sql,/WHEN pref_snapshot.item_id IS NOT NULL THEN pref_snapshot.origem->>'opcao_troca' ELSE p.opcao_troca/);
});
