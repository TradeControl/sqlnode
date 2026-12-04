CREATE PROCEDURE App.proc_PeriodClose
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @CurrentStatusCode smallint = 1;
    DECLARE @ClosedStatusCode smallint = 2;
    DECLARE @StartOn datetime;
    DECLARE @YearNumber smallint;

    BEGIN TRY
        SELECT
            @StartOn = active_period.StartOn,
            @YearNumber = active_period.YearNumber
        FROM App.fnActivePeriod() AS active_period;

        IF @StartOn IS NULL
            THROW 51001, 'Period End cannot run because no active accounting period exists.', 1;

        -- Bring the period table up to date before replacing the active period values.
        EXEC Cash.proc_GeneratePeriods;

        BEGIN TRANSACTION;

        UPDATE Cash.tbPeriod
        SET
            InvoiceValue = 0,
            InvoiceTax = 0
        WHERE StartOn = @StartOn;

        WITH invoice_entries AS
        (
            SELECT
                invoice.CashCode,
                invoice.StartOn,
                category.CashPolarityCode,
                SUM(invoice.InvoiceValue) AS InvoiceValue,
                SUM(invoice.TaxValue) AS TaxValue
            FROM Invoice.vwRegisterDetail AS invoice
                JOIN Cash.vwCodeActive AS cash_code
                    ON invoice.CashCode = cash_code.CashCode
                JOIN Cash.vwCategoryActive AS category
                    ON cash_code.CategoryCode = category.CategoryCode
            WHERE invoice.StartOn = @StartOn
            GROUP BY
                invoice.CashCode,
                invoice.StartOn,
                category.CashPolarityCode
        ),
        invoice_summary AS
        (
            SELECT
                CashCode,
                StartOn,
                CASE CashPolarityCode
                    WHEN 0 THEN InvoiceValue * -1
                    ELSE InvoiceValue
                END AS InvoiceValue,
                CASE CashPolarityCode
                    WHEN 0 THEN TaxValue * -1
                    ELSE TaxValue
                END AS TaxValue
            FROM invoice_entries
        )
        UPDATE period
        SET
            period.InvoiceValue = summary.InvoiceValue,
            period.InvoiceTax = summary.TaxValue
        FROM Cash.tbPeriod AS period
            JOIN invoice_summary AS summary
                ON period.CashCode = summary.CashCode
                AND period.StartOn = summary.StartOn;

        WITH asset_entries AS
        (
            SELECT
                payment.CashCode,
                accounting_period.StartOn,
                CASE cash_category.CashPolarityCode
                    WHEN 0 THEN (payment.PaidInValue - payment.PaidOutValue) * -1
                    ELSE payment.PaidInValue - payment.PaidOutValue
                END AS AssetValue
            FROM Cash.tbPayment AS payment
                JOIN Subject.tbAccount AS account
                    ON payment.AccountCode = account.AccountCode
                JOIN Cash.vwCodeActive AS cash_code
                    ON payment.CashCode = cash_code.CashCode
                JOIN Cash.vwCategoryActive AS cash_category
                    ON cash_code.CategoryCode = cash_category.CategoryCode
                CROSS APPLY
                (
                    SELECT TOP (1) year_period.StartOn
                    FROM App.tbYearPeriod AS year_period
                    WHERE year_period.StartOn <= payment.PaidOn
                    ORDER BY year_period.StartOn DESC
                ) AS accounting_period
            WHERE account.AccountTypeCode = 2
                AND payment.PaymentStatusCode = 1
                AND payment.PaidOn >= @StartOn
        ),
        asset_summary AS
        (
            SELECT
                CashCode,
                StartOn,
                SUM(AssetValue) AS AssetValue
            FROM asset_entries
            WHERE StartOn = @StartOn
            GROUP BY
                CashCode,
                StartOn
        )
        UPDATE period
        SET period.InvoiceValue = summary.AssetValue
        FROM Cash.tbPeriod AS period
            JOIN asset_summary AS summary
                ON period.CashCode = summary.CashCode
                AND period.StartOn = summary.StartOn;

        UPDATE App.tbYearPeriod
        SET CashStatusCode = @ClosedStatusCode
        WHERE StartOn = @StartOn;

        IF NOT EXISTS
        (
            SELECT 1
            FROM App.tbYearPeriod
            WHERE YearNumber = @YearNumber
                AND CashStatusCode < @ClosedStatusCode
        )
        BEGIN
            UPDATE App.tbYear
            SET CashStatusCode = @ClosedStatusCode
            WHERE YearNumber = @YearNumber;
        END;

        WITH next_period AS
        (
            SELECT
                active_period.YearNumber,
                active_period.MonthNumber
            FROM App.fnActivePeriod() AS active_period
        )
        UPDATE year_period
        SET year_period.CashStatusCode = @CurrentStatusCode
        FROM App.tbYearPeriod AS year_period
            JOIN next_period
                ON year_period.YearNumber = next_period.YearNumber
                AND year_period.MonthNumber = next_period.MonthNumber;

        WITH next_period AS
        (
            SELECT active_period.YearNumber
            FROM App.fnActivePeriod() AS active_period
        )
        UPDATE year_record
        SET year_record.CashStatusCode = @CurrentStatusCode
        FROM App.tbYear AS year_record
            JOIN next_period
                ON year_record.YearNumber = next_period.YearNumber;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        EXEC App.proc_ErrorLog;
    END CATCH;
END;
