import { totalCentavos, totaisPendencias, alternativasDe, unidadeExibicao } from './valores.mjs?v=20270101-compacto';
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
  aviso.textContent='Pedido #'+d.pedido+' · Até '+new Date(d.expira_em).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo',dateStyle:'short',timeStyle:'short'});
  const form=el('form'),campos=el('fieldset'),choices=new Map(),cards=[];
  let enviando=false,indice=0,buscando=0;
  const progresso=el('p','','pend-progresso');progresso.setAttribute('aria-live','polite');
  const barra=el('progress');barra.max=d.itens.length;barra.value=0;barra.setAttribute('aria-label','Produtos respondidos');
  const resumo=el('p','','pend-total');
  const anterior=el('button','Voltar'),proximo=el('button','Próximo','pend-primario'),enviar=el('button','Confirmar escolhas','pend-primario');
  anterior.type=proximo.type='button';enviar.type='submit';
  const nav=el('div',null,'pend-cliente-nav');nav.append(anterior,proximo,enviar);
  function sync(){
    const completos=choices.size===d.itens.length;
    progresso.textContent='Produto '+(indice+1)+' de '+d.itens.length+' · '+choices.size+' respondidos';
    barra.value=choices.size;
    anterior.disabled=indice===0||enviando;
    proximo.hidden=indice===d.itens.length-1;
    proximo.disabled=!choices.has(String(d.itens[indice].id))||enviando||buscando>0;
    enviar.hidden=indice!==d.itens.length-1;
    enviar.disabled=!completos||enviando||buscando>0;
    const t=totaisPendencias(d.itens,choices);
    resumo.hidden=!completos;
    resumo.textContent=completos?'Substituições escolhidas: aprox. '+dinheiro(t.substituicoes/100)+(t.outros?' · Outra opção a confirmar pela equipe.':' · Diferença estimada: '+dinheiro(t.diferenca/100)):'';
  }
  function mostrar(n,scroll=true){
    indice=n;cards.forEach((c,j)=>{c.hidden=j!==n;});sync();
    if(scroll){form.scrollIntoView({block:'start'});cards[n].querySelector('h2')?.focus({preventScroll:true});}
  }
  anterior.onclick=()=>{if(indice>0)mostrar(indice-1);};
  proximo.onclick=()=>{if(choices.has(String(d.itens[indice].id))&&indice<d.itens.length-1)mostrar(indice+1);};
  for(const i of d.itens){
    const card=el('section',null,'pend-card pend-cliente-item'),nome=el('h2',i.descricao);nome.tabIndex=-1;
    card.append(el('p','Indisponível','pend-tag'),nome,el('p',quantidade(i.qtd)+' '+unidadeExibicao(i.unidade)+' em falta · '+dinheiro(total(i)),'pend-original'));
    const id=String(i.id),outroBox=el('div',null,'pend-outro');outroBox.hidden=true;
    const outro=el('textarea');outro.rows=2;outro.maxLength=240;outro.placeholder='Ex.: outra marca ou produto';outro.setAttribute('aria-label','Produto que você prefere');
    const busca=el('input');busca.type='search';busca.maxLength=80;busca.placeholder='Buscar pelo nome ou SKU';busca.setAttribute('aria-label','Buscar produto');
    const buscar=el('button','Buscar');buscar.type='button';
    const resultados=el('div',null,'pend-busca-cliente-resultados'),statusBusca=el('p','','pend-nota');statusBusca.setAttribute('role','status');
    const buscaLinha=el('div',null,'pend-busca-cliente');buscaLinha.append(busca,buscar);
    let geracao=0;const cache=new Map();
    const atualizarOutro=()=>{const t=outro.value.trim();if(t.length>=3)choices.set(id,'outro:'+t);else choices.delete(id);sync();};
    outro.addEventListener('input',atualizarOutro);
    busca.addEventListener('input',()=>{geracao++;resultados.replaceChildren();statusBusca.textContent='';});
    async function consultar(){
      const termo=busca.value.trim();if(termo.length<3){statusBusca.textContent='Digite pelo menos 3 caracteres.';return;}
      if(buscar.disabled||enviando)return;
      const g=++geracao;buscar.disabled=true;buscando++;sync();statusBusca.textContent='Buscando…';resultados.replaceChildren();
      try{
        const k=termo.toLowerCase();let r=cache.get(k);
        if(!r){r=await rpc('buscar_produtos',{item_id:id,termo});if(r.estado==='ok'&&cache.size<12)cache.set(k,r);}
        if(g!==geracao||outroBox.hidden||enviando)return;
        if(r.estado!=='ok'||!Array.isArray(r.produtos)){statusBusca.textContent='Busca indisponível. Você pode descrever o produto.';return;}
        statusBusca.textContent=r.produtos.length?'Selecione uma opção para solicitar.':'Nenhum produto encontrado. Descreva o que prefere.';
        for(const p of r.produtos){
          const bot=el('button',p.descricao,'pend-produto-encontrado');bot.type='button';
          bot.onclick=()=>{outro.value=('SKU '+p.sku+' — '+p.descricao).slice(0,240);atualizarOutro();resultados.replaceChildren();statusBusca.textContent='Produto selecionado. A equipe confirmará disponibilidade e preço.';};
          resultados.append(bot);
        }
      }catch{if(g===geracao)statusBusca.textContent='Não foi possível buscar. Descreva o produto abaixo.';}
      finally{buscar.disabled=false;buscando--;sync();}
    }
    buscar.onclick=consultar;busca.addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();void consultar();}});
    outroBox.append(buscaLinha,statusBusca,resultados,outro,el('p','Preço e disponibilidade serão confirmados pela equipe.','pend-nota'));
    const alternativas=alternativasDe(i);
    if(alternativas.length)card.append(el('h3','Escolha a substituição','pend-subtitulo'));
    else card.append(el('p','Sem sugestão disponível','pend-nota'));
    function opcao(value,t,sub=null,cls=''){
      const label=el('label',null,'pend-opcao '+cls),input=el('input');input.type='radio';input.name='item-'+id;input.value=value;
      const texto=el('span',null,'pend-opcao-texto');texto.append(el('strong',t));if(sub)texto.append(el('small',sub));
      input.addEventListener('change',()=>{outroBox.hidden=value!=='outro';if(value==='outro')atualizarOutro();else{geracao++;choices.set(id,value);sync();}});
      label.append(input,texto);card.append(label);
    }
    for(const s of alternativas){
      const peso=unidadeExibicao(s.unidade)==='kg';
      opcao(Array.isArray(i.sugestoes)?'alternativa:'+s.sku:'aceitar',s.descricao,dinheiro(s.preco)+' / '+unidadeExibicao(s.unidade)+' · '+(peso?'Peso e total estimados':'Total de referência')+': '+dinheiro(total(s)),'pend-opcao-aceitar');
    }
    opcao('retirar','Retirar do pedido',null,'pend-opcao-curta');
    opcao('outro','Escolher outro produto',null,'pend-opcao-curta');
    card.append(outroBox);campos.append(card);cards.push(card);
  }
  const rodape=el('div',null,'pend-cliente-rodape');rodape.append(resumo,nav,el('p','Valores aproximados. Peso, disponibilidade e valor final serão conferidos pela equipe.','pend-nota'));
  form.append(progresso,barra,campos,rodape);host.replaceChildren(form);mostrar(0,false);
  form.addEventListener('submit',async event=>{
    event.preventDefault();
    if (enviando || choices.size!==d.itens.length || buscando>0 || !confirm('Confirmar todas as escolhas?')) return;
    enviando=true;campos.disabled=true;sync();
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
