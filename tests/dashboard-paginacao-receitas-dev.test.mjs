import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('tabelas paginadas e ações fixas',()=>{const s=ler('global/js/dashboard/painel.js');assert.match(s,/porPagina=10/);assert.match(s,/rows\.slice\(inicio,fim\)/);assert.match(s,/pagina=0;preencher\(ordenadas\)/);assert.match(s,/dash-acao-fixa/);});
test('receita por SKU e quantidade de cestas',()=>{const s=ler('global/js/dashboard/composicoes-pedido.js');assert.match(s,/d\.referencias\.filter\(x=>x\.sku===m\.sku\)/);assert.match(s,/q\*Number\(x\.quantidade\)/);assert.match(s,/ref.append\(el\('summary','Receita genérica cadastrada \(referência opcional\)'\),receitasPorModelo\(d\)\)/);});
