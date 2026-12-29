import { textoPdf, validarPdf } from './helpers/manual-pdf.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {montarOverlay,ARQUIVOS,ESPECIAIS,BASE_ATIVA} from '../scripts/preparar-release-v740.mjs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('overlay preserva identidade oficial e inclui funcionalidades da candidata',()=>{
 const official={
 'global/js/portal-supabase.js':"const BASE = 'https://oficial.supabase.co';\nconst EDGE_PUBLIC_KEY = 'chave-fixture';\nconst SESSAO_DEV83 = 'sessao-oficial';\n      'https://oficial.com/recuperar-senha.html',\n      'https://legado.com/recuperar-senha.html',\n      'https://alternativo.com/recuperar-senha.html',\n",
 'index.html':'    <meta name="portal-comunicacao" content="producao" />\n    <title>Oficial</title>\n      content="default-src \'self\'; connect-src https://oficial.supabase.co"\n        <p class="coletor-acesso-endereco">https://oficial.com/coletor/index.html</p>',
 'coletor/app.mjs':"const BASE = 'https://oficial.supabase.co',\n  KEY = 'chave-fixture',\n    !['https://oficial.com/recuperar-senha.html'].includes(callback.href)\n",
 'coletor/index.html':"      content=\"default-src 'self'; connect-src https://oficial.supabase.co\"",
 'coletor/acougue.html':"      content=\"default-src 'self'; connect-src https://oficial.supabase.co\"",
 'coletor/offline.mjs':"    const r = indexedDB.open('bigmais-coletor-prod-offline', 1);\n    locks.request('bigmais-coletor-prod:' + uid, opcoes, async l=>{",
 'global/js/config.js':'const VERSAO_PORTAL = "v7.3.8";\nconst AMBIENTE_PORTAL = "producao";',
 'versao.json':'{"versao":"v7.3.8"}',
 'consulta-separacao/index.html':'<html><head></head><body><footer>Portal Bigmais em Casa</footer></body></html>',
 'acompanhar/index.html':'<html><head></head><body><footer>Privacidade</footer></body></html>',
 'entregas/motorista/index.html':'<html><head><meta name="portal-versao" content="v7.3.8" /></head><body><span class="badge-versao-cabecalho">v7.3.8</span><script src="../../global/js/config.js?v=v7.3.8"></script></body></html>',
 'horas/index.html':'<html><head><meta name="portal-versao" content="v7.3.8" /></head><body><script src="../global/js/config.js?v=v7.3.8"></script></body></html>',
 'global/js/novidades-portal.js':'const PORTAL_COMUNICADO_ATUAL = '+JSON.stringify({id:'anterior',blocos:[['Anterior',['preservar']]]},null,2)+';\n    produtos:/produto|catálogo|cesta/i',
 };
 const o=montarOverlay(p=>{assert.ok(Object.hasOwn(official,p),p);return official[p]},ler);
 assert.equal(Object.keys(o).length,38);assert.match(o['index.html'],/portal-versao" content="v7\.4\.0"/);assert.doesNotMatch(o['index.html'],/v7\.4\.0-rc1/);
 assert.match(o['global/js/portal-supabase.js'],/sessao-oficial/);
 assert.match(o['coletor/offline.mjs'],/bigmais-coletor-prod-offline/);
 assert.match(o['coletor/offline.mjs'],/AbortSignal.timeout\(30000\)/);
 assert.match(o['coletor/sw.js'],/bigmais-coletor-prod-static-v740/);
 assert.match(o['coletor/app.mjs'],/\/functions\/v1\/bigmais-producao'/);
 assert.match(o['supabase/functions/bigmais-producao/importador-csv.mjs'],/SEPARADORES/);
 assert.match(o['global/js/novidades-portal.js'],/Anterior/);
 assert.ok(o['global/js/dashboard/rupturas.js']);assert.ok(o['global/js/produtos/equivalencias.js']);
 assert.ok(!Object.hasOwn(o,'CNAME'));assert.ok(!Object.hasOwn(o,'global/js/auth-dev.js'));assert.ok(!Object.hasOwn(o,'supabase/functions/bigmais-producao/index.ts'));
 assert.match(o['global/js/config.js'],/AMBIENTE_PORTAL = "producao"/);
 for(const p of ["coletor/index.html","coletor/acougue.html","consulta-separacao/index.html","acompanhar/index.html","entregas/motorista/index.html","horas/index.html"]){assert.ok(o[p].includes('name="portal-versao" content="v7.4.0"'),p);assert.doesNotMatch(o[p],/v7\.4\.0-rc1/);}
});
test('manual candidato inclui Produtos e sincronização no corpo dos capítulos',()=>{const pdf=ler('docs/MANUAL-DO-USUARIO.pdf');assert.ok(validarPdf(pdf)>=18);const t=textoPdf(pdf);assert.match(t,/17\. Produtos, cestas e etiquetas/);assert.match(t,/30 segundos por operação/);});
