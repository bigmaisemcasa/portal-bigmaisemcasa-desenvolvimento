import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const ui=ler('global/js/dashboard/painel.js'),sql=ler('supabase/desenvolvimento/dashboard-resumo-v1.sql');
test('resumo não mostra cartões de quantidade agregada',()=>{assert.doesNotMatch(ui,/cartao\('Quantidade (UN|KG)'/);});
test('comparativos de peso usam pares completos',()=>{for(const campo of ['peso_inicial','peso_final','peso_valor_inicial','peso_valor_final']){assert.match(sql,new RegExp('IS NOT NULL\\) '+campo+'[,\\n]'));assert.ok(ui.includes('x.'+campo));}});
test('situações de pagamento são exibidas sem sublinhados',()=>{assert.match(ui,/v\.status_pagamento\.map\(x=>\[situacao\(x\.nome\)/);});
