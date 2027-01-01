import { totalCentavos, totaisPendencias, alternativasDe } from './valores.mjs?v=20270101-backoffice';
const API = 'https://lnvasplogizmwksncqhs.supabase.co/rest/v1/rpc/bigmais_dev_pendencias_cliente_v1';
const KEY = 'sb_publishable_G0evilg_wK4-Plt52KQYtA_BJ-PbVgk';
const aviso = document.getElementById('aviso');
const host = document.getElementById('conteudo');
const codigo = location.hash.slice(1);
const el = (tag, text, cls) => {
  const node = document.createElement(tag);
  if (text != null) node.textContent = text;
  if (cls) node.className = cls;
  return node;
};
const dinheiro = n => Number(n).toLocaleString('pt-BR', {style:'currency',currency:'BRL'});
const quantidade = n => Number(n).toLocaleString('pt-BR', {maximumFractionDigits:3});
const total = i => totalCentavos(i)/100;
async function rpc(acao, escolhas = {}) {
  const r = await fetch(API, {
    method:'POST', headers:{apikey:KEY,'Content-Type':'application/json'},
    body:JSON.stringify({p_acao:acao,p_codigo:codigo,p_escolhas:escolhas}),
    cache:'no-store',referrerPolicy:'no-referrer'
  });
  if (!r.ok) throw Error('Falha de comunicação.');
  return r.json();
}
function concluir(jaRespondido = false) {
  host.replaceChildren();
  aviso.textContent = jaRespondido ? 'Este link já foi respondido. Nenhuma escolha anterior foi alterada.' : 'Resposta registrada. Obrigado!';
  const card = el('section',null,'pend-card');
  card.append(el('h2',jaRespondido?'Resposta anterior preservada':'Tudo certo!'),el('p','A equipe poderá conferir suas escolhas. Esta página é de homologação e não altera o pedido no sistema oficial.'));
  host.append(card);
}
function render(d) {
  if (d.estado === 'respondido') return concluir();
  if (d.estado !== 'aguardando' || !Array.isArray(d.itens) || !d.itens.length) {
    host.replaceChildren();
    aviso.textContent = 'Link indisponível, vencido ou cancelado. Entre em contato com a equipe.';
    return;
  }
  aviso.textContent = 'Pedido #' + d.pedido + ' · Responda até ' + new Date(d.expira_em).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'}) + ' (Brasília).';
  const form = el('form');
  const campos = el('fieldset');
  const choices = new Map();
  let enviando=false;
  const resumo = el('p',null,'pend-total');
  resumo.setAttribute('aria-live','polite');
  const enviar = el('button','Confirmar minhas escolhas','pend-primario');
  enviar.type='submit';
  const sync = () => {
    const completos = choices.size === d.itens.length;
    enviar.disabled = !completos;
    const t = totaisPendencias(d.itens, choices);
    const original=t.original/100, substituicoes=t.substituicoes/100;
    resumo.textContent = choices.size + ' de ' + d.itens.length + ' respondidos.' + (completos ? ' Itens originais: '+dinheiro(original)+' · Substituições escolhidas: '+dinheiro(substituicoes)+(t.outros?' · Outra alternativa solicitada; valor a confirmar':' · Diferença estimada: '+dinheiro(t.diferenca/100))+'. Valores apenas das pendências.' : '');
  };
  for (const i of d.itens) {
    const card=el('section',null,'pend-card');
    card.append(el('p','Produto indisponível','pend-tag'),el('h2',i.descricao),
      el('p','Quantidade pendente: '+quantidade(i.qtd)+' '+(i.unidade||'')+' · '+dinheiro(i.preco)+' por '+(i.unidade||'unidade')),
      el('p','Valor dos itens pendentes: '+dinheiro(total(i))));
    const alternativas=alternativasDe(i),opcoes=[];
    for(const s of alternativas){const box=el('div',null,'pend-sug');box.append(el('h3','Alternativa · '+s.descricao),el('p',quantidade(s.qtd)+' '+(s.unidade||'')+' · '+dinheiro(s.preco)+' por '+(s.unidade||'unidade')),el('p','Total sugerido: '+dinheiro(total(s))));card.append(box);opcoes.push([Array.isArray(i.sugestoes)?'alternativa:'+s.sku:'aceitar','Aceitar '+s.descricao]);}
    if(!alternativas.length)card.append(el('p','Sem sugestão disponível.','pend-nota'));
    opcoes.push(['retirar','Recusar e retirar quantidade pendente'],['outro','Solicitar outro produto']);
    const outro=el('textarea');outro.rows=2;outro.maxLength=240;outro.placeholder='Qual produto, marca ou tamanho prefere?';outro.hidden=true;outro.setAttribute('aria-label','Outra alternativa solicitada');
    const id=String(i.id),atualizarOutro=()=>{const t=outro.value.trim();if(t.length>=3)choices.set(id,'outro:'+t);else choices.delete(id);sync();};
    outro.addEventListener('input',atualizarOutro);
    for(const [value,rotulo] of opcoes){const label=el('label',null,'pend-opcao'),input=el('input');input.type='radio';input.name='item-'+id;input.value=value;input.required=true;input.addEventListener('change',()=>{outro.hidden=value!=='outro';if(value==='outro')atualizarOutro();else{choices.set(id,value);sync();}});label.append(input,document.createTextNode(rotulo));card.append(label);}card.append(outro);
    campos.append(card);
  }
  form.append(campos,resumo,enviar,el('p','A escolha é definitiva neste link. Fretes, descontos e peso final podem alterar o total do pedido.','pend-nota'));
  host.replaceChildren(form);sync();
  form.addEventListener('submit',async event=>{
    event.preventDefault();
    if (enviando || choices.size!==d.itens.length || !confirm('Confirmar todas as escolhas?')) return;
    enviando=true;campos.disabled=true;enviar.disabled=true;
    try {
      const result=await rpc('responder',Object.fromEntries(choices));
      if(result.estado==='respondido') concluir();
      else if(result.estado==='ja_respondido') concluir(true);
      else {host.replaceChildren();aviso.textContent='Este link não está mais disponível.';}
    } catch {
      aviso.textContent='Não foi possível confirmar a resposta. Tente novamente.';
      enviando=false;campos.disabled=false;sync();
    }
  });
}
if (!/^[0-9a-f]{32}$/.test(codigo)) aviso.textContent='Link inválido.';
else rpc('consulta').then(render).catch(()=>{
  aviso.textContent='Não foi possível consultar. Confira sua conexão e tente novamente.';
  const b=el('button','Tentar novamente');b.onclick=()=>location.reload();host.append(b);
});
// Navegar para outro link na mesma aba nunca reutiliza escolhas ou token anteriores.
window.addEventListener('hashchange',()=>location.reload());
