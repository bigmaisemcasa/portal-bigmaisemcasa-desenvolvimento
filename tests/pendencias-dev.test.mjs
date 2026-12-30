import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync,existsSync} from 'node:fs';
import {execFileSync} from 'node:child_process';

const read = path => readFileSync(new URL('../'+path, import.meta.url),'utf8');
test('módulos de pendências e integração: sintaxe válida',()=>{
  for(const path of ['producao/pendencias/staff.mjs','producao/pendencias/cliente.mjs','producao/painel-ui.mjs','global/js/portal-supabase.js'])
    execFileSync(process.execPath,['--check',new URL('../'+path,import.meta.url).pathname],{stdio:'pipe'});
});
test('página de homologação: arquivos locais e ambiente experimental',()=>{
  const html=read('producao/pendencias/index.html');
  const js=read('producao/pendencias/cliente.mjs');
  assert.match(html,/noindex,nofollow/);
  assert.match(html,/no-referrer/);
  assert.match(js,/lnvasplogizmwksncqhs\.supabase\.co/);
  assert.match(js,/location\.hash/);
  for(const path of ['pendencias.css','cliente.mjs'])
    assert.ok(existsSync(new URL('../producao/pendencias/'+path,import.meta.url)));
  assert.doesNotMatch(js,/vhjmucuhtgljqskxuhim|service_role|sb_secret_/);
});
test('integração sob demanda e persistência isolada',()=>{
  const panel=read('producao/painel-ui.mjs');
  const ctrl=read('global/js/portal-supabase.js');
  const sql=read('supabase/desenvolvimento/pendencias-teste-v1.sql');
  assert.match(panel,/import\('\.\/pendencias\/staff\.mjs/);
  assert.match(ctrl,/bigmais_dev_pendencias_staff_v1/);
  assert.match(sql,/ENABLE ROW LEVEL SECURITY/);
  assert.match(sql,/pode_exp\('consultar_pedidos_producao',p\.loja_id\)/);
  assert.match(sql,/FOR UPDATE/);
  assert.doesNotMatch(sql,/(?:UPDATE|INSERT INTO|DELETE FROM)\s+bigmais_exp\.(?:pedidos|pedidos_itens|producao_designacao_itens)\b/i);
});
