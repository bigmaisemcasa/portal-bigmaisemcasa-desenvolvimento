import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const ui=ler('global/js/dashboard/painel.js'),portal=ler('global/js/portal-supabase.js');
const fn=new Function('const data=d=>d,dinheiro=n=>n==null?"Indisponível":String(n),numero=String,percentual=(n,d)=>d>0?(n/d*100).toFixed(2)+"%":"—";'+ui.slice(ui.indexOf('  function diaVigente('),ui.indexOf('  function desenhar(){'))+';return {diaVigente,mensagemDiaria}')();
test('hoje usa fuso de São Paulo e virada do mês',()=>{assert.equal(fn.diaVigente(new Date('2027-01-01T01:00:00Z')),'2026-12-31');assert.equal(fn.diaVigente(new Date('2027-01-01T12:00:00Z')),'2027-01-01');});
test('resumo não transforma ausência em zero e usa base fiscal',()=>{const d={inicio:'2026-12-28',fim:'2026-12-28',resumo:{pedidos:10,sem_final:1,comparaveis:9,valor_faturado:900,inicial:1000,final:900,entregas:8,retiradas:2}};const m=fn.mensagemDiaria(d,'Loja 9');assert.match(m,/Faturamento: \*900\*/);assert.match(m,/Tíquete médio: 100/);assert.match(m,/faturamento parcial/);assert.match(m,/80.00%/);assert.match(fn.mensagemDiaria({...d,resumo:{pedidos:0}},'Loja 9'),/Nenhum pedido faturado registrado/);assert.throws(()=>fn.mensagemDiaria({...d,fim:'2026-12-29'},'Loja 9'));});
test('importador compartilha autorização e fluxo',()=>{assert.match(portal,/producaoAbasPermitidas\(\).includes\('importacao'\)/);assert.match(portal,/op:'contexto_v2',area:'importacao'/);assert.match(portal,/m.abrirPreviaProducao\(\{autorizar,validarServidor,atual:vivo/);assert.match(ui,/if\(confirmado\)carregar\(\)/);assert.match(ler('producao/previa-ui.mjs'),/aoConcluir\?\.\(\)/);});

test('resumo do dia sinaliza parcial, inclusive sem pedidos',()=>{const d={inicio:'2026-12-28',fim:'2026-12-28',resumo:{pedidos:0}};assert.match(fn.mensagemDiaria(d,'Loja 9','2026-12-28'),/Parcial do dia/);assert.doesNotMatch(fn.mensagemDiaria(d,'Loja 9','2026-12-29'),/Parcial do dia/);});
