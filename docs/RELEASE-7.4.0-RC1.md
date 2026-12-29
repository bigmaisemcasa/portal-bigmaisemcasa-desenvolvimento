# 7.4.0-rc1 — pacote de homologação (29/12/2026)

Não publicado. Base oficial fixada em `87a3c9b4f5a3e376fefb50cdd12c4715e3d623f5`. A candidata contém as correções acumuladas e preserva as funcionalidades da 7.3.8.

## Entregas a verificar
| Área | Itens obrigatórios |
|---|---|
| Dashboard | 8 guias, permissões editáveis e escopo de lojas, indicadores fiscais e operacionais, grupos e acompanhamento, importação compartilhada e WhatsApp diário (data prevista; itens e volumes UN + KG). |
| Produtos | Pendentes, sete permissões, filtros/cache, cadastro/edição/exclusão protegida, departamentos, cestas, equivalências, impressão A4 e Argox de 20 itens. |
| Rupturas | Top 10 por departamento, data prevista, somente faltas integrais de faturados, exclusão de composições, taxa e participação, exclusões separadas, estoque C5 opcional por loja/data. |
| Comercial/Produtividade | Separadores por chapa, sem duplicar múltiplos responsáveis, turnos e comissões, valores faturados/cortados/incluídos, conciliação e composição direta/candidata. |
| Coletor | EAN 0000000000604 (SKU 788), colisão SKU 604, EAN zerado, DV, balança UN/KG, sugestão online/offline, preferência CANCELAR/TROCAR/LIGAR, fila, 30 s, HTTP 403/409/500/503, retomada e snapshots. |
| Regressão | Login, recuperação, perfis, domínio/URLs, Agenda, Colaboradores, Solicitações, Entregas, Produção, Açougue, consultas públicas, atalhos, impressão e importação. |

## Montagem seletiva (sem publicar)
Executar de um checkout limpo da candidata, em ambiente local: `node scripts/preparar-release-v740.mjs <checkout-oficial> <diretorio-novo-fora-dos-repositorios>`.
O script lê o Git oficial no commit fixado e gera apenas o overlay e hashes de conteúdo. Não faz commit, push, deploy, migração, concessão de permissões ou mudança de domínio. Mantém CNAME, chaves, identidades de sessão, IndexedDB, manifests, QR codes, handler Edge oficial e arquivos exclusivos da produção. O parser Edge recebe a coluna SEPARADORES. O PDF geral ainda exige revisão visual e adaptação editorial oficial.

## Ordem e bloqueios
1. Confirmar backup do banco e fila dos dispositivos, janela e autorização; revalidar main e hashes SQL.
2. Revisar overlay e versões estáticas, manual e testes; testar login e Apps nos domínios oficiais e legados. Preparar cliente compatível sem novas concessões.
3. Aplicar migrações compatíveis conforme roteiro (v2 de rupturas), Edge oficial preservando JWT/flags, depois concessão explícita. Não executar SQL DEV que concede permissões em massa.
4. Homologar com equipamento físico e dados de teste; só promover com aprovação. Reversão: commit base, Edge v22, desabilitar concessões novas, sem apagar registros, snapshots ou fila.

Pendências: backup, validação efetiva do overlay na base oficial, conferência visual PDF, testes físicos e autorização. Nenhuma escrita em produção.

Manual PDF da candidata: 34 páginas, complemento de Produtos/permissões/sincronização na p. 34; estrutura validada, renderização e edição oficial pendentes. O overlay de 34 arquivos ainda não inclui o PDF marcado como desenvolvimento. A montagem seletiva foi conferida contra os arquivos oficiais de configuração e identidade; não foi executada uma publicação.

Correção adicional: nomenclaturas de produtos, quadro de qualidade e total potencial das cestas. Atualizar manual PDF, capítulo 18 (Produtos/Composições), na revisão visual. ATENÇÃO: main oficial passou a 77d22eb0169063c1dbd6780d416ff19c4a6d70c5; revalidar base, contratos e overlay antes da promoção. O script permanece bloqueado para base divergente.

Regra definitiva (29/12): pedidos com cesta isolados integralmente; valor final por pedido, sem equivalências obrigatórias, sem potencial, múltiplos modelos separados. Rupturas por data prevista excluem pedidos com cesta. Aplicar as SQLs dashboard-resumo-v1.sql, dashboard-composicoes-pedido-v1.sql e dashboard-rupturas-v2.sql na revisão atual; catálogo de equivalências preservado, não utilizado pelo Dashboard. PDF operacional: revisar capítulo 18, seções Produtos/Composições, p. 31 (rupturas) e p. 32 (faturamento das cestas), substituindo regra anterior. Base oficial 77d22eb... ainda exige revalidação.


### Revisão de base oficial e homologação efetiva
Base oficial 77d22eb0169063c1dbd6780d416ff19c4a6d70c5; hotfix de cancelamento posterior incorporado ao DEV e testado com rollback. Pré-verificação atualizada somente após verificar o contrato oficial e as cinco âncoras do importador de separadores. Na publicação não sobrescrever a função oficial: aplicar a migração de separadores sobre a função atual; hotfix idempotente já presente no ativo. A regra integral das cestas é a vigente. Manual PDF revisto nas páginas 22, 26, 31 e 32 e complementado quanto a cancelamento. Revisão visual e backup continuam necessários. Não há autorização de publicação nem alteração do ativo.

Identificação de homologação: v7.4.0-rc1 em index.html, config.js e versao.json. O ativo permanece v7.3.8 até promoção autorizada. RC1 indica candidata, não publicação oficial.


### Versionamento uniforme dos aplicativos
Portal, Coletor, Açougue, Consulta de separação, Minhas Entregas, Cálculo de Horas e Acompanhamento exibem v7.4.0-rc1 no desenvolvimento. A promoção seletiva gera v7.4.0 nos mesmos pontos, preservando as páginas oficiais independentes. O cache estático do coletor muda de versão sem tocar IndexedDB, fila, autenticação ou dados. Se o coletor apresentar aviso de atualização, finalize a operação e use o botão de atualização existente. Os identificadores de cache de módulos não alterados permanecem intencionalmente independentes.

Pacote seletivo atualizado para 38 arquivos. Teste antigo de versão 7.3.4 corrigido; a CI continua exigindo isolamento e integridade.
