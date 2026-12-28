import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const sql=readFileSync(new URL('../supabase/desenvolvimento/dashboard-acompanhamento-v1.sql',import.meta.url),'utf8');
test('escopo, revisão, filtro fiscal e paginação',()=>{for(const s of ['cargo_exigir_sessao_v1','Loja não autorizada','g.revisao=rev','i.sku=ANY(codigos)','i.qtd_origem>0','LIMIT 50 OFFSET desloc','ENABLE ROW LEVEL SECURITY','SECURITY INVOKER'])assert.ok(sql.includes(s));});
