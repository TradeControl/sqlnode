/*
    Filing-only UK Corporation Tax liability for the exceptional first
    accounts period which begins on incorporation and exceeds twelve months.

    This function is deliberately parameterised and is not referenced by the
    annual planning, accrual, statement or What-if projections.  The caller
    must establish the first-accounts/incorporation boundary and invoke the
    function for each allocated CT period in sequence, passing the preceding
    period's closing loss as @OpeningLoss.
*/
CREATE FUNCTION Cash.fnTaxCorpFirstAccountsLiabilityUKByVersion
(
    @CategoryVersionId nvarchar(10),
    @PeriodStart date,
    @PeriodEnd date,
    @OpeningLoss decimal(38,5)
)
RETURNS TABLE
AS
RETURN
(
WITH annual_context AS
(
    SELECT liability.*
    FROM Cash.fnTaxCorpLiabilityUKByVersion(@CategoryVersionId) liability
    WHERE liability.PeriodStart <= @PeriodEnd
      AND liability.PeriodEnd >= @PeriodStart
), context_summary AS
(
    SELECT
        ContextCount = COUNT_BIG(*),
        JurisdictionCode = MIN(JurisdictionCode),
        JurisdictionCodeMaximum = MAX(JurisdictionCode),
        TaxSourceCode = MIN(TaxSourceCode),
        TaxSourceCodeMaximum = MAX(TaxSourceCode),
        ReportingProfileCode = MIN(ReportingProfileCode),
        ReportingProfileCodeMaximum = MAX(ReportingProfileCode),
        AssociatedCompanyCount = MIN(AssociatedCompanyCount),
        AssociatedCompanyCountMaximum = MAX(AssociatedCompanyCount),
        MainRate = MIN(MainRate),
        MainRateMaximum = MAX(MainRate),
        SmallProfitsRate = MIN(SmallProfitsRate),
        SmallProfitsRateMaximum = MAX(SmallProfitsRate),
        MarginalReliefFraction = MIN(MarginalReliefFraction),
        MarginalReliefFractionMaximum = MAX(MarginalReliefFraction),
        LowerLimit = MIN(LowerLimit),
        LowerLimitMaximum = MAX(LowerLimit),
        UpperLimit = MIN(UpperLimit),
        UpperLimitMaximum = MAX(UpperLimit),
        IsProvisional = CONVERT(bit, MAX(CONVERT(int, IsProvisional))),
        RateFindingCount = SUM(CASE WHEN RateFindingCode IS NULL THEN 0 ELSE 1 END),
        ProfileFindingCount = SUM(CASE WHEN ProfileFindingCode IS NULL THEN 0 ELSE 1 END)
    FROM annual_context
), profit_codes AS
(
    SELECT CashCode, CashTypeCode, CashPolarityCode
    FROM App.fnTaxBizCashCodesByVersion(@CategoryVersionId)
), distribution_codes AS
(
    SELECT DISTINCT mapping.CashCode
    FROM context_summary context
    JOIN Cash.fnTaxTagCashCodeByVersion(@CategoryVersionId) mapping
      ON mapping.TaxSourceCode = context.TaxSourceCode
     AND mapping.TagCode = N'RelevantDistributions'
), depreciation_codes AS
(
    SELECT DISTINCT mapping.CashCode
    FROM context_summary context
    JOIN Cash.fnTaxTagCashCodeByVersion(@CategoryVersionId) mapping
      ON mapping.TaxSourceCode = context.TaxSourceCode
     AND mapping.TagCode = N'AddBacks.AccountingDepreciation'
), invoice_lines AS
(
    SELECT project.CashCode,
           InvoiceValue = CONVERT(decimal(38,5), CASE invoice_type.CashPolarityCode
               WHEN 0 THEN project.InvoiceValue * -1 ELSE project.InvoiceValue END)
    FROM Invoice.tbProject project
    JOIN Invoice.tbInvoice invoice ON invoice.InvoiceNumber = project.InvoiceNumber
    JOIN Invoice.tbType invoice_type ON invoice_type.InvoiceTypeCode = invoice.InvoiceTypeCode
    WHERE CONVERT(date, invoice.InvoicedOn) BETWEEN @PeriodStart AND @PeriodEnd

    UNION ALL

    SELECT item.CashCode,
           InvoiceValue = CONVERT(decimal(38,5), CASE invoice_type.CashPolarityCode
               WHEN 0 THEN item.InvoiceValue * -1 ELSE item.InvoiceValue END)
    FROM Invoice.tbItem item
    JOIN Invoice.tbInvoice invoice ON invoice.InvoiceNumber = item.InvoiceNumber
    JOIN Invoice.tbType invoice_type ON invoice_type.InvoiceTypeCode = invoice.InvoiceTypeCode
    WHERE CONVERT(date, invoice.InvoicedOn) BETWEEN @PeriodStart AND @PeriodEnd
), asset_account_lines AS
(
    -- Asset-account postings do not pass through Invoice.tbItem. Include the
    -- exact posted transaction dates so capitalisation and depreciation are
    -- allocated to the correct CT period without changing the annual model.
    SELECT payment.CashCode,
           InvoiceValue = CONVERT(decimal(38,5), payment.PaidInValue - payment.PaidOutValue)
    FROM Cash.tbPayment payment
    JOIN Subject.tbAccount account ON account.AccountCode = payment.AccountCode
    WHERE account.AccountTypeCode = 2
      AND payment.PaymentStatusCode = 1
      AND payment.CashCode IS NOT NULL
      AND CONVERT(date, payment.PaidOn) BETWEEN @PeriodStart AND @PeriodEnd
), ledger_profit AS
(
    SELECT AccountingResult = CONVERT(decimal(38,5), COALESCE(SUM(line.InvoiceValue), 0))
    FROM
    (
        SELECT CashCode, InvoiceValue
        FROM invoice_lines

        UNION ALL

        SELECT CashCode, InvoiceValue
        FROM asset_account_lines
    ) line
    JOIN profit_codes code ON code.CashCode = line.CashCode
    WHERE code.CashTypeCode < 3
), accounting_depreciation AS
(
    SELECT AccountingDepreciation = CONVERT(decimal(38,5), COALESCE(-SUM(line.InvoiceValue), 0))
    FROM
    (
        SELECT CashCode, InvoiceValue
        FROM invoice_lines

        UNION ALL

        SELECT CashCode, InvoiceValue
        FROM asset_account_lines
    ) line
    JOIN depreciation_codes code ON code.CashCode = line.CashCode
), distributions AS
(
    SELECT RelevantDistributions = CONVERT(decimal(38,5), COALESCE(SUM(line.InvoiceValue), 0))
    FROM invoice_lines line
    JOIN distribution_codes code ON code.CashCode = line.CashCode
), adjustments AS
(
    SELECT BusinessTaxAdjustment = CONVERT(decimal(38,5), COALESCE(SUM(
        period.BusinessTaxAdjustment
        * CONVERT(decimal(38,12),
            DATEDIFF(day,
                CASE WHEN CONVERT(date, period.StartOn) < @PeriodStart
                    THEN @PeriodStart ELSE CONVERT(date, period.StartOn) END,
                CASE WHEN EOMONTH(period.StartOn) > @PeriodEnd
                    THEN @PeriodEnd ELSE EOMONTH(period.StartOn) END) + 1)
        / CONVERT(decimal(38,12), DAY(EOMONTH(period.StartOn)))
    ), 0))
    FROM App.tbYearPeriod period
    WHERE CONVERT(date, period.StartOn) <= @PeriodEnd
      AND EOMONTH(period.StartOn) >= @PeriodStart
), prepared AS
(
    SELECT context.*,
           AccountingResult = CONVERT(decimal(38,5), profit.AccountingResult),
           depreciation.AccountingDepreciation,
           distribution.RelevantDistributions,
           TaxableResultBeforeRelief = CONVERT(decimal(38,5),
               profit.AccountingResult + depreciation.AccountingDepreciation
               - distribution.RelevantDistributions),
           OpeningLoss = CONVERT(decimal(38,5), COALESCE(@OpeningLoss, 0)),
           adjustment.BusinessTaxAdjustment
    FROM context_summary context
    CROSS JOIN ledger_profit profit
    CROSS JOIN accounting_depreciation depreciation
    CROSS JOIN distributions distribution
    CROSS JOIN adjustments adjustment
), loss_position AS
(
    SELECT prepared.*,
           LossCreated = CONVERT(decimal(38,5), CASE
               WHEN TaxableResultBeforeRelief < 0 THEN -TaxableResultBeforeRelief ELSE 0 END),
           LossUsed = CONVERT(decimal(38,5), CASE
               WHEN TaxableResultBeforeRelief <= 0 THEN 0
               WHEN OpeningLoss < TaxableResultBeforeRelief THEN OpeningLoss
               ELSE TaxableResultBeforeRelief END),
           ClosingLoss = CONVERT(decimal(38,5), CASE
               WHEN TaxableResultBeforeRelief < 0 THEN OpeningLoss - TaxableResultBeforeRelief
               WHEN OpeningLoss > TaxableResultBeforeRelief THEN OpeningLoss - TaxableResultBeforeRelief
               ELSE 0 END),
           TaxableTotalProfits = CONVERT(decimal(38,5), CASE
               WHEN TaxableResultBeforeRelief > OpeningLoss
                   THEN TaxableResultBeforeRelief - OpeningLoss ELSE 0 END),
           HasUniformContext = CONVERT(bit, CASE
               WHEN ContextCount > 0
                AND JurisdictionCode = JurisdictionCodeMaximum
                AND TaxSourceCode = TaxSourceCodeMaximum
                AND ReportingProfileCode = ReportingProfileCodeMaximum
                AND AssociatedCompanyCount = AssociatedCompanyCountMaximum
                AND MainRate = MainRateMaximum
                AND SmallProfitsRate = SmallProfitsRateMaximum
                AND MarginalReliefFraction = MarginalReliefFractionMaximum
                AND LowerLimit = LowerLimitMaximum
                AND UpperLimit = UpperLimitMaximum THEN 1 ELSE 0 END)
    FROM prepared
)
SELECT
    PeriodStart = @PeriodStart,
    PeriodEnd = @PeriodEnd,
    projection.JurisdictionCode,
    projection.TaxSourceCode,
    projection.ReportingProfileCode,
    projection.AccountingDepreciation,
    projection.TaxableResultBeforeRelief,
    projection.OpeningLoss,
    projection.LossCreated,
    projection.LossUsed,
    projection.ClosingLoss,
    projection.TaxableTotalProfits,
    projection.RelevantDistributions,
    kernel.AugmentedProfits,
    AssociatedCompanyCount = CONVERT(int, projection.AssociatedCompanyCount),
    projection.MainRate,
    projection.SmallProfitsRate,
    projection.MarginalReliefFraction,
    projection.LowerLimit,
    projection.UpperLimit,
    kernel.AdjustedLowerLimit,
    kernel.AdjustedUpperLimit,
    kernel.TaxBeforeMarginalRelief,
    kernel.MarginalRelief,
    kernel.CorporationTaxChargeable,
    projection.BusinessTaxAdjustment,
    TaxDue = CONVERT(decimal(38,5), kernel.CorporationTaxChargeable),
    kernel.CalculationCode,
    RateFindingCode = CONVERT(nvarchar(40), CASE
        WHEN projection.ContextCount = 0 THEN N'CT-RATE-MISSING'
        WHEN projection.HasUniformContext = 0 THEN N'CT-RATE-SPLIT-REQUIRED'
        WHEN projection.RateFindingCount <> 0 THEN N'CT-RATE-NOT-FILING-READY'
        WHEN projection.IsProvisional = 1 THEN N'CT-RATE-PROVISIONAL'
        ELSE NULL END),
    ProfileFindingCode = CONVERT(nvarchar(40), CASE
        WHEN projection.ContextCount = 0 THEN N'CT-PROFILE-MISSING'
        WHEN projection.HasUniformContext = 0 THEN N'CT-PROFILE-PERIOD-COVERAGE'
        WHEN projection.ProfileFindingCount <> 0 THEN N'CT-PROFILE-NOT-FILING-READY'
        ELSE NULL END),
    KernelFindingCode = CONVERT(nvarchar(40), CASE
        WHEN projection.BusinessTaxAdjustment <> 0 THEN N'CT-FILING-ADJUSTMENT'
        ELSE kernel.FindingCode END),
    IsAccrualReady = CONVERT(bit, 0),
    IsFilingReady = CONVERT(bit, CASE
        WHEN projection.ContextCount > 0
         AND projection.HasUniformContext = 1
         AND projection.RateFindingCount = 0
         AND projection.ProfileFindingCount = 0
         AND projection.IsProvisional = 0
         AND projection.BusinessTaxAdjustment = 0
         AND kernel.IsValid = 1 THEN 1 ELSE 0 END)
FROM loss_position projection
CROSS APPLY Cash.fnTaxCorpMarginalReliefUK
(
    projection.TaxableTotalProfits,
    projection.RelevantDistributions,
    @PeriodStart,
    @PeriodEnd,
    CONVERT(int, projection.AssociatedCompanyCount),
    projection.MainRate,
    projection.SmallProfitsRate,
    projection.LowerLimit,
    projection.UpperLimit,
    projection.MarginalReliefFraction
) kernel
);
GO
