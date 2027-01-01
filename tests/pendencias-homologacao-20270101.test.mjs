import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {totalCentavos,totaisPendencias} from '../producao/pendencias/valores.mjs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('totais em centavos preservam quantidades fracionadas e arredondamento por linha',()=>{
  assert.equal(totalCentavos({qtd:'0.150',preco:'19.90'}),299);
  assert.equal(totalCentavos({qtd:'3',preco:'0.10'}),30);
  const itens=[{id:'1',qtd:'0.150',preco:'19.90',sugestao:{qtd:'0.150',preco:'25.00'}},{id:'2',qtd:2,preco:3.50,sugestao:null}];
  assert.deepEqual(totaisPendencias(itens),{original:999,substituicoes:375,diferenca:-624});
  assert.deepEqual(totaisPendencias(itens,new Map([['1','retirar'],['2','retirar']])),{original:999,substituicoes:0,diferenca:-999});
  assert.deepEqual(totaisPendencias(itens,new Map([['1','aceitar'],['2','retirar']])),{original:999,substituicoes:375,diferenca:-624});
});
test('emissão e resposta usam totais comuns e protegem estado de envio',()=>{
  const staff=ler('producao/pendencias/staff.mjs'),cliente=ler('producao/pendencias/cliente.mjs');
  assert.match(staff,/totaisPendencias.*valores\.mjs/);
  assert.match(cliente,/alternativasDe.*valores\.mjs/); // Cliente não exibe totais de sugestão.
  assert.match(staff,/temRascunho/);assert.match(staff,/linkId.*estado==='aguardando'/);
  assert.match(cliente,/enviando \|\| choices/);assert.match(cliente,/ja_respondido/);
  assert.match(cliente,/hashchange/);
});
test('migração DEV verifica sessão, escopo, escolha anterior e reverte dados de ensaio',()=>{
  const sql=ler('supabase/desenvolvimento/pendencias-teste-v1-seguranca-20270101.sql');
  assert.match(sql,/cargo_exigir_sessao_v1/);assert.match(sql,/p\.loja_id=r\.loja/);
  assert.match(sql,/p_escolhas IS DISTINCT FROM r\.escolhas/);
  assert.match(sql,/SQLSTATE 'PZ001'/);
  assert.doesNotMatch(sql,/(?:UPDATE|INSERT INTO|DELETE FROM)\s+bigmais_exp\.(?:pedidos|pedidos_itens|producao_designacao_itens)\b/i);
});
