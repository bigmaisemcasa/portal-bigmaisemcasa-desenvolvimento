import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { criarResumoHistoricoAcougue } from '../producao/acougue-ui.mjs';

const ler = p => readFileSync(new URL('../'+p, import.meta.url), 'utf8');
function fixture() {
  let agora = Date.parse('2026-12-29T12:00:00Z'), ativo = true, falhar = false;
  const chamadas = [];
  const resumo = criarResumoHistoricoAcougue({
    atual: () => ativo,
    agora: () => agora,
    request: async (op, dados) => {
      chamadas.push([op, dados.data]);
      if (falhar) throw Error('Sem conexão');
      return { modo: 'HISTORICO_ACOUGUE', data: dados.data,
        eventos: [{ situacao: 'PREPARADO' }, { situacao: 'PARCIAL' }] };
    },
  });
  return { resumo, chamadas, avancar: ms => { agora += ms; },
    data: d => { agora = Date.parse(d); }, falhar: v => { falhar = v; },
    encerrar: () => { ativo = false; } };
}

test('fila a cada 20s não repete histórico entre consultas de um minuto', async () => {
  const f = fixture();
  for (let i = 0; i < 180; i++) {
    const r = await f.resumo.atualizar();
    assert.deepEqual(r.totais, { preparados: 1, faltas: 1, recusas: 0 });
    f.avancar(20000);
  }
  assert.equal(f.chamadas.length, 60);
});
test('atualização manual e mutação confirmada forçam histórico', async () => {
  const f = fixture();
  await f.resumo.atualizar();
  await f.resumo.atualizar(true);
  await f.resumo.atualizar(true);
  assert.equal(f.chamadas.length, 3);
});
test('falha não exibe totais como zero nem mantém totais desconfirmados', async () => {
  const f = fixture();
  await f.resumo.atualizar();
  f.falhar(true);
  assert.equal(await f.resumo.atualizar(true), null);
  assert.equal(f.resumo.obter(), null);
  await f.resumo.atualizar();
  assert.equal(f.chamadas.length, 2);
  f.falhar(false);
  f.avancar(60000);
  assert.ok(await f.resumo.atualizar());
});
test('virada de dia em Brasília invalida os números anteriores', async () => {
  const f = fixture();
  f.data('2026-12-30T02:59:50Z');
  await f.resumo.atualizar();
  f.avancar(20000);
  assert.equal(f.resumo.obter(), null);
  const r = await f.resumo.atualizar();
  assert.equal(r.dia, '2026-12-30');
  assert.deepEqual(f.chamadas.map(x => x[1]), ['2026-12-29', '2026-12-30']);
});
test('consultas simultâneas de histórico compartilham a mesma requisição', async () => {
  const f = fixture();
  const [a, b] = await Promise.all([f.resumo.atualizar(), f.resumo.atualizar(true)]);
  assert.deepEqual(a, b);
  assert.equal(f.chamadas.length, 1);
  f.encerrar();
  assert.equal(f.resumo.obter(), null);
  assert.equal(await f.resumo.atualizar(true), null);
});
test('resposta em trânsito não restaura dados após invalidação', async () => {
  let resolver;
  const c = criarResumoHistoricoAcougue({
    atual: () => true, request: () => new Promise(r => { resolver = r; })
  });
  const consulta = c.atualizar();
  await Promise.resolve();
  c.invalidar();
  resolver({ modo: 'HISTORICO_ACOUGUE', eventos: [] });
  assert.equal(await consulta, null);
  assert.equal(c.obter(), null);
});
test('tablet preserva consulta da fila e revalidação, separa o histórico e não altera o coletor comum', () => {
  const ui = ler('producao/acougue-ui.mjs'), app = ler('coletor/app.mjs');
  const offline = ler('coletor/offline.mjs');
  assert.match(ui, /setInterval\(reconectar,20000\)/);
  const lerFila = ui.slice(ui.indexOf('async function ler(){'), ui.indexOf('async function carregar('));
  assert.match(lerFila, /request\('coletor_listar'/);
  assert.match(lerFila, /request\('acougue_avulsas'/);
  assert.doesNotMatch(lerFila, /acougue_historico/);
  assert.match(ui, /String\(x.revisao_execucao\)!==String\(i.revisao_execucao\)/);
  assert.match(ui, /String\(x.revisao_conferencia\)!==String\(i.revisao_conferencia\)/);
  assert.match(ui, /await resumoDia.atualizar\(true\)/);
  assert.match(app, /somentePendencias: modoAcougue/);
  assert.match(offline, /somentePendencias = false/);
  assert.match(offline, /return vivo\(\) && \(!somentePendencias \|\| s.fila.length > 0\)/);
  assert.match(offline, /while \(deveSincronizar\(\)\)/);
  assert.match(offline, /if \(deveSincronizar\(\)\) agendar\(s.fila.length \? 10000 : 30000\)/);
  assert.match(offline, /reconciliar\(depois, e\) !== 'aplicado'/);
  assert.match(offline, /fila: s.fila.slice\(1\)/);
});
