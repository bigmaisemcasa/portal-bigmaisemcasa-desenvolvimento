# Paridade das otimizações — 01/01/2027

Referência oficial: 36bbd8a9bfdc678c4c28d2aec66e967868c331d2. Fonte sincronizada no commit 60e255ebfc43c5f4e7ef2df0d38baf2e2aa8cb09, com 366 arquivos idênticos ao ativo e sem CNAME. Não houve republicação forçada do ativo na sincronização.

DEV mantém projeto experimental, rotas Edge Function próprias, versões, domínios, chaves de armazenamento, recursos em desenvolvimento e seus testes. Foram incorporados carregamento seletivo, cadência do tablet e espera por recusas de finalização; também o reaproveitamento da resposta confirmada e retentativa progressiva do coletor convencional. A primeira validação DEV apontou referências estáticas antigas de cache/HTML e indentação de adaptador; os testes mantêm verificações funcionais e de isolamento.

Migrações DEV instaladas: fila e snapshots, produtos pendentes, projeção V3. Comparação de fila: 104 itens de coletor e 12 do açougue, resultados iguais. V3 validada com data da base experimental e perfis admin/operacional. Definições experimentais da RPC de açougue e projeção diferem da produção: o patch mantém critérios do próprio ambiente; não é substituição integral. Importação por SKU já estava instalada. Scripts de aplicação e reversão em supabase/desenvolvimento.

Não equivale a paridade integral dos dois portais: existem recursos exclusivos, fixtures, funções e testes DEV. A revisão de consumo real requer operação comparável; testes de tablet físico, sincronização, perfil e navegação autenticada permanecem necessários. O workflow do repositório-fonte ainda utiliza push --force e deve ser revisado antes da próxima publicação oficial.
