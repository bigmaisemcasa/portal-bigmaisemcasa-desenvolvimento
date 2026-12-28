import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const s=ler('supabase/desenvolvimento/dashboard-resumo-v1.sql'),u=ler('global/js/dashboard/painel.js');
test('auditoria preserva base e populações',()=>{assert.match(s,/t\.n>0 AND t\.faltam=0 AND t\.inativos_valor=0 THEN t\.total\+v\.taxa_origem-v\.desconto_total_produtos-v\.cashback/);assert.match(s,/qtd_origem>0 AND NOT coalesce\(item_cortado,false\)\) linhas_atendidas/);assert.match(s,/inclusoes_nao_atendidas/);assert.match(u,/total:r\.pedidos,base:'pedidos faturados/);assert.match(u,/r\.valor_faturado\/conhecidos/);assert.match(u,/r\.comparaveis!==conhecidos\|\|r\.final!==r\.valor_faturado/);});
test('manual está acessível e contempla todos os módulos',()=>{const m=ler('docs/MANUAL-DASHBOARD.html');for(const nome of ['Visão geral','Comercial','Produtos','Produtividade','Entregas','Conciliação','Composições','Acompanhamento','FAQ'])assert.ok(m.includes(nome));assert.match(u,/docs\/MANUAL-DASHBOARD.html/);});

test('PDF integral preserva capítulos e inclui Dashboard com paginação consistente',()=>{const pdf=ler('docs/MANUAL-DO-USUARIO.pdf');const paginas=(pdf.match(/\/Type \/Page \/Parent/g)||[]).length;assert.ok(paginas>=28);assert.equal(Number(pdf.match(/\/Type \/Pages \/Kids \[[^\]]+\] \/Count (\d+)/)[1]),paginas);assert.ok(pdf.includes('18. DASHBOARD'));assert.ok(pdf.includes('Faturamento: soma do valor final'));assert.ok(pdf.includes('Gerenciar grupos'));const marcador=Number(pdf.match(/startxref\n(\d+)\n%%EOF/)[1]);assert.equal(pdf.slice(marcador,marcador+5),'xref\n');});
