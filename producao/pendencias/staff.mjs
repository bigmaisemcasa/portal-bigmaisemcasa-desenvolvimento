import { totaisPendencias } from './valores.mjs?v=20270101';
// Protótipo exclusivo do DEV; usa a sessão do portal e não grava na base dos pedidos.
const el = (tag,text,cls) => {
  const n=document.createElement(tag);
  if(text!=null)n.textContent=text;
  if(cls)n.className=cls;
  return n;
};
const money = n => Number(n).toLocaleString('pt-BR',{style:'currency',currency:'BRL'});
const qty = n => Number(n).toLocaleString('pt-BR',{maximumFractionDigits:3});
const data = n => new Date(n).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'});
function button(text,handler,cls) {
  const b=el('button',text,cls);b.type='button';b.onclick=handler;return b;
}
function label(text,input) {const l=el('label',text);l.append(input);return l;}
function number(value,step,min,max) {
  const n=el('input');n.type='number';n.step=step;n.min=min;n.max=max;n.required=true;
  n.inputMode='decimal';n.value=value==null?'':String(value);return n;
}
// A validação não depende do estado disabled do fieldset durante o envio.
function validNumber(input) {
  const n=input.valueAsNumber, min=Number(input.min), max=Number(input.max), step=Number(input.step);
  return input.value!==''&&Number.isFinite(n)&&n>=min&&n<=max&&Math.abs((n-min)/step-Math.round((n-min)/step))<1e-6;
}
export function abrirPendencias({host,pedidoPk,rpc,atual}) {
  const css = new URL('./pendencias.css',import.meta.url).href;
  if (![...document.querySelectorAll('link[rel="stylesheet"]')].some(l=>l.href===css)) {
    const l=el('link');l.rel='stylesheet';l.href=css;document.head.append(l);
  }
  const root=el('section',null,'pendencias-dev');
  const aviso=el('p','Consultando o pedido…','pend-nota');
  aviso.setAttribute('role','status');aviso.setAttribute('aria-live','polite');
  const controls=el('fieldset'), linkArea=el('div'), content=el('div');
  let temRascunho=()=>false, linkId=null;
  const descartar=()=>!temRascunho()||confirm('Descartar a seleção ainda não enviada?');
  const voltar=button('Fechar pendências',()=>{if(!busy&&descartar())host.replaceChildren();});
  const vivo=()=>root.isConnected&&atual();
  let busy=false;
  const call=(op,dados={})=>rpc(op,pedidoPk,dados);
  root.append(el('h2','Gerenciar pendências — teste DEV'),
    el('p','Use pedidos importados. Nenhuma escolha altera a operação oficial. Não envie links a clientes durante a homologação.','pend-nota'),
    aviso,voltar,linkArea,controls);
  controls.append(content);host.replaceChildren(root);
  function msg(t,erro=false){if(vivo()){aviso.textContent=t;aviso.classList.toggle('pend-erro',erro);}}
  async function run(fn){
    if(busy||!vivo())return;
    busy=true;controls.disabled=true;voltar.disabled=true;
    try{await fn();}catch(e){msg(e?.message||'Operação não concluída. Tente novamente.',true);}
    finally{busy=false;if(vivo()){controls.disabled=false;voltar.disabled=false;}}
  }
  function showLink(d,numero){
    const url=new URL('./index.html',import.meta.url);url.hash=d.codigo;
    linkId=String(d.id);
    const card=el('section',null,'pend-card');
    const input=el('input');input.type='text';input.readOnly=true;input.value=url.href;input.setAttribute('aria-label','Link individual de teste');
    const copy=async(text)=>{
      try{await navigator.clipboard.writeText(text);msg('Copiado. Use somente para homologação.');}
      catch{input.focus();input.select();msg('Selecione e copie o link manualmente.',true);}
    };
    const actions=el('div',null,'pend-acoes');
    actions.append(button('Copiar link',()=>copy(url.href)),button('Copiar mensagem',()=>copy('Bigmais em Casa — TESTE INTERNO\nPedido #'+numero+'\nConfira as pendências e escolha as substituições:\n'+url.href+'\nVálido até '+data(d.expira_em)+'.')));
    const open=el('a','Abrir página do cliente');open.href=url.href;open.target='_blank';open.rel='noopener noreferrer';
    card.append(el('h3','Link individual gerado'),el('p','Copie agora: o código secreto não fica disponível no histórico. Válido até '+data(d.expira_em)+'.','pend-nota'),input,actions,open);
    linkArea.replaceChildren(card);
  }
  function render(d){
    if(!vivo())return;
    temRascunho=()=>false;
    if(linkId&&!d.historico.some(h=>String(h.id)===linkId&&h.estado==='aguardando')){linkId=null;linkArea.replaceChildren();}
    content.replaceChildren();
    content.append(el('h3','Pedido #'+d.pedido+' · Loja '+d.loja),el('p','Situação: '+(d.status||'—')+' · Preferência: '+(d.preferencia||'Não informada'),'pend-nota'));
    const history=el('section',null,'pend-card');
    history.append(el('h3','Histórico de respostas'));
    const refresh=button('Atualizar respostas',()=>{if(descartar())run(load);});
    history.append(refresh);
    if(!d.historico.length)history.append(el('p','Nenhuma solicitação de teste registrada.'));
    const estados={aguardando:'Aguardando cliente',respondido:'Respondido',cancelado:'Cancelado',expirado:'Expirado',processado:'Processado'};
    for(const h of d.historico){
      const box=el('div',null,'pend-card');
      box.append(el('h3',estados[h.estado]||h.estado),el('p','Criado: '+data(h.criado_em)+' · Prazo: '+data(h.expira_em),'pend-nota'));
      if(h.respondido_em)box.append(el('p','Respondido em '+data(h.respondido_em),'pend-nota'));
      for(const i of h.itens){
        const choice=h.escolhas?.[i.id];
        const descr=choice==='aceitar'&&i.sugestao?'ACEITO: '+i.sugestao.descricao+' ('+i.sugestao.sku+') · '+qty(i.sugestao.qtd)+' '+(i.sugestao.unidade||'')+' · '+money(i.sugestao.preco)+' / unidade de venda':choice==='retirar'?'RETIRAR':'Sem resposta';
        box.append(el('p',i.sku+' · '+i.descricao+' · '+qty(i.qtd)+' '+(i.unidade||'')+' → '+descr));
      }
      if(h.estado==='aguardando'||h.estado==='respondido'){
        const op=h.estado==='aguardando'?'cancelar':'processar';
        box.append(button(op==='cancelar'?'Cancelar link':'Marcar como processado',()=>run(async()=>{
          if(!confirm(op==='cancelar'?'Cancelar o link de teste?':'Confirmar conferência das escolhas? Isso não modifica o pedido oficial.'))return;
          await call(op,{id:h.id});if(vivo()){linkArea.replaceChildren();await load();}
        })));
      }
      if(h.escolhas){
        const t=totaisPendencias(h.itens,new Map(Object.entries(h.escolhas)));
        box.append(el('p','Original pendente: '+money(t.original/100)+' · Aceito: '+money(t.substituicoes/100)+' · Diferença estimada: '+money(t.diferenca/100),'pend-nota'));
      }
      history.append(box);
    }
    content.append(history);
    if(d.historico.some(h=>h.estado==='aguardando')){
      content.append(el('p','Já existe um link ativo. Atualize as respostas ou cancele-o antes de gerar outro.','pend-nota'));return;
    }
    if(String(d.status).toUpperCase()==='CANCELADO'){content.append(el('p','Pedido cancelado: emissão bloqueada.'));return;}
    if(!d.itens.length){content.append(el('p','Nenhum item elegível na importação.'));return;}
    const reference=el('section',null,'pend-card');
    reference.append(el('h3','Imagem de referência'),el('p','Cole ou selecione a imagem do sistema. Ela permanece no navegador. Neste protótipo, selecione os SKUs manualmente; não há OCR automático.','pend-nota'));
    const imageInput=el('input');imageInput.type='file';imageInput.accept='image/png,image/jpeg,image/webp';
    const preview=el('img');preview.className='pend-preview';preview.alt='Imagem de referência';preview.hidden=true;
    function showImage(file){
      if(!file||!['image/png','image/jpeg','image/webp'].includes(file.type)||file.size>8*1024*1024){msg('Selecione PNG, JPEG ou WebP de até 8 MB.',true);return;}
      const reader=new FileReader();
      reader.onload=()=>{if(vivo()&&preview.isConnected){preview.src=reader.result;preview.hidden=false;}};
      reader.readAsDataURL(file);
    }
    imageInput.onchange=()=>showImage(imageInput.files[0]);
    reference.tabIndex=0;reference.addEventListener('paste',e=>{
      const f=[...(e.clipboardData?.files||[])].find(x=>x.type.startsWith('image/'));
      if(f){e.preventDefault();showImage(f);}
    });
    reference.append(imageInput,preview);
    content.append(reference);
    const search=el('input');search.type='search';search.placeholder='Filtrar SKU ou descrição';
    content.append(el('h3','Produtos reais do pedido'),label('Localizar produto',search));
    const rows=el('div'), selected=el('p','0 selecionados','pend-nota'), state=[];
    for(const item of d.itens){
      const card=el('section',null,'pend-card');
      const check=el('input');check.type='checkbox';
      const title=el('label');title.append(check,document.createTextNode(item.sku+' · '+item.descricao));
      card.append(title,el('p','Solicitado: '+qty(item.qtd)+' '+(item.unidade||'')+' · Preço importado: '+(item.preco==null?'não informado':money(item.preco)),'pend-nota'));
      const edit=el('fieldset');edit.hidden=true;edit.disabled=true;
      const step=['UN','UNIDADE','UNIDADES'].includes(String(item.unidade).toUpperCase())?'1':'0.001';
      const q=number(item.qtd,step,step,item.qtd), p=number(item.preco,'0.01','0','100000');
      const grid=el('div',null,'pend-grid');grid.append(label('Quantidade indisponível',q),label('Preço original unitário',p));
      const mode=el('select');
      for(const [value,text] of [['','Definir sugestão'],['sem','Sem sugestão disponível'],['com','Com sugestão de substituição']]){
        const o=el('option',text);o.value=value;mode.append(o);
      }
      mode.required=true;
      const sug=el('fieldset');sug.hidden=true;sug.disabled=true;sug.className='pend-sug';
      const sku=el('input');sku.type='text';sku.maxLength=40;sku.placeholder='SKU da sugestão';sku.required=true;
      const result=el('p','Informe o SKU e consulte o catálogo.');
      const sQ=number(null,'0.001','0.001','10000'),sP=number(null,'0.01','0','100000');
      const entry={item,card,check,edit,q,p,mode,sku,sQ,sP,produto:null};
      sku.addEventListener('input',()=>{entry.produto=null;result.textContent='Consulte o SKU novamente.';});
      const lookup=button('Localizar sugestão',()=>run(async()=>{
        const value=sku.value.trim();
        if(!value||value===item.sku)throw Error('Informe um SKU de substituição diferente do original.');
        const produto=await call('sku',{sku:value});
        if(!vivo()||sku.value.trim()!==value)return;
        entry.produto=produto;
        result.textContent=produto.sku+' · '+produto.descricao+' · '+(produto.unidade||'');
        const integer=['UN','UNIDADE','UNIDADES'].includes(String(produto.unidade).toUpperCase());
        sQ.step=integer?'1':'0.001';sQ.min=sQ.step;
        atualizarResumo();
      }));
      const gridSug=el('div',null,'pend-grid');gridSug.append(label('Quantidade sugerida',sQ),label('Preço unitário confirmado',sP));
      sug.append(label('SKU da sugestão',sku),lookup,result,gridSug);
      mode.addEventListener('change',()=>{sug.hidden=mode.value!=='com';sug.disabled=sug.hidden;});
      edit.append(grid,label('Substituição',mode),sug);
      card.append(edit);rows.append(card);state.push(entry);
      check.onchange=()=>{
        edit.hidden=!check.checked;edit.disabled=!check.checked;
        selected.textContent=state.filter(x=>x.check.checked).length+' selecionados';
      };
    }
    search.addEventListener('input',()=>{
      const term=search.value.trim().toLocaleLowerCase('pt-BR');
      for(const x of state)x.card.hidden=!x.check.checked&&!String(x.item.sku+' '+x.item.descricao).toLocaleLowerCase('pt-BR').includes(term);
    });
    const prazo=number(20,'1','5','1440');
    const resumo=el('p','Selecione produtos e confira os valores.','pend-total');
    resumo.setAttribute('aria-live','polite');
    temRascunho=()=>state.some(x=>x.check.checked);
    function montarDados(){
      const list=state.filter(x=>x.check.checked);
      const dados=[], valores=[];
      for(const x of list){
        if(!validNumber(x.q)||!validNumber(x.p)||!x.mode.value)throw Error('Confira quantidade, preço e opção de substituição do SKU '+x.item.sku+'.');
        const i={id:x.item.id,qtd:x.q.value,preco:x.p.value};
        const v={id:x.item.id,qtd:i.qtd,preco:i.preco,sugestao:null};
        if(x.mode.value==='com'){
          if(!x.produto||x.produto.sku!==x.sku.value.trim()||!validNumber(x.sQ)||!validNumber(x.sP))throw Error('Confira SKU, quantidade e preço da sugestão de '+x.item.sku+'.');
          Object.assign(i,{sku_sug:x.produto.sku,qtd_sug:x.sQ.value,preco_sug:x.sP.value});
          v.sugestao={qtd:i.qtd_sug,preco:i.preco_sug};
        }
        dados.push(i);valores.push(v);
      }
      return {dados,valores};
    }
    function atualizarResumo(){
      try{
        const {valores}=montarDados();
        if(!valores.length){resumo.textContent='Selecione produtos e confira os valores.';return;}
        const t=totaisPendencias(valores);
        resumo.textContent='Original pendente: '+money(t.original/100)+' · Se todas as sugestões forem aceitas: '+money(t.substituicoes/100)+' · Diferença estimada: '+money(t.diferenca/100)+'. Sem frete e descontos.';
      }catch{resumo.textContent='Complete as quantidades, preços e sugestões dos itens selecionados para conferir os valores.';}
    }
    rows.addEventListener('input',atualizarResumo);
    rows.addEventListener('change',atualizarResumo);
    content.append(rows,selected,resumo,label('Prazo para resposta (minutos)',prazo));
    const send=button('Conferir e gerar link',()=>run(async()=>{
      const {dados,valores}=montarDados();
      if(!dados.length)throw Error('Selecione pelo menos um produto indisponível.');
      if(!validNumber(prazo))throw Error('Prazo entre 5 e 1440 minutos.');
      const t=totaisPendencias(valores);
      if(!confirm('Gerar link de TESTE para '+dados.length+' item(ns)?\nOriginal pendente: '+money(t.original/100)+'\nSe todas as sugestões forem aceitas: '+money(t.substituicoes/100)+'\nDiferença estimada: '+money(t.diferenca/100)+'\nConfira os itens antes de confirmar.'))return;
      const result=await call('criar',{minutos:prazo.value,itens:dados});
      if(!vivo())return;
      if(!result?.codigo)throw Error('Servidor não confirmou a emissão.');
      temRascunho=()=>false;
      showLink(result,d.pedido);await load();
    }), 'pend-primario');
    content.append(send);
  }
  async function load(){
    const d=await call('consulta');
    if(vivo()){render(d);msg('Consulta concluída.');}
  }
  run(load);
}
