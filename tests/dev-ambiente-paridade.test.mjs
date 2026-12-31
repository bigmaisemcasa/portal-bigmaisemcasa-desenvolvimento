import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const publicos=['index.html','home.html','recuperar-senha.html','manifest.json','versao.json','sw.js'];
const pastas=['global','producao','coletor','consulta-separacao','entregas','solicitacoes','acompanhar','horas','home','login','admin'];
const exts=new Set(['.js','.mjs','.css','.html','.svg','.json','.webmanifest','.xml']);
function arquivos(p){
 if(!fs.existsSync(p))return [];
 if(fs.statSync(p).isFile())return [p];
 return fs.readdirSync(p,{withFileTypes:true}).flatMap(e=>arquivos(path.join(p,e.name)));
}
const lista=[...publicos.flatMap(arquivos),...pastas.flatMap(arquivos)].filter(p=>exts.has(path.extname(p).toLowerCase()));
test('aplicacao e PWA identificados como desenvolvimento 7.4.0-rc1',()=>{
 const conf=fs.readFileSync('global/js/config.js','utf8');
 const versao=JSON.parse(fs.readFileSync('versao.json','utf8'));
 const site=fs.readFileSync('index.html','utf8');
 assert.match(conf,/AMBIENTE_PORTAL\s*=\s*["']desenvolvimento["']/);
 assert.equal(versao.versao,'v7.4.0-rc1');
 assert.match(conf,/VERSAO_PORTAL\s*=\s*"v7\.4\.0-rc1"/);
 assert.match(site,/name="portal-versao" content="v7\.4\.0-rc1"/);
 for(const classe of ['badge-versao-cabecalho','rodape-login','rodape-home']){
  const linha=site.split('\n').find(l=>l.includes('class="'+classe+'"'));
  assert.ok(linha&&linha.includes(versao.versao),classe+' versão divergente');
 }
 assert.match(site,/content="desenvolvimento"/);
 assert.match(site,/lnvasplogizmwksncqhs\.supabase\.co/);
 assert.match(JSON.parse(fs.readFileSync('manifest.json','utf8')).name,/Desenvolvimento/);
 assert.equal(fs.existsSync('CNAME'),false,'Não configurar o domínio oficial no DEV');
});
test('nenhum recurso publico aponta para a operacao oficial',()=>{
 assert(lista.length>60,'Inventario publico incompleto');
 for(const p of lista){
  const s=fs.readFileSync(p,'utf8');
  assert(!s.includes('vhjmucuhtgljqskxuhim'),p+' referencia banco oficial');
  assert(!s.includes('portalbigmaisemcasa.com.br'),p+' referencia dominio oficial');
  assert(!/bigmaisemcasa\.github\.io\/portal-bigmaisemcasa(?!-desenvolvimento(?:[^A-Za-z0-9_-]|$))/.test(s),p+' referencia projeto oficial');
  assert(!s.includes('paixa-o.github.io'),p+' referencia endereço pessoal antigo');
  assert(!s.includes('-desenvolvimento-desenvolvimento'),p+' tem URL DEV duplicada');
  assert(!/bigmais-producao(?!-dev)/.test(s),p+' chama endpoint oficial de producao');
 }
});
test('consulta e coletor mantem endpoints experimentais',()=>{
 const modulo=fs.readFileSync('global/js/servico-supabase.js','utf8');
 const coletor=fs.readFileSync('coletor/app.mjs','utf8');
 assert.match(modulo,/bigmais-producao-dev/);
 assert.match(coletor,/bigmais-producao-dev/);
 assert.match(coletor,/lnvasplogizmwksncqhs\.supabase\.co/);
});

test('versão uniforme nos Apps e cache estático do coletor',()=>{
 const v=JSON.parse(fs.readFileSync('versao.json','utf8')).versao;
 for(const p of ["coletor/index.html","coletor/acougue.html","consulta-separacao/index.html","acompanhar/index.html","entregas/motorista/index.html","horas/index.html"]){
  const html=fs.readFileSync(p,'utf8');assert.ok(html.includes('name="portal-versao" content="'+v+'"'),p);
  if(!p.startsWith('horas/'))assert.ok(html.replace(/<meta[^>]+>/g,'').includes(v),p+' sem rótulo visível');
  if(/^(horas|entregas\/motorista)\//.test(p))assert.ok(html.includes('config.js?v='+v),p+' cache config');
 }
 assert.ok(fs.readFileSync('coletor/sw.js','utf8').includes('bigmais-coletor-dev-static-'+v.slice(1)+'-'));
});
