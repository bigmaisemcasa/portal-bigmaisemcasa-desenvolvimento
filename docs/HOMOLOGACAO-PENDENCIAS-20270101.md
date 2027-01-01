# Homologação de pendências — 01/01/2027 (DEV)

Referência de produção conferida: 36bbd8a9. Nenhuma alteração oficial. A migração de segurança foi aplicada no banco experimental com testes transacionais bem-sucedidos: sessão inexistente recusada, consulta e catálogo, emissão, hash, duplicidade, link inválido, resposta incompleta, aceite, retirada, reenvio, conflito, conferência, cancelamento, expiração e vínculo de loja. A checagem de pedido cancelado é executada quando existe amostra cancelada na base. Todas as amostras são revertidas. Não foi alterado pedido, item ou designação.

Interface: resumo estimado em centavos, confirmação de emissão, totais de escolhas no histórico, aviso de descarte de seleção e link ocultado ao atualizar histórico fechado. Resposta conflitante não é confirmada como se fosse nova; tentativas idênticas mantêm a resposta anterior. Sem polling e sem bibliotecas novas. Atualização manual de histórico. Nenhum envio externo.

Validação manual restante: Admin → Produção → Pedidos (período com importação DEV) → Ver produtos → Gerenciar pendências (teste); selecionar SKU, confirmar valores, emitir, abrir link em navegador privado/celular, responder, atualizar histórico, conferir e processar. Testar cancelamento e prazo, sem enviar a cliente real. OCR e permissões próprias ainda não implementados; não promover à produção.

Reversão SQL: supabase/desenvolvimento/reverter-pendencias-teste-v1-seguranca-20270101.sql. Reverter frontend separadamente mantendo isolamento e histórico.
