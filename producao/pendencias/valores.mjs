// Valores por item em centavos; quantidades comerciais em milésimos.
export function totalCentavos(item) {
  return Math.round(Math.round(Number(item.qtd)*1000)*Math.round(Number(item.preco)*100)/1000);
}

export function totaisPendencias(itens, escolhas = null) {
  let original=0, substituicoes=0;
  for (const item of itens) {
    original+=totalCentavos(item);
    if (item.sugestao && (escolhas === null || escolhas.get(String(item.id)) === 'aceitar')) {
      substituicoes+=totalCentavos(item.sugestao);
    }
  }
  return {original, substituicoes, diferenca:substituicoes-original};
}
