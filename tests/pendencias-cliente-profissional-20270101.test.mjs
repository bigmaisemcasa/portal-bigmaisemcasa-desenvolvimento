import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';
import {segundosRestantes,formatarPrazo,montarResposta,avisoAlternativa} from '../producao/pendencias/cliente-regras.mjs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('prazo sincronizado não reinicia e não fica negativo',()=>{
 const a='2027-01-01T12:00:00Z',b='2027-01-01T12:20:00Z';
 assert.equal(segundosRestantes(b,a),1200);assert.equal(segundosRestantes(b,a,61000),1139);assert.equal(segundosRestantes(b,a,1201000),0);
 assert.equal(formatarPrazo(1200),'20:00');assert.equal(formatarPrazo(3601),'01:00:01');assert.equal(formatarPrazo(0),'00:00');
});
test('observações preservam escolhas e não incluem itens externos',()=>{
 const c=new Map([['1','retirar'],['2','outro:SKU 123']]);
 assert.deepEqual(montarResposta(c,new Map([['1','  observação  '],['3','fora'],['2',' ']])),{'1':'retirar','2':'outro:SKU 123',_observacoes:{'1':'observação'}});
 assert.deepEqual(montarResposta(c,new Map()),Object.fromEntries(c));
});
test('cliente mostra apenas preço unitário, confirma alternativas e bloqueia expiração',()=>{
 const s=ler('producao/pendencias/cliente.mjs'),staff=ler('producao/pendencias/staff.mjs'),timer=ler('producao/pendencias/cliente-regras.mjs');
 assert.match(s,/precoUnitario\(s\)/);assert.doesNotMatch(s,/totalCentavos|totaisPendencias|quantidade\(s\.qtd\)/);
 assert.match(s,/if\(temOutra\(\)\)revisao/);assert.match(s,/onExpire:.*expirado=true/);
 assert.match(staff,/_observacoes/);assert.match(avisoAlternativa,/cancelaremos apenas o item pendente/);assert.doesNotMatch(timer,/fetch\(|rpc\(/);
});
