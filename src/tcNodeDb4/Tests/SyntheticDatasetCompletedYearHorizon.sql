/*
    Synthetic MIS completed-year horizon regression.

    Run against a completed App.proc_DatasetSyntheticMIS generation. The test
    is read-only: it does not build or reset the node.
*/
SET NOCOUNT ON;

DECLARE
    @ExpectedCompletedYears smallint = 3,
    @Tolerance decimal(18, 5) = 0.10;

IF NOT EXISTS
(
    SELECT 1
    FROM App.tbOptions AS options
    JOIN Cash.tbCategoryVersion AS version
      ON version.VersionId = options.CategoryVersionId
    WHERE version.VersionStatusCode IN (1, 2)
)
    THROW 52002, 'Synthetic dataset has no active commissioned Category Tree.', 1;

DECLARE @CompletedYears TABLE
(
    SequenceNumber int NOT NULL,
    YearNumber smallint NOT NULL,
    PeriodStart date NOT NULL,
    PeriodEnd date NOT NULL
);

INSERT INTO @CompletedYears (SequenceNumber, YearNumber, PeriodStart, PeriodEnd)
SELECT
    ROW_NUMBER() OVER (ORDER BY y.YearNumber),
    y.YearNumber,
    MIN(CONVERT(date, yp.StartOn)),
    EOMONTH(MAX(CONVERT(date, yp.StartOn)))
FROM App.tbYear y
JOIN App.tbYearPeriod yp ON yp.YearNumber = y.YearNumber
WHERE y.CashStatusCode = 2
GROUP BY y.YearNumber;

IF (SELECT COUNT(*) FROM @CompletedYears) <> @ExpectedCompletedYears
    THROW 51992, 'Synthetic dataset does not contain the expected number of completed years.', 1;

IF EXISTS
(
    SELECT 1
    FROM @CompletedYears current_year
    JOIN @CompletedYears prior_year
      ON prior_year.SequenceNumber = current_year.SequenceNumber - 1
    WHERE current_year.YearNumber <> prior_year.YearNumber + 1
       OR current_year.PeriodStart <> DATEADD(day, 1, prior_year.PeriodEnd)
)
    THROW 51993, 'Synthetic completed years are not consecutive.', 1;

IF EXISTS
(
    SELECT 1
    FROM Cash.vwEquityReconciliationByYear bridge
    JOIN @CompletedYears completed ON completed.YearNumber = bridge.YearNumber
    WHERE ABS(bridge.Variance) > @Tolerance
)
    THROW 51994, 'Synthetic completed-year Equity Bridge exceeds tolerance.', 1;

DECLARE
    @VehicleGrossCost decimal(18, 5),
    @VehicleCapitalValue decimal(18, 5),
    @VehicleTaxRate decimal(18, 4),
    @VehicleTaxDecimals smallint;

SELECT @VehicleGrossCost = PaidOutValue
FROM Cash.tbPayment
WHERE PaymentReference = N'White Van';

SELECT @VehicleCapitalValue = PaidInValue
FROM Cash.tbPayment
WHERE PaymentReference = N'White Van (Capitalised)';

SELECT
    @VehicleTaxRate = TaxRate,
    @VehicleTaxDecimals = Decimals
FROM App.tbTaxCode
WHERE TaxCode = N'T1';

IF (SELECT COUNT(*) FROM Cash.tbPayment WHERE PaymentReference = N'White Van') <> 1
   OR (SELECT COUNT(*) FROM Cash.tbPayment WHERE PaymentReference = N'White Van (Capitalised)') <> 1
   OR @VehicleGrossCost IS NULL
   OR @VehicleCapitalValue IS NULL
   OR @VehicleTaxRate IS NULL
   OR @VehicleTaxDecimals IS NULL
    THROW 51999, 'Synthetic White Van accounting evidence is incomplete.', 1;

DECLARE @ExpectedVehicleCapitalValue decimal(18, 5) =
    CASE
        WHEN @VehicleTaxRate > 0
            THEN CAST(ROUND(@VehicleGrossCost / (1 + @VehicleTaxRate), @VehicleTaxDecimals) AS decimal(18, 5))
        ELSE @VehicleGrossCost
    END;

IF @VehicleCapitalValue <> @ExpectedVehicleCapitalValue
    THROW 52000, 'Synthetic White Van was not capitalised at its recoverable-VAT net value.', 1;

DECLARE @ExpectedVehicleWriteOff decimal(18, 5) =
    CAST(@ExpectedVehicleCapitalValue * 0.20 AS decimal(18, 5));

IF (SELECT COUNT(*) FROM Cash.tbPayment WHERE PaymentReference = N'Depreciation - White Van') <> 5
   OR EXISTS
   (
       SELECT 1
       FROM Cash.tbPayment
       WHERE PaymentReference = N'Depreciation - White Van'
         AND PaidOutValue <> @ExpectedVehicleWriteOff
   )
    THROW 52001, 'Synthetic White Van depreciation is not based on its capitalised value.', 1;

IF EXISTS
(
    SELECT 1
    FROM Subject.tbAccount equipment
    WHERE equipment.CashCode = N'CC-DEPRC'
      AND equipment.AccountClosed = 0
)
AND EXISTS
(
    SELECT 1
    FROM Cash.tbPayment depreciation
    JOIN Subject.tbAccount account
      ON account.AccountCode = depreciation.AccountCode
    WHERE depreciation.PaymentReference = N'Depreciation - White Van'
      AND account.CashCode <> N'CC-DEPRJ'
)
    THROW 52002, 'Synthetic MIN depreciation was not posted to the equipment-adjustment account.', 1;

IF EXISTS
(
    SELECT 1
    FROM @CompletedYears completed
    CROSS APPLY Cash.fnTaxBizBalanceSheetUK(N'UK-CO-ACCTS-2026', completed.PeriodEnd) projection
    WHERE projection.ValidationStatus <> N'Ready'
)
    THROW 51995, 'A synthetic completed-year statutory balance-sheet projection is not ready.', 1;

IF NOT EXISTS
(
    SELECT 1
    FROM Object.tbFlow parent_flow
    JOIN Object.tbFlow child_flow ON child_flow.ParentCode = parent_flow.ChildCode
)
    THROW 51996, 'The synthetic dataset does not contain a multi-level Object/BOM flow.', 1;

IF NOT EXISTS
(
    SELECT 1
    FROM Project.tbFlow parent_flow
    JOIN Project.tbFlow child_flow ON child_flow.ParentProjectCode = parent_flow.ChildProjectCode
)
    THROW 51997, 'The synthetic dataset does not contain a multi-level Project flow.', 1;

IF EXISTS
(
    SELECT 1
    FROM @CompletedYears completed
    WHERE NOT EXISTS
        (SELECT 1 FROM Project.tbProject project WHERE project.ActionOn BETWEEN completed.PeriodStart AND completed.PeriodEnd)
       OR NOT EXISTS
        (SELECT 1 FROM Invoice.tbInvoice invoice WHERE invoice.InvoicedOn BETWEEN completed.PeriodStart AND completed.PeriodEnd)
       OR NOT EXISTS
        (SELECT 1 FROM Cash.tbPayment payment WHERE payment.PaidOn BETWEEN completed.PeriodStart AND completed.PeriodEnd)
)
    THROW 51998, 'A synthetic completed year is missing Project, invoice or payment activity.', 1;

SELECT
    completed.SequenceNumber,
    completed.YearNumber,
    completed.PeriodStart,
    completed.PeriodEnd,
    bridge.OpeningCapital,
    bridge.ClosingCapital,
    bridge.Profit,
    bridge.BusinessTax,
    bridge.ProfitAfterTax,
    bridge.CapitalMovement,
    bridge.CapitalDelta,
    bridge.Variance,
    Projects = (SELECT COUNT(*) FROM Project.tbProject project
        WHERE project.ActionOn BETWEEN completed.PeriodStart AND completed.PeriodEnd),
    Invoices = (SELECT COUNT(*) FROM Invoice.tbInvoice invoice
        WHERE invoice.InvoicedOn BETWEEN completed.PeriodStart AND completed.PeriodEnd),
    Payments = (SELECT COUNT(*) FROM Cash.tbPayment payment
        WHERE payment.PaidOn BETWEEN completed.PeriodStart AND completed.PeriodEnd)
FROM @CompletedYears completed
JOIN Cash.vwEquityReconciliationByYear bridge ON bridge.YearNumber = completed.YearNumber
ORDER BY completed.SequenceNumber;

SELECT
    ObjectFlows = (SELECT COUNT(*) FROM Object.tbFlow),
    MultiLevelObjectLinks =
    (
        SELECT COUNT(*)
        FROM Object.tbFlow parent_flow
        JOIN Object.tbFlow child_flow ON child_flow.ParentCode = parent_flow.ChildCode
    ),
    ProjectFlows = (SELECT COUNT(*) FROM Project.tbFlow),
    MultiLevelProjectLinks =
    (
        SELECT COUNT(*)
        FROM Project.tbFlow parent_flow
        JOIN Project.tbFlow child_flow ON child_flow.ParentProjectCode = parent_flow.ChildProjectCode
    );
