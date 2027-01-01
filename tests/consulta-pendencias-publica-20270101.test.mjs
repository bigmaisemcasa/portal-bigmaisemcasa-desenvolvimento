import test from 'node:test';
import assert from 'node:assert/strict';
import {webcrypto} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {criarHandler} from '../supabase/functions/bigmais-consulta-pendencias-dev/handler.mjs';
import {preferenciaTrocaCodigo,preferenciaTrocaRotulo} from '../producao/pendencias/preferencia.mjs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('preferências ausentes e complementares: contato, não autorização',()=>{
 for(const x of [null,undefined,'','desconhecido','ENTRE EM CONTATO','LIGAR'])assert.equal(preferenciaTrocaCodigo(x),'LIGAR');
 assert.equal(preferenciaTrocaRotulo('TROCAR'),'Autorizado');assert.equal(preferenciaTrocaCodigo('Cancelar o item'),'CANCELAR');
});
test('consulta independente filtra campos extras e não divulga texto livre',async()=>{
 const handler=criarHandler({env:n=>n==='SUPABASE_URL'?'https://lnvasplogizmwksncqhs.supabase.co':'TESTE',cryptoImpl:webcrypto,fetcher:async()=>new Response(JSON.stringify({pedido:'1234',estado:'respondido',telefone:'SEGREDO',itens:[{sku:'1',descricao:'A',estado:'aceito',preco:9,substituto:{sku:'2',descricao:'B',obs:'SEGREDO'}},{sku:'3',descricao:'C',estado:'outra_opcao',texto:'SEGREDO'}]}))});
 const req=new Request('https://example.test',{method:'POST',headers:{origin:'https://bigmaisemcasa.github.io','Content-Type':'application/json'},body:JSON.stringify({pedido:'1234'})});
 const r=await handler(req);assert.equal(r.status,200);assert.equal(r.headers.get('cache-control'),'no-store');const d=await r.json();
 assert.deepEqual(d,{pedido:'1234',estado:'respondido',itens:[{sku:'1',descricao:'A',estado:'aceito',substituto:{sku:'2',descricao:'B'}},{sku:'3',descricao:'C',estado:'outra_opcao',substituto:null}]});
 const invalido=await handler(new Request('https://example.test',{method:'POST',body:JSON.stringify({pedido:'1234',outro:'x'})}));assert.equal(invalido.status,400);
});
test('página sem login e sem consultas periódicas, RPC exclusiva service_role',()=>{
 const h=ler('consulta-pendencias/index.html'),s=ler('consulta-pendencias/consulta.js'),sql=ler('supabase/desenvolvimento/consulta-pendencias-publica-20270101.sql');
 assert.match(h,/noindex,nofollow/);assert.match(s,/pagina\*12/);assert.doesNotMatch(s,/setInterval|setTimeout|service_role/);
 assert.match(sql,/TO service_role/);assert.match(sql,/FROM PUBLIC,anon,authenticated/);assert.match(sql,/SEGREDO_TESTE/);
});