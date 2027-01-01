// Valores por item em centavos; quantidades comerciais em milésimos.
export function totalCentavos(item) {
  return Math.round(Math.round(Number(item.qtd)*1000)*Math.round(Number(item.preco)*100)/1000);
}

export function alternativasDe(i){return Array.isArray(i.sugestoes)?i.sugestoes:i.sugestao?[i.sugestao]:[];}
export function escolhaDe(i,e){if(e==='aceitar')return i.sugestao||alternativasDe(i)[0]||null;if(typeof e==='string'&&e.startsWith('alternativa:'))return alternativasDe(i).find(a=>a.sku===e.slice(12))||null;return null;}
export function totaisPendencias(itens, escolhas = null) {
  let original=0, substituicoes=0, outros=0;
  for (const item of itens) {
    original+=totalCentavos(item);
    const e=escolhas?.get(String(item.id)),a=escolhas===null?alternativasDe(item)[0]:escolhaDe(item,e);if(a)substituicoes+=totalCentavos(a);if(String(e||'').startsWith('outro:'))outros++;
  }
  return {original, substituicoes, diferenca:substituicoes-original,...(outros?{outros}:{})};
}
