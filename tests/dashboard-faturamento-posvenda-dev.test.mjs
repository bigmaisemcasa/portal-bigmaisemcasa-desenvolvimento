import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const sql=readFileSync(new URL('../supabase/desenvolvimento/dashboard-resumo-v1.sql',import.meta.url),'utf8');
const ui=readFileSync(new URL('../global/js/dashboard/painel.js',import.meta.url),'utf8');
test('faturamento usa somente situação elegível e nota no período',()=>{const c=sql.split('validos AS MATERIALIZED (')[1].split('), itens AS')[0];assert.match(c,/status_origem IN \('ENTREGUE','PRONTO PARA ENTREGA','DISPONIVEL PARA RETIRADA'\)/);assert.match(c,/data_nota_fiscal BETWEEN ini AND fim/);assert.match(c,/nota_fiscal/);assert.match(sql,/SELECT data_nota_fiscal data/);});
test('pós-venda separa valor estorno e devolvido, valida protocolo e não soma ao faturamento',()=>{assert.match(sql,/valor_estorno/);assert.match(sql,/valor_devolvido_registrado/);assert.match(sql,/repeticoes=1/);assert.match(sql,/pedidoNaoPago/);assert.match(ui,/Não deduzimos automaticamente os estornos do faturamento/);});
