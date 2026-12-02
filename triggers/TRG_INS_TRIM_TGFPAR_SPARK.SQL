CREATE OR REPLACE TRIGGER TRG_INS_TRIM_TGFPAR_SPARK
BEFORE INSERT ON TGFPAR
FOR EACH ROW
/*==============================================================================
  Nome do Script : TRG_INS_TRIM_TGFPAR_SPARK
  Tipo           : Trigger
  Descrição      : Remove espaços em branco do início de NOMEPARC e
                   RAZAOSOCIAL na inclusão de parceiros. Evita o erro da
                   integração via API: "valor do campo Parceiro->Razão social
                   não pode começar com espaço em branco".
  Tabela         : TGFPAR
  Evento         : BEFORE INSERT
  Escopo         : FOR EACH ROW

  Tabelas        : TGFPAR -- cadastro de parceiros (alterado via :NEW)

  Autor          : Silvio Vieira
  Cargo          : Analista de Sistemas Sênior
  Empresa        : Spark Eletrônica
  Data de Criação: 02/12/2026
  Última Revisão : Dezembro/2026 — Criação

  Observações    : - Em vez de rejeitar o cadastro, a trigger corrige o valor
                     (remove espaço, TAB e quebras de linha no início), para a
                     integração não falhar por um detalhe de digitação.
                   - Espaços no meio e no fim do texto são preservados.
                   - Se o campo for só espaços, vira NULL (Oracle trata '' como
                     NULL) e o NOT NULL/validação nativa responde normalmente.
                   - Idempotente: convive com TRG_INC_UPD_TGFPAR_UPPER_SPARK
                     sem depender da ordem de disparo.
                   - Só cobre INSERT, conforme pedido. Se a integração também
                     alterar esses campos via UPDATE, incluir UPDATE OF.
                   - Nome com 30 caracteres (limite da DDL_LOG.OBJETO).
==============================================================================*/
BEGIN
    IF :NEW.NOMEPARC IS NOT NULL THEN
        :NEW.NOMEPARC := REGEXP_REPLACE(:NEW.NOMEPARC, '^[[:space:]]+', '');
    END IF;

    IF :NEW.RAZAOSOCIAL IS NOT NULL THEN
        :NEW.RAZAOSOCIAL := REGEXP_REPLACE(:NEW.RAZAOSOCIAL, '^[[:space:]]+', '');
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        RAISE_APPLICATION_ERROR(-20001,
            'TRG_INS_TRIM_TGFPAR_SPARK: Erro ao remover espaços iniciais de NOMEPARC/RAZAOSOCIAL. ' ||
            'CODPARC=' || :NEW.CODPARC || ' — ' || SQLERRM);
END;
/
