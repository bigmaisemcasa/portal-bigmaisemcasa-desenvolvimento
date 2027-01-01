import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('consulta pública incluída no pacote Pages e verificada antes da publicação',()=>{
 const s=ler('.github/workflows/publicar-desenvolvimento-v734.yml');assert.match(s,/for diretorio in [^\n]*\bconsulta-pendencias\b/);
 for(const f of ['index.html','consulta.js','estilo.css'])assert.ok(s.includes('test -s _site/consulta-pendencias/'+f));
});
test('Admin configura contato diretamente na Central, sem pedido ou link',()=>{
 const s=ler('producao/pendencias/central.mjs'),j=ler('global/js/portal-supabase.js'),sql=ler('supabase/desenvolvimento/pendencias-config-whatsapp-20270101.sql');
 assert.match(s,/Configurar WhatsApp/);assert.match(s,/if\(podeConfigurar\)acoesTopo.append\(configurar\)/);
 assert.match(s,/rpc\('contatos_setor'\)/);assert.match(s,/rpc\('salvar_contato_setor',\{loja:id,telefone\}\)/);
 assert.match(j,/podeConfigurar: permissions\?\.perfil==='admin'/);assert.match(sql,/Configuração restrita ao Admin/);assert.match(sql,/Operacional alterou contato/);
});
