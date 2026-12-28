'use strict';
// Filtros e grupos comerciais independentes da separação.
function portalDashboardAcompanhamento({host,consultar,filtros,podeAcessar,el,tabela,cartao,numero,dinheiro,data,grafico}){
  const area=el('section');host.append(area);
  const ok=()=>area.isConnected&&podeAcessar();
  const aviso=el('p','Carregando filtros…','nota');aviso.setAttribute('role','status');
  const form=el('form',null,'dash-filtros'),grupo=el('select'),dept=el('select'),busca=el('input');
  busca.type='search';busca.maxLength=160;busca.placeholder='SKU, EAN ou descrição';
  const campo=(t,c)=>{const l=el('label',t);l.append(c);return l;};
  const bot=(t,fn,classe='sec')=>{const b=el('button',t,classe);b.type='button';b.onclick=fn;return b;};
  const btn=el('button','Consultar vendas');btn.type='submit';btn.disabled=true;
  const editar=bot('Gerenciar grupos',()=>abrirEditor());editar.hidden=true;
  form.append(campo('Grupo de acompanhamento',grupo),campo('Departamento',dept),campo('Pesquisar produto',busca),btn,editar);
  const resultados=el('div'),editor=el('div');area.append(aviso,form,editor,resultados);
  let config=null,seq=0,ocupado=false,editorSeq=0;
  async function carregarConfig(){
    const d=await consultar('config',filtros);if(!ok())return;
    if(!Array.isArray(d?.grupos)||!Array.isArray(d.departamentos))throw Error('Configuração indisponível');
    config=d;const g=grupo.value,dp=dept.value;
    grupo.replaceChildren(new Option('Todos os produtos',''),...d.grupos.filter(x=>x.ativo).map(x=>new Option(x.nome,x.id)));
    dept.replaceChildren(new Option('Todos os departamentos',''),...d.departamentos.map(x=>new Option(x,x)));
    if([...grupo.options].some(x=>x.value===g))grupo.value=g;
    if([...dept.options].some(x=>x.value===dp))dept.value=dp;
    editar.hidden=!d.gerencia;btn.disabled=ocupado;aviso.textContent='Selecione os filtros e consulte. Grupos usam os SKUs cadastrados atualmente, inclusive para períodos anteriores.';
  }
  function render(d,p){
    const r=d.resumo,k=el('div',null,'dash-kpis');
    k.append(cartao('Valor dos itens faturados',dinheiro(r.valor),numero(r.sem_valor)+' linhas sem valor informado'),cartao('Pedidos com os itens',numero(r.pedidos)),cartao('Linhas faturadas',numero(r.linhas)),cartao('SKUs distintos',numero(r.skus)),cartao('Desconto registrado nos itens',dinheiro(r.desconto_item),numero(r.sem_desconto)+' linhas sem desconto informado'));
    const dep=tabela('Vendas por departamento',['Departamento','Pedidos','Linhas','Valor dos itens','Sem valor'],d.departamentos.map(x=>[x.departamento,numero(x.pedidos),numero(x.linhas),dinheiro(x.valor),numero(x.sem_valor)]));
    const prod=tabela('Produtos · até 50 por valor',['SKU','Produto','Departamento','Unidade','Quantidade','Pedidos','Valor dos itens','Sem valor'],d.produtos.map(x=>[x.sku,x.descricao,x.departamento,x.unidade,numero(x.quantidade),numero(x.pedidos),dinheiro(x.valor),numero(x.sem_valor)]));
    const detalhes=tabela('Detalhamento das vendas',['Loja','Pedido','Data NF','SKU','Produto','Departamento','Unidade','Qtd. original','Qtd. final','Valor original','Valor final','Desconto do item','Status'],d.vendas.map(x=>[x.loja,x.pedido,data(x.data),x.sku,x.descricao,x.departamento,x.unidade,numero(x.qtd_original),numero(x.qtd_origem),dinheiro(x.valor_original),dinheiro(x.valor_origem),dinheiro(x.desconto),String(x.status||'').replace(/_/g,' ')]));
    const anterior=bot('Anterior',()=>executarConsulta({...p,offset:Math.max(0,p.offset-50)})),proxima=bot('Próxima',()=>executarConsulta({...p,offset:p.offset+50}));anterior.disabled=p.offset===0;proxima.disabled=p.offset+50>=r.linhas;
    const pag=el('div',null,'dash-filtros');pag.append(anterior,proxima,el('span',r.linhas?numero(p.offset+1)+'–'+numero(Math.min(p.offset+50,r.linhas))+' de '+numero(r.linhas):'0 linhas','nota'));
    resultados.replaceChildren(k,el('p','Valores das linhas efetivamente faturadas, sem rateio de frete, cupom de pedido ou estorno. Um pedido pode conter vários departamentos; não some as contagens. Quantidades por unidade não são somadas.','nota'),grafico('Vendas por departamento',d.departamentos.map(x=>[x.departamento,x.valor]),dinheiro),grafico('Valor dos itens por dia',d.diario.map(x=>[data(x.data),x.valor]),dinheiro),dep,prod,el('p',numero(d.total_produtos)+' combinações de SKU, departamento e unidade. Refine a pesquisa para localizar um produto.','nota'),detalhes,pag);
  }
  async function executarConsulta(p){
    if(!ok()||ocupado)return;ocupado=true;btn.disabled=true;const n=++seq;resultados.replaceChildren();aviso.textContent='Consultando vendas…';
    try{const d=await consultar('consultar',p);if(!ok()||n!==seq)return;if(!d?.resumo||!Array.isArray(d.vendas))throw Error('Resposta incompleta');render(d,p);aviso.textContent='Resultado de '+data(filtros.p_inicio)+' a '+data(filtros.p_fim)+' · '+(p.grupo?config.grupos.find(x=>x.id===p.grupo)?.nome||'Grupo':'Todos os produtos')+' · '+(p.departamento||'Todos os departamentos')+(p.busca?' · Pesquisa: '+p.busca:'');}
    catch{if(ok()&&n===seq)aviso.textContent='Consulta indisponível. Confira os filtros e tente novamente.';}
    finally{if(ok()&&n===seq){ocupado=false;btn.disabled=false;}}
  }
  form.onsubmit=e=>{e.preventDefault();executarConsulta({...filtros,grupo:grupo.value||null,departamento:dept.value||null,busca:busca.value.trim()||null,offset:0});};
  function abrirEditor(){
    if(!config?.gerencia||!ok())return;
    const atual=++editorSeq,sec=el('section',null,'dash-bloco'),formG=el('form',null,'dash-filtros'),nome=el('input'),codigos=el('textarea'),ativo=el('select'),lista=el('select'),msg=el('p',null,'nota'),cat=el('div');
    nome.required=true;nome.maxLength=80;codigos.required=true;codigos.rows=5;codigos.maxLength=120000;codigos.placeholder='Um SKU por linha ou separado por vírgula';
    ativo.append(new Option('Ativo','true'),new Option('Inativo','false'));
    lista.append(new Option('+ Novo grupo',''),...config.grupos.map(g=>new Option(g.nome+(g.ativo?'':' (inativo)'),g.id)));
    let original=null,gravando=false;
    const vivo=()=>ok()&&atual===editorSeq&&sec.isConnected;
    lista.onchange=()=>{original=config.grupos.find(g=>g.id===lista.value)||null;nome.value=original?.nome||'';codigos.value=(original?.skus||[]).join('\n');ativo.value=String(original?.ativo??true);};
    const salvar=el('button','Salvar grupo');salvar.type='submit';
    formG.append(campo('Grupo cadastrado',lista),campo('Nome',nome),campo('SKUs',codigos),campo('Situação',ativo),salvar);
    const buscar=el('form',null,'dash-filtros'),term=el('input');term.type='search';term.required=true;term.maxLength=160;term.placeholder='SKU, EAN ou nome';const b=el('button','Buscar no catálogo','sec');b.type='submit';buscar.append(campo('Adicionar produtos',term),b);
    const fechar=bot('Fechar grupos',()=>{editorSeq++;editor.replaceChildren();});
    sec.append(el('h3','Grupos de acompanhamento'),el('p','Compartilhados entre administradores. Um SKU pode pertencer a vários grupos. Inativar preserva o cadastro; nenhum grupo modifica Produção.','nota'),fechar,formG,buscar,cat,msg);editor.replaceChildren(sec);
    buscar.onsubmit=async e=>{e.preventDefault();if(!vivo()||gravando)return;b.disabled=true;cat.replaceChildren();try{const d=await consultar('catalogo',{busca:term.value.trim()});if(!vivo())return;for(const x of d.produtos){const linha=el('div',null,'dash-filtros');linha.append(el('span',x.sku+' · '+x.descricao+' · '+(x.departamento||'')),bot('Adicionar',()=>{const s=new Set(codigos.value.split(/[\s,;]+/).filter(Boolean));s.add(x.sku);codigos.value=[...s].join('\n');}));cat.append(linha);}if(!d.produtos.length)cat.append(el('p','Nenhum produto encontrado.','nota'));}catch{if(vivo())msg.textContent='Busca de catálogo indisponível.';}finally{if(vivo())b.disabled=false;}};
    formG.onsubmit=async e=>{e.preventDefault();if(!vivo()||gravando||ocupado)return;gravando=true;ocupado=true;btn.disabled=true;salvar.disabled=true;try{const skus=[...new Set(codigos.value.split(/[\s,;]+/).filter(Boolean))];const d=await consultar('salvar',{id:original?.id||null,revisao:original?.revisao||0,nome:nome.value.trim(),skus,ativo:ativo.value==='true'});if(!vivo())return;if(!d?.sucesso)throw Error('Não confirmado');await carregarConfig();if(vivo()){resultados.replaceChildren();abrirEditor();aviso.textContent='Grupo salvo. Selecione o grupo e consulte novamente.';}}catch{if(vivo())msg.textContent='Não foi possível salvar. Verifique nome único, SKUs cadastrados e se o grupo foi alterado por outro usuário.';}finally{if(ok()){ocupado=false;btn.disabled=false;}if(vivo()){gravando=false;salvar.disabled=false;}}};
  }
  carregarConfig().catch(()=>{if(ok())aviso.textContent='Não foi possível carregar os filtros. Reabra a aba.';});
}
