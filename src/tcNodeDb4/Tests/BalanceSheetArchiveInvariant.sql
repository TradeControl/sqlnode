/*
    Balance-sheet and Equity Bridge archive-horizon regression.

    The test exposes archived years to establish a complete baseline, then
    archives every year except the latest in sequence. Remaining annual and
    monthly results must be identical to that baseline. All changes roll back.
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF (SELECT COUNT(*) FROM App.tbYear) < 2
    THROW 52040, 'BalanceSheetArchiveInvariant requires at least two financial years.', 1;

BEGIN TRAN BalanceSheetArchiveInvariant;
BEGIN TRY
    UPDATE App.tbYear
    SET CashStatusCode = 2
    WHERE CashStatusCode = 3;

    UPDATE App.tbYearPeriod
    SET CashStatusCode = 2
    WHERE CashStatusCode = 3;

    SELECT
        YearNumber,
        Description,
        OpeningCapital,
        ClosingCapital,
        Profit,
        BusinessTax,
        ProfitAfterTax,
        TaxCarry,
        CapitalMovement,
        OpeningSubjectPosition,
        OpeningAccountPosition,
        OpeningLossesCarriedForward,
        ClosingLossesCarriedForward,
        LossesCarriedForwardDelta,
        CapitalDelta,
        Variance
    INTO #EquityBaseline
    FROM Cash.vwEquityReconciliationByYear;

    SELECT
        AssetCode,
        AssetName,
        CashPolarityCode,
        LiquidityLevel,
        StartOn,
        YearNumber,
        MonthNumber,
        Balance
    INTO #BalanceSheetBaseline
    FROM Cash.vwBalanceSheet;

    SELECT StartOn, TaxDue, TaxPaid, Balance
    INTO #CorporationTaxBaseline
    FROM Cash.vwTaxBizStatement;

    SELECT StartOn, VatDue, VatPaid, Balance
    INTO #VatBaseline
    FROM Cash.vwTaxVatStatement;

    CREATE TABLE #Results
    (
        ArchivedYear smallint NOT NULL,
        VisibleYears int NOT NULL,
        EquityMismatches int NOT NULL,
        BalanceSheetMismatches int NOT NULL,
        CorporationTaxMismatches int NOT NULL,
        VatMismatches int NOT NULL,
        DuplicateBalanceSheetPeriods int NOT NULL,
        FailedEquityYears int NOT NULL
    );

    DECLARE
        @YearNumber smallint =
        (
            SELECT MIN(YearNumber)
            FROM App.tbYear
            WHERE CashStatusCode BETWEEN 1 AND 2
        ),
        @FinalYearNumber smallint =
        (
            SELECT MAX(YearNumber)
            FROM App.tbYear
            WHERE CashStatusCode BETWEEN 1 AND 2
        ),
        @VisibleStartOn datetime;

    WHILE @YearNumber < @FinalYearNumber
    BEGIN
        UPDATE App.tbYear
        SET CashStatusCode = 3
        WHERE YearNumber = @YearNumber;

        UPDATE App.tbYearPeriod
        SET CashStatusCode = 3
        WHERE YearNumber = @YearNumber;

        SELECT @VisibleStartOn = MIN(period.StartOn)
        FROM App.tbYear AS year_definition
            JOIN App.tbYearPeriod AS period
                ON year_definition.YearNumber = period.YearNumber
        WHERE year_definition.CashStatusCode < 3;

        INSERT #Results
        SELECT
            @YearNumber,
            (SELECT COUNT(*) FROM Cash.vwEquityReconciliationByYear),
            (
                SELECT COUNT(*)
                FROM
                (
                    SELECT * FROM Cash.vwEquityReconciliationByYear
                    EXCEPT
                    SELECT * FROM #EquityBaseline WHERE YearNumber > @YearNumber

                    UNION ALL

                    SELECT * FROM #EquityBaseline WHERE YearNumber > @YearNumber
                    EXCEPT
                    SELECT * FROM Cash.vwEquityReconciliationByYear
                ) AS differences
            ),
            (
                SELECT COUNT(*)
                FROM
                (
                    SELECT
                        AssetCode, AssetName, CashPolarityCode, LiquidityLevel,
                        StartOn, YearNumber, MonthNumber, Balance
                    FROM Cash.vwBalanceSheet
                    EXCEPT
                    SELECT
                        AssetCode, AssetName, CashPolarityCode, LiquidityLevel,
                        StartOn, YearNumber, MonthNumber, Balance
                    FROM #BalanceSheetBaseline
                    WHERE StartOn >= @VisibleStartOn

                    UNION ALL

                    SELECT
                        AssetCode, AssetName, CashPolarityCode, LiquidityLevel,
                        StartOn, YearNumber, MonthNumber, Balance
                    FROM #BalanceSheetBaseline
                    WHERE StartOn >= @VisibleStartOn
                    EXCEPT
                    SELECT
                        AssetCode, AssetName, CashPolarityCode, LiquidityLevel,
                        StartOn, YearNumber, MonthNumber, Balance
                    FROM Cash.vwBalanceSheet
                ) AS differences
            ),
            (
                SELECT COUNT(*)
                FROM
                (
                    SELECT StartOn, TaxDue, TaxPaid, Balance
                    FROM Cash.vwTaxBizStatement
                    EXCEPT
                    SELECT StartOn, TaxDue, TaxPaid, Balance
                    FROM #CorporationTaxBaseline
                    WHERE StartOn >= @VisibleStartOn

                    UNION ALL

                    SELECT StartOn, TaxDue, TaxPaid, Balance
                    FROM #CorporationTaxBaseline
                    WHERE StartOn >= @VisibleStartOn
                    EXCEPT
                    SELECT StartOn, TaxDue, TaxPaid, Balance
                    FROM Cash.vwTaxBizStatement
                ) AS differences
            ),
            (
                SELECT COUNT(*)
                FROM
                (
                    SELECT StartOn, VatDue, VatPaid, Balance
                    FROM Cash.vwTaxVatStatement
                    EXCEPT
                    SELECT StartOn, VatDue, VatPaid, Balance
                    FROM #VatBaseline
                    WHERE StartOn >= @VisibleStartOn

                    UNION ALL

                    SELECT StartOn, VatDue, VatPaid, Balance
                    FROM #VatBaseline
                    WHERE StartOn >= @VisibleStartOn
                    EXCEPT
                    SELECT StartOn, VatDue, VatPaid, Balance
                    FROM Cash.vwTaxVatStatement
                ) AS differences
            ),
            (
                SELECT COUNT(*)
                FROM
                (
                    SELECT AssetCode, AssetName, CashPolarityCode, StartOn
                    FROM Cash.vwBalanceSheet
                    GROUP BY AssetCode, AssetName, CashPolarityCode, StartOn
                    HAVING COUNT(*) > 1
                ) AS duplicates
            ),
            (
                SELECT COUNT(*)
                FROM Cash.vwEquityReconciliationByYear
                WHERE ABS(Variance) > 0.10
            );

        SELECT @YearNumber = MIN(YearNumber)
        FROM App.tbYear
        WHERE YearNumber > @YearNumber;
    END;

    SELECT *,
        Result = CASE
            WHEN EquityMismatches = 0
             AND BalanceSheetMismatches = 0
             AND CorporationTaxMismatches = 0
             AND VatMismatches = 0
             AND DuplicateBalanceSheetPeriods = 0
             AND FailedEquityYears = 0
                THEN N'PASS'
            ELSE N'FAIL'
        END
    FROM #Results
    ORDER BY ArchivedYear;

    IF EXISTS
    (
        SELECT 1
        FROM #Results
        WHERE EquityMismatches <> 0
           OR BalanceSheetMismatches <> 0
           OR CorporationTaxMismatches <> 0
           OR VatMismatches <> 0
           OR DuplicateBalanceSheetPeriods <> 0
           OR FailedEquityYears <> 0
    )
        THROW 52041, 'Accounting results changed across the archive horizon.', 1;

    ROLLBACK TRAN BalanceSheetArchiveInvariant;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRAN BalanceSheetArchiveInvariant;
    THROW;
END CATCH;
