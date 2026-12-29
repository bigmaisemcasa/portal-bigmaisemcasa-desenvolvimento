# Candidata de homologação — 29/12/2026

## Escopo e referência
Produção (somente leitura): main 87a3c9b4f5a3e376fefb50cdd12c4715e3d623f5. Desenvolvimento: branch develop-v5.0.8, candidata após este documento. Comparação intermediária: 54 caminhos compartilhados com blobs diferentes, 31 exclusivos do ativo, 114 exclusivos do desenvolvimento (incluem testes, docs e SQL). Não fazer cópia integral nem substituir arquivos específicos de ambiente. Versão final deve ser decidida após a homologação; a base dev ainda exibe 7.3.4, a produção 7.3.8 ou posterior conforme leitura da tag publicada. Não alterar a versão apenas para simular publicação.

## Pacote funcional
- Dashboard completo: permissões editáveis, visão geral, Comercial, Produtos, Produtividade, Entregas, Conciliação, Composições, Acompanhamento e grupos; importação compartilhada; resumo WhatsApp por data prevista; volumes UN + KG; relatório Top 10 rupturas por departamento sem composições, PDF e saldo C5 manual.
- Indicadores novos: SEPARADORES (Rotas) por chapa/loja, turnos por data NF e data prevista, comissões dos motoristas/ajudantes (consultar_entregas + Dashboard Entregas), faturamento direto das cestas, inclusões candidatas e valor total dos pedidos, faturamento do SKU nos rankings de corte/inclusão.
- Coletor: preferência CANCELAR/TROCAR/LIGAR, sugestões ocultas em CANCELAR, snapshot preservado; EAN curto com zeros, SKU literal, ambiguidade bloqueada, PLU de balança UN/KG, cache estático atualizado sem excluir IndexedDB. Conferir etiquetas físicas e testes de sincronização reais.
- Não confundir designação auxiliar com separação comercial; não atribuir inclusões avulsas a cestas nem comissões registradas a pagamento.

## Sequência de homologação e publicação (não executada no ativo)
1. Ler novamente GitHub main e funções implantadas do Supabase ativo; comparar arquivos, permissões, contratos SQL/RPC e funções Edge. Backup do banco e identificação dos commits/versões de Edge anteriores. Preservar dados, credenciais, RLS, domínio portalbigmaisemcasa.com.br, QR codes, recuperação de senha, URLs e manifests oficiais, filas offline e snapshots selados. Não usar banco DEV nem migrar registros DEV para produção.
2. Montar candidata em branch isolada a partir do main ativo; portar somente os arquivos e diffs funcionais. Reconciliar divergências das funções de produção (incluindo importador e coletor legado). Conferir as SQLs existentes, não reaplicar migrações históricas indiscriminadamente.
3. Aplicar em ambiente de homologação os contratos de permissões/catálogo Dashboard, equivalências, resumo, composições, acompanhamento, previsão e rupturas; adicionar separadores em pedidos_detalhes e adaptar importação e reenvio sem regredir pedidos; depois publicar o parser Edge compatível. Usar os arquivos supabase/desenvolvimento/dashboard-*.sql, composicao-equivalencias-v1.sql, importador-separadores-20261229.sql e coletor-ean-curto-20261229.sql como referências revisadas. A migração coletor-preferencia-troca-20261229.sql exige conferir âncoras na versão ativa. As rotinas do ambiente de desenvolvimento não devem ser transportadas integralmente, pois podem conter guardas de piloto. Validar permissões em servidor e ausência de dados fora da loja.
4. Validar frontend e cache de cada App; manter ambiente alvo explícito. Testar autenticação, mudança de perfil, recuperação de senha, Apps em domínio oficial e legado, importação nova e reenvio, integridade dos pedidos, estados vazios e dados ausentes. Testar coletor e tablet com aparelhos físicos, UN/KG, EAN 0000000000604 e SKU 604 de outro produto, DV inválido, ambiguidades, sugestão online/offline, preferências, fila pendente, retomada de rede e correções. Nenhuma baixa real de cliente durante homologação.
5. Testar perfil global, perfil por loja, perfis sem acesso e permissões parciais; comparar totais Dashboard com CSVs, valores das comissões com lançamentos, composição direta e candidatos, relatório PDF (páginas, estoque C5 ausente/zero/negativo e loja correta). Importar nova extração com SEPARADORES para recuperar histórico; não inventar atribuições. Conferir desempenho da consulta e da tela Produtos.
6. Executar suíte integral de regressão e verificar GitHub Actions. Revisar PDF geral e manual de cálculos, documentação e notas da versão; validação visual nos navegadores/dispositivos usados. Se houver falha, bloquear publicação. Só promover para produção após autorização explícita e janela de menor movimento.
7. Publicação controlada: SQL retrocompatível primeiro, Edge depois e frontend por último. Validar imediatamente login, importador, coletor e totais; manter plano de reversão de GitHub/Edge e SQL compatível, sem apagar coluna ou registros já gravados e sem limpar dados offline. Se falhar, reverter código/Edge e interromper novas gravações afetadas. Registrar hashes, migrações, aprovador e evidências.

## Evidências e pendências
- 01–28/12 DEV: 1.510 pedidos faturados e R$ 617.607,19; 4.046 rupturas integrais, R$ 74.883,53; comissões R$ 329,00 + R$ 102,60; 29 pedidos com cestas (28 com indícios), R$ 87,88 faturamento direto, R$ 14.559,95 inclusões candidatas, R$ 14.981,35 total dos pedidos.
- Importador: teste transacional de gravação e preservação do separador sem coluna; agregação de responsável único/múltiplos validada com rollback. Histórico ainda sem separadores até reimportação. Edge DEV versão 32, JWT preservado. Turnos, comissões e composição validados no banco.
- EAN: testes locais e SQL DEV; validação física de etiqueta, conferência de sugestões RPC e fila real ainda obrigatórias. Catálogo offline é parcial.
- C5: não há integração automática ou estoque histórico; preencher saldo por SKU/loja/data. PDF de rupturas gerado localmente, revisão visual real ainda obrigatória.
- Não se declara candidata apta a produção sem homologação integral. Produção não alterada neste ciclo.


Manual PDF atualizado para 33 páginas: indicadores (32) e complemento do coletor (33). Estrutura, sumário e paginação conferidos; revisão visual integral na homologação.

## Preparação isolada (29/12)
- Branch homologacao/20261229 a partir de 12c64230 (CI anterior aprovada, run 52508723382). Sem deploy automático: workflow novo só testa, sem permissões Pages.
- Paridade de Produtos: base v7.3.8 preserva pendentes, autorização por ação, filtros com cache e impressão oficial; Equivalências integradas. RPCs de pendências existem em ambos os bancos; não reaplicar migração histórica. PDF geral deverá incorporar pendências e permissões com a revisão visual.
- Catálogo Dashboard e concessão devem ser separados: o cliente ativo antigo rejeita ações desconhecidas; primeiro preparar cliente compatível (Dashboard oculto até marcador v1), atualizar sessões, depois catálogo/RPCs e concessão explícita aos perfis autorizados. Não executar UPDATE em massa do SQL DEV.
- Branch de produção não foi criada; o commit do ativo não está acessível como objeto no repositório DEV, portanto portabilidade será por diffs seletivos. Todas as alterações permanecem no repositório DEV.

## Pré-verificação do Supabase oficial — somente leitura
- 6/6 assinaturas e hashes confirmados pelo script `supabase/homologacao/00-preflight-contratos-ativo.sql`. As 5 âncoras da migração de separadores, a de reenvio, as 2 da preferência e as 3 de identificação EAN em cada RPC foram localizadas exatamente uma vez. Isso comprova compatibilidade textual, não execução da migração.
- 13 de 18 relações referenciadas pelas SQLs comerciais já existem. As 5 faltantes são novas tabelas de equivalências (3) e grupos Dashboard (2), criadas pelas próprias migrações. Validar colunas, permissões e dados na aplicação de teste; não copiar dados DEV.
- Ordem corrigida: frontend oficial retrocompatível primeiro (Dashboard oculto sem marcador), atualização dos clientes e encerramento de sessões antigas; migrações de catálogo sem concessão, separadores, equivalências, Dashboard e coletor; Edge oficial compatível; testes; liberar ações para usuários aprovados. Evitar troca de domínio e publicação em cascata do espelho sem controle. A concessão inicial fica explícita e não será feita em massa.
- A primeira CI da branch isolada encontrou uma expectativa antiga de três colunas na Argox genérica. O teste agora exige o formato oficial de duas colunas e preserva SKU em etiqueta conferida. Validação física continua obrigatória.


### Ajuste final do relatório de rupturas
Usar dashboard-rupturas-v2.sql (data prevista de entrega/retirada) antes de publicar o frontend correspondente; conservar v1 para clientes antigos. Em DEV, consulta de 01 a 29/12 retornou 1.510 faturados, 4.046 rupturas e R$ 74.883,53. Exclusões em página própria; manual geral p. 31 atualizado. Revisar visualmente PDF e interface na homologação.
