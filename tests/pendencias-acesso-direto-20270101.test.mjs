import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('atalho de conferência respeita sessão e autorização; fila não retorna escolhas brutas',()=>{
 const j=ler('global/js/portal-supabase.js'),s=ler('supabase/desenvolvimento/pendencias-fila-respostas-20270101.sql');
 assert.match(j,/get\('conferencia'\)!=='1'\|\|!token/);assert.match(j,/if\(!podeConferirPendenciasDev\(\)\)/);assert.match(j,/await abrirPreviaProducaoV1\('conferencia-pendencias'\)/);
 assert.match(s,/to_jsonb\(x\)-'prioridade'-'escolhas'/);assert.match(s,/FROM pagina x/);assert.match(s,/e.key<>'_observacoes'/);
});