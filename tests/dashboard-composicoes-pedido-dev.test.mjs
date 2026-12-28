import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const sql=ler('supabase/desenvolvimento/dashboard-composicoes-pedido-v1.sql');
test('escopo e paginação',()=>{assert.match(sql,/cargo_exigir_sessao_v1/);assert.match(sql,/Loja não autorizada/);assert.match(sql,/LIMIT 10 OFFSET p_offset/);assert.match(sql,/data_nota_fiscal BETWEEN p_inicio AND p_fim/);assert.match(sql,/SECURITY INVOKER/);});
test('candidatos não são confirmação e dados financeiros não são alterados',()=>{assert.match(sql,/VALORES_COMPATIVEIS/);assert.match(sql,/MULTIPLAS_COMPOSICOES/);assert.match(sql,/diferenca_indicativa/);assert.doesNotMatch(sql,/\b(?:UPDATE|INSERT INTO|DELETE FROM)\s+bigmais_exp\.pedidos/i);});
