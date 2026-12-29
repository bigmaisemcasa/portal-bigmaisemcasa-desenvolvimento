import test from 'node:test';import assert from 'node:assert/strict';
import {localizarBipe,eanEquivalente} from '../producao/coletor-ui.mjs';
import {sugestaoLocal} from '../coletor/offline.mjs';
const p={sku:'788',ean:'604',unidade_designada:'UN',piloto_real:true};
const outro={sku:'604',ean:'7696',unidade_designada:'UN',piloto_real:true};
const etiqueta=bloco=>{const s='2'+bloco+'00450';return s+((10-[...s].reduce((a,c,i)=>a+Number(c)*(i%2?3:1),0)%10)%10);};
test('EAN preenchido não se confunde com SKU e código curto ambíguo não seleciona automaticamente',()=>{assert.equal(eanEquivalente('604','0000000000604'),true);assert.equal(localizarBipe([[p],[outro]],'0000000000604').grupos[0][0].sku,'788');assert.equal(localizarBipe([[p],[outro]],'604').grupos.length,2);assert.equal(localizarBipe([[p]],'0000000000000').grupos.length,0);});
test('etiqueta com PLU de seis posições e preenchimento reconhece UN e KG',()=>{for(const unidade_designada of ['UN','KG'])assert.equal(localizarBipe([[{...p,unidade_designada}]],etiqueta('000604')).grupos[0][0].sku,'788');});
test('offline não resolve código ambíguo entre produtos conhecidos',()=>{const cache={'9|788':{...p,unidade:'UN'},'9|604':{...outro,unidade:'UN'}};assert.equal(sugestaoLocal(cache,'9','0000000000604').sku,'788');assert.equal(sugestaoLocal(cache,'9','604'),null);});
