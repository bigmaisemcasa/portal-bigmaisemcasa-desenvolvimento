'use strict';
// Interface isolada: não faz requisições ao banco e não utiliza credenciais.
function portalCriarDashboard({podeAcessar, ocupado}) {
  const root = document.getElementById('dashboardConteudo');
  let geracao = 0;
  const moeda = new Intl.NumberFormat('pt-BR',{style:'currency',currency:'BRL'});
  const numero = new Intl.NumberFormat('pt-BR',{maximumFractionDigits:3});
  const dinheiro = n=>n==null?'Indisponível':moeda.format(n/100);
  function el(tag, texto, classe) {
    const e=document.createElement(tag);
    if(texto!=null)e.textContent=String(texto);
    if(classe)e.className=classe;
    return e;
  }
  function tabela(titulo,cabecalhos,linhas) {
    const sec=el('section',null,'dash-bloco');
    sec.append(el('h3',titulo));
    if(!linhas.length){sec.append(el('p','Nenhum registro no período.','nota'));return sec;}
    const wrap=el('div',null,'dash-tabela'),t=el('table');
    const thead=el('thead'),tr=el('tr'),tbody=el('tbody');
    for(const c of cabecalhos){const th=el('th',c);th.scope='col';tr.append(th);}
    thead.append(tr);t.append(thead,tbody);
    for(const linha of linhas){const row=el('tr');for(const v of linha)row.append(el('td',v??'—'));tbody.append(row);}
    wrap.append(t);sec.append(wrap);return sec;
  }
  function cartao(rotulo,valor,nota) {
    const e=el('div',null,'dash-kpi');
    e.append(el('span',rotulo),el('strong',valor),el('small',nota));return e;
  }
  function campo(rotulo,input) {
    const label=el('label',rotulo);label.append(input);return label;
  }
  function desenhar(dados,montar) {
    const h=el('h2','Dashboard');
    const aviso=el('p','PRÉVIA DE DESENVOLVIMENTO — dados fictícios. Não representa vendas ou entregas reais.','dash-aviso');
    const form=el('form',null,'dash-filtros');
    const loja=el('select');loja.append(new Option('Todas as lojas fictícias',''));
    for(const l of dados.lojas)loja.append(new Option(l,l));
    const inicio=el('input'),fim=el('input');
    for(const d of [inicio,fim]){d.type='date';d.required=true;d.min='2026-12-27';d.max='2026-12-28';}
    inicio.value='2026-12-27';fim.value='2026-12-28';
    const consultar=el('button','Consultar');consultar.type='submit';
    const limpar=el('button','Limpar','sec');limpar.type='button';
    form.append(campo('Loja',loja),campo('De',inicio),campo('Até',fim),consultar,limpar);
    const nota=el('p','Comercial: data do pedido. Entregas: data prevista. Solicitações: data da solicitação.','nota');
    const status=el('p',null,'nota');status.setAttribute('role','status');
    const tabs=el('div',null,'dash-abas');tabs.setAttribute('aria-label','Indicadores do Dashboard');
    const conteudo=el('div',null,'dash-conteudo');
    const nomes=['Comercial','Produtos','Entregas','Trocas e devoluções','Conciliação'];
    let ativa=0,visao=null;
    const botoes=nomes.map((nome,i)=>{
      const b=el('button',nome,'sec');b.type='button';
      b.addEventListener('click',()=>{if(!podeAcessar())return;ativa=i;render();});
      tabs.append(b);return b;
    });
    function render(){
      if(!podeAcessar())return;
      botoes.forEach((b,i)=>{b.classList.toggle('sec',i!==ativa);b.setAttribute('aria-pressed',String(i===ativa));});
      conteudo.replaceChildren();if(!visao)return;
      const r=visao.resumo;
      if(ativa===0){
        const k=el('div',null,'dash-kpis');
        k.append(cartao('Valor final dos pedidos',dinheiro(r.valorFinalCentavos),'Não equivale a faturamento'),cartao('Valor inicial',dinheiro(r.valorInicialCentavos),'Pedidos não cancelados'),cartao('Tíquete médio',dinheiro(r.tiqueteMedioCentavos),'Por pedido não cancelado'),cartao('Pedidos',r.pedidos,'Exclui '+r.cancelados+' cancelados'),cartao('Entregas',r.entregas,'Modalidade entrega'),cartao('Retiradas',r.retiradas,'Modalidade retirada'));
        conteudo.append(k);
        const sec=el('section',null,'dash-bloco');sec.append(el('h3','Pedidos por status'));
        const total=Object.values(r.porStatus).reduce((a,b)=>a+b,0);
        for(const [nome,n] of Object.entries(r.porStatus)){
          const linha=el('div',null,'dash-barra'),p=el('progress');p.max=total||1;p.value=n;p.setAttribute('aria-label',nome);
          linha.append(el('span',nome),p,el('strong',n));sec.append(linha);
        }
        if(!total)sec.append(el('p','Nenhum pedido no período.','nota'));conteudo.append(sec);
      }else if(ativa===1){
        conteudo.append(el('p','Quantidades por SKU e unidade; UN e KG nunca são somados.','nota'),tabela('Produtos', ['SKU','Descrição','Unidade','Quantidade','Linhas cortadas'],visao.produtos.map(p=>[p.sku,p.descricao,p.unidade,numero.format(p.quantidade),p.cortes])));
      }else if(ativa===2){
        conteudo.append(el('p','Concluídos = modalidade ENTREGA e status ENTREGUE. Lançamentos de ajudantes não entram na contagem. Diferença = lançados − concluídos. Comparação aproximada por data prevista, sem vínculo por pedido.','nota'),tabela('Conferência de entregas',['Loja','Data prevista','Previstos','Concluídos','Lançados','Diferença'],visao.entregas.map(e=>[e.loja,e.data,e.previstos,e.concluidos,e.lancados,e.diferenca])));
      }else if(ativa===3){
        conteudo.append(el('p','Solicitações são demonstradas separadamente. Nenhum valor de estorno é deduzido nesta prévia.','nota'),tabela('Solicitações',['Loja','Data','Tipo','Protocolo','Status'],visao.solicitacoes.map(s=>[s.loja,s.data,s.tipo,s.protocolo,s.status])));
      }else{
        conteudo.append(el('p','Produtos + taxa − desconto total de produtos − cashback. Diferença = informado − calculado. Valores em centavos.','nota'),tabela('Conciliação financeira',['Loja','Pedido','Informado','Calculado','Diferença','Situação'],r.conciliacao.map(c=>[c.loja,c.pedido,dinheiro(c.informado),dinheiro(c.calculado),dinheiro(c.diferenca),({CORRETO:'Conciliado',DIVERGENCIA:'Divergência',SEM_ITENS:'Sem itens',DADO_INVALIDO:'Dado inválido'})[c.status]||c.status])));
      }
    }
    function consultarAgora(){
      if(!podeAcessar()||ocupado())return;
      visao=null;conteudo.replaceChildren();
      if(!form.checkValidity()||inicio.value>fim.value){status.textContent='Confira o período selecionado.';return;}
      try{
        visao=montar(dados,{loja:loja.value,inicio:inicio.value,fim:fim.value});
        status.textContent='Amostra fictícia filtrada.';render();
      }catch{status.textContent='Não foi possível calcular a amostra. Confira os dados.';}
    }
    form.addEventListener('submit',e=>{e.preventDefault();consultarAgora();});
    limpar.addEventListener('click',()=>{loja.value='';inicio.value='2026-12-27';fim.value='2026-12-28';consultarAgora();});
    root.replaceChildren(h,aviso,form,nota,status,tabs,conteudo);consultarAgora();
  }
  async function abrir(){
    if(!podeAcessar()||!root)return;
    const atual=++geracao;
    root.replaceChildren(el('p','Carregando prévia…','nota'));
    try{
      const [dados,modulo]=await Promise.all([import('./demonstracao.mjs'),import('./visao-demonstracao.mjs')]);
      if(atual!==geracao||!podeAcessar())return;
      desenhar(dados,modulo.montarVisaoDemonstracao);
    }catch{
      if(atual===geracao&&podeAcessar())root.replaceChildren(el('p','Prévia indisponível. Volte ao início e tente novamente.','nota'));
    }
  }
  function fechar(){geracao++;root?.replaceChildren();}
  return {abrir,fechar};
}
