# Varredura de paridade antes do Dashboard — 28/12/2026

Referências: ativo paixa-o/portal-bigmaisemcasa main b9dc5b540341c57e520c3eb61318c0342c5c0991 (v7.3.8); candidata de desenvolvimento 2d0c0bbe1f20ec4d6ba0ad34463075b9f8b6a570 (base v7.3.4).

Comparação de blobs: 145 caminhos diferentes (inclusive arquivos exclusivos e os três arquivos da fase 1 do Dashboard). Não são 145 regressões confirmadas.

## Tratamento
- Preservar BASE de desenvolvimento, URLs, manifests, QR, configuração, service workers e workflows específicos. Não substituir por produção.
- Produção v7.3.8: produtos usam consultar_produtos em vez de consultar + perfil. Revisar migração, catálogo, contratos RPC e permissões editáveis antes de transportar módulo. Conferir cadastro pendente.
- Coletor, açougue, consulta pública e rotas de domínio: comparar contratos e testes de cada ambiente; manter alterações específicas de snapshots e reservas v7.4.0. Validar login, cache e sincronização em dispositivo de teste.
- Agenda, Argox e cestas: preservar ajustes exclusivos do desenvolvimento; revisar paridade com versões ativas. Revisar documentação e versões de cache por mudança.
- Dashboard: navegação e componentes comuns aos ambientes. Não acoplar a autorização antiga de produtos; futura ação própria consultar_dashboard com autorização por loja no servidor.
- Banco experimental indisponível (timeout); nenhuma migração, deploy ou sincronização cega executada.
- Checklist antes de mesclar: paridade funcional, testes de regressão por módulo, autorização servidor, completude da consulta, manual PDF, revisão de domínio, homologação e publicação somente dev.
