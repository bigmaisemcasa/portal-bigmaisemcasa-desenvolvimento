import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';
import {numeroWhatsApp,linkWhatsApp,convitePendencias,linhasSolicitacao} from '../producao/pendencias/operacao-regras.mjs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('WhatsApp usa número brasileiro validado e mensagem com prazo e link',()=>{
 assert.equal(numeroWhatsApp('(33) 99999-0000'),'5533999990000');assert.equal(numeroWhatsApp('+55 33 99999-0000'),'5533999990000');
 assert.equal(numeroWhatsApp(''), '');assert.equal(numeroWhatsApp('https://example.com'),'');
 const t=convitePendencias('123','https://example.com/#abc','2027-01-01T12:20:00Z');assert.match(t,/09:20/);assert.match(t,/não será possível/);
 assert.match(linkWhatsApp('33999990000',t),/^https:\/\/wa\.me\/5533999990000\?text=/);
});
test('resumo classifica mais de vinte produtos e preserva observações',()=>{
 const itens=Array.from({length:25},(_,i)=>({id:String(i),sku:'x'+i,sugestoes:[{sku:'y'+i}]}));
 const escolhas=Object.fromEntries(itens.map((x,i)=>[x.id,i%3===0?'alternativa:y'+i:i%3===1?'retirar':'outro:SKU 123']));
 escolhas._observacoes={'0':'nota'};const r=linhasSolicitacao({itens,escolhas});assert.equal(r.length,25);assert.equal(r[0].estado,'aceito');assert.equal(r[1].estado,'retirar');assert.equal(r[2].estado,'outro');assert.equal(r[0].obs,'nota');
});
test('recuperação protegida, conferência somente leitura e importação em janela',()=>{
 const s=ler('supabase/desenvolvimento/pendencias-operacao-20270101.sql'),c=ler('producao/pendencias/central.mjs'),f=ler('producao/pendencias/conferencia.mjs'),u=ler('producao/pendencias/operacao-ui.mjs');
 assert.match(s,/pgp_sym_encrypt/);assert.match(s,/vault\.create_secret/);assert.match(s,/Link anterior válido/);assert.match(s,/REVOKE ALL ON FUNCTION public\.bigmais_dev_pendencias_conferencia_v1/);
 assert.match(c,/importar\.showModal/);assert.doesNotMatch(c,/arquivo\.type='file'/);assert.match(f,/resumoSolicitacao\(primeiro,\{conferencia:true\}\)/);assert.doesNotMatch(f,/setInterval|setTimeout/);assert.match(u,/pagina\*12/);
});