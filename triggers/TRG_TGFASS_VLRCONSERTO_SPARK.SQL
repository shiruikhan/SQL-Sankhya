CREATE OR REPLACE TRIGGER TRG_TGFASS_VLRCONSERTO_SPARK
BEFORE INSERT OR UPDATE ON AD_TGFASS
FOR EACH ROW
FOLLOWS TRG_TGFASS_INC_SPARK
WHEN (NEW.DTCONCLUSAO IS NOT NULL
      AND NEW.TECNICO   IS NOT NULL
      AND NEW.T_CODPROD IS NOT NULL
      AND NVL(NEW.STATUS, 'X') NOT IN ('T', 'RT', 'D', 'ED'))
/*==============================================================================
  Nome do Script : TRG_TGFASS_VLRCONSERTO_SPARK
  Tipo           : Trigger
  Descrição      : Preenche dois valores da O.S. de assistência técnica a
                   partir do preço vigente do produto (T_CODPROD), via a
                   function nativa SNK_PRECO:
                     - VLRCONSERTO      via SNK_PRECO(14, T_CODPROD) — tabela
                       de preços padrão de serviços.
                     - VLRSERVTECNICO   via SNK_PRECO(15, T_CODPROD) — tabela
                       de preços específica de AD_TGFASS.
                   A function já resolve o NUTAB vigente (DTVIGOR <= SYSDATE)
                   e obtém o preço através de STP_OBTEM_PRECO2.
                   Em O.S. de Retorno Técnico (STATUS 'RTC') os valores são
                   fixos: VLRCONSERTO = 0 e VLRSERVTECNICO = -20.
                   Só preenche com a O.S. concluída (DTCONCLUSAO), técnico
                   (TECNICO) e produto (T_CODPROD) informados.
  Tabela         : AD_TGFASS
  Evento         : BEFORE INSERT OR UPDATE
  Escopo         : FOR EACH ROW

  Tabelas        : AD_TGFASS -- cadastro de O.S. de assistência (alterado via :NEW)

  Dependencias   : TRG_TGFASS_INC_SPARK -- popula T_CODPROD na inclusão; esta trigger
                   usa FOLLOWS para garantir que T_CODPROD já esteja
                   preenchido antes de buscar o preço
                   SNK_PRECO (function nativa Sankhya) -- resolve o preço
                   vigente do produto na tabela informada (CODTAB, CODPROD)

  Autor          : Silvio Vieira
  Cargo          : Analista de Sistemas Sênior
  Empresa        : Spark Eletrônica
  Data de Criação: 17/09/2026
  Última Revisão : Setembro/2026 — adicionadas restrições de cálculo: exige
                   TECNICO preenchido e STATUS diferente de 'T', 'RT' ou 'D'.
                   Setembro/2026 — Performance: adicionada cláusula WHEN
                   idêntica ao único IF do corpo, para não disparar em
                   nenhum INSERT/UPDATE de AD_TGFASS fora do filtro.
                   Comportamento observável inalterado.
                   Novembro/2026 — Remapeamento de STATUS no dicionário:
                   'T' (agora Perda/Troca) passa a calcular normalmente e
                   'TR' (Troca) assume seu lugar na lista sem cálculo.
                   Novo tratamento para 'RTC' (Retorno Técnico) com valores
                   fixos. Passa a exigir DTCONCLUSAO preenchida (além de
                   TECNICO e T_CODPROD) para qualquer preenchimento.
                   Dezembro/2026 — STATUS 'ED' (Devolução E-commerce) passa a
                   não calcular, igual às demais devoluções ('D', 'RT').
                   'T' (Perda/Troca) volta a não calcular e 'TR' (Troca) passa
                   a calcular normalmente (inverte o remapeamento de Nov/2026).

  Observações    : - Pré-requisito para qualquer preenchimento: DTCONCLUSAO,
                     TECNICO e T_CODPROD preenchidos; faltando qualquer um,
                     os campos permanecem inalterados.
                   - STATUS 'RTC': VLRCONSERTO = 0 e VLRSERVTECNICO = -20,
                     sempre sobrescritos (independe de valor já informado).
                   - Demais STATUS: cada campo só é preenchido se estiver
                     nulo ou zerado (não sobrescreve valor já
                     preenchido/ajustado); os dois são avaliados de forma
                     independente.
                   - Não calcula quando STATUS estiver em ('T', 'RT', 'D', 'ED')
                     (Perda/Troca, Retorno/Troca, Devolução ou Devolução
                     E-commerce). 'TR' (Troca) calcula normalmente.
                   - Tabelas de preços são fixas: CODTAB = 14 (VLRCONSERTO) e
                     CODTAB = 15 (VLRSERVTECNICO).
                   - Se SNK_PRECO retornar 0 (sem NUTAB vigente ou sem preço
                     cadastrado para o produto), o respectivo campo permanece
                     inalterado.
==============================================================================*/
DECLARE
    V_PRECO               AD_TGFASS.VLRCONSERTO%TYPE;
    V_VLRCONSERTO_RTC     CONSTANT AD_TGFASS.VLRCONSERTO%TYPE    := 0;
    V_VLRSERVTECNICO_RTC  CONSTANT AD_TGFASS.VLRSERVTECNICO%TYPE := -20;
BEGIN
    ---------------------------------------------------------------------------
    -- 1. Pré-requisitos: O.S. concluída, com técnico e produto, e STATUS
    --    que gera valor
    ---------------------------------------------------------------------------
    IF :NEW.DTCONCLUSAO IS NOT NULL
       AND :NEW.TECNICO   IS NOT NULL
       AND :NEW.T_CODPROD IS NOT NULL
       AND NVL(:NEW.STATUS, 'X') NOT IN ('T', 'RT', 'D', 'ED') THEN

        -----------------------------------------------------------------------
        -- 2. Retorno Técnico: valores fixos
        -----------------------------------------------------------------------
        IF :NEW.STATUS = 'RTC' THEN
            :NEW.VLRCONSERTO    := V_VLRCONSERTO_RTC;
            :NEW.VLRSERVTECNICO := V_VLRSERVTECNICO_RTC;

        -----------------------------------------------------------------------
        -- 3. Demais STATUS: preço vigente do produto
        -----------------------------------------------------------------------
        ELSE
            IF NVL(:NEW.VLRCONSERTO, 0) = 0 THEN
                V_PRECO := SNK_PRECO(14, :NEW.T_CODPROD);

                IF NVL(V_PRECO, 0) > 0 THEN
                    :NEW.VLRCONSERTO := V_PRECO;
                END IF;
            END IF;

            IF NVL(:NEW.VLRSERVTECNICO, 0) = 0 THEN
                V_PRECO := SNK_PRECO(15, :NEW.T_CODPROD);

                IF NVL(V_PRECO, 0) > 0 THEN
                    :NEW.VLRSERVTECNICO := V_PRECO;
                END IF;
            END IF;
        END IF;

    END IF;
EXCEPTION
    WHEN OTHERS THEN
        RAISE_APPLICATION_ERROR(-20001, 'Erro na trigger TRG_TGFASS_VLRCONSERTO_SPARK: ' || SQLERRM);
END;
