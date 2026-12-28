import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ler=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const ui=ler('global/js/dashboard/painel.js'),ed=ler('global/js/dashboard/grupos-acompanhamento.js'),sql=ler('supabase/desenvolvimento/dashboard-acompanhamento-v1.sql');
const h=ui.slice(ui.indexOf('  function somarInformados('),ui.indexOf('  function grafico(titulo'));
const {participacao,somarInformados}=new Function(h+';return {participacao,somarInformados}')();
test('participação usa total e mantém nulos e sinais',()=>{assert.equal(participacao(25,100),.25);assert.equal(participacao(-10,100),-.1);assert.equal(participacao(null,100),null);assert.equal(participacao(5,0),null);assert.equal(somarInformados([null]),null);assert.equal(somarInformados([null,2,3]),5);});
test('grupos usam seleção única, revisão e consulta de membros autorizada',()=>{assert.match(ed,/new Map/);assert.match(ed,/revisao:original\?\.revisao/);assert.match(ed,/consultar\('membros'/);assert.match(sql,/IF p_acao='membros' THEN\s*IF NOT gerencia/);});
