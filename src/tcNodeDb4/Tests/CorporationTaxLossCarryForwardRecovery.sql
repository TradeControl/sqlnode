/*
    Corporation Tax loss creation and recovery scenario.

    The ordinary synthetic project graph is retained. Only the selling prices
    of root sales projects in the first generated financial year are reduced;
    subsequent years use the established prices. This proves that a genuine
    trading loss is carried forward and consumed by a later profitable year.

    Destructive when @Apply = 1. Run only against the disposable local company
    MIN-tree database named below. The default dry run makes the intended
    mutation visible before the node is reset.
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @Apply bit = 0;
DECLARE @ExpectedDatabase sysname = N'tcNodeDb4-COMIPFVT1-COMIN26';
DECLARE @AsOfDate date = CONVERT(date, '20261127');
DECLARE @FirstYearPriceRatio decimal(18,7) = 0.9300000;

IF DB_NAME() <> @ExpectedDatabase
    THROW 51430, 'The CT loss-recovery scenario is restricted to the disposable local company MIN-tree database.', 1;

IF @Apply = 0
BEGIN
    SELECT DatabaseName = DB_NAME(),
           InstalledBuild = App.fnVersion(),
           ApplyChanges = @Apply,
           TemplateCode = N'COSTD26',
           PriceRatio = CONVERT(decimal(18,7), 1.0000000),
           FirstYearPriceRatio = @FirstYearPriceRatio,
           CompletedYearCount = 2,
           FinancialMonth = 7,
           AsOfDate = @AsOfDate,
           Result = N'DRY RUN - set @Apply = 1 after confirming the recovery point.';
    RETURN;
END;

EXEC App.proc_DatasetSyntheticMIS
    @IsCompany = 1,
    @IsVatRegistered = 1,
    @PriceRatio = 1.0000000,
    @FirstYearPriceRatio = @FirstYearPriceRatio,
    @UseStdCompanyTemplate = 1,
    @CompletedYearCount = 2,
    @FinancialMonth = 7,
    @AsOfDate = @AsOfDate;

DECLARE @CategoryVersionId nvarchar(10) =
(
    SELECT CategoryVersionId
    FROM App.tbOptions
);

SELECT ScenarioSequence = ROW_NUMBER() OVER (ORDER BY liability.YearNumber),
       liability.*
INTO #CompletedLiability
FROM Cash.fnTaxCorpLiabilityUKByVersion(@CategoryVersionId) liability
WHERE liability.PeriodEnd < @AsOfDate;

IF (SELECT COUNT(*) FROM #CompletedLiability) <> 2
    THROW 51431, 'The CT loss-recovery scenario did not produce exactly two completed financial years.', 1;

IF NOT EXISTS
(
    SELECT 1
    FROM #CompletedLiability
    WHERE ScenarioSequence = 1
      AND AccountingResult < 0
      AND TaxableResultBeforeRelief < 0
      AND OpeningLoss = 0
      AND LossCreated = -TaxableResultBeforeRelief
      AND ClosingLoss = LossCreated
      AND TaxableTotalProfits = 0
      AND TaxDue = 0
)
    THROW 51432, 'The first completed year did not create the expected zero-tax trading loss.', 1;

IF NOT EXISTS
(
    SELECT 1
    FROM #CompletedLiability recovery
    JOIN #CompletedLiability loss_year
      ON loss_year.ScenarioSequence = 1
    WHERE recovery.ScenarioSequence = 2
      AND recovery.AccountingResult > 0
      AND recovery.TaxableResultBeforeRelief > 0
      AND recovery.OpeningLoss = loss_year.ClosingLoss
      AND recovery.LossCreated = 0
      AND recovery.LossUsed = loss_year.ClosingLoss
      AND recovery.ClosingLoss = 0
      AND recovery.TaxableTotalProfits = recovery.TaxableResultBeforeRelief - recovery.LossUsed
      AND recovery.TaxableTotalProfits > 0
      AND recovery.TaxDue > 0
)
    THROW 51433, 'The second completed year did not consume the opening loss and leave a taxable profit.', 1;

IF EXISTS
(
    SELECT YearNumber, OpeningLoss, LossCreated, LossUsed, ClosingLoss,
           TaxableTotalProfits, TaxBeforeMarginalRelief, MarginalRelief,
           BusinessTaxAdjustment, TaxDue
    FROM #CompletedLiability

    EXCEPT

    SELECT YearNumber, OpeningLoss, LossCreated, LossUsed, ClosingLoss,
           TaxableProfitAfterRelief, TaxBeforeRelief, TaxReliefApplied * -1,
           BusinessTaxAdjustment, TaxDue
    FROM Cash.vwTaxBizComputationByYear
    WHERE PeriodEnd < @AsOfDate
)
OR EXISTS
(
    SELECT YearNumber, OpeningLoss, LossCreated, LossUsed, ClosingLoss,
           TaxableProfitAfterRelief, TaxBeforeRelief, TaxReliefApplied * -1,
           BusinessTaxAdjustment, TaxDue
    FROM Cash.vwTaxBizComputationByYear
    WHERE PeriodEnd < @AsOfDate

    EXCEPT

    SELECT YearNumber, OpeningLoss, LossCreated, LossUsed, ClosingLoss,
           TaxableTotalProfits, TaxBeforeMarginalRelief, MarginalRelief,
           BusinessTaxAdjustment, TaxDue
    FROM #CompletedLiability
)
    THROW 51434, 'The active annual computation differs from the version-explicit loss-recovery projection.', 1;

IF EXISTS
(
    SELECT 1
    FROM Cash.fnEquityReconciliationByYearByVersion(@CategoryVersionId) bridge
    JOIN #CompletedLiability liability
      ON liability.YearNumber = bridge.YearNumber
    WHERE ABS(bridge.Variance) > 0.10
       OR ABS(bridge.OpeningLossesCarriedForward - liability.OpeningLoss) > 0.01
       OR ABS(bridge.ClosingLossesCarriedForward - liability.ClosingLoss) > 0.01
)
    THROW 51435, 'The loss-recovery scenario does not reconcile through the Equity Bridge.', 1;

SELECT DatabaseName = DB_NAME(),
       InstalledBuild = App.fnVersion(),
       CategoryVersionId = @CategoryVersionId,
       FirstYearPriceRatio = @FirstYearPriceRatio,
       LossYear = MIN(CASE WHEN ScenarioSequence = 1 THEN Description END),
       RecoveryYear = MIN(CASE WHEN ScenarioSequence = 2 THEN Description END),
       LossCreated = SUM(CASE WHEN ScenarioSequence = 1 THEN LossCreated ELSE 0 END),
       LossUsed = SUM(CASE WHEN ScenarioSequence = 2 THEN LossUsed ELSE 0 END),
       RecoveryYearTaxDue = SUM(CASE WHEN ScenarioSequence = 2 THEN TaxDue ELSE 0 END),
       Result = N'PASS'
FROM #CompletedLiability;

SELECT ScenarioSequence,
       YearNumber,
       Description,
       AccountingResult,
       RelevantDistributions,
       TaxableResultBeforeRelief,
       OpeningLoss,
       LossCreated,
       LossUsed,
       ClosingLoss,
       TaxableTotalProfits,
       TaxBeforeMarginalRelief,
       MarginalRelief,
       TaxDue
FROM #CompletedLiability
ORDER BY ScenarioSequence;
