CREATE OR REPLACE TRIGGER TRG_INS_LIMCRED_TGFPAR_SPARK
BEFORE INSERT ON TGFPAR
FOR EACH ROW
/*==============================================================================
  Nome do Script : TRG_INS_LIMCRED_TGFPAR_SPARK
  Tipo           : Trigger
  Descrição      : Atribui o limite de crédito inicial de R$ 1,00 aos novos
                   clientes vinculados a um vendedor, quando o limite de
                   crédito não for informado pelo departamento comercial.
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

  Observações    : - Só atua quando LIMCRED chega nulo, CLIENTE = 'S' e
                     CODVEND > 0 (cliente com vendedor vinculado).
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
    THEN
        :NEW.LIMCRED := 1;
    END IF;
END;
/
