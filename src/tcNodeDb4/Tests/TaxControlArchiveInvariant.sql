/*
    Tax-control archive-horizon regression.

    The accounting statements must carry matching historical liabilities and
    payments even when the contributing years are archived. All fixture
    changes are rolled back.
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (SELECT 1 FROM App.tbYear WHERE CashStatusCode = 3)
    THROW 52030, 'TaxControlArchiveInvariant requires at least one archived year.', 1;

DECLARE
    @CorporationTaxBefore decimal(38,5),
    @CorporationTaxExposed decimal(38,5),
    @VatBefore decimal(38,5),
    @VatExposed decimal(38,5);

SELECT TOP (1) @CorporationTaxBefore = Balance
FROM Cash.vwTaxBizStatement
ORDER BY StartOn DESC, TaxDue DESC;

SELECT TOP (1) @VatBefore = Balance
FROM Cash.vwTaxVatStatement
ORDER BY RowNumber DESC;

BEGIN TRAN TaxControlArchiveInvariant;

UPDATE App.tbYear
SET CashStatusCode = 2
WHERE CashStatusCode = 3;

SELECT TOP (1) @CorporationTaxExposed = Balance
FROM Cash.vwTaxBizStatement
ORDER BY StartOn DESC, TaxDue DESC;

SELECT TOP (1) @VatExposed = Balance
FROM Cash.vwTaxVatStatement
ORDER BY RowNumber DESC;

IF COALESCE(@CorporationTaxExposed, 0) <> COALESCE(@CorporationTaxBefore, 0)
BEGIN
    ROLLBACK TRAN TaxControlArchiveInvariant;
    THROW 52031, 'Corporation Tax control balance changed when archived years were exposed.', 1;
END;

IF COALESCE(@VatExposed, 0) <> COALESCE(@VatBefore, 0)
BEGIN
    ROLLBACK TRAN TaxControlArchiveInvariant;
    THROW 52032, 'VAT control balance changed when archived years were exposed.', 1;
END;

ROLLBACK TRAN TaxControlArchiveInvariant;

SELECT
    CorporationTaxBalance = @CorporationTaxBefore,
    VatBalance = @VatBefore,
    ArchiveInvariant = CONVERT(bit, 1);
