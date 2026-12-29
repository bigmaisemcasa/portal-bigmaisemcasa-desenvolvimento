import { textoPdf, validarPdf } from './helpers/manual-pdf.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const s=ler('supabase/desenvolvimento/dashboard-resumo-v1.sql'),u=ler('global/js/dashboard/painel.js');
test('auditoria preserva base e populações',()=>{assert.match(s,/t\.n>0 AND t\.faltam=0 AND t\.inativos_valor=0 THEN t\.total\+v\.taxa_origem-v\.desconto_total_produtos-v\.cashback/);assert.match(s,/qtd_origem>0 AND NOT coalesce\(item_cortado,false\)\) linhas_atendidas/);assert.match(s,/inclusoes_nao_atendidas/);assert.match(u,/total:r\.pedidos,base:'pedidos faturados/);assert.match(u,/r\.valor_faturado\/conhecidos/);assert.match(u,/r\.comparaveis!==conhecidos\|\|r\.final!==r\.valor_faturado/);});
test('manual está acessível e contempla todos os módulos',()=>{const m=ler('docs/MANUAL-DASHBOARD.html');for(const nome of ['Visão geral','Comercial','Produtos','Produtividade','Entregas','Conciliação','Composições','Acompanhamento','FAQ'])assert.ok(m.includes(nome));assert.match(u,/docs\/MANUAL-DASHBOARD.html/);});

test('PDF operacional preserva capítulos e técnico concentra os cálculos',()=>{const u=ler('docs/MANUAL-DO-USUARIO.pdf'),d=ler('docs/MANUAL-DASHBOARD.pdf');assert.ok(validarPdf(u)>=18);assert.ok(validarPdf(d)>=10);assert.match(textoPdf(u),/18\. Dashboard: acompanhamento e comunicação diária/);assert.match(textoPdf(d),/Faturamento: soma do valor final/);assert.match(textoPdf(d),/Gerenciar grupos/);});

test('documentação distingue uso operacional dos cálculos da previsão',()=>{const md=ler('docs/MANUAL-DASHBOARD.md'),manual=ler('docs/MANUAL-DO-USUARIO.md'),html=ler('docs/MANUAL-DASHBOARD.html'),calc=ler('docs/DASHBOARD-CONCILIACAO.md'),pdf=ler('docs/MANUAL-DASHBOARD.pdf');for(const d of [md,html,calc]){assert.match(d,/29\/12\/2026/);assert.match(d,/data prevista/i);assert.match(d,/qtd_origem/);}assert.match(manual,/Abertura/);assert.match(manual,/Fechamento/);assert.match(manual,/UN \+ KG/);assert.match(textoPdf(pdf),/9,3 volumes/);assert.match(textoPdf(pdf),/12\. Cálculos do resumo diário/);assert.match(textoPdf(pdf),/13\. Relatório executivo/);assert.match(textoPdf(pdf),/Volumes = soma/);});
