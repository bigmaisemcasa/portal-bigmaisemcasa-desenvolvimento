// Dados INVENTADOS para a prévia. Nenhum pedido, produto ou colaborador real.
const lojas = ['Loja fictícia A', 'Loja fictícia B'];
const pedidos = [
  [1,0,'2026-12-27','ENTREGUE','ENTREGA','160.00','150.00','10.00','0.00','0.00'],
  [2,0,'2026-12-27','ENTREGUE','RETIRADA','100.00','100.00','0.00','0.00','0.00'],
  [3,1,'2026-12-27','CANCELADO','ENTREGA','90.00','90.00','0.00','0.00','0.00'],
  [4,1,'2026-12-28','ENTREGUE','ENTREGA','230.00','211.00','10.00','5.00','0.00'],
  [5,0,'2026-12-28','PRONTO PARA ENTREGA','ENTREGA','130.00','120.00','10.00','0.00','0.00'],
  [6,1,'2026-12-28','ENTREGUE','ENTREGA','75.00','75.00','5.00','0.00','0.00'],
].map(([id,l,data,status_origem,modalidade,valor_original,valor_origem,taxa_origem,desconto_total_produtos,cashback])=>({
  id,loja_id:lojas[l],pedido_id:'DEMO-'+id,data_pedido:data,data_prevista:data,status_origem,modalidade,valor_original,valor_origem,taxa_origem,desconto_total_produtos,cashback
}));
const itens=[
  [1,1,'A','Produto exemplo A','UN',3,2,'100.00',false],
  [2,1,'B','Produto exemplo B','KG',1,1,'40.00',false],
  [3,2,'A','Produto exemplo A','UN',2,2,'100.00',false],
  [4,3,'A','Produto exemplo A','UN',2,2,'90.00',false],
  [5,4,'C','Produto exemplo C','UN',4,4,'206.01',false],
  [6,5,'B','Produto exemplo B','KG',2.5,2.2,'110.00',false],
  [7,5,'C','Produto exemplo C','UN',1,0,'0.00',true],
  [8,6,'B','Produto exemplo B','KG',2,2,'70.00',false],
].map(([id,pedido_pk,sku,descricao,unidade,qtd_original,qtd_origem,valor_origem,item_cortado])=>({id,pedido_pk,sku,descricao,unidade,qtd_original,qtd_origem,valor_origem,item_cortado}));
const entregas=[
  {loja:lojas[0],data:'2026-12-27',quantidade:1,funcao:'MOTORISTA'},
  {loja:lojas[0],data:'2026-12-27',quantidade:1,funcao:'AJUDANTE'},
  {loja:lojas[1],data:'2026-12-28',quantidade:1,funcao:'MOTORISTA'}
];
const solicitacoes=[
  {loja:lojas[0],data:'2026-12-27',tipo:'DEV',status:'CONCLUIDA',protocolo:'DEMO-DEV-1'},
  {loja:lojas[1],data:'2026-12-28',tipo:'TRC',status:'PENDENTE',protocolo:'DEMO-TRC-1'}
];
export {lojas,pedidos,itens,entregas,solicitacoes};
