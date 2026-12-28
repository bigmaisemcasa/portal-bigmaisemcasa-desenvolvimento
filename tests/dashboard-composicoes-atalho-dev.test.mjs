import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('atalho preserva identidade após classificação e limpa detalhe ao trocar seleção',()=>{
 const s=ler('global/js/dashboard/composicoes-pedido.js'),t=ler('global/js/dashboard/painel.js');
 assert.match(s,/new Map\(linhas\.map\(\(linha,i\)=>\[linha,i\]\)\)/);
 assert.match(s,/b\.onclick=\(\)=>selecionar\(indice,true\)/);
 assert.match(s,/seletor\.onchange=\(\)=>\{\s*geracaoDetalhe\+\+;\s*detalhe\.replaceChildren\(\)/);
 assert.match(s,/x\.pedido!==p\.pedido\|\|x\.loja_id!==p\.loja_id/);
 assert.match(t,/td\.append\(acaoLinha\(linha\)\)/);
});
