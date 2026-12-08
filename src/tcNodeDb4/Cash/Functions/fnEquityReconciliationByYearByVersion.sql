CREATE FUNCTION Cash.fnEquityReconciliationByYearByVersion
(
    @CategoryVersionId nvarchar(10)
)
RETURNS TABLE
AS
RETURN
(
    WITH opening_subject_position AS
    (
        SELECT OpeningSubjectPosition = -SUM(subject.OpeningBalance)
        FROM Subject.tbSubject AS subject
        WHERE subject.OpeningBalance <> 0
    ),
    opening_account_position AS
    (
        SELECT OpeningAccountPosition = SUM(account.OpeningBalance)
        FROM Subject.tbAccount AS account
        WHERE account.AccountTypeCode = 0
          AND account.AccountClosed = 0
          AND account.OpeningBalance <> 0
    ),
    year_bounds AS
    (
        SELECT period.YearNumber, YearEndOn = MAX(period.StartOn)
        FROM App.tbYearPeriod AS period
        JOIN App.tbYear AS year
          ON year.YearNumber = period.YearNumber
        -- Archived years provide the opening anchor for the first displayed
        -- current/closed year. Forecast years are deliberately excluded.
        WHERE year.CashStatusCode BETWEEN 1 AND 3
        GROUP BY period.YearNumber
    ),
    closing_capital AS
    (
        SELECT bounds.YearNumber,
               StartOn = bounds.YearEndOn,
               Capital = SUM(balance_sheet.Balance)
        FROM year_bounds AS bounds
        JOIN Cash.vwBalanceSheet AS balance_sheet
          ON balance_sheet.StartOn = bounds.YearEndOn
        GROUP BY bounds.YearNumber, bounds.YearEndOn
    ),
    reported_business_tax_position_by_year AS
    (
        SELECT bounds.YearNumber,
               BusinessTaxPosition = SUM(tax.Balance)
        FROM year_bounds AS bounds
        JOIN Cash.vwBalanceSheetTax AS tax
          ON tax.StartOn = bounds.YearEndOn
        GROUP BY bounds.YearNumber
    ),
    business_tax_due_by_year AS
    (
        -- Reconciliation must include the estimated charge for historical
        -- split-rate years even though the statutory liability provider
        -- correctly keeps those rows out of filing/accrual output.
        SELECT YearNumber,
               TaxDue = SUM(TaxDue)
        FROM Cash.fnTaxBizComputationByYearSelectedByVersion(@CategoryVersionId)
        GROUP BY YearNumber
    ),
    business_tax_paid_by_year AS
    (
        SELECT period.YearNumber,
               TaxPaid = SUM(payment.PaidOutValue - payment.PaidInValue)
        FROM Cash.tbPayment AS payment
        JOIN Cash.tbTaxType AS tax_type
          ON tax_type.CashCode = payment.CashCode
         AND tax_type.TaxTypeCode = Cash.fnGetBizTaxType()
        JOIN App.tbYearPeriod AS period
          ON payment.PaidOn >= period.StartOn
         AND payment.PaidOn < DATEADD(month, 1, period.StartOn)
        GROUP BY period.YearNumber
    ),
    estimated_business_tax_position_by_year AS
    (
        SELECT bounds.YearNumber,
               BusinessTaxPosition = SUM
               (
                   COALESCE(paid.TaxPaid, 0) - COALESCE(due.TaxDue, 0)
               ) OVER (ORDER BY bounds.YearNumber ROWS UNBOUNDED PRECEDING)
        FROM year_bounds AS bounds
        LEFT JOIN business_tax_due_by_year AS due
          ON due.YearNumber = bounds.YearNumber
        LEFT JOIN business_tax_paid_by_year AS paid
          ON paid.YearNumber = bounds.YearNumber
    ),
    adjusted_closing_capital AS
    (
        SELECT capital.YearNumber,
               capital.StartOn,
               Capital = capital.Capital
                   - COALESCE(reported_tax.BusinessTaxPosition, 0)
                   + COALESCE(estimated_tax.BusinessTaxPosition, 0)
        FROM closing_capital AS capital
        LEFT JOIN reported_business_tax_position_by_year AS reported_tax
          ON reported_tax.YearNumber = capital.YearNumber
        LEFT JOIN estimated_business_tax_position_by_year AS estimated_tax
          ON estimated_tax.YearNumber = capital.YearNumber
    ),
    balances AS
    (
        SELECT capital.YearNumber,
               OpeningCapital = LAG(capital.Capital) OVER (ORDER BY capital.StartOn),
               ClosingCapital = capital.Capital
        FROM adjusted_closing_capital AS capital
    ),
    invoice_details AS
    (
        SELECT InvoiceNumber, CashCode, InvoiceValue, TaxValue
        FROM Invoice.tbProject

        UNION ALL

        SELECT InvoiceNumber, CashCode, InvoiceValue, TaxValue
        FROM Invoice.tbItem
    ),
    non_deductible_profit_by_period AS
    (
        -- DB3 kept non-deductible expenditure outside the corporation-tax
        -- category tree. It still reduces accounting profit and equity.
        SELECT period.StartOn,
               ProfitAdjustment = SUM
               (
                   CASE invoice_type.CashPolarityCode
                       WHEN 0 THEN (detail.InvoiceValue + detail.TaxValue) * -1
                       ELSE detail.InvoiceValue + detail.TaxValue
                   END
               )
        FROM invoice_details AS detail
        JOIN Invoice.tbInvoice AS invoice
          ON invoice.InvoiceNumber = detail.InvoiceNumber
        JOIN Invoice.tbType AS invoice_type
          ON invoice_type.InvoiceTypeCode = invoice.InvoiceTypeCode
        JOIN Cash.tbCategoryCodeMap AS category_map
          ON category_map.VersionId = @CategoryVersionId
         AND category_map.CashCode = detail.CashCode
        JOIN App.tbYearPeriod AS period
          ON invoice.InvoicedOn >= period.StartOn
         AND invoice.InvoicedOn < DATEADD(month, 1, period.StartOn)
        WHERE category_map.CategoryCode = N'NRIC'
        GROUP BY period.StartOn
    ),
    profit_by_year AS
    (
        -- The period P&L cache stops before App.fnActivePeriod(). The balance
        -- sheet includes invoices in that period, so use the invoice-backed
        -- provider here to keep both sides of the bridge on the same horizon.
        -- A positive VAT adjustment increases the VAT liability without an
        -- invoice entry, so it reduces the profit retained in equity.
        SELECT period.YearNumber,
               Profit = SUM(COALESCE(profit.NetProfit, 0)
                   - period.VatAdjustment
                   + COALESCE(non_deductible.ProfitAdjustment, 0))
        FROM App.tbYearPeriod AS period
        LEFT JOIN Cash.fnTaxBizTotalsByPeriodByVersion(@CategoryVersionId) AS profit
          ON profit.StartOn = period.StartOn
        LEFT JOIN non_deductible_profit_by_period AS non_deductible
          ON non_deductible.StartOn = period.StartOn
        GROUP BY period.YearNumber
    ),
    business_tax_by_year AS
    (
        SELECT YearNumber,
               BusinessTaxExpense = CASE Cash.fnGetBizTaxType()
                   WHEN 0 THEN TaxDue
                   ELSE 0
               END,
               TaxCarry = TaxReliefApplied,
               OpeningLoss,
               ClosingLoss
        FROM Cash.fnTaxBizComputationByYearSelectedByVersion(@CategoryVersionId)
    ),
    loss_cf_delta AS
    (
        SELECT YearNumber,
               OpeningLossesCarriedForward = LAG(ClosingLoss) OVER (ORDER BY YearNumber),
               ClosingLossesCarriedForward = ClosingLoss
        FROM business_tax_by_year
    ),
    capital_position_by_year AS
    (
        SELECT bounds.YearNumber,
               CapitalPosition = SUM(asset.Balance)
        FROM year_bounds AS bounds
        JOIN Cash.vwBalanceSheetAssets AS asset
          ON asset.StartOn = bounds.YearEndOn
        JOIN Subject.tbAccount AS account
          ON account.AccountCode = asset.AssetCode
        WHERE account.BalanceConstraintCode = 2
        GROUP BY bounds.YearNumber
    ),
    capital_movement_by_year AS
    (
        SELECT YearNumber,
               CapitalMovement = COALESCE(CapitalPosition, 0)
                   - COALESCE(LAG(CapitalPosition) OVER (ORDER BY YearNumber), 0)
        FROM capital_position_by_year
    ),
    dividend_movement_by_year AS
    (
        -- Dividends reduce equity when declared. DB3 represents the
        -- declaration with an invoice; the later payment only settles the
        -- resulting subject balance. DI is the migrated DB3 category and
        -- CA-DIVID is its DB4 equivalent.
        SELECT period.YearNumber,
               DividendMovement = SUM
               (
                   CASE invoice_type.CashPolarityCode
                       WHEN 0 THEN detail.InvoiceValue * -1
                       ELSE detail.InvoiceValue
                   END
               )
        FROM invoice_details AS detail
        JOIN Invoice.tbInvoice AS invoice
          ON invoice.InvoiceNumber = detail.InvoiceNumber
        JOIN Invoice.tbType AS invoice_type
          ON invoice_type.InvoiceTypeCode = invoice.InvoiceTypeCode
        JOIN App.tbYearPeriod AS period
          ON invoice.InvoicedOn >= period.StartOn
         AND invoice.InvoicedOn < DATEADD(month, 1, period.StartOn)
        JOIN Cash.tbCategoryCodeMap AS category_map
          ON category_map.VersionId = @CategoryVersionId
         AND category_map.CashCode = detail.CashCode
        WHERE category_map.CategoryCode IN (N'DI', N'CA-DIVID')
        GROUP BY period.YearNumber
    ),
    reconciliation AS
    (
        SELECT year.YearNumber,
               year.Description,
               OpeningCapital = CASE
                   -- Archived years do not have rows in Cash.vwBalanceSheet.
                   -- Derive their closing anchor by rolling the first visible
                   -- year backwards from its reported closing position.
                   WHEN balance.OpeningCapital IS NULL THEN ROUND
                   (
                       balance.ClosingCapital
                       - (COALESCE(profit.Profit, 0)
                           - COALESCE(tax.BusinessTaxExpense, 0))
                       - COALESCE(movement.CapitalMovement, 0)
                       - COALESCE(dividend.DividendMovement, 0)
                       - COALESCE((SELECT OpeningAccountPosition FROM opening_account_position), 0),
                       2
                   )
                   ELSE ROUND(balance.OpeningCapital, 2)
               END,
               ClosingCapital = ROUND(balance.ClosingCapital, 2),
               Profit = ROUND(profit.Profit, 2),
               BusinessTax = ROUND(COALESCE(tax.BusinessTaxExpense, 0), 2),
               ProfitAfterTax = ROUND(COALESCE(profit.Profit, 0)
                   - COALESCE(tax.BusinessTaxExpense, 0), 2),
               TaxCarry = ROUND(COALESCE(tax.TaxCarry, 0), 2),
               OpeningSubjectPosition = CASE
                   WHEN balance.OpeningCapital IS NULL
                       THEN COALESCE((SELECT OpeningSubjectPosition FROM opening_subject_position), 0)
                   ELSE 0
               END,
               OpeningAccountPosition = CASE
                   WHEN balance.OpeningCapital IS NULL
                       THEN COALESCE((SELECT OpeningAccountPosition FROM opening_account_position), 0)
                   ELSE 0
               END,
               OpeningLossesCarriedForward =
                   ROUND(COALESCE(loss.OpeningLossesCarriedForward, 0), 2),
               ClosingLossesCarriedForward =
                   ROUND(COALESCE(loss.ClosingLossesCarriedForward, 0), 2),
               LossesCarriedForwardDelta =
                   ROUND(COALESCE(loss.ClosingLossesCarriedForward, 0)
                       - COALESCE(loss.OpeningLossesCarriedForward, 0), 2),
               CapitalDelta = ROUND(balance.ClosingCapital
                   - CASE
                       WHEN balance.OpeningCapital IS NULL THEN
                           balance.ClosingCapital
                           - (COALESCE(profit.Profit, 0)
                               - COALESCE(tax.BusinessTaxExpense, 0))
                           - COALESCE(movement.CapitalMovement, 0)
                           - COALESCE(dividend.DividendMovement, 0)
                           - COALESCE((SELECT OpeningAccountPosition FROM opening_account_position), 0)
                       ELSE balance.OpeningCapital
                     END, 2),
               CapitalMovement = COALESCE(movement.CapitalMovement, 0)
                   + COALESCE(dividend.DividendMovement, 0)
        FROM App.tbYear AS year
        JOIN balances AS balance
          ON balance.YearNumber = year.YearNumber
        LEFT JOIN profit_by_year AS profit
          ON profit.YearNumber = year.YearNumber
        LEFT JOIN business_tax_by_year AS tax
          ON tax.YearNumber = year.YearNumber
        LEFT JOIN loss_cf_delta AS loss
          ON loss.YearNumber = year.YearNumber
        LEFT JOIN capital_movement_by_year AS movement
          ON movement.YearNumber = year.YearNumber
        LEFT JOIN dividend_movement_by_year AS dividend
          ON dividend.YearNumber = year.YearNumber
        WHERE year.CashStatusCode BETWEEN 1 AND 2
    )
    SELECT YearNumber,
           Description,
           OpeningCapital = CONVERT(decimal(38,5), OpeningCapital),
           ClosingCapital = CONVERT(decimal(38,5), ClosingCapital),
           Profit,
           BusinessTax,
           ProfitAfterTax,
           TaxCarry,
           CapitalMovement = CONVERT(decimal(38,5), CapitalMovement),
           OpeningSubjectPosition,
           OpeningAccountPosition,
           OpeningLossesCarriedForward,
           ClosingLossesCarriedForward,
           LossesCarriedForwardDelta,
           CapitalDelta = CONVERT(decimal(38,5), CapitalDelta),
           Variance = CONVERT(decimal(38,5),
               CapitalDelta
               - (ProfitAfterTax + CapitalMovement + OpeningAccountPosition))
    FROM reconciliation
);
