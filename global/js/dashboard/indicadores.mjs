// Dashboard — núcleo de cálculo puro (sem acesso ao banco ou DOM).
// Valores monetários em centavos; entradas usam NUMERIC canônico do banco.
// Conciliação conforme amostra: produtos + taxa - desconto total de produtos - cashback.
// Não descontar frete/promoção/cupom novamente sem validar a semântica da origem.

function centavos(valor) {
  if (valor === null || valor === undefined || valor === "") return null;
  const texto = String(valor).trim();
  if (!/^-?\d+(?:\.\d{1,2})?$/.test(texto)) return null;
  const negativo = texto.startsWith("-");
  const [inteiro, decimal = ""] = texto.replace(/^-/, "").split(".");
  const resultado = Number(inteiro) * 100 + Number(decimal.padEnd(2, "0"));
  return Number.isSafeInteger(resultado) ? (negativo ? -resultado : resultado) : null;
}

function normalizar(texto) {
  return String(texto ?? "").trim().normalize("NFD").replace(/[\u0300-\u036f]/g, "").toUpperCase();
}

function conciliarPedido(pedido, itens) {
  const valores = [pedido.valor_origem, pedido.taxa_origem, pedido.desconto_total_produtos, pedido.cashback].map(centavos);
  const valoresItens = itens.map(item => centavos(item.valor_origem));
  const [informado, taxa, desconto, cashback] = valores;
  const base = { loja: pedido.loja_id, pedido: pedido.pedido_id, informado };
  if (!itens.length) return { ...base, status: "SEM_ITENS" };
  if ([...valores, ...valoresItens].some(v => v === null)) return { ...base, status: "DADO_INVALIDO" };
  const produtos = valoresItens.reduce((s, v) => s + v, 0);
  const calculado = produtos + taxa - desconto - cashback;
  const diferenca = informado - calculado;
  if (![produtos, calculado, diferenca].every(Number.isSafeInteger)) return { ...base, status: "DADO_INVALIDO" };
  return { ...base, produtos, taxa, desconto, cashback, calculado, diferenca, status: diferenca === 0 ? "CORRETO" : "DIVERGENCIA" };
}

function resumirPedidos(pedidos, itens) {
  const grupos = new Map();
  const itensVistos = new Set();
  const pedidosVistos = new Set();
  const chavesVistas = new Set();
  for (const item of itens) {
    if (item.id == null || item.pedido_pk == null || itensVistos.has(String(item.id))) throw new Error("Item sem identificador ou duplicado");
    itensVistos.add(String(item.id));
    const chave = String(item.pedido_pk);
    if (!grupos.has(chave)) grupos.set(chave, []);
    grupos.get(chave).push(item);
  }
  const resultado = { pedidos: 0, cancelados: 0, entregas: 0, retiradas: 0, modalidadeDesconhecida: 0, valorInicialCentavos: 0, valorFinalCentavos: 0, valoresInvalidos: 0, porStatus: Object.create(null), conciliacao: [], itensOrfaos: 0 };
  for (const pedido of pedidos) {
    const pk = String(pedido.id ?? "");
    const chave = JSON.stringify([String(pedido.loja_id ?? ""), String(pedido.pedido_id ?? "")]);
    if (!pk || pedido.loja_id == null || pedido.pedido_id == null || pedidosVistos.has(pk) || chavesVistas.has(chave)) throw new Error("Pedido sem identificador ou duplicado");
    pedidosVistos.add(pk); chavesVistas.add(chave);
    const status = normalizar(pedido.status_origem) || "NAO INFORMADO";
    resultado.porStatus[status] = (resultado.porStatus[status] ?? 0) + 1;
    if (status === "CANCELADO") { resultado.cancelados++; continue; }
    resultado.pedidos++;
    const modalidade = normalizar(pedido.modalidade);
    if (modalidade === "ENTREGA") resultado.entregas++;
    else if (modalidade === "RETIRADA") resultado.retiradas++;
    else resultado.modalidadeDesconhecida++;
    const inicial = centavos(pedido.valor_original), final = centavos(pedido.valor_origem);
    if (inicial === null || final === null) resultado.valoresInvalidos++;
    else { resultado.valorInicialCentavos += inicial; resultado.valorFinalCentavos += final; }
    resultado.conciliacao.push(conciliarPedido(pedido, grupos.get(pk) ?? []));
  }
  for (const [pk, linhas] of grupos) if (!pedidosVistos.has(pk)) resultado.itensOrfaos += linhas.length;
  if (resultado.valoresInvalidos || !Number.isSafeInteger(resultado.valorInicialCentavos) || !Number.isSafeInteger(resultado.valorFinalCentavos)) {
    resultado.valorInicialCentavos = null; resultado.valorFinalCentavos = null;
  }
  resultado.tiqueteMedioCentavos = resultado.pedidos && resultado.valorFinalCentavos !== null ? Math.round(resultado.valorFinalCentavos / resultado.pedidos) : null;
  return resultado;
}

export { centavos, conciliarPedido, resumirPedidos };
