/*
    A VAT adjustment in a period without VAT-coded invoices must participate
    in the VAT summary, balance sheet and rebuild calculation path.
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRANSACTION;

DECLARE @AdjustmentPeriod datetime =
(
    SELECT TOP (1) period.StartOn
    FROM App.tbYearPeriod AS period
        JOIN App.tbYear AS year_definition
            ON period.YearNumber = year_definition.YearNumber
    WHERE year_definition.CashStatusCode = 3
      AND NOT EXISTS
      (
          SELECT 1
          FROM Cash.vwTaxVatSummary AS vat
          WHERE vat.StartOn = period.StartOn
      )
    ORDER BY period.StartOn
);

IF @AdjustmentPeriod IS NULL
    THROW 52100, 'The VAT adjustment-only test requires an archived period without VAT rows.', 1;

EXEC Cash.proc_TaxAdjustment
    @StartOn = @AdjustmentPeriod,
    @TaxTypeCode = 1,
    @TaxAdjustment = 123.45,
    @TaxAdjustmentNote = N'VAT adjustment-only regression test';

DECLARE @PostedOn datetime =
(
    SELECT TOP (1) StartOn
    FROM App.tbYearPeriod
    WHERE VatAdjustment = 123.45
      AND VatAdjustmentNote = N'VAT adjustment-only regression test'
    ORDER BY StartOn
);

IF @PostedOn IS NULL
    THROW 52101, 'The VAT adjustment procedure did not record the test adjustment.', 1;

IF NOT EXISTS
(
    SELECT 1
    FROM Cash.vwTaxVatSummary
    WHERE StartOn = @PostedOn
      AND TaxCode = N'ADJ'
      AND vatAdjustment = 123.45
      AND netVatDue = 123.45
)
    THROW 52102, 'An adjustment-only VAT period was omitted from the VAT summary.', 1;

ROLLBACK TRANSACTION;

SELECT N'PASS' AS VatAdjustmentOnlyPeriod;
