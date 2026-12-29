import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('preserva hotfix oficial de sincronização com HTTP explícito e timeout de 30 segundos',()=>{
 const s=ler('coletor/offline.mjs');
 assert.match(s,/remoto\(op, dados, AbortSignal.timeout\(30000\)\)/);
 const ini=s.indexOf('// Uma resposta HTTP comprova comunicação');
 const fim=s.indexOf('\n    } finally {',ini);
 assert.ok(ini>=0&&fim>ini);
 const fn=new Function('e','online','retomavel','let rede,erro;const navigator={onLine:online},falhaComunicacaoRetomavel=()=>retomavel;'+s.slice(ini,fim)+';return {rede,erro};');
 for(const status of [403,409,500,503]){const x=fn({status},true,true);assert.equal(x.rede,true);assert.match(x.erro,new RegExp('HTTP '+status));}
 assert.equal(fn({},false,true).rede,false);assert.equal(fn({},true,true).rede,false);
 assert.match(fn({},false,true).erro,/Sem internet/);
 assert.match(s,/bigmais-coletor-dev-offline/);
 assert.match(s,/\[loja \+ '\|sku\|' \+ produto.sku\]/);
 assert.match(s,/fila: s.fila.slice\(1\)/);
});
