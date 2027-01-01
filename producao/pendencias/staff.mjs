import { localizarSkusNoTexto } from './central-regras.mjs?v=20270101';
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
export function abrirPendencias({host,pedidoPk,rpc,atual,centralRpc=null,onClose=null}) {
  const css = new URL('./pendencias.css?v=20270101-central',import.meta.url).href;
  if (![...document.querySelectorAll('link[rel="stylesheet"]')].some(l=>l.href===css)) {
    const l=el('link');l.rel='stylesheet';l.href=css;document.head.append(l);
  }
  const root=el('section',null,'pendencias-dev');
  const aviso=el('p','Consultando o pedido…','pend-nota');
  aviso.setAttribute('role','status');aviso.setAttribute('aria-live','polite');
  const controls=el('fieldset'), linkArea=el('div'), content=el('div');
  let temRascunho=()=>false, linkId=null;
  const descartar=()=>!temRascunho()||confirm('Descartar a seleção ainda não enviada?');
  const voltar=button(onClose?'Voltar à central':'Fechar pendências',()=>{if(!busy&&descartar()){host.replaceChildren();onClose?.();}});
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
    const history=el('details',null,'pend-card');
    history.open=d.historico.some(h=>['aguardando','respondido'].includes(h.estado));
    history.append(el('summary','Histórico e respostas ('+d.historico.length+')'));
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
    if(d.historico.some(h=>h.estado==='respondido')){
      content.append(el('p','Confira e marque as respostas anteriores como processadas antes de emitir outro link.','pend-nota'));return;
    }
    if(d.historico.some(h=>h.estado==='aguardando')){
      content.append(el('p','Já existe um link ativo. Atualize as respostas ou cancele-o antes de gerar outro.','pend-nota'));return;
    }
    if(String(d.status).toUpperCase()==='CANCELADO'){content.append(el('p','Pedido cancelado: emissão bloqueada.'));return;}
    if(!d.itens.length){content.append(el('p','Nenhum item elegível na importação.'));return;}
    const reference=el('details',null,'pend-card');
    reference.append(el('summary','Importar SKUs de texto ou imagem (opcional)'),el('p','Cole texto do sistema ou uma captura. A imagem permanece no navegador. O reconhecimento de texto depende do suporte local do navegador; confirme os SKUs e quantidades antes de emitir.','pend-nota'));
    const imageInput=el('input');imageInput.type='file';imageInput.accept='image/png,image/jpeg,image/webp';
    const preview=el('img');preview.className='pend-preview';preview.alt='Imagem de referência';preview.hidden=true;
    const texto=el('textarea');texto.rows=3;texto.maxLength=50000;texto.placeholder='Cole o texto com os SKUs dos produtos indisponíveis';
    const candidatosTexto=el('p','','pend-nota');
    const aplicarTexto=button('Localizar SKUs no pedido',()=>{
      const r=localizarSkusNoTexto(texto.value,d.itens);
      if(!r.encontrados.length){candidatosTexto.textContent='Nenhum SKU único identificado. Confira o texto ou selecione manualmente.'+(r.ambiguos.length?' Ambíguos: '+r.ambiguos.join(', '):'');return;}
      const ids=new Set(r.encontrados);
      const descr=state.filter(x=>ids.has(String(x.item.id))).map(x=>x.item.sku+' · '+x.item.descricao).join('\n');
      if(!confirm('Selecionar '+ids.size+' candidato(s)? As quantidades devem ser conferidas.\n'+descr))return;
      for(const x of state)if(ids.has(String(x.item.id))){x.check.checked=true;x.check.onchange();}
      selecionadosApenas.checked=true;filtrar();atualizarResumo();
      candidatosTexto.textContent=ids.size+' SKU(s) localizado(s). Confira as quantidades.'+(r.ambiguos.length?' Ambíguos não selecionados: '+r.ambiguos.join(', '):'');
    });
    let arquivoImagem=null,ocrGeracao=0;
    const reconhecer=button('Reconhecer texto da imagem',()=>run(async()=>{
      if(!arquivoImagem)throw Error('Selecione uma imagem.');
      if(typeof globalThis.TextDetector!=='function'||typeof createImageBitmap!=='function')throw Error('OCR local não disponível neste navegador. Cole o texto reconhecido pelo sistema ou selecione os itens manualmente.');
      const g=ocrGeracao,bitmap=await createImageBitmap(arquivoImagem);
      try{
        const linhas=await new globalThis.TextDetector().detect(bitmap);
        if(vivo()&&g===ocrGeracao){texto.value=linhas.map(x=>x.rawValue||'').join('\n').slice(0,50000);candidatosTexto.textContent='Confira o texto reconhecido e clique em Localizar SKUs.';}
      }finally{bitmap.close();}
    }));
    reconhecer.disabled=typeof globalThis.TextDetector!=='function'||typeof createImageBitmap!=='function';
    function showImage(file){
      if(!file||!['image/png','image/jpeg','image/webp'].includes(file.type)||file.size>8*1024*1024){msg('Selecione PNG, JPEG ou WebP de até 8 MB.',true);return;}
      arquivoImagem=file;const g=++ocrGeracao;
      const reader=new FileReader();
      reader.onload=()=>{if(vivo()&&preview.isConnected&&g===ocrGeracao){preview.src=reader.result;preview.hidden=false;}};
      reader.readAsDataURL(file);
    }
    imageInput.onchange=()=>showImage(imageInput.files[0]);
    reference.tabIndex=0;reference.addEventListener('paste',e=>{
      const f=[...(e.clipboardData?.files||[])].find(x=>x.type.startsWith('image/'));
      if(f){e.preventDefault();showImage(f);}
    });
    reference.append(imageInput,preview,reconhecer,el('p',reconhecer.disabled?'OCR de imagem indisponível neste navegador. Você pode colar texto com SKUs.':'O reconhecimento é local e não envia imagens ao servidor.','pend-nota'),texto,aplicarTexto,candidatosTexto);
    content.append(reference);
    const search=el('input');search.type='search';search.placeholder='Filtrar SKU ou descrição';
    content.append(el('h3','Produtos reais do pedido'),label('Localizar produto',search));
    const rows=el('div'), selected=el('p','0 selecionados','pend-nota'), state=[];
    const auto=new Map((d.candidatos||[]).map(x=>[String(x.id),x]));
    const selecionadosApenas=el('input');selecionadosApenas.type='checkbox';selecionadosApenas.checked=auto.size>0;
    content.append(el('p',auto.size?auto.size+' candidato(s) do coletor pré-selecionado(s). Confirme as faltas antes de gerar o link.':'Nenhum candidato automático. Pesquise SKU, cole texto ou selecione produtos.','pend-nota'),label('Mostrar somente selecionados',selecionadosApenas));
    for(const item of d.itens){
      const card=el('section',null,'pend-card');
      const check=el('input');check.type='checkbox';
      const title=el('label');title.append(check,document.createTextNode(item.sku+' · '+item.descricao));
      card.append(title,el('p','Solicitado: '+qty(item.qtd)+' '+(item.unidade||'')+' · Preço importado: '+(item.preco==null?'não informado':money(item.preco)),'pend-nota'));
      const edit=el('fieldset');edit.hidden=true;edit.disabled=true;
      const step=['UN','UNIDADE','UNIDADES'].includes(String(item.unidade).toUpperCase())?'1':'0.001';
      const candidato=auto.get(String(item.id));
      const q=number(candidato?.qtd??item.qtd,step,step,item.qtd), p=number(item.preco==null?null:Math.round(Number(item.preco)*100)/100,'0.01','0','100000');
      if(candidato){check.checked=true;edit.hidden=false;edit.disabled=false;card.append(el('p','Candidato do coletor · Designação #'+candidato.designacao_id+' · Falta indicada: '+qty(candidato.qtd)+' '+(item.unidade||''),'pend-auto'));}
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
      if(candidato?.sugestao_sku){mode.value='com';sug.hidden=false;sug.disabled=false;sku.value=candidato.sugestao_sku;result.textContent='Sugestão informada na separação. Localize no catálogo para conferir.';}
      sku.addEventListener('input',()=>{entry.produto=null;result.textContent='Consulte o SKU novamente.';});
      function aplicarProduto(produto){
        entry.produto=produto;sku.value=produto.sku;
        result.textContent=produto.sku+' · '+produto.descricao+' · '+(produto.unidade||'');
        const integer=['UN','UNIDADE','UNIDADES'].includes(String(produto.unidade).toUpperCase());
        sQ.step=integer?'1':'0.001';sQ.min=sQ.step;
        if(String(produto.unidade).toUpperCase()===String(item.unidade).toUpperCase()&&validNumber(q))sQ.value=q.value;
        else sQ.value='';
        sP.value='';atualizarResumo();
      }
      const lookup=button('Localizar SKU',()=>run(async()=>{
        const value=sku.value.trim();
        if(!value||value===item.sku)throw Error('Informe um SKU de substituição diferente do original.');
        const produto=await call('sku',{sku:value});
        if(!vivo()||sku.value.trim()!==value)return;
        aplicarProduto(produto);
      }));
      const gridSug=el('div',null,'pend-grid');gridSug.append(label('Quantidade sugerida',sQ),label('Preço unitário confirmado',sP));
      sug.append(label('SKU da sugestão',sku),lookup,result);
      if(centralRpc){
        const termo=el('input');termo.type='search';termo.maxLength=80;termo.placeholder='SKU, EAN ou descrição';
        const achados=el('div',null,'pend-sug-resultados');
        const consultarSugestoes=(busca)=>run(async()=>{
          const produtos=await centralRpc('sugestoes',{pedido_pk:String(pedidoPk),item_id:String(item.id),...(busca?{termo:busca}:{})});
          if(!vivo()||!achados.isConnected)return;
          achados.replaceChildren(el('p',produtos.length?'Candidatos do catálogo. Confirme estoque e preço.':'Nenhum candidato. Tente outra descrição.','pend-nota'));
          for(const produto of produtos){
            const linha=el('div',null,'pend-sug-linha');
            linha.append(el('span',produto.sku+' · '+produto.descricao+' · '+(produto.unidade||'')+(produto.origem==='equivalencia'?' · Equivalência cadastrada':'')),button('Usar',()=>{aplicarProduto(produto);achados.replaceChildren();}));
            achados.append(linha);
          }
        });
        sug.append(button('Sugerir produtos semelhantes',()=>consultarSugestoes('')),label('Buscar no catálogo',termo),button('Buscar',()=>{const t=termo.value.trim();if(t.length<3){msg('Digite pelo menos três caracteres.',true);return;}consultarSugestoes(t);}),achados);
        termo.addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();const t=termo.value.trim();if(t.length>=3)consultarSugestoes(t);}});
      }
      sug.append(gridSug);
      mode.addEventListener('change',()=>{sug.hidden=mode.value!=='com';sug.disabled=sug.hidden;});
      edit.append(grid,label('Substituição',mode),sug);
      card.append(edit);rows.append(card);state.push(entry);
      check.onchange=()=>{
        edit.hidden=!check.checked;edit.disabled=!check.checked;
        selected.textContent=state.filter(x=>x.check.checked).length+' selecionados';
        filtrar();atualizarResumo();
      };
    }
    function filtrar(){
      const term=search.value.trim().toLocaleLowerCase('pt-BR');
      for(const x of state)x.card.hidden=!x.check.checked&&(selecionadosApenas.checked&&!term||!String(x.item.sku+' '+x.item.descricao).toLocaleLowerCase('pt-BR').includes(term));
    }
    search.addEventListener('input',filtrar);selecionadosApenas.onchange=filtrar;
    selected.textContent=state.filter(x=>x.check.checked).length+' selecionados';filtrar();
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
    content.append(send);atualizarResumo();
  }
  async function load(){
    const d=centralRpc?await centralRpc('preparar',{pedido_pk:String(pedidoPk)}):await call('consulta');
    if(vivo()){render(d);msg('Consulta concluída.');}
  }
  run(load);
  return {podeNavegar:()=>!busy&&!temRascunho(),atualizarDados:()=>{if(!busy&&descartar())return run(load);}};
}
