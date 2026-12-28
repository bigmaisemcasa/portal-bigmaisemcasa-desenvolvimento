import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('abas e detalhe protegidos no servidor',()=>{const s=ler('supabase/desenvolvimento/dashboard-resumo-v1.sql');assert.match(s,/resultado:=resultado-ARRAY\['bairros','clientes'/);assert.match(s,/consultar_dashboard_conciliacao/);assert.match(ler('supabase/desenvolvimento/dashboard-acompanhamento-v1.sql'),/gerenciar_dashboard_grupos/);assert.match(ler('global/js/dashboard/painel.js'),/b.hidden=!permite\(i\)/);});
