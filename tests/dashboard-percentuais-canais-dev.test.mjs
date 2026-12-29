import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const ui=ler('global/js/dashboard/painel.js'),comp=ler('global/js/dashboard/composicoes-pedido.js');
const h=ui.slice(ui.indexOf('  function somarInformados('),ui.indexOf('  function grafico(titulo'));
const {participacao}=new Function(h+';return {participacao}')();
test('percentuais e bases',()=>{assert.equal(participacao(31,31),1);assert.equal(participacao(0,0),null);assert.equal(participacao(null,100),null);assert.equal(Math.round(participacao(-211.05,2489.35)*10000)/100,-8.48);assert.match(ui,/percentual\(x.valor_incluido,i.valor_incluido\)/);assert.match(ui,/percentual\(e.concluidos,e.previstos\)/);assert.match(comp,/Faturamento dos pedidos por modelo de cesta/);});
