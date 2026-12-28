'use strict';
// Consulta real por demanda. Dados agregados e escopo definidos no servidor.
function portalCriarDashboard({podeAcessar, ocupado, contexto, consultar}) {
  const root = document.getElementById('dashboardConteudo');
  let geracao=0;
  const brl=new Intl.NumberFormat('pt-BR',{style:'currency',currency:'BRL'});
  const num=new Intl.NumberFormat('pt-BR',{maximumFractionDigits:3});
  const pct=new Intl.NumberFormat('pt-BR',{style:'percent',maximumFractionDigits:2});
  const dinheiro=n=>n==null?'Indisponível':brl.format(n);
  const numero=n=>n==null?'—':num.format(n);
  const situacao=valor=>valor==null?'Não informado':String(valor).replace(/_/g,' ').trim().toLocaleLowerCase('pt-BR').replace(/^./u,c=>c.toLocaleUpperCase('pt-BR')).replace(/\bliberacao\b/g,'liberação').replace(/\bseparacao\b/g,'separação').replace(/\banalise\b/g,'análise').replace(/\bnao\b/g,'não').replace(/\bconcluida\b/g,'concluída').replace(/\bconcluido\b/g,'concluído');

  const razao=(a,b)=>a==null||!b?'—':pct.format(a/b);
  const data=d=>d?String(d).slice(0,10).split('-').reverse().join('/'):'—';
  const el=(tag,txt,classe)=>{const e=document.createElement(tag);if(txt!=null)e.textContent=String(txt);if(classe)e.className=classe;return e;};
  function tabela(titulo,cabs,linhas){
    const sec=el('section',null,'dash-bloco');sec.append(el('h3',titulo));
    if(!linhas.length){sec.append(el('p','Nenhum registro no período.','nota'));return sec;}
    const wrap=el('div',null,'dash-tabela'),t=el('table'),head=el('thead'),tr=el('tr'),body=el('tbody');
    for(const c of cabs){const th=el('th',c);th.scope='col';tr.append(th);}
    head.append(tr);t.append(head,body);
    for(const linha of linhas){const r=el('tr');for(const v of linha)r.append(el('td',v??'—'));body.append(r);}
    wrap.append(t);sec.append(wrap);return sec;
  }
  function cartao(rotulo,valor,nota=''){
    const e=el('div',null,'dash-kpi');e.append(el('span',rotulo),el('strong',valor),el('small',nota));return e;
  }
  function grafico(titulo,linhas,formatar=numero){
    const sec=el('section',null,'dash-bloco');sec.append(el('h3',titulo));
    if(!linhas.length){sec.append(el('p','Nenhum registro no período.','nota'));return sec;}
    const max=Math.max(1,...linhas.map(x=>Math.abs(Number(x[1])||0)));
    for(const [nome,valor] of linhas){
      const linha=el('div',null,'dash-barra'),p=el('progress');p.max=max;p.value=valor==null?0:Math.abs(Number(valor));p.setAttribute('aria-label',nome);p.title=formatar(valor);
      linha.append(el('span',nome),p,el('strong',formatar(valor)));sec.append(linha);
    }return sec;
  }
  function graficoLinha(titulo,linhas){
    const sec=el('section',null,'dash-bloco');
    sec.append(el('h3',titulo));
    const pontos=linhas.filter(x=>x.valor!=null);
    if(!pontos.length){sec.append(el('p','Sem valores conhecidos no período.','nota'));return sec;}
    const ns='http://www.w3.org/2000/svg';
    const criar=(tag,attrs)=>{const n=document.createElementNS(ns,tag);for(const [k,v] of Object.entries(attrs))n.setAttribute(k,String(v));return n;};
    const svg=criar('svg',{viewBox:'0 0 720 230',role:'img','aria-label':titulo,class:'dash-linha'});
    const max=Math.max(1,...pontos.map(x=>Number(x.valor))),min=Math.min(0,...pontos.map(x=>Number(x.valor)));
    const x=k=>20+(pontos.length===1?340:k*680/(pontos.length-1)),y=valor=>195-(Number(valor)-min)*170/(max-min);
    for(let a=0;a<5;a++){const yy=25+a*42.5;svg.append(criar('line',{x1:20,x2:700,y1:yy,y2:yy,stroke:'#dbe1e8','stroke-dasharray':'3 4'}));}
    svg.append(criar('polyline',{points:pontos.map((p,k)=>x(k)+','+y(p.valor)).join(' '),fill:'none',stroke:'#d32f2f','stroke-width':3,'stroke-linecap':'round','stroke-linejoin':'round'}));
    pontos.forEach((p,k)=>{const dot=criar('circle',{cx:x(k),cy:y(p.valor),r:4,fill:'#d32f2f'});const t=criar('title',{});t.textContent=data(p.data)+': '+dinheiro(p.valor);dot.append(t);svg.append(dot);});
    const legends=el('div',null,'dash-legenda');legends.append(el('span',data(pontos[0].data)),el('span','Máximo '+dinheiro(max)),el('span',data(pontos[pontos.length-1].data)));
    sec.append(svg,legends);
    const detalhe=el('details');detalhe.append(el('summary','Ver valores por dia'),tabela('Valores diários conhecidos',['Data','Pedidos','Valor','Pendentes'],linhas.map(p=>[data(p.data),numero(p.pedidos),dinheiro(p.valor),numero(p.pendentes)])));sec.append(detalhe);return sec;
  }
  function graficoModalidade(r){
    const sec=el('section',null,'dash-bloco');sec.append(el('h3','Modalidade dos pedidos'));
    const total=Number(r.entregas)+Number(r.retiradas);
    if(!total){sec.append(el('p','Nenhum pedido de entrega ou retirada.','nota'));return sec;}
    const ring=el('div',null,'dash-rosca');ring.style.background='conic-gradient(#d32f2f 0 '+(r.entregas/total*100)+'%, #e4a23c 0)';
    const center=el('div',null,'dash-rosca-centro');center.append(el('strong',numero(total)),el('small','Pedidos'));ring.append(center);
    const labels=el('div',null,'dash-rosca-label');labels.append(el('p','Entregas: '+numero(r.entregas)+' · '+razao(r.entregas,total)),el('p','Retiradas: '+numero(r.retiradas)+' · '+razao(r.retiradas,total)));
    const wrap=el('div',null,'dash-rosca-wrap');wrap.append(ring,labels);sec.append(wrap);return sec;
  }
  const campo=(rotulo,input)=>{const label=el('label',rotulo);label.append(input);return label;};
  function desenhar(){
    const h=el('h2','Dashboard');
    const aviso=el('p','Vendas: data da nota fiscal. Operação: data do pedido ou previsão de entrega. Pós-venda: data da solicitação. Confira a cobertura.','dash-aviso');
    const form=el('form',null,'dash-filtros');
    const loja=el('select');loja.append(new Option('Minhas lojas autorizadas',''));
    for(const l of contexto()?.lojas||[])loja.append(new Option(l.rotulo,l.id));
    const inicio=el('input'),fim=el('input');for(const d of [inicio,fim]){d.type='date';}
    const consultarBtn=el('button','Consultar');consultarBtn.type='submit';
    const limpar=el('button','Limpar','sec');limpar.type='button';
    form.append(campo('Loja',loja),campo('De',inicio),campo('Até',fim),consultarBtn,limpar);
    const status=el('p',null,'nota');status.setAttribute('role','status');
    const tabs=el('div',null,'dash-abas');tabs.setAttribute('aria-label','Indicadores do Dashboard');
    const conteudo=el('div',null,'dash-conteudo');
    const nomes=['Visão geral','Comercial','Produtos','Produtividade','Entregas','Conciliação'];
    let ativa=0,v=null,sequencia=0;
    const botoes=nomes.map((nome,i)=>{const b=el('button',nome,'sec');b.type='button';b.addEventListener('click',()=>{if(podeAcessar()){ativa=i;render();}});tabs.append(b);return b;});
    function render(){
      if(!podeAcessar())return;
      botoes.forEach((b,i)=>{b.classList.toggle('sec',i!==ativa);b.setAttribute('aria-pressed',String(i===ativa));});
      conteudo.replaceChildren();if(!v)return;
      const r=v.resumo,i=v.itens,c=v.conciliacao,o=v.operacional,pv=v.posvenda;
      const ranking=(titulo,rows)=>tabela(titulo,['Nome','Pedidos','Valor conhecido','% pedidos'],rows.map(x=>[x.nome,numero(x.pedidos),dinheiro(x.valor),razao(x.pedidos,r.pedidos)]));
      if(ativa===0){
        const k=el('div',null,'dash-kpis');
        k.append(cartao('Pedidos faturados',numero(r.pedidos),'NF e data informadas; situação elegível'),cartao('Valor faturado conhecido',dinheiro(r.valor_faturado),numero(r.sem_final)+' faturados sem valor final'),cartao('Valor inicial comparável',dinheiro(r.inicial),numero(r.comparaveis)+' pedidos com ambos os valores'),cartao('Valor final comparável',dinheiro(r.final),'Mesmo conjunto do valor inicial'),cartao('Desvio do valor',dinheiro(r.inicial==null||r.final==null?null:r.inicial-r.final),razao(r.inicial==null||r.final==null?null:r.inicial-r.final,r.inicial)),cartao('Tíquete médio comparável',dinheiro(r.comparaveis?r.final/r.comparaveis:null)),cartao('Pedidos sem valor final',numero(r.sem_final)),cartao('Entregas',numero(r.entregas),razao(r.entregas,r.pedidos)),cartao('Retiradas',numero(r.retiradas),razao(r.retiradas,r.pedidos)),cartao('Linhas atendidas',numero(i.linhas_atendidas)));
        const op=el('div',null,'dash-kpis');op.append(cartao('Pedidos recebidos',numero(o.recebidos),'Data do pedido'),cartao('Cancelados',numero(o.cancelados),'Data do pedido'),cartao('Sem critério de faturamento',numero(o.sem_criterio_fiscal),'Não cancelados; data do pedido'));
        const pos=el('div',null,'dash-kpis');pos.append(cartao('Devoluções concluídas',numero(pv.devolucoes_concluidas)),cartao('Trocas concluídas',numero(pv.trocas_concluidas)),cartao('Estornos concluídos · valor conhecido',dinheiro(pv.valor_estornos_concluidos),numero(pv.estornos_concluidos)+' protocolos; '+numero(pv.estornos_sem_valor)+' sem valor válido'));
        conteudo.append(k,graficoLinha('Evolução diária do faturamento conhecido',v.diario),el('h3','Pós-venda · data da solicitação'),pos,el('p','Valores de estorno não abatidos do faturamento. Consulte Conciliação.','nota'),el('h3','Operação · data do pedido'),op,grafico('Pedidos por status',v.status.map(x=>[situacao(x.nome),x.quantidade])),graficoModalidade(r),tabela('Resumo de produtos faturados',['Indicador','Resultado'],[['Linhas originalmente pedidas',numero(i.linhas_originais)],['Linhas incluídas',numero(i.incluidos)],['Linhas cortadas',numero(i.cortados)],['Cortes / linhas originais',razao(i.cortados,i.linhas_originais)],['Rupturas (não encontrado)',numero(i.rupturas)],['Valor dos itens incluídos',dinheiro(i.valor_incluido)],['Valor original dos itens cortados',dinheiro(i.valor_cortado)],['Variação líquida KG (inicial − final)',dinheiro(i.variacao_kg)],['Pedidos com previsão no mesmo dia',numero(r.mesmo_dia)+' · '+razao(r.mesmo_dia,r.com_previsao)],['Primeira compra','Não importada'],['Sacolas e volumes','Não importados']]));
      }else if(ativa===1){
        conteudo.append(el('p','Cobertura: bairro '+numero(v.cobertura.bairro)+' de '+numero(r.pedidos)+' pedidos; cliente identificado '+numero(v.cobertura.cliente)+'. Rankings de pedidos faturados por valor conhecido; CPF não é enviado.','nota'),grafico('Top bairros · valor',v.bairros.slice(0,10).map(x=>[x.nome,x.valor]),dinheiro),ranking('Top 20 bairros',v.bairros),ranking('Top 20 clientes identificados',v.clientes),grafico('Formas de pagamento',v.pagamentos.map(x=>[situacao(x.nome),x.quantidade])),grafico('Status do pagamento',v.status_pagamento.map(x=>[situacao(x.nome),x.quantidade])),el('p','Primeiras compras, canais e bandeiras: aguardando importação validada.','nota'));
      }else if(ativa===2){
        const prod=(titulo,rows,q,val,extra)=>tabela(titulo,['SKU','Produto','Unidade','Quantidade','Valor',extra?'Rupturas':'Linhas'],rows.map(x=>[x.sku,x.descricao,x.unidade,numero(x[q]),dinheiro(x[val]),numero(extra?x.rupturas:x.cortes)]));
        conteudo.append(grafico('Top produtos por valor conhecido',v.vendidos.slice(0,10).map(x=>[x.descricao,x.valor]),dinheiro),tabela('Top 20 vendidos',['SKU','Produto','Unidade','Quantidade','Valor'],v.vendidos.map(x=>[x.sku,x.descricao,x.unidade,numero(x.quantidade),dinheiro(x.valor)])),prod('Top 20 cortes por valor original',v.cortes,'qtd_cortada','valor_cortado',true),tabela('Top 20 inclusões',['SKU','Produto','Unidade','Quantidade','Valor','Linhas'],v.inclusoes.map(x=>[x.sku,x.descricao,x.unidade,numero(x.qtd_incluida),dinheiro(x.valor_incluido),numero(x.inclusoes)])),tabela('Top 20 variações KG por diferença absoluta em R$',['SKU','Produto','Peso inicial (KG)','Peso final (KG)','Diferença (KG)','Valor inicial','Valor final','Diferença (R$)','Variação %'],v.peso.map(x=>[x.sku,x.descricao,numero(x.peso_inicial),numero(x.peso_final),numero(x.variacao_qtd),dinheiro(x.peso_valor_inicial),dinheiro(x.peso_valor_final),dinheiro(x.variacao_valor),razao(x.variacao_valor,x.peso_valor_inicial)])),el('p','Cortes incluem todos os motivos; ruptura = não encontrado. Variações excluem cortes e inclusões; peso e valor usam pares completos, diferença = inicial menos final.','nota'));
      }else if(ativa===3){
        conteudo.append(el('h3','Produtividade por separador comercial'),el('p','Indisponível: o identificador comercial do separador ainda não é persistido na importação. As designações do coletor não substituem a separação comercial final.','dash-aviso'));
      }else if(ativa===4){
        const k=el('div',null,'dash-kpis');
        k.append(cartao('Taxas de entrega conhecidas',dinheiro(r.taxa_entrega),numero(r.sem_taxa)+' pedidos sem taxa informada no total'),cartao('Taxas de retirada conhecidas',dinheiro(r.taxa_retirada)),cartao('Valor de entregas conhecido',dinheiro(r.valor_entrega)),cartao('Valor de retiradas conhecido',dinheiro(r.valor_retirada)));
        conteudo.append(k,grafico('Top rotas · valor conhecido',v.rotas.slice(0,10).map(x=>[x.nome,x.valor]),dinheiro),ranking('Top rotas',v.rotas),el('p','Concluídos = modalidade ENTREGA e status ENTREGUE. Lançamentos de motoristas, sem ajudantes; diferença = lançados − concluídos. Comparação aproximada por data prevista, não por pedido.','nota'),tabela('Conferência de entregas',['Loja','Data','Previstos','Concluídos','Lançados','Diferença'],v.entregas.map(e=>[e.loja,data(e.data),numero(e.previstos),numero(e.concluidos),numero(e.lancados),numero(e.diferenca)])));
      }else{
        const k=el('div',null,'dash-kpis');k.append(cartao('Conciliados',numero(c.corretos)),cartao('Divergentes',numero(c.divergentes)),cartao('Pendentes de informação',numero(c.pendentes)));
        const pos=el('div',null,'dash-kpis');pos.append(cartao('Devoluções concluídas',numero(pv.devolucoes_concluidas),'Protocolos DEV'),cartao('Trocas concluídas',numero(pv.trocas_concluidas),'Protocolos TRC'),cartao('Estornos concluídos',dinheiro(pv.valor_estornos_concluidos),numero(pv.estornos_concluidos)+' protocolos · '+numero(pv.estornos_sem_valor)+' sem valor válido'),cartao('Aguardando financeiro',dinheiro(pv.valor_estornos_pendentes),numero(pv.estornos_pendentes_sem_valor)+' sem valor válido'),cartao('Estornos vinculados a DEV',numero(pv.estornos_vinculados),'Não somar DEV e EST como perda dupla'));
        conteudo.append(k,grafico('Conciliação',[['Conciliados',c.corretos],['Divergentes',c.divergentes],['Pendentes',c.pendentes]]),tabela('Até 100 divergências e pendências',['Loja','Pedido','Informado','Calculado','Diferença'],v.divergencias.map(x=>[x.loja,x.pedido,dinheiro(x.informado),dinheiro(x.calculado),dinheiro(x.diferenca)])),el('h3','Pós-venda · data da solicitação'),pos,grafico('Motivos das devoluções',v.motivos_posvenda.filter(x=>x.tipo==='DEV').map(x=>[situacao(x.motivo),x.quantidade])),tabela('Trocas, devoluções e estornos',['Tipo','Status','Quantidade','Estorno conhecido','Valor devolvido informado em EST','EST sem valor válido','Pedido localizado','DEV vinculada'],v.solicitacoes.map(x=>[String(x.tipo??'').replace(/_/g,' '),situacao(x.status),numero(x.quantidade),dinheiro(x.valor_estorno),dinheiro(x.valor_devolvido_registrado),numero(x.sem_valor),numero(x.pedidos_localizados),numero(x.dev_vinculadas)])),tabela('Motivos por tipo',['Tipo','Motivo','Quantidade'],v.motivos_posvenda.map(x=>[x.tipo,situacao(x.motivo),numero(x.quantidade)])),el('p','Conciliação: produtos + taxa − desconto total de produtos − cashback. Pós-venda por data da solicitação e status atual, não por data de pagamento. Valor devolvido e estorno são campos distintos do mesmo EST, não somar. Não deduzimos automaticamente os estornos do faturamento: falta validar se já foram refletidos na origem e a data financeira efetiva.','nota'));
      }
    }
    async function carregar(){
      if(!podeAcessar()||ocupado())return;
      if((inicio.value&&!fim.value)||(!inicio.value&&fim.value)||inicio.value>fim.value){status.textContent='Informe um período válido.';return;}
      if(inicio.value&&((Date.parse(fim.value)-Date.parse(inicio.value))/86400000>92)){status.textContent='Selecione até 93 dias.';return;}
      const s=++sequencia,g=geracao;v=null;conteudo.replaceChildren();status.textContent='Consultando dados…';consultarBtn.disabled=true;
      try{
        const d=await consultar({p_inicio:inicio.value||null,p_fim:fim.value||null,p_loja:loja.value||null});
        if(g!==geracao||s!==sequencia||!podeAcessar())return;
        if(!d||!d.resumo||!d.itens||!d.conciliacao||!d.operacional||!d.posvenda||!Array.isArray(d.status))throw Error('Resposta incompleta');
        v=d;inicio.value=d.inicio;fim.value=d.fim;
        status.textContent='Base de pedidos: '+data(d.base_inicio)+' a '+data(d.base_fim)+' · Última atualização dos pedidos: '+(d.ultima_importacao?new Date(d.ultima_importacao).toLocaleString('pt-BR'):'não informada')+'.';
        render();
      }catch(e){if(g===geracao&&s===sequencia){v=null;conteudo.replaceChildren();status.textContent='Consulta indisponível. Confira sua sessão, o período e tente novamente.';}}
      finally{if(g===geracao&&s===sequencia)consultarBtn.disabled=false;}
    }
    form.addEventListener('submit',e=>{e.preventDefault();carregar();});
    limpar.addEventListener('click',()=>{loja.value='';inicio.value='';fim.value='';carregar();});
    root.replaceChildren(h,aviso,form,status,tabs,conteudo);render();carregar();
  }
  function abrir(){if(podeAcessar()&&root){geracao++;desenhar();}}
  function fechar(){geracao++;root?.replaceChildren();}
  return {abrir,fechar};
}
