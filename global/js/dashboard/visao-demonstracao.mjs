import {resumirPedidos} from './indicadores.mjs';
function montarVisao(dados, filtros, resumirPedidos) {
  const dentro = (loja, data) => (!filtros.loja || filtros.loja === loja) && data >= filtros.inicio && data <= filtros.fim;
  const pedidos = dados.pedidos.filter(p=>dentro(p.loja_id,p.data_pedido));
  const ids = new Set(pedidos.map(p=>p.id));
  const itens = dados.itens.filter(i=>ids.has(i.pedido_pk));
  const resumo = resumirPedidos(pedidos,itens);
  const validos = new Set(pedidos.filter(p=>p.status_origem!=='CANCELADO').map(p=>p.id));
  const produtos = new Map();
  for (const i of itens) {
    if (!validos.has(i.pedido_pk)) continue;
    const chave = JSON.stringify([i.sku,i.unidade]);
    const p = produtos.get(chave) || {sku:i.sku,descricao:i.descricao,unidade:i.unidade,quantidade:0,cortes:0};
    p.quantidade += i.qtd_origem;
    p.cortes += i.item_cortado ? 1 : 0;
    produtos.set(chave,p);
  }
  const grupos = new Map();
  const linha = (loja,data) => {
    const chave = JSON.stringify([loja,data]);
    if (!grupos.has(chave)) grupos.set(chave,{loja,data,previstos:0,concluidos:0,lancados:0});
    return grupos.get(chave);
  };
  for (const p of dados.pedidos) {
    if (!dentro(p.loja_id,p.data_prevista) || p.modalidade!=='ENTREGA' || p.status_origem==='CANCELADO') continue;
    const g=linha(p.loja_id,p.data_prevista);
    g.previstos++;
    if(p.status_origem==='ENTREGUE')g.concluidos++;
  }
  for (const e of dados.entregas) {
    if(dentro(e.loja,e.data)&&e.funcao==='MOTORISTA')linha(e.loja,e.data).lancados+=e.quantidade;
  }
  const entregas = [...grupos.values()].map(g=>({...g,diferenca:g.lancados-g.concluidos})).sort((a,b)=>a.data.localeCompare(b.data)||a.loja.localeCompare(b.loja));
  return {resumo,produtos:[...produtos.values()].sort((a,b)=>a.unidade.localeCompare(b.unidade)||b.quantidade-a.quantidade),entregas,solicitacoes:dados.solicitacoes.filter(s=>dentro(s.loja,s.data))};
}
export function montarVisaoDemonstracao(dados,filtros){return montarVisao(dados,filtros,resumirPedidos);}
