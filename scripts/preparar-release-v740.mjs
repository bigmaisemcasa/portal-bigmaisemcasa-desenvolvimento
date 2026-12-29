// Monta apenas arquivos para revisão local. Não publica, não migra banco e não altera checkouts.
import {execFileSync} from 'node:child_process';
import {mkdirSync,writeFileSync,existsSync,realpathSync} from 'node:fs';
import {resolve,dirname,relative,isAbsolute,join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';
export const BASE_ATIVA='77d22eb0169063c1dbd6780d416ff19c4a6d70c5';
export const ARQUIVOS=[
  "index.html",
  "global/js/portal-supabase.js",
  "global/js/administracao/regras-acesso.js",
  "global/js/administracao/formularios-acesso.js",
  "global/js/produtos/gestao-catalogo.js",
  "global/js/produtos/equivalencias.js",
  "global/css/gestao-produtos.css",
  "global/css/dashboard.css",
  "global/css/ajuda-contextual.css",
  "global/js/ajuda-contextual.js",
  "global/js/dashboard/painel.js",
  "global/js/dashboard/acompanhamento.js",
  "global/js/dashboard/composicoes-pedido.js",
  "global/js/dashboard/grupos-acompanhamento.js",
  "global/js/dashboard/rupturas.js",
  "producao/coletor-ui.mjs",
  "producao/importador-csv.mjs",
  "producao/previa-ui.mjs",
  "producao/producao.css",
  "coletor/app.mjs",
  "coletor/offline.mjs",
  "coletor/sw.js",
  "coletor/index.html",
  "coletor/acougue.html",
  "coletor/estilo.css",
  "docs/MANUAL-DASHBOARD.html",
  "docs/MANUAL-DASHBOARD.md",
  "docs/DASHBOARD-CONCILIACAO.md",
  "docs/MANUAL-DO-USUARIO.md",
  "docs/CHANGELOG.md"
];
export const ESPECIAIS=[
  "index.html",
  "global/js/portal-supabase.js",
  "coletor/app.mjs",
  "coletor/offline.mjs",
  "coletor/sw.js",
  "coletor/index.html",
  "coletor/acougue.html",
  "global/js/novidades-portal.js",
  "global/js/config.js",
  "versao.json",
  "consulta-separacao/index.html",
  "acompanhar/index.html",
  "entregas/motorista/index.html",
  "horas/index.html"
];
const CACHE='v740-rc1-20261229';
function identificarApp(s,p,versao){
 const meta=/<meta name="portal-versao" content="[^"]+"\s*\/?>/;
 if(meta.test(s))s=s.replace(meta, '<meta name="portal-versao" content="'+versao+'" />');
 else {if(!s.includes('<head>'))throw Error('Head ausente: '+p);s=s.replace('<head>','<head><meta name="portal-versao" content="'+versao+'" />');}
 s=s.replace(/(<span class="badge-versao-cabecalho">)[^<]+(<\/span>)/g,'$1'+versao+'$2');
 s=s.replace(/(global\/js\/config\.js\?v=)[^"]+/g,'$1'+versao);
 if(p==='consulta-separacao/index.html'){
  if(!/<footer>Portal Bigmais em Casa(?: • v[0-9.]+(?:-rc[0-9]+)?)?<\/footer>/.test(s))throw Error('Rodapé consulta divergente');
  s=s.replace(/<footer>Portal Bigmais em Casa(?: • v[0-9.]+(?:-rc[0-9]+)?)?<\/footer>/,'<footer>Portal Bigmais em Casa • '+versao+'</footer>');
 }
 if(p==='acompanhar/index.html'){
  if(!s.includes('</footer>'))throw Error('Rodapé acompanhamento divergente');
  s=s.replace(/\s*<div class="versao-app">Portal Bigmais em Casa • [^<]+<\/div>/,'');
  s=s.replace('</footer>','<div class="versao-app">Portal Bigmais em Casa • '+versao+'</div>\n      </footer>');
 }
 return s;
}
function uma(s,re){const m=s.match(re);if(!m)throw Error('Contrato ausente: '+re);return m[0];}
function trocar(s,re,v){if(!re.test(s))throw Error('Contrato ausente: '+re);return s.replace(re,()=>v);}
const linha=(s,ativo,re)=>trocar(s,re,uma(ativo,re));
export function montarOverlay(lerAtivo,lerCandidata){
 const o={};for(const p of ARQUIVOS)o[p]=lerCandidata(p);
 // Copiar as configurações oficiais reais, não deduzir nem substituir credenciais.
 let p='global/js/portal-supabase.js',s=o[p],a=lerAtivo(p);
 for(const re of [/^const BASE = .*;$/m,/^const EDGE_PUBLIC_KEY = .*;$/m,/^const SESSAO_DEV83 = .*;$/m])s=linha(s,a,re);
 const rec=/^(?:\s*'https:\/\/[^'\n]+\/recuperar-senha\.html',\n){3}/m;
 s=linha(s,a,rec);o[p]=s;
 p='index.html';s=o[p];a=lerAtivo(p);
 for(const re of [/^\s*<meta name="portal-comunicacao"[^\n]+$/m,/^\s*<title>[^\n]+$/m,/^\s*content="default-src 'self'; connect-src[^\n]+$/m,/^\s*<p class="coletor-acesso-endereco">[^\n]+$/m])s=linha(s,a,re);
 const rotulos=s.match(/v7\.4\.0-rc1(?=["<])/g)||[];
 if(rotulos.length!==4)throw Error('Identificação da candidata divergente');
 s=s.replace(/v7\.4\.0-rc1(?=["<])/g,'v7.4.0');o[p]=s;
 p='coletor/app.mjs';s=o[p];a=lerAtivo(p);
 for(const re of [/^const BASE = .*,$/m,/^\s*KEY = .*,$/m,/^\s*!\[.*recuperar-senha\.html.*\.includes\(callback\.href\)$/m])s=linha(s,a,re);
 s=trocar(s,/\/functions\/v1\/bigmais-producao-dev/,'/functions/v1/bigmais-producao');o[p]=s;
 for(const p of ['coletor/index.html','coletor/acougue.html']){
  o[p]=linha(o[p],lerAtivo(p),/^\s*content="default-src 'self'; connect-src[^\n]+$/m);
  o[p]=o[p].replace(/v7\.4\.0-rc1(?=["<])/g,'v7.4.0');
 }
 // Demais Apps: preservar integralmente o arquivo oficial, mudando apenas a identificação da versão.
 for(const p of ["consulta-separacao/index.html","acompanhar/index.html","entregas/motorista/index.html","horas/index.html"])o[p]=identificarApp(lerAtivo(p),p,'v7.4.0');
 p='coletor/offline.mjs';s=o[p];a=lerAtivo(p);
 for(const re of [/^\s*const r = indexedDB\.open\(.*$/m,/^\s*locks\.request\(.*$/m])s=linha(s,a,re);
 o[p]=s;
 p='coletor/sw.js';s=o[p];s=trocar(s,/^const CACHE = .*;$/m,"const CACHE = 'bigmais-coletor-prod-static-"+CACHE+"';");s=trocar(s,/'bigmais-coletor-dev-static-'/,"'bigmais-coletor-prod-static-'");o[p]=s;
 o['global/js/config.js']=trocar(lerAtivo('global/js/config.js'),/VERSAO_PORTAL = "v7\.3\.8"/,'VERSAO_PORTAL = "v7.4.0"');
 const versao=JSON.parse(lerAtivo('versao.json'));if(versao.versao!=='v7.3.8')throw Error('Versão oficial mudou');o['versao.json']=JSON.stringify({...versao,versao:'v7.4.0'},null,2)+'\n';
 const novidades=lerAtivo('global/js/novidades-portal.js');
 const release=[
 ['Dashboard e permissões',['Indicadores por loja e período: Visão geral, Comercial, Produtos, Produtividade, Entregas, Conciliação, Composições e Acompanhamento.','Acessos editáveis; histórico dos separadores depende da reimportação da coluna SEPARADORES.','Importação de pedidos, resumo WhatsApp diário, volumes UN + KG, turnos, comissões, grupos e análise integral de cestas.']],
 ['Produtos e rupturas',['Relatório PDF Top 10 por departamento, pela data prevista de entrega ou retirada dos pedidos faturados; sem pedidos com cesta.','Taxa de falta e participação no departamento com denominadores explícitos; estoque C5 opcional manual, por loja e data.','Faturamento efetivo integral dos pedidos com cesta, sem estimativa de componentes; pendências, ações de Produtos e cache preservados.']],
 ['Coletor e açougue',['EAN curto com zeros, etiquetas de balança UN/KG e bloqueio de ambiguidades.','Preferência de troca do cliente, sem nova sugestão em Cancelar item.','Fila offline preservada, timeout de 30 segundos e códigos HTTP explícitos; sem alteração automática de quantidade.']],
 ['Cestas e manual',['Receitas de referência e impressão Argox monocromática; formato oficial preservado, tentativa compacta de 9 pt e opção A4.','Manual operacional, ajuda e manual de cálculos atualizados.','Importação preserva cancelamento posterior com motivo, sem reabertura de pedidos finalizados.']]
 ];
 const ini=novidades.indexOf('const PORTAL_COMUNICADO_ATUAL = '),fim=novidades.indexOf('\n};',ini);
 if(ini<0||fim<0)throw Error('Comunicado oficial divergente');
 const anterior=JSON.parse(novidades.slice(ini+'const PORTAL_COMUNICADO_ATUAL = '.length,fim+2));
 const novo={...anterior,id:'2026-12-v740-dashboard-coletor',titulo:'Novidades do Portal Bigmais em Casa — 7.4.0',introducao:'Novos indicadores e relatórios, melhorias no coletor e preservação das funcionalidades existentes.',blocos:[...release,...anterior.blocos]};
 o['global/js/novidades-portal.js']=novidades.slice(0,ini)+'const PORTAL_COMUNICADO_ATUAL = '+JSON.stringify(novo,null,2)+';'+novidades.slice(fim+3);
 o['global/js/novidades-portal.js']=trocar(o['global/js/novidades-portal.js'],/    produtos:\/produto\|catálogo\|cesta\/i/, '    dashboard:/dashboard|ruptura|indicadores|comiss/i,\n    produtos:/produto|catálogo|cesta/i');
 o['supabase/functions/bigmais-producao/importador-csv.mjs']=lerCandidata('supabase/functions/bigmais-producao-dev/importador-csv.mjs');
 // A entrada, handler, segredos, JWT e flags da função Edge oficial ficam na base ativa.
 for(const p of Object.keys(o)){
  if(/\.(js|mjs|html|css)$/.test(p)&&!p.startsWith('docs/')){
   o[p]=o[p].replace(/\?v=dev-[a-zA-Z0-9-]+/g,'?v='+CACHE);
   if(/lnvasplogizmwksncqhs|portal-bigmaisemcasa-desenvolvimento|bigmais-producao-dev|bigmais-coletor-dev-offline|bigmais-coletor-dev-static-/.test(o[p]))throw Error('Identidade DEV no arquivo '+p);
  }
 }
 // O PDF geral é incorporado após revisão visual, não publicar edição marcada como DEV.
 return o;
}
const git=(cwd,...args)=>execFileSync('git',args,{cwd,encoding:'utf8',maxBuffer:32*1024*1024});
const hash=s=>createHash('sha256').update(s).digest('hex');
function dentro(p,base){const r=relative(base,p);return r===''||(!r.startsWith('..')&&!isAbsolute(r));}
function cli(){
 const [ativo,saida,...rest]=process.argv.slice(2);if(!ativo||!saida||rest.length)throw Error('Uso: node scripts/preparar-release-v740.mjs <checkout-oficial> <diretorio-novo-de-saida>');
 const ca=realpathSync(ativo),cd=realpathSync(fileURLToPath(new URL('..',import.meta.url))),out=resolve(saida);
 if(existsSync(out)||dentro(out,ca)||dentro(out,cd)||dentro(realpathSync(dirname(out)),ca)||dentro(realpathSync(dirname(out)),cd))throw Error('Saída deve ser nova e fora dos repositórios');
 if(git(ca,'rev-parse','HEAD').trim()!==BASE_ATIVA)throw Error('Base oficial mudou; revisar novamente');
 if(git(cd,'status','--porcelain').trim())throw Error('Checkout da candidata deve estar limpo');
 const cand=git(cd,'rev-parse','HEAD').trim();
 const ler=(cwd,ref,p)=>git(cwd,'show',ref+':'+p);
 const overlay=montarOverlay(p=>ler(ca,BASE_ATIVA,p),p=>ler(cd,cand,p));
 mkdirSync(out);for(const [p,s] of Object.entries(overlay)){const dest=join(out,p);mkdirSync(dirname(dest),{recursive:true});writeFileSync(dest,s);}
 writeFileSync(join(out,'MANIFESTO.json'),JSON.stringify({base:BASE_ATIVA,candidata:cand,versao:'v7.4.0-rc1',publicacaoAutorizada:false,arquivos:Object.entries(overlay).map(([path,s])=>({path,sha256:hash(s)})),pendencias:['PDF oficial e homologação visual','backup do banco','migrações e validação Edge','aprovação operacional']},null,2)+'\n');
 console.log('Overlay gerado para revisão: '+Object.keys(overlay).length+' arquivos. Nenhum deploy ou alteração no ativo.');
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url))cli();
