import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('gestão em dialog nativo e fechamento protegido',()=>{const a=ler('global/js/dashboard/acompanhamento.js'),g=ler('global/js/dashboard/grupos-acompanhamento.js');assert.match(a,/el\('dialog',null,'dash-grupos-dialog'\)/);assert.match(a,/dialog.showModal\(\)/);assert.match(a,/e.preventDefault\(\);controlador\?\.solicitarFechamento\(\)/);assert.match(g,/if\(!gravando&&descartar\(\)\)aoFechar\(\)/);assert.match(g,/telaLista.hidden=true;novo.hidden=true/);assert.match(g,/telaLista.hidden=false;novo.hidden=false/);});
