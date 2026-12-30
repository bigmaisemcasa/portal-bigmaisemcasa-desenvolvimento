# Importação de pedidos — desempenho e segurança (30/12/2026)

## Base e diagnóstico
Portal oficial na referência 0af7a0dbdc80285f277de0e68001457d983fd326. Banco consultado somente para leitura. Em 30/12 às 05:13 (Brasília), as estatísticas acumuladas da RPC `bigmais_exp_atualizar_base_pedidos_v1` registravam 54 chamadas, 582.371,1 ms totais, 10.784,65 ms de média e 48.869,69 ms de máximo. São tempos de execução PostgreSQL, não tempos de importação completos.

O navegador confere os CSVs, valida contexto antes/depois da normalização e compara os hashes SHA-256 e resumo com a prévia do servidor. O servidor repete a validação dos bytes, autenticação, prova de prévia, escopo e revisão na confirmação. **Essas etapas não são dispensáveis.** O histórico é consultado sob demanda.

## Primeira alteração — frontend DEV
`producao/previa-ui.mjs` guarda em memória os dois objetos File selecionados, seus bytes, texto UTF-8 e hashes; leituras independentes são iniciadas juntas. Ao repetir Conferir localmente / Validar no servidor com a mesma seleção, reaproveita somente essa leitura. Não reaproveita autorização, normalização, resumo ou prova de importação. Cada validação reconfirma o contexto, limites e escopo; o servidor mantém a validação independente. O limite combinado de 10 MiB permanece. Trocar ou limpar arquivos, concluir a gravação ou sair da tela descarta a referência; falha de leitura permite nova tentativa. Nenhum CSV persistido em IndexedDB/localStorage. Não há alteração de layout, comandos ou procedimento descrito no manual operacional.

Em um fluxo de conferência local seguido de validação remota do mesmo par, a leitura e o SHA-256 locais caem de quatro operações de cada tipo para duas; isto não reduz chamadas de segurança nem representa redução de 50% na duração integral. `tests/importacao-leitura-arquivos.test.mjs` testa seleção por identidade, invalidação, falha, concorrência e contrato de integração. `global/js/portal-supabase.js` e `index.html` versionam o carregamento.

## Próxima candidata — catálogo por SKU
A função interna `bigmais_exp.importar_pedidos_lote_v1` consulta `count(*),min(id),min(departamento)` em produtos para cada linha, inclusive repetição do mesmo SKU em pedidos diferentes. No lote concluído 56, de 29/12, a fotografia dos pedidos atualmente vinculados indica 1.085 pedidos, 20.325 linhas e 3.674 SKUs distintos. Um mapa por SKU poderia reduzir de 20.325 para 3.674 resoluções (82%); os valores são aproximação do lote, não contagem instrumentada do payload original. Linhas históricas cortadas podem estar incluídas. O índice de SKU, cardinalidade e consistência do catálogo durante a transação precisam ser confirmados. Preservar a validação de SKU ambíguo, produtos não cadastrados, cadastro de separadores, cancelamentos, alterações reais, revisão do lote, atualização de ultima_importacao_id inclusive para pedidos inalterados e trilha de auditoria. Não substituir a checagem do servidor por cache de navegador.

A função pública já identifica reenvio por hash e loja; o importador interno já diferencia cabeçalhos, detalhes e itens inalterados antes de gravar. Não remover o vínculo com a última importação, pois é usado na identificação do lote e nas consultas posteriores. Não alterar bloqueios concorrentes nem a lógica de designações sem testes específicos.

## Validação e reversão
Testar CSVs iguais/diferentes, arquivo inválido, troca de arquivo, prévia local e remota, reenvio reconhecido, erro de revisão e importação nova no DEV. Comparar tempos de leitura/parse/servidor separadamente. Para reverter o frontend, restaurar previa-ui.mjs, o import dinâmico e a versão do orquestrador em index.html. Nesta etapa nenhuma RPC ou registro do banco foi modificado; não houve publicação oficial.
