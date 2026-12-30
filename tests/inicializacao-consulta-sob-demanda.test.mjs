import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';

const codigo = readFileSync(new URL('../global/js/portal-supabase.js', import.meta.url), 'utf8');
const trecho = codigo.match(/async function abrirSessaoDev83\(tipo, ms\) \{[\s\S]*?\n\}/)?.[0];
assert.ok(trecho);

function simular({ acoes=['consultar'], own=false, invalidar=false, contextoInvalido=false }={}) {
  const calls=[], modulos=[], paginas=[], elementos=new Map();
  const $=id=>{
    if (!elementos.has(id)) elementos.set(id,{hidden:true,value:'',textContent:''});
    return elementos.get(id);
  };
  const ctx={token:'sessao-atual',email:'teste@example.invalid',permissions:null,minDisponivel48:false,minMode:false,$,
    contextoValido(d){ if(contextoInvalido) throw Error('Contexto inválido'); return d; },
    storeOptions(){},setModule(m){modulos.push(m);},minPeriodo51:()=>({}),minPage:async()=>paginas.push('entregas'),msg(){}};
  ctx.post=async (path,body,auth)=>{
    assert.equal(auth,true);
    calls.push(path.split('/').at(-1));
    if(path.endsWith('contexto_acesso')) return {data:{acoes}};
    if(path.endsWith('minhas_disponiveis48')){
      if(invalidar)ctx.token=null;
      return {data:own};
    }
    throw Error('Consulta inicial inesperada');
  };
  const abrir=runInNewContext(trecho+'\nabrirSessaoDev83',ctx);
  return {abrir,calls,modulos,paginas,$,ctx};
}
test('login interno consulta contexto e disponibilidade, não histórico de solicitações',async()=>{
  const s=simular();
  await s.abrir('interno',100);
  assert.deepEqual(s.calls,['bigmais_exp_contexto_acesso','bigmais_exp_minhas_disponiveis48']);
  assert.deepEqual(s.modulos,['home']);
  assert.equal(s.$('total').textContent,'—');
  assert.equal(s.$('portal').hidden,false);
});
test('login entregador continua restrito às entregas individuais',async()=>{
  const s=simular({own:true});
  await s.abrir('entregador',100);
  assert.deepEqual(s.calls,['bigmais_exp_minhas_disponiveis48']);
  assert.deepEqual(s.paginas,['entregas']);
  assert.equal(s.$('portal').hidden,true);
  assert.equal(s.$('painelMinhas').hidden,false);
});
test('perfil interno sem ações com entregas mantém fallback individual',async()=>{
  const s=simular({acoes:[],own:true});
  await s.abrir('interno',100);
  assert.deepEqual(s.modulos,['home','min']);
  assert.deepEqual(s.paginas,['entregas']);
});
test('contexto inválido e sessão encerrada continuam impedindo a abertura',async()=>{
  const x=simular({contextoInvalido:true});
  await assert.rejects(x.abrir('interno',0),/Contexto inválido/);
  assert.equal(x.$('portal').hidden,true);
  const y=simular({invalidar:true});
  await assert.rejects(y.abrir('interno',0),/Contexto de entregas inválido/);
  assert.equal(y.$('portal').hidden,true);
});
test('abertura autorizada da aba continua buscando e validando os indicadores',()=>{
  assert.match(codigo,/\$\('tabSolicitacoes'\)\.addEventListener\('click', async \(\) => \{\s*if \(!busy && token && temAcao\('consultar'\)\)/);
  assert.match(codigo,/await page\(currentFilters\(\), \[null\]\)/);
  assert.match(codigo,/portalValidarHistoricoSolicitacoes\(data\)/);
  assert.match(codigo,/portalRenderizarIndicadoresSolicitacoes\(\$, data, ms, cursors\)/);
});
