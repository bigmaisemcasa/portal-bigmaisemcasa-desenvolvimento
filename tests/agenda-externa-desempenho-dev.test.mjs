import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
const fonte = readFileSync(new URL('../docs/agenda-externa/integracao-desenvolvimento.gs', import.meta.url), 'utf8');

function fixture({ secret = 'x'.repeat(40), falhaCriacao = false, falhaPagina = false } = {}) {
  const calls = [], triggers = [], logs = [];
  let released = 0, locked = false;
  const old = { nome: 'testarIntegracaoPortalDev', getHandlerFunction() { return this.nome; } };
  const other = { nome: 'outraRotina', getHandlerFunction() { return this.nome; } };
  triggers.push(old, other);
  const response = body => ({ getResponseCode: () => 200, getContentText: () => JSON.stringify(body) });
  const ctx = {
    console: { log: s => logs.push(s) },
    LockService: { getScriptLock: () => ({
      tryLock: () => { if (locked) return false; locked = true; return true; },
      releaseLock: () => { locked = false; released++; },
    }) },
    PropertiesService: { getScriptProperties: () => ({
      getProperty: name => { assert.equal(name, 'AGENDA_SYNC_SECRET_DEV'); return secret; },
    }) },
    ScriptApp: {
      getProjectTriggers: () => [...triggers],
      newTrigger: nome => {
        const t = { nome, getHandlerFunction() { return this.nome; },
          forUserCalendar(cal) { this.cal = cal; return this; },
          onEventUpdated() { this.tipo = 'cal'; return this; },
          timeBased() { this.tipo = 'tempo'; return this; },
          everyMinutes(n) { this.min = n; return this; },
          create() {
            if (falhaCriacao && this.tipo === 'tempo') throw Error('Falha de instalação');
            triggers.push(this); return this;
          }
        };
        return t;
      },
      deleteTrigger: t => { const i = triggers.indexOf(t); if (i >= 0) triggers.splice(i, 1); },
    },
    UrlFetchApp: { fetch: (url, opt) => {
      assert.ok(url.startsWith('https://lnvasplogizmwksncqhs.supabase.co/'));
      calls.push({ url, opt });
      return response(opt.method === 'get' ? { remetentes: ['permitido@example.com'] } : { importados: 1, desativados: 0 });
    } },
    Calendar: { Events: { list: (_, args) => {
      const ev = { id: 'e1', organizer: { email: 'permitido@example.com' },
        attendees: [{ self: true, responseStatus: 'accepted' }],
        start: { dateTime: '2027-01-01T12:00:00-03:00' }, end: { dateTime: '2027-01-01T13:00:00-03:00' },
        summary: 'Teste' };
      if (falhaPagina && args.pageToken) throw Error('Calendário indisponível');
      return { items: [ev, { ...ev, id: 'privado', visibility: 'private' }, { ...ev, id: 'bloqueado', organizer: { email: 'outro@example.com' } }],
        ...(falhaPagina ? { nextPageToken: 'p2' } : {}) };
    } } },
  };
  runInNewContext(fonte, ctx);
  return { ctx, calls, triggers, old, other, released: () => released };
}

test('DEV utiliza apenas credencial e endpoint experimentais', () => {
  assert.doesNotMatch(fonte, /vhjmucuhtgljqskxuhim|AGENDA_SYNC_SECRET_PROD/);
  const f = fixture();
  f.ctx.testarIntegracaoPortalDev();
  assert.equal(f.calls.length, 2);
  const body = JSON.parse(f.calls[1].opt.payload);
  assert.equal(body.completo, true);
  assert.deepEqual(body.eventos.map(e => e.id), ['e1']);
  assert.equal(f.released(), 1);
});
test('instala acionadores de evento e 15 minutos sem duplicar nem afetar outros', () => {
  const f = fixture();
  f.ctx.ativarSincronizacaoOtimizadaDev();
  f.ctx.ativarSincronizacaoOtimizadaDev();
  assert.equal(f.triggers.length, 3);
  assert.ok(f.triggers.includes(f.other));
  assert.equal(f.triggers.filter(t => t.tipo === 'cal').length, 1);
  assert.equal(f.triggers.filter(t => t.min === 15).length, 1);
  f.ctx.desativarSincronizacaoDev();
  assert.deepEqual(f.triggers, [f.other]);
});
test('falha de instalação mantém acionador anterior e desfaz criação parcial', () => {
  const f = fixture({ falhaCriacao: true });
  assert.throws(() => f.ctx.ativarSincronizacaoOtimizadaDev(), /Falha de instalação/);
  assert.deepEqual(f.triggers, [f.old, f.other]);
  assert.equal(f.released(), 1);
});
test('sem segredo não cria acionadores nem consulta servidor', () => {
  const f = fixture({ secret: '' });
  assert.throws(() => f.ctx.ativarSincronizacaoOtimizadaDev(), /credencial experimental/);
  assert.throws(() => f.ctx.testarIntegracaoPortalDev(), /AGENDA_SYNC_SECRET_DEV/);
  assert.equal(f.calls.length, 0);
  assert.deepEqual(f.triggers, [f.old, f.other]);
});
test('falha de paginação não publica lote parcial', () => {
  const f = fixture({ falhaPagina: true });
  assert.throws(() => f.ctx.testarIntegracaoPortalDev(), /Calendário indisponível/);
  assert.equal(f.calls.length, 1);
  assert.equal(f.calls[0].opt.method, 'get');
  assert.equal(f.released(), 1);
});
