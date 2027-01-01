import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('catálogo de permissão novo é ativado apenas com contrato confirmado',()=>{
  const c={};runInNewContext(ler('global/js/administracao/regras-acesso.js'),c);
  const antigo=c.portalGruposProducao([],{producao_catalogo:'completo-v2'});
  const novo=c.portalGruposProducao([],{producao_catalogo:'completo-v2',pendencias_catalogo:'v1'});
  assert.ok(!antigo.flatMap(g=>g[1]).some(x=>x[0]==='gerenciar_pendencias_producao'));
  assert.ok(novo.flatMap(g=>g[1]).some(x=>x[0]==='gerenciar_pendencias_producao'));
  const els={pconsultar_pedidos_producao:{checked:false,disabled:false},pgerenciar_pendencias_producao:{checked:true}};
  c.portalDependenciasProducao('p',false,k=>els[k],()=>true);
  assert.equal(els.pconsultar_pedidos_producao.checked,true);
  assert.equal(els.pconsultar_pedidos_producao.disabled,true);
});
test('gestão autorizada depende de consulta de pedidos e concessão explícita',()=>{
  const src=ler('global/js/portal-supabase.js');
  const corpo=src.match(/function podeGerenciarPendenciasDev\(\) \{([\s\S]*?)\n\}/)[1];
  const f=(permissions,token=true,minMode=false)=>Function('permissions','token','minMode','temAcao',corpo)(permissions,token,minMode,k=>permissions.acoes.includes(k));
  assert.ok(f({perfil:'admin',acoes:['consultar_pedidos_producao']}));
  assert.ok(!f({perfil:'atendimento',pendencias_catalogo:'v1',acoes:['consultar_pedidos_producao']}));
  assert.ok(!f({perfil:'atendimento',pendencias_catalogo:'v1',acoes:['gerenciar_pendencias_producao']}));
  assert.ok(f({perfil:'atendimento',pendencias_catalogo:'v1',acoes:['consultar_pedidos_producao','gerenciar_pendencias_producao']}));
  assert.ok(!f({perfil:'admin',acoes:['consultar_pedidos_producao']},false));
});
test('permissão no SQL não é concedida automaticamente a operacionais',()=>{
  const s=ler('supabase/desenvolvimento/pendencias-central-permissoes-20270101.sql');
  assert.match(s,/WHERE perfil='admin' AND tipo_acesso='admin'/);
  assert.match(s,/SQLSTATE 'PZ002'/);assert.match(s,/Central permitiu pedido fora da loja/);
  assert.match(s,/Revogação não respeitada/);
  assert.match(s,/pendencias_dev_loja_autorizada_v1/);
  assert.match(s,/l\.id=a\.loja_id/);
  assert.match(ler('producao/pendencias/central.mjs'),/new Option\(rotulo,l\.id\)/);
});
