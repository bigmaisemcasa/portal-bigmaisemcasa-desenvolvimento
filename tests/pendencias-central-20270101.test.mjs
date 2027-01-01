import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {localizarSkusNoTexto,dataBrasilia} from '../producao/pendencias/central-regras.mjs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('texto local só seleciona SKU completo, único, sem inferir quantidade',()=>{
  const itens=[{id:1,sku:'12345'},{id:2,sku:'2345'},{id:3,sku:'AB-001'},{id:4,sku:'DUPL'},{id:5,sku:'DUPL'},{id:6,sku:'12'}];
  assert.deepEqual(localizarSkusNoTexto('12345 2 UN\nAB-001\nDUPL\n12',itens),{encontrados:['1','3'],ambiguos:['DUPL']});
  assert.deepEqual(localizarSkusNoTexto('123456 23451',itens),{encontrados:[],ambiguos:[]});
  assert.equal(dataBrasilia(new Date('2027-01-01T01:00:00Z')),'2026-12-31');
});
test('central isolada, acesso direto, paginação e nenhuma consulta periódica',()=>{
  const js=ler('global/js/portal-supabase.js'),h=ler('index.html'),c=ler('producao/pendencias/central.mjs'),staff=ler('producao/pendencias/staff.mjs');
  assert.match(h,/id="producaoPendenciasDev"/);
  assert.match(js,/modo === 'pendencias'/);assert.match(js,/bigmais_dev_pendencias_central_v1/);
  assert.match(c,/rpc\('buscar'/);assert.match(c,/rpc\('fila'/);assert.match(c,/\(pagina\+1\)\*30/);
  assert.doesNotMatch(c,/setInterval|setTimeout/);assert.match(staff,/centralRpc\('preparar'/);
  assert.match(staff,/TextDetector/);assert.match(staff,/localizarSkusNoTexto/);
  for(const p of ['producao/pendencias/central.mjs','producao/pendencias/central-regras.mjs','producao/pendencias/staff.mjs','global/js/portal-supabase.js','global/js/utilitarios.js'])
    execFileSync(process.execPath,['--check',new URL('../'+p,import.meta.url).pathname],{stdio:'pipe'});
});
test('RPC limita escopo, exclui designações superadas e não grava pedidos',()=>{
  const s=ler('supabase/desenvolvimento/pendencias-central-v1-20270101.sql');
  assert.match(s,/cargo_exigir_sessao_v1/);assert.match(s,/NOT di.origem_superada/);assert.match(s,/di.concluido_em IS NOT NULL/);
  assert.match(s,/LIMIT 30 OFFSET/);assert.match(s,/LIMIT 12/);assert.match(s,/FROM PUBLIC,anon,authenticated/);
  assert.doesNotMatch(s,/(?:UPDATE|INSERT INTO|DELETE FROM)\s+bigmais_exp\.(?:pedidos|pedidos_itens|producao_designacao_itens)\b/i);
});
