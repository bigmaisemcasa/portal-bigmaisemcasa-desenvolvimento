import test from "node:test";
import assert from "node:assert/strict";
import { centavos, conciliarPedido, resumirPedidos } from "../global/js/dashboard/indicadores.mjs";

test("concilia desconto sem duplicar", () => assert.equal((()=>conciliarPedido({valor_origem:"165.47",taxa_origem:"13.90",desconto_total_produtos:"0",cashback:"0"},[{valor_origem:"151.57"}]).status==="CORRETO")(), true));
test("concilia desconto agregado", () => assert.equal((()=>conciliarPedido({valor_origem:"95.02",taxa_origem:"13",desconto_total_produtos:"17.98",cashback:"0",desconto_promocao:"17.98"},[{valor_origem:"100"}]).diferenca===0)(), true));
test("sinaliza centavo", () => assert.equal((()=>conciliarPedido({valor_origem:"100.01",taxa_origem:"0",desconto_total_produtos:"0",cashback:"0"},[{valor_origem:"100"}]).diferenca===1)(), true));
test("sem itens", () => assert.equal((()=>conciliarPedido({},[]).status==="SEM_ITENS")(), true));
test("não mascara ausência", () => assert.equal((()=>conciliarPedido({valor_origem:"100",taxa_origem:null,desconto_total_produtos:"0",cashback:"0"},[{valor_origem:"100"}]).status==="DADO_INVALIDO")(), true));
test("rejeita datas e formatos ambíguos", () => assert.equal((()=>centavos("########")===null && centavos("1,23")===null && centavos("1.234")===null)(), true));
test("separa cancelamento e modalidade", () => assert.equal((()=>{const p={id:1,loja_id:"9",pedido_id:"1",status_origem:"ENTREGUE",modalidade:"ENTREGA",valor_original:"100",valor_origem:"90",taxa_origem:"0",desconto_total_produtos:"0",cashback:"0"};const r=resumirPedidos([p,{...p,id:2,pedido_id:"2",status_origem:"CANCELADO"}],[{id:1,pedido_pk:1,valor_origem:"90"}]);return r.pedidos===1&&r.cancelados===1&&r.entregas===1&&r.valorFinalCentavos===9000&&r.conciliacao[0].diferenca===0;})(), true));
test("rejeita cabeçalho duplicado", () => assert.equal((()=>{const p={id:1,loja_id:"9",pedido_id:"1"};try{resumirPedidos([p,p],[]);return false;}catch{return true;}})(), true));
test("detecta item órfão", () => assert.equal((()=>resumirPedidos([],[{id:1,pedido_pk:7,valor_origem:"1"}]).itensOrfaos===1)(), true));
