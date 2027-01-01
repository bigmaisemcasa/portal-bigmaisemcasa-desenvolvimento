import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {quantidadeProporcional,unidadeExibicao} from '../producao/pendencias/valores.mjs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('quantidade ausente usa referência proporcional inclusive PESO; explícita preservada',()=>{
  assert.equal(quantidadeProporcional(2,'PESO'),2);
  assert.equal(quantidadeProporcional(.350,'KG'),.35);
  assert.equal(quantidadeProporcional(.350,'UNIDADE'),1);
  assert.equal(quantidadeProporcional(2,'PESO',.75),.75);
  assert.equal(quantidadeProporcional(0,'KG'),'');
  assert.equal(unidadeExibicao('PESO'),'kg');
});
test('cliente: um item por etapa, logo local, busca por ação e alternativa não confirmada',()=>{
  const s=ler('producao/pendencias/cliente.mjs'),h=ler('producao/pendencias/index.html'),sql=ler('supabase/desenvolvimento/pendencias-busca-cliente-20270101.sql');
  assert.match(s,/cards\.forEach\(\(c,j\)=>\{c\.hidden=j!==n/);
  assert.match(s,/rpc\('buscar_produtos',\{item_id:id,termo\}\)/);
  assert.match(s,/produto\.sku\+' — '\+produto\.descricao/);
  assert.match(h,/\.\.\/\.\.\/global\/assets\/logo-bigmais\.png/);
  assert.match(sql,/c\.departamento=v_dep/);
  assert.match(sql,/LIMIT 8/);
  assert.match(sql,/Token vencido aceito/);
  assert.doesNotMatch(s,/setInterval|setTimeout/);
});
