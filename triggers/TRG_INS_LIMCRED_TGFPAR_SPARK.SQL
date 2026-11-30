CREATE OR REPLACE TRIGGER TRG_INS_LIMCRED_TGFPAR_SPARK
BEFORE INSERT ON TGFPAR
FOR EACH ROW
/*==============================================================================
  Nome do Script : TRG_INS_LIMCRED_TGFPAR_SPARK
  Tipo           : Trigger
  Descrição      : Atribui o limite de crédito inicial de R$ 1,00 aos novos
                   clientes vinculados a um vendedor, quando o limite de
                   crédito não for informado pelo departamento comercial.
                   Clientes vinculados aos vendedores de marketplace/e-commerce
                   (CODVEND 5, 6, 42, 43, 44 e 54) são isentos: não recebem
                   limite inicial, para que os pedidos desses canais não caiam
                   em liberação de limite de crédito.
  Tabela         : TGFPAR
  Evento         : BEFORE INSERT
  Escopo         : FOR EACH ROW

  Tabelas        : TGFPAR -- cadastro de parceiros (alterado via :NEW)
  Dependencias   : STP_GET_ATUALIZANDO -- indica operação em massa/rotina de
                   atualização, na qual a trigger não deve atuar

  Autor          : Lucas Gabriel
  Empresa        : Spark Eletrônica
  Data de Criação: 26/11/2026
  Última Revisão : Novembro/2026 — Criação
                   Novembro/2026 — Isenção dos CODVEND de marketplace/e-commerce
                   (5, 6, 42, 43, 44 e 54), cujos pedidos passaram a solicitar
                   liberação de limite de crédito por causa do limite de R$ 1,00

  Observações    : - Só atua quando LIMCRED chega nulo, CLIENTE = 'S' e
                     CODVEND > 0 (cliente com vendedor vinculado) fora da
                     lista de isentos.
                   - CODVEND isentos: 5 (Mercado Livre), 6 (e-commerce),
                     42 (Shopee), 43 (Mercado Livre 2), 44 (TikTok) e 54.
                     Para esses, LIMCRED permanece nulo.
                   - LIMCRED informado (inclusive zero) é preservado.
                   - Não atua durante rotinas de atualização em massa
                     (STP_GET_ATUALIZANDO).
==============================================================================*/
BEGIN
    IF STP_GET_ATUALIZANDO THEN
        RETURN;
    END IF;

    IF :NEW.LIMCRED IS NULL
       AND NVL(:NEW.CLIENTE, 'N') = 'S'
       AND NVL(:NEW.CODVEND, 0) > 0
       AND :NEW.CODVEND NOT IN (5, 6, 42, 43, 44, 54)
    THEN
        :NEW.LIMCRED := 1;
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        RAISE_APPLICATION_ERROR(-20001,
            'TRG_INS_LIMCRED_TGFPAR_SPARK: Erro ao definir limite de crédito inicial. ' ||
            'CODPARC=' || :NEW.CODPARC || ' — ' || SQLERRM);
END;
/
