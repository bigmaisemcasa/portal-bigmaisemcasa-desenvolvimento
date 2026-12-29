import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const schema=ler('supabase/desenvolvimento/composicao-equivalencias-v1.sql'),sql=ler('supabase/desenvolvimento/dashboard-resumo-v1.sql');
test('grupo único, autorização, auditoria e revisão',()=>{assert.match(schema,/PRIMARY KEY\(tipo,chave\)/);assert.match(schema,/cargo_exigir_sessao_v1/);assert.match(schema,/gerenciar_cestas/);assert.match(schema,/ENABLE ROW LEVEL SECURITY/);assert.match(schema,/versao_atual,0\)<>rev/);});
test('equivalências não são requisito do Dashboard nem alteram conciliação',()=>{assert.doesNotMatch(sql,/JOIN bigmais_exp\.composicao_equivalencias_v1/);assert.match(sql,/sum\(valor_origem\) total FROM itens GROUP BY 1/);});
