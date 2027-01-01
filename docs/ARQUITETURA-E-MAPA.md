# Arquitetura e mapa de manutenção

## Visão geral
O portal é um frontend estático hospedado no GitHub Pages, com JavaScript e CSS por áreas. A persistência e regras de autorização/negócio usam Supabase (PostgreSQL, RPC e Edge Functions). Existem interfaces especializadas para produção, coletor e açougue. Integrações de agenda e automações complementam o sistema.

Para rastreamento por **guia visível → arquivo → API → regras → teste**, consulte também o [Catálogo de módulos e fluxos](CATALOGO-DE-MODULOS-E-FLUXOS.md). O catálogo separa código realmente carregado das entradas legadas ainda dependentes de verificação.

## Entradas principais
| Caminho | Responsabilidade | Cuidados |
|---|---|---|
| `index.html` | Estrutura e diálogos da aplicação principal | Alterações podem afetar várias áreas. |
| `global/js/portal-supabase.js` | Orquestração do portal e integração de módulos | Arquivo grande; dividir progressivamente, sem alterar contratos públicos. |
| `global/js/administracao/` | Colaboradores, registros, agenda, cadastros e permissões | Verificar hierarquia e lojas. |
| `global/js/entregas/relatorios.js` | Filtrar/validar/paginar lançamentos, consolidar comissões e gerar o Excel OOXML local para RH. Declara `devRelatorios` e `devRH`, carregados antes do JS principal. | Não consulta Supabase nem controla permissões; manter a validação dos registros e valores antes do Excel. |
| `global/css/` | Estilos compartilhados | Evitar sobrescritas e regressões em mobile. |
| `producao/` | Gestão, designações, mapas, importação, açougue e filtros | Respeitar elegibilidade, data e imutabilidade. |
| `coletor/` | Aplicação do coletor, cache e operação offline | Não descartar fila local nem misturar versões do cache. |
| `solicitacoes/` | DEV/TRC, estornos e documentos | Manter consultas históricas próprias. |
| `supabase/functions/bigmais-producao/` | API de produção | Filtrar na origem; medir latência por operação. |
| `supabase/producao/` | SQL e histórico de correções | Conferir migrações efetivamente aplicadas no banco antes de repetir. |
| `tests/` | Testes de regressão JavaScript | Complementar com testes RPC e equipamentos. |
| `.github/workflows/` | Validação, sincronização e publicação | Evitar publicação automática de candidato sem homologação. |

## Memória de leituras da Central de Produção

`producao/cache-consultas.mjs` mantém respostas JSON autorizadas em memória volátil por sessão, contexto e dia. Atualização manual, revisão/escopo e mutações descartam as cópias. A autorização e validação de gravações permanecem no servidor. Sem migração SQL. Reversão: restaurar os arquivos da interface e referências de versão.

## Consultas temporais de Produção
O contrato aplicado de corte de dados está em `supabase/producao/proposta-janela-hoje-amanha-v733.sql` e sua reversão em `supabase/producao/reverter-janela-hoje-amanha-v733.sql`. Ele altera apenas a leitura de pedidos operacionais por data, usando `America/Sao_Paulo`, sem alterar o calendário comercial nem as tabelas. Pedidos vinculados a designações escapam desse corte; as RPCs do coletor e do açougue não são alteradas. A interface mantém os filtros históricos nas guias apropriadas. O banco oficial foi validado transacionalmente com reversão, e a migração foi registrada como `v733_producao_janela_hoje_amanha_operacional_20261217`. Repetir testes em novas alterações e não aplicar scripts sem conferir as definições atuais.

## Atualização do tablet de Açougue (DEV)

A fila e as sugestões avulsas continuam usando consultas autorizadas a cada 20 segundos, somente com tela visível e conexão. A revalidação das revisões de execução e conferência precede a baixa. O resumo histórico é independente, temporário por sessão e dia de Brasília, com intervalo de 60 segundos, atualização manual e após gravações; não é usado para autorizar o preparo. O histórico detalhado continua sob demanda. `coletor/offline.mjs` recebe `somentePendencias: modoAcougue`: mantém o bloqueio local, a conciliação e a tentativa de envio dos registros antigos, sem consulta periódica da fila convencional vazia no tablet. No coletor comum o comportamento anterior permanece. O cache estático do coletor/tablet foi versionado em conjunto; IndexedDB e regras SQL não foram modificados.

## Pendências de substituição — protótipo DEV

A operação dispõe de recuperação cifrada do token (chave no Vault, acesso apenas via RPC staff com sessão/loja), contato de retorno por loja configurável pelo Admin, telefone do cliente da importação atual consultado somente na janela de envio, e RPC de conferência somente leitura, sem contatos ou código. A captura JSON é validada localmente contra pedido, loja, unidades e quantidades; os SKUs de alternativas são resolvidos em lote pelo catálogo autorizado. A RPC de emissão aceita até dez alternativas, preserva o contrato anterior, e a resposta pública valida a opção oferecida ou solicitação de outra. A nova aba Produção/Pendências abre `producao/pendencias/central.mjs` sob demanda, com a sessão já existente, sem abrir contexto ou consulta de outros módulos. A via anterior em Pedidos também é preservada. A RPC `bigmais_dev_pendencias_central_v1` consulta fila paginada (30), pedido exato, dados de edição e sugestões (12), usando os índices existentes, e o auxiliar privado `pendencias_dev_candidatos_v1` projeta faltas vigentes do coletor convencional, sem gravar pedidos/designações. A permissão `gerenciar_pendencias_producao` depende de `consultar_pedidos_producao`, é concedida por loja através do catálogo existente e não é automática para operacionais. OCR nativo opcional e texto são processados localmente; não há upload. A aba Produção/Pedidos abre `producao/pendencias/staff.mjs` sob demanda, com a sessão já existente; a função `bigmais_dev_pendencias_staff_v1` verifica sessão vigente, Admin ativo ou perfil operacional com permissão específica e ação consultar_pedidos_producao, além do escopo da loja no banco experimental. A tabela privada `bigmais_exp.pendencias_teste_v1` tem RLS e sem acesso direto de clientes. O link tem token aleatório, armazenado apenas como hash; a página `producao/pendencias/index.html` usa a RPC de cliente com validação de token, prazo, vínculo a pedido não cancelado/arquivado e escolhas completas, sem login e sem nome/telefone/CPF. A resposta é transacional e idempotente, e o histórico não é alterado pelas importações. Sem polling, sem OCR remoto, sem escrita nas tabelas de pedidos ou designações. Migrações adicionais `pendencias-central-v1-20270101.sql` e `pendencias-central-permissoes-20270101.sql` preservam o isolamento e a revogação de acesso. Uso apenas interno até homologação. Migrações: `supabase/desenvolvimento/pendencias-teste-v1.sql`, `pendencias-teste-v1-validacao.sql` e `pendencias-teste-v1-seguranca-20270101.sql`. O último script testa o ciclo de resposta com reversão dos registros de ensaio. Reenvio idêntico confirma a resposta anterior; divergência informa que o link já foi respondido. `valores.mjs` calcula valores em centavos, sem novas consultas. Não promover ao oficial. Reversão: retirar acesso na UI e revogar EXECUTE das duas RPCs, preservando o histórico.

## Regras críticas
1. Designações encerradas preservam o registro do que foi designado; edição comercial posterior não reescreve o histórico. Pedido cancelado pode ser retirado conforme o fluxo autorizado.
2. Complementos e saldo físico exigem conferência e reserva atômica; não reutilizar saldo parcial, divergente ou com registros offline pendentes.
3. Acesso depende de perfil, permissão e loja habilitada; não usar apenas ocultação de botões como autorização.
4. O coletor precisa sincronizar pendências antes de limpeza de cache, troca de versão ou encerramento de sessão.
5. Restringir o conjunto de pedidos **operacionais** de produção não deve eliminar histórico, pedidos de solicitações nem designações em andamento.

## Contrato do módulo de relatórios de Entregas (7.3.4)
`global/js/entregas/relatorios.js` é carregado como **script clássico**, imediatamente antes de `global/js/portal-supabase.js` em `index.html`. Não o carregar com `async` nem transformá-lo isoladamente em ES Module sem adaptar o consumo.

| Nome | Responsabilidade | Entrada / saída |
|---|---|---|
| `devRelatorios.filtrar` | Filtragem de lançamentos já autorizados por período, loja, função, pessoa e busca. | Recebe registros e filtros; retorna lista ordenada, sem atualizar servidor. |
| `devRelatorios.conferirHistorico` | Valida IDs, datas, colaborador, quantidade, tarifa e comissão antes do uso local. | Lança erro para dados duplicados/inválidos. |
| `devRelatorios.resumir` | Agrupa quantidades e valores por função/pessoa. | Recebe lista; devolve totais e grupos. |
| `devRelatorios.paginar` | Divide a lista local. | Recebe lista, página e tamanho. |
| `devRH.consolidar` | Monta resumo e detalhamento diário para RH a partir de histórico conferido. | Exige competência `AAAA-MM` e histórico validado; devolve cabeçalhos, linhas e totais. |
| `devRH.excel` | Serializa XLSX sem macros, fórmulas ou dependências externas. | Recebe o resultado de `consolidar`; devolve `Uint8Array`. |

**Limites:** a autorização para exportar relatórios permanece no orquestrador e no servidor, não neste módulo. A retirada desse código de `portal-supabase.js` não altera os lançamentos, o banco ou a interface.

## Como localizar uma funcionalidade
Começar pelo texto do botão em `index.html`; procurar o handler em `global/js/` ou `producao/`; identificar a chamada RPC/Edge Function; localizar SQL em `supabase/`; conferir testes e permissões. Verificar sempre a versão efetivamente publicada e o estado do banco.

## Antes de refatorar
Registrar dependências de importação, eventos globais, cache do service worker, chamadas de RPC, parâmetros de URL e perfis de teste. Não remover arquivos só por não serem importados no `index.html`: coletor, tablet e links públicos têm entradas próprias.


## Candidata DEV 20/12/2026 — Cadastro de Produtos, Cestas e Agenda

> Ainda não publicada nem homologada em navegador autorizado. Alterações limitadas ao branch feat/dev-catalogo-cestas-portal-20261220 e ao Supabase experimental lnvasplogizmwksncqhs. O portal e banco oficiais não fazem parte desse rollout.

| Componente | Função | Segurança/impacto |
|---|---|---|
| global/js/produtos/gestao-catalogo.js | Janela de consulta paginada, cadastro individual/CSV, composição genérica, conferência de marca e impressão A4/Argox | Só usa RPCs; acesso de leitura para perfis de catálogo e gravação somente Admin; marcas em memória |
| global/css/gestao-produtos.css | Estilos responsivos da janela | Seletor isolado para evitar regressões |
| global/js/ajuda-contextual.js | Guia leve da página aberta, construído somente no clique | Não faz requisições nem carrega imagens automaticamente |
| global/css/ajuda-contextual.css | Estilos do manual, organização de jornadas/agenda e detalhes dos eventos | Sem alterar regras de negócios |
| global/js/novidades-portal.js | Novidades por módulo; global apenas no início | A identificação do aviso lido também inclui o módulo |
| global/js/administracao/agenda-real.js | Detalhes e participantes adicionais em eventos | Eventos externos continuam consulta; edição respeita gerenciar_eventos |
| global/js/administracao/equipe-colaboradores.js | Ordenação de férias e folgas por datas vigentes, próximas e encerradas | Só apresentação, sem editar lançamentos |
| supabase/desenvolvimento/catalogo-cestas-v1-20261220.sql | Cria tabelas isoladas e quatro RPCs públicas para consultar, cadastrar e editar composição | RLS; nenhum acesso direto a tabelas; validações no servidor |
| supabase/desenvolvimento/agenda-participantes-v1-20261220.sql | Evento principal segue em colaboradores_registros; tabela de vínculos adicionais e RPC de consulta/gravação | RLS, autenticação real, restrição por loja e revisão |
| supabase/desenvolvimento/agenda-participantes-recorrentes-v1-20261220.sql | Permite gerenciar participantes nas séries com ocorrências futuras | Mantém autorização de gerenciar_eventos |

**Fluxos:** Produtos abre da tela inicial; consulta usa bigmais_exp_consultar_catalogo, cadastro usa bigmais_exp_produtos_cadastrar_v1; composição usa bigmais_exp_cestas_listar_v1, bigmais_exp_cestas_consultar_v1, bigmais_exp_cestas_gravar_v1; impressão só gera documento no navegador. Agenda detalha por bigmais_exp_agenda_participantes_v1, preservando as rotinas preexistentes de edição/cancelamento da agenda.

**Validação para liberar:** autenticação, escopo por loja, permissão Admin/atendimento, cadastro real sem colidir com SKU/EAN existentes, versões de cesta concorrentes, layout responsivo, impressão física Argox (modelo ainda não recebido), regressão de PWA/coletor/produção, CI. Nenhum dado fictício deve ser criado.

## Isolamento de aplicativos instaláveis

Escopos do Portal e Coletor limitados à entrada index.html; Açougue à entrada acougue.html. As consultas e Minhas Entregas usam seus diretórios. IDs existentes preservados; manifesto legado de Entregas mantém o ID implícito anterior. Launch handler navigate-new quando suportado. A canonicalização mantém query/hash. Coletor e Açougue compartilham propositalmente o cache estático e a fila offline; nenhum armazenamento operacional é apagado. Extensão ZIP estática versionada em producao/pendencias/extensao, validada por SHA-256 durante a publicação.
