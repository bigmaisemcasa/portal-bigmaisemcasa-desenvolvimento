'use strict';
// Consulta por demanda; o servidor decide quais pedidos e lojas podem ser acessados.
// Valor indicativo: soma de dois conjuntos disjuntos de linhas; não confirma atribuição a cestas.
function portalValorPotencialCestas(r){
  if(!r)return null;
  if(Number(r.pedidos)===0)return 0;
  const direto=r.valor_comp_faturado;
  const inclusoes=Number(r.com_remocao)===0?0:r.valor_inclusoes_candidatas;
  if(direto==null||inclusoes==null||!Number.isFinite(Number(direto))||!Number.isFinite(Number(inclusoes)))return null;
  return Math.round((Number(direto)+Number(inclusoes))*100)/100;
}
function portalDashboardComposicoes({host,consultar,filtros,podeAcessar,el,tabela,cartao,numero,dinheiro,data,percentual}){
  const area=el('section');host.append(area);
  const valido=()=>area.isConnected&&podeAcessar();
  const aviso=el('p','Consultando composições…','nota');aviso.setAttribute('role','status');area.append(aviso);
  const resumo=el('div'),lista=el('div'),detalhe=el('div');area.append(resumo,lista,detalhe);
  const rotulos={SEM_REMOCAO_INTEGRAL:'Sem remoção integral',SEM_INCLUSOES:'Removido sem inclusões',VALORES_INCOMPLETOS:'Valores incompletos',MULTIPLAS_COMPOSICOES:'Múltiplas composições',VALORES_COMPATIVEIS:'Com inclusões',DIFERENCA_DE_VALOR:'Com inclusões'};
  let geracaoLista=0,geracaoDetalhe=0,offset=0;
  function renderResumo(d){
    const r=d.resumo,k=el('div',null,'dash-kpis');
    k.append(
      cartao('Cestas · faturado no SKU',dinheiro(r.valor_comp_faturado),'Venda direta confirmada no próprio SKU'),
      cartao('Produtos incluídos em pedidos com cesta removida',dinheiro(r.valor_inclusoes_candidatas),'Valor faturado dos SKUs incluídos; pode conter avulsos'),
      cartao('Total potencial das cestas',dinheiro(portalValorPotencialCestas(r)),'Venda direta + inclusões candidatas; não confirmado'),
      cartao('Faturamento total dos pedidos com cestas',dinheiro(r.valor_total_pedidos),numero(r.pedidos_sem_valor)+' pedidos sem valor informado'),
      cartao('Valor original das cestas removidas',dinheiro(r.valor_removido),'Referência antes do desmembramento'),
      cartao('Pedidos com cesta',numero(r.pedidos)),
      cartao('Cestas removidas (unidades)',numero(r.unidades_removidas)),
      cartao('Pedidos com possível desmembramento',numero(r.com_indicio)),
      cartao('Pedidos com cesta removida sem inclusões',numero(r.sem_inclusoes))
    );
    resumo.replaceChildren(k,
      el('p','Faturamento exclusivo das cestas desmembradas: não confirmado. O total potencial soma o faturamento direto no SKU das cestas e o valor de todos os produtos incluídos em pedidos com cesta removida. Pode incluir avulsos; não somar ao faturamento total dos pedidos. Para confirmar por modelo, é necessário identificar e atribuir os componentes efetivamente faturados.','dash-aviso'),
      tabela('Cestas por modelo · vendas diretas e remoções',['SKU','Modelo','Pedidos','Unidades pedidas originalmente','Unidades faturadas no SKU (inclui inclusões)','Unidades removidas','% das unidades originais removidas','Valor original','Faturamento direto no SKU'],d.modelos.map(x=>[x.sku,x.descricao,numero(x.pedidos),numero(x.unidades_originais),numero(x.unidades_faturadas),numero(x.unidades_removidas),percentual(x.unidades_removidas,x.unidades_originais),dinheiro(x.valor_original),dinheiro(x.valor_faturado_sku)])),
      el('p','Unidades faturadas no SKU podem incluir cestas acrescentadas posteriormente; por isso, todas as unidades originalmente pedidas podem ter sido removidas mesmo existindo venda direta. O percentual compara somente as unidades removidas com as originalmente pedidas. Faturamento direto igual a zero não significa que não houve venda da cesta desmembrada.','nota')
    );
  }
  function receitasPorModelo(d){
    const sec=el('section',null,'dash-bloco dash-receitas');sec.append(el('h3','Composições genéricas por modelo'),el('p','Receita atual de referência. Quantidade total = quantidade por cesta × quantidade original (ou final, se incluída). Não confirma os SKUs efetivamente utilizados.','nota'));
    const modelos=new Map();
    for(const i of d.itens.filter(x=>x.composto)){
      const m=modelos.get(i.sku)||{sku:i.sku,descricao:i.descricao,qtd:0,ausente:false};
      const q=i.incluido?i.qtd_origem:i.qtd_original;
      if(q==null)m.ausente=true;else m.qtd+=Number(q);
      modelos.set(i.sku,m);
    }
    for(const m of modelos.values()){
      const refs=d.referencias.filter(x=>x.sku===m.sku),q=m.ausente?null:m.qtd;
      const box=el('div',null,'dash-receita-modelo');box.append(el('h4',m.sku+' · '+m.descricao),el('p',numero(q)+' cesta(s) de referência','nota'));
      if(!refs.length){box.append(el('p','Receita não localizada.','dash-aviso'));sec.append(box);continue;}
      box.append(tabela('Receita cadastrada · versão '+numero(refs[0].versao),['Componente genérico','Qtd. por cesta','Qtd. no pedido','Peso individual (KG)'],refs.map(x=>[x.descricao_generica,numero(x.quantidade),numero(q==null||x.quantidade==null?null:q*Number(x.quantidade)),numero(x.peso_individual_kg)])));sec.append(box);
    }
    return sec;
  }
  async function abrirPedido(p){
    if(!valido()||!p)return;
    const seq=++geracaoDetalhe;
    detalhe.replaceChildren(el('p','Consultando pedido '+p.pedido+'…','nota'));
    try{
      const d=await consultar({...filtros,p_loja:p.loja_id,p_pedido:p.pedido,p_offset:0});
      if(!valido()||seq!==geracaoDetalhe)return;
      if(d.total!==1||!Array.isArray(d.itens)||!Array.isArray(d.referencias))throw Error('Pedido indisponível');
      const x=d.pedidos?.[0],k=el('div',null,'dash-kpis');
      if(!x||x.pedido!==p.pedido||x.loja_id!==p.loja_id)throw Error('Pedido divergente');
      k.append(cartao('Valor faturado do pedido',dinheiro(x.valor_pedido)),cartao('Faturamento direto da composição',dinheiro(x.valor_comp_faturado)),cartao('Valor original de referência',dinheiro(x.valor_removido)),cartao('Valor dos produtos adicionados',dinheiro(x.valor_adicionado),'Valor faturado dos SKUs adicionados; pode incluir itens avulsos'),cartao('Diferença entre inclusões e referência',dinheiro(x.diferenca_indicativa),percentual(x.diferenca_indicativa,x.valor_removido)+' · Variação esperada, não é erro por si só'));
      const cab=['SKU','Produto','Unidade','Qtd. original','Qtd. final','Valor original','Valor final','Situação'];
      const linha=i=>[i.sku,i.descricao,i.unidade,numero(i.qtd_original),numero(i.qtd_origem),dinheiro(i.valor_original),dinheiro(i.valor_origem),i.cortado?'Removido':i.incluido?'Adicionado':'Original'];
      const fechar=el('button','Fechar pedido','sec');fechar.type='button';fechar.onclick=()=>{geracaoDetalhe++;detalhe.replaceChildren();};
      detalhe.replaceChildren(el('h3','Pedido '+x.pedido+' · '+x.loja),fechar,k,el('p',rotulos[x.situacao]||'A conferir','nota'),tabela('Composições do pedido',cab,d.itens.filter(i=>i.composto).map(linha)),receitasPorModelo(d),tabela('Produtos adicionados candidatos',cab,d.itens.filter(i=>i.candidato).map(linha)),tabela('Demais produtos do pedido',cab,d.itens.filter(i=>!i.composto&&!i.candidato).map(linha)),el('p','A receita e o preço genérico são referências. O faturamento respeita os SKUs efetivamente faturados. Variações de preço são esperadas e não indicam ruptura. Inclusões avulsas e várias cestas ainda exigem atribuição para identificar o valor de cada composição.','nota'));
      detalhe.scrollIntoView({block:'start'});
    }catch(e){if(valido()&&seq===geracaoDetalhe)detalhe.replaceChildren(el('p','Não foi possível consultar o pedido. Selecione novamente.','nota'));}
  }
  async function carregar(n){
    const seq=++geracaoLista;geracaoDetalhe++;detalhe.replaceChildren();lista.replaceChildren();aviso.textContent='Consultando composições…';
    try{
      const d=await consultar({...filtros,p_pedido:null,p_offset:n});
      if(!valido()||seq!==geracaoLista)return;
      if(!d?.resumo||!Array.isArray(d.pedidos)||!Array.isArray(d.modelos))throw Error('Resposta incompleta');
      offset=n;renderResumo(d);
      aviso.textContent=numero(d.total)+' pedidos com composição no período. Remoções aparecem primeiro.';
      const seletor=el('select');seletor.setAttribute('aria-label','Selecionar pedido para conferir');
      seletor.append(new Option('Selecione o pedido para detalhar',''));
      d.pedidos.forEach((p,i)=>seletor.append(new Option(p.pedido+' · '+p.loja,String(i))));
      const abrir=el('button','Conferir pedido');abrir.type='button';abrir.disabled=true;
      function selecionar(indice,consultarAgora){
        if(!valido())return;
        const p=d.pedidos[indice];if(!p)return;
        seletor.value=String(indice);abrir.disabled=false;
        if(consultarAgora)abrirPedido(p);
      }
      seletor.onchange=()=>{
        geracaoDetalhe++;
        detalhe.replaceChildren();
        abrir.disabled=seletor.value==='';
      };
      abrir.onclick=()=>{if(seletor.value!=='')selecionar(Number(seletor.value),true);};
      const linhas=d.pedidos.map(x=>[x.loja,x.pedido,data(x.data),numero(x.unidades_removidas),numero(x.linhas_adicionadas),dinheiro(x.valor_comp_faturado),dinheiro(x.valor_pedido),dinheiro(x.valor_removido),dinheiro(x.valor_adicionado),dinheiro(x.diferenca_indicativa),percentual(x.diferenca_indicativa,x.valor_removido),rotulos[x.situacao]||'A conferir']);
      const indices=new Map(linhas.map((linha,i)=>[linha,i]));
      const sec=tabela('Pedidos com composições',['Loja','Pedido','Data NF','Unidades removidas','Inclusões candidatas (linhas)','Faturado diretamente na cesta','Faturado no pedido','Valor removido','Valor dos produtos incluídos','Variação (R$)','Variação (%)','Situação'],linhas,linha=>{
        const indice=indices.get(linha),p=d.pedidos[indice];
        const b=el('button','Conferir','sec');b.type='button';
        b.setAttribute('aria-label','Conferir pedido '+p.pedido+' · '+p.loja);
        b.onclick=()=>selecionar(indice,true);
        return b;
      });
      const anterior=el('button','Anterior','sec'),proxima=el('button','Próxima','sec');anterior.type=proxima.type='button';anterior.disabled=offset===0;proxima.disabled=offset+10>=d.total;anterior.onclick=()=>carregar(Math.max(0,offset-10));proxima.onclick=()=>carregar(offset+10);
      const controles=el('div',null,'dash-filtros');controles.append(seletor,abrir,anterior,proxima,el('span',d.total?numero(offset+1)+'–'+numero(Math.min(offset+10,d.total))+' de '+numero(d.total):'0 pedidos','nota'));lista.replaceChildren(controles,sec);
    }catch(e){if(valido()&&seq===geracaoLista){resumo.replaceChildren();aviso.textContent='Consulta de composições indisponível.';const b=el('button','Tentar novamente','sec');b.type='button';b.onclick=()=>carregar(n);lista.append(b);}}
  }
  carregar(0);
}
