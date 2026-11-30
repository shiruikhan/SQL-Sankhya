/*==============================================================================
  Nome do Script : TRANSF_SERIES_150_PARA_109
  Tipo           : Script avulso (bloco anônimo PL/SQL)
  Descrição      : Gera 1 nota de transferência (TOP 704) levando TODAS as
                   séries das 4 notas da feira (841684, 841209, 840572,
                   840579), de produtos do grupo 3340000 (e subgrupos) e com
                   saldo no local 150, para o local 109, na empresa 1, com parceiro 3 e usuário 0. Estrutura igual
                   às transferências existentes com série (STP_RESERVA_SPARK /
                   STP_VGERENCIAL_SPARK): item N com ATUALESTOQUE = -1 no
                   local de origem e espelho -N com +1 no local de destino;
                   TGFSER com -1 na sequência N e +1 na sequência -N.
  Tabelas        : TGFCAB, TGFITE, TGFSER, TGFTOP, TGFTPV, TGFPRO
  Tabela de Log  : AD_LOG_ERROS
  Dependencias   : SNK_GET_NUNOTA (nativa Sankhya), OBTEMCUSTO_SPARK
  Uso            : Execução manual (SQL Developer/Toad). NÃO faz COMMIT:
                   confira as consultas de conferência ao final e então
                   execute COMMIT (ou ROLLBACK).

  Autor          : Silvio Vieira
  Cargo          : Analista de Sistemas Sênior
  Empresa        : Spark Eletrônica
  Data de Criação: 27/11/2026
  Última Revisão : 27/11/2026 — Criação
                   27/11/2026 — Séries deixam de ser lista fixa: são buscadas
                   pelos critérios (4 notas, grupo 3340000, saldo no 150)
                   27/11/2026 — QTDNEG de cada item passa a ser reconciliada
                   com as séries gravadas e conferida (saída e espelho); a
                   execução é desfeita se qualquer item divergir

  Observações    : - Valida antes de gravar que cada série tem saldo 1 no
                     local 150 da empresa 1; qualquer divergência aborta sem
                     gerar nota.
                   - CODCENCUS = 0 (padrão das transferências com série).
                   - Custo unitário: OBTEMCUSTO_SPARK no local 150; nulo/zero
                     vira 0,01.
                   - O banco pode gerar sozinho o espelho -N em TGFITE (visto
                     em STP_MOVMATASSIST_SPARK); por isso o espelho só é
                     inserido se não existir. Mesma proteção em TGFSER.
==============================================================================*/
DECLARE
    V_CODEMP        CONSTANT NUMBER := 1;
    V_CODPARC       CONSTANT NUMBER := 3;
    V_CODTIPOPER    CONSTANT NUMBER := 704;
    V_CODUSU        CONSTANT NUMBER := 0;
    V_LOCAL_ORIG    CONSTANT NUMBER := 150;
    V_LOCAL_DEST    CONSTANT NUMBER := 109;

    -- 'CODPROD;SERIE' — preenchida na etapa 0 a partir dos critérios abaixo
    V_SERIES        SYS.ODCIVARCHAR2LIST := SYS.ODCIVARCHAR2LIST();
    V_GRUPO_PAI     CONSTANT NUMBER := 3340000;

    V_NUNOTA        TGFCAB.NUNOTA%TYPE;
    V_DHTIPOPER     TGFTOP.DHALTER%TYPE;
    V_QTD           PLS_INTEGER;
    V_QTD_ESP       PLS_INTEGER;
    V_ERROS         VARCHAR2(4000);
    V_SQLERRM       VARCHAR2(4000);
    V_BACKTRACE     VARCHAR2(4000);

    -- Registra erros em AD_LOG_ERROS com transacao autonoma
    PROCEDURE LOG_ERRO(
        P_OPERACAO      VARCHAR2,
        P_NUNOTA        NUMBER,
        P_ERR_CODE      NUMBER,
        P_ERR_MSG       VARCHAR2,
        P_ERR_BACKTRACE VARCHAR2,
        P_CALL_STACK    VARCHAR2
    ) IS
        PRAGMA AUTONOMOUS_TRANSACTION;
        V_IDLOG NUMBER;
    BEGIN
        SELECT NVL(MAX(IDLOG), 0) + 1 INTO V_IDLOG FROM AD_LOG_ERROS;
        INSERT INTO AD_LOG_ERROS (
            IDLOG, TRIGGER_NAME, OPERACAO, NUNOTA,
            ERROR_CODE, ERROR_MESSAGE, ERROR_BACKTRACE, CALL_STACK
        ) VALUES (
            V_IDLOG, 'TRANSF_SERIES_150_109', P_OPERACAO, P_NUNOTA,
            P_ERR_CODE, P_ERR_MSG, P_ERR_BACKTRACE, P_CALL_STACK
        );
        COMMIT;
    EXCEPTION
        WHEN OTHERS THEN NULL;
    END LOG_ERRO;
BEGIN
    ---------------------------------------------------------------------------
    -- 0. Seleciona as séries: presentes nas 4 notas da feira, de produtos do
    --    grupo 3340000 (e subgrupos) e com saldo no local 150 da empresa 1
    ---------------------------------------------------------------------------
    SELECT  SF.CODPROD || ';' || SF.SERIE
      BULK COLLECT INTO V_SERIES
      FROM  (
                SELECT  DISTINCT SER.CODPROD
                       ,SER.SERIE
                  FROM  TGFSER SER
                 WHERE  SER.NUNOTA IN (841684, 841209, 840572, 840579)
            ) SF
            INNER JOIN TGFPRO PRO ON PRO.CODPROD = SF.CODPROD
     WHERE  PRO.CODGRUPOPROD IN (
                SELECT  GRU.CODGRUPOPROD
                  FROM  TGFGRU GRU
                 START WITH GRU.CODGRUPOPROD = V_GRUPO_PAI
               CONNECT BY PRIOR GRU.CODGRUPOPROD = GRU.CODGRUPAI
            )
       AND  (
                SELECT  NVL(SUM(SER.ATUALESTOQUE), 0)
                  FROM  TGFSER SER
                        INNER JOIN TGFITE ITE ON ITE.NUNOTA    = SER.NUNOTA
                                             AND ITE.SEQUENCIA = SER.SEQUENCIA
                                             AND ITE.CODPROD   = SER.CODPROD
                 WHERE  SER.CODPROD      = SF.CODPROD
                   AND  SER.SERIE        = SF.SERIE
                   AND  ITE.CODEMP       = V_CODEMP
                   AND  ITE.CODLOCALORIG = V_LOCAL_ORIG
            ) > 0
     ORDER BY SF.CODPROD, SF.SERIE;

    IF V_SERIES.COUNT = 0 THEN
        RAISE_APPLICATION_ERROR(-20005, 'Nenhuma série encontrada nos critérios. Nenhuma nota foi gerada.');
    END IF;

    DBMS_OUTPUT.PUT_LINE('Séries selecionadas: ' || V_SERIES.COUNT);

    ---------------------------------------------------------------------------
    -- 1. Valida: cada série precisa ter saldo 1 no local 150 da empresa 1
    ---------------------------------------------------------------------------
    FOR R_SER IN (
        SELECT  TO_NUMBER(SUBSTR(COLUMN_VALUE, 1, INSTR(COLUMN_VALUE, ';') - 1)) AS CODPROD
               ,SUBSTR(COLUMN_VALUE, INSTR(COLUMN_VALUE, ';') + 1)               AS SERIE
          FROM  TABLE(V_SERIES)
    ) LOOP
        SELECT  NVL(SUM(SER.ATUALESTOQUE), 0)
          INTO  V_QTD
          FROM  TGFSER SER
                INNER JOIN TGFITE ITE ON ITE.NUNOTA    = SER.NUNOTA
                                     AND ITE.SEQUENCIA = SER.SEQUENCIA
                                     AND ITE.CODPROD   = SER.CODPROD
         WHERE  SER.CODPROD       = R_SER.CODPROD
           AND  SER.SERIE         = R_SER.SERIE
           AND  ITE.CODEMP        = V_CODEMP
           AND  ITE.CODLOCALORIG  = V_LOCAL_ORIG;

        IF V_QTD <> 1 THEN
            V_ERROS := SUBSTR(V_ERROS || CHR(10) || R_SER.CODPROD || ' / ' || R_SER.SERIE ||
                       ' (saldo no local ' || V_LOCAL_ORIG || ' = ' || V_QTD || ')', 1, 4000);
        END IF;
    END LOOP;

    IF V_ERROS IS NOT NULL THEN
        RAISE_APPLICATION_ERROR(-20001, 'Séries sem saldo 1 no local ' || V_LOCAL_ORIG ||
            '. Nenhuma nota foi gerada:' || V_ERROS);
    END IF;

    SELECT MAX(DHALTER) INTO V_DHTIPOPER FROM TGFTOP WHERE CODTIPOPER = V_CODTIPOPER;

    IF V_DHTIPOPER IS NULL THEN
        RAISE_APPLICATION_ERROR(-20002, 'TOP ' || V_CODTIPOPER || ' não encontrada em TGFTOP.');
    END IF;

    ---------------------------------------------------------------------------
    -- 2. Cabeçalho da transferência (TOP 704)
    ---------------------------------------------------------------------------
    V_NUNOTA := SNK_GET_NUNOTA;

    INSERT INTO TGFCAB (
        NUNOTA, CODEMP, CODCENCUS, NUMNOTA, DTNEG, CODEMPNEGOC, CODPARC, RATEADO, CODVEICULO,
        CODTIPOPER, DHTIPOPER, TIPMOV, CODTIPVENDA, DHTIPVENDA, CODVEND, COMISSAO, CODMOEDA,
        CODOBSPADRAO, VLRSEG, VLRICMSSEG, VLRDESTAQUE, VLRJURO, VLRVENDOR, VLROUTROS, VLREMB,
        VLRICMSEMB, VLRDESCSERV, IPIEMB, TIPIPIEMB, VLRDESCTOT, VLRDESCTOTITEM, VLRFRETE,
        ICMSFRETE, BASEICMSFRETE, TIPFRETE, VLRNOTA, CODPARCTRANSP, QTDVOL, PENDENTE, BASEICMS,
        VLRICMS, BASEIPI, VLRIPI, ISSRETIDO, BASEISS, VLRISS, APROVADO, STATUSNOTA, IRFRETIDO,
        VLRIRF, DTALTER, CODPARCDEST, VLRSUBST, BASESUBSTIT, CODPROJ, NUMCONTRATO, BASEINSS,
        VLRINSS, VLRREPREDTOT, PERCDESC, CODPARCREMETENTE, CODPARCCONSIGNATARIO, CODPARCREDESPACHO,
        CODNAT, TROCO, CODUSUCOMPRADOR, CIF_FOB, OBSERVACAO, CODUSU, CODUSUINC, AD_CODLOCALDEST
    ) VALUES (
        V_NUNOTA, V_CODEMP, 0, 0, TRUNC(SYSDATE), V_CODEMP, V_CODPARC, 'N', 0,
        V_CODTIPOPER, V_DHTIPOPER, 'T', 0, (SELECT MAX(DHALTER) FROM TGFTPV WHERE CODTIPVENDA = 0), 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 'N', 0, 0, 0,
        0, 0, 'S', 0, 0, 0, 'N', 0,
        0, 0, 0, 'N', 0, 0, 'S', 'L', 'N',
        0, SYSDATE, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0,
        0, 0, 0, 'S', 'TRANSFERENCIA DE SERIES DO LOCAL ' || V_LOCAL_ORIG || ' PARA O LOCAL ' || V_LOCAL_DEST,
        V_CODUSU, V_CODUSU, V_LOCAL_DEST
    );

    ---------------------------------------------------------------------------
    -- 3. Itens: 1 por produto (QTDNEG = nº de séries), saída do local 150
    ---------------------------------------------------------------------------
    INSERT INTO TGFITE (
        NUNOTA, SEQUENCIA, CODEMP, CODPROD, CODLOCALORIG, CODCFO, QTDNEG, QTDENTREGUE, QTDCONFERIDA,
        VLRUNIT, VLRCUS, BASEIPI, VLRIPI, BASEICMS, VLRICMS, VLRDESC, BASESUBSTIT, VLRSUBST, PENDENTE,
        CODVOL, ATUALESTOQUE, RESERVA, STATUSNOTA, CODVEND, CODEXEC, FATURAR, VLRREPRED, VLRDESCBONIF, PERCDESC
    )
    SELECT  V_NUNOTA
           ,ROW_NUMBER() OVER (ORDER BY S.CODPROD)
           ,V_CODEMP
           ,S.CODPROD
           ,V_LOCAL_ORIG
           ,0
           ,S.QTD
           ,0
           ,0
           ,NVL(NULLIF(OBTEMCUSTO_SPARK(S.CODPROD, 'S', V_CODEMP, 'S', V_LOCAL_ORIG, 'N', NULL, SYSDATE, 1), 0), 0.01)
           ,0, 0, 0, 0, 0, 0, 0, 0
           ,'N'
           ,PRO.CODVOL
           ,-1
           ,'N'
           ,'L'
           ,0
           ,0
           ,'S'
           ,0
           ,0
           ,0
      FROM  (
                SELECT  TO_NUMBER(SUBSTR(COLUMN_VALUE, 1, INSTR(COLUMN_VALUE, ';') - 1)) AS CODPROD
                       ,COUNT(*) AS QTD
                  FROM  TABLE(V_SERIES)
                 GROUP BY TO_NUMBER(SUBSTR(COLUMN_VALUE, 1, INSTR(COLUMN_VALUE, ';') - 1))
            ) S
            INNER JOIN TGFPRO PRO ON PRO.CODPROD = S.CODPROD;

    -- Espelho (-N) com entrada no local 109: só insere se o banco não gerou
    SELECT COUNT(*) INTO V_QTD_ESP FROM TGFITE WHERE NUNOTA = V_NUNOTA AND SEQUENCIA < 0;

    IF V_QTD_ESP = 0 THEN
        INSERT INTO TGFITE (
            NUNOTA, SEQUENCIA, CODEMP, CODPROD, CODLOCALORIG, CODCFO, QTDNEG, QTDENTREGUE, QTDCONFERIDA,
            VLRUNIT, VLRCUS, BASEIPI, VLRIPI, BASEICMS, VLRICMS, VLRDESC, BASESUBSTIT, VLRSUBST, PENDENTE,
            CODVOL, ATUALESTOQUE, RESERVA, STATUSNOTA, CODVEND, CODEXEC, FATURAR, VLRREPRED, VLRDESCBONIF, PERCDESC
        )
        SELECT  ITE.NUNOTA, -ITE.SEQUENCIA, ITE.CODEMP, ITE.CODPROD, V_LOCAL_DEST, 0, ITE.QTDNEG, 0, 0,
                ITE.VLRUNIT, 0, 0, 0, 0, 0, 0, 0, 0, 'N',
                ITE.CODVOL, 1, 'N', 'L', 0, 0, 'S', 0, 0, 0
          FROM  TGFITE ITE
         WHERE  ITE.NUNOTA = V_NUNOTA
           AND  ITE.SEQUENCIA > 0;
    ELSE
        UPDATE TGFITE
           SET CODLOCALORIG = V_LOCAL_DEST
         WHERE NUNOTA = V_NUNOTA AND SEQUENCIA < 0 AND CODLOCALORIG <> V_LOCAL_DEST;
    END IF;

    ---------------------------------------------------------------------------
    -- 4. Séries (TGFSER): -1 na sequência N e +1 na sequência -N
    ---------------------------------------------------------------------------
    INSERT INTO TGFSER (NUNOTA, CODPROD, SEQUENCIA, SERIE, ATUALESTOQUE, CODUSU, DTALTER)
    SELECT  V_NUNOTA, ITE.CODPROD, ITE.SEQUENCIA, S.SERIE, -1, V_CODUSU, SYSDATE
      FROM  TGFITE ITE
            INNER JOIN (
                SELECT  TO_NUMBER(SUBSTR(COLUMN_VALUE, 1, INSTR(COLUMN_VALUE, ';') - 1)) AS CODPROD
                       ,SUBSTR(COLUMN_VALUE, INSTR(COLUMN_VALUE, ';') + 1)               AS SERIE
                  FROM  TABLE(V_SERIES)
            ) S ON S.CODPROD = ITE.CODPROD
     WHERE  ITE.NUNOTA = V_NUNOTA
       AND  ITE.SEQUENCIA > 0
       AND  NOT EXISTS (SELECT 1 FROM TGFSER X
                         WHERE X.NUNOTA = V_NUNOTA AND X.CODPROD = ITE.CODPROD
                           AND X.SEQUENCIA = ITE.SEQUENCIA AND X.SERIE = S.SERIE);

    INSERT INTO TGFSER (NUNOTA, CODPROD, SEQUENCIA, SERIE, ATUALESTOQUE, CODUSU, DTALTER)
    SELECT  V_NUNOTA, ITE.CODPROD, ITE.SEQUENCIA, S.SERIE, 1, V_CODUSU, SYSDATE
      FROM  TGFITE ITE
            INNER JOIN (
                SELECT  TO_NUMBER(SUBSTR(COLUMN_VALUE, 1, INSTR(COLUMN_VALUE, ';') - 1)) AS CODPROD
                       ,SUBSTR(COLUMN_VALUE, INSTR(COLUMN_VALUE, ';') + 1)               AS SERIE
                  FROM  TABLE(V_SERIES)
            ) S ON S.CODPROD = ITE.CODPROD
     WHERE  ITE.NUNOTA = V_NUNOTA
       AND  ITE.SEQUENCIA < 0
       AND  NOT EXISTS (SELECT 1 FROM TGFSER X
                         WHERE X.NUNOTA = V_NUNOTA AND X.CODPROD = ITE.CODPROD
                           AND X.SEQUENCIA = ITE.SEQUENCIA AND X.SERIE = S.SERIE);

    ---------------------------------------------------------------------------
    -- 5. Reconcilia a quantidade dos itens com as séries gravadas: QTDNEG de
    --    cada item (saída e espelho) = nº de séries da mesma sequência
    ---------------------------------------------------------------------------
    UPDATE TGFITE ITE
       SET ITE.QTDNEG = (SELECT COUNT(*)
                           FROM TGFSER SER
                          WHERE SER.NUNOTA    = ITE.NUNOTA
                            AND SER.CODPROD   = ITE.CODPROD
                            AND SER.SEQUENCIA = ITE.SEQUENCIA)
     WHERE ITE.NUNOTA = V_NUNOTA;

    ---------------------------------------------------------------------------
    -- 6. Conferência: quantidades por item, séries de saída (-1) e entrada (+1)
    ---------------------------------------------------------------------------
    V_ERROS := NULL;

    FOR R_CONF IN (
        SELECT  ITE.SEQUENCIA
               ,ITE.CODPROD
               ,ITE.QTDNEG
               ,ITE.CODLOCALORIG
               ,ITE.ATUALESTOQUE
               ,(SELECT COUNT(*)
                   FROM TABLE(V_SERIES) T
                  WHERE TO_NUMBER(SUBSTR(T.COLUMN_VALUE, 1, INSTR(T.COLUMN_VALUE, ';') - 1)) = ITE.CODPROD) AS QTD_ESPERADA
          FROM  TGFITE ITE
         WHERE  ITE.NUNOTA = V_NUNOTA
    ) LOOP
        IF R_CONF.QTDNEG <> R_CONF.QTD_ESPERADA
           OR R_CONF.CODLOCALORIG <> CASE WHEN R_CONF.SEQUENCIA > 0 THEN V_LOCAL_ORIG ELSE V_LOCAL_DEST END
           OR R_CONF.ATUALESTOQUE <> CASE WHEN R_CONF.SEQUENCIA > 0 THEN -1 ELSE 1 END THEN
            V_ERROS := SUBSTR(V_ERROS || CHR(10) || 'seq ' || R_CONF.SEQUENCIA || ' prod ' || R_CONF.CODPROD ||
                       ': QTDNEG ' || R_CONF.QTDNEG || ' (esperado ' || R_CONF.QTD_ESPERADA ||
                       '), local ' || R_CONF.CODLOCALORIG || ', ATUALESTOQUE ' || R_CONF.ATUALESTOQUE, 1, 4000);
        END IF;
    END LOOP;

    SELECT COUNT(*) INTO V_QTD FROM TGFITE WHERE NUNOTA = V_NUNOTA;

    SELECT  COUNT(DISTINCT SUBSTR(COLUMN_VALUE, 1, INSTR(COLUMN_VALUE, ';') - 1))
      INTO  V_QTD_ESP
      FROM  TABLE(V_SERIES);

    IF V_QTD <> 2 * V_QTD_ESP THEN
        V_ERROS := SUBSTR(V_ERROS || CHR(10) || 'nota com ' || V_QTD || ' itens (esperado ' || (2 * V_QTD_ESP) ||
                   ', 2 por produto)', 1, 4000);
    END IF;

    IF V_ERROS IS NOT NULL THEN
        RAISE_APPLICATION_ERROR(-20004, 'Itens da nota ' || V_NUNOTA || ' divergentes. Nota desfeita:' || V_ERROS);
    END IF;

    SELECT COUNT(*) INTO V_QTD FROM TGFSER WHERE NUNOTA = V_NUNOTA AND ATUALESTOQUE = -1;
    SELECT COUNT(*) INTO V_QTD_ESP FROM TGFSER WHERE NUNOTA = V_NUNOTA AND ATUALESTOQUE = 1;

    IF V_QTD <> V_SERIES.COUNT OR V_QTD_ESP <> V_SERIES.COUNT THEN
        RAISE_APPLICATION_ERROR(-20003, 'Conferência falhou na nota ' || V_NUNOTA ||
            ': esperado ' || V_SERIES.COUNT || ' séries de saída e entrada, obtido ' ||
            V_QTD || ' / ' || V_QTD_ESP || '.');
    END IF;

    DBMS_OUTPUT.PUT_LINE('Nota ' || V_NUNOTA || ' gerada (TOP ' || V_CODTIPOPER || ') com ' ||
        V_SERIES.COUNT || ' séries. Confira e execute COMMIT ou ROLLBACK.');
EXCEPTION
    WHEN OTHERS THEN
        V_SQLERRM   := SQLERRM;
        V_BACKTRACE := DBMS_UTILITY.FORMAT_ERROR_BACKTRACE;
        ROLLBACK;
        LOG_ERRO(
            P_OPERACAO      => 'TRF150-109',
            P_NUNOTA        => V_NUNOTA,
            P_ERR_CODE      => SQLCODE,
            P_ERR_MSG       => V_SQLERRM,
            P_ERR_BACKTRACE => V_BACKTRACE,
            P_CALL_STACK    => DBMS_UTILITY.FORMAT_CALL_STACK
        );
        RAISE_APPLICATION_ERROR(-20010, SUBSTR(
            'Erro na transferência de séries 150 -> 109: ' || V_SQLERRM ||
            ' | Origem: ' || REPLACE(V_BACKTRACE, CHR(10), ' '), 1, 2000));
END;
/

---------------------------------------------------------------------------
-- Conferência (execute antes do COMMIT): substitua :P_NUNOTA pela nota gerada
---------------------------------------------------------------------------
-- SELECT * FROM TGFCAB WHERE NUNOTA = :P_NUNOTA;
-- SELECT * FROM TGFITE WHERE NUNOTA = :P_NUNOTA ORDER BY SEQUENCIA;
-- SELECT * FROM TGFSER WHERE NUNOTA = :P_NUNOTA ORDER BY CODPROD, SEQUENCIA, SERIE;
-- COMMIT;
