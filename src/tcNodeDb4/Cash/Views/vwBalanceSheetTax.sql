CREATE VIEW Cash.vwBalanceSheetTax
AS
	WITH period_totals AS
	(
		SELECT DATEFROMPARTS(YEAR(computation.PeriodEnd), MONTH(computation.PeriodEnd), 1) AS StartOn,
			computation.TaxDue AS BusinessTax
		FROM Cash.fnTaxBizComputationByYearSelected() computation
			JOIN App.tbYear year_definition
				ON year_definition.YearNumber = computation.YearNumber
		WHERE year_definition.CashStatusCode BETWEEN 1 AND 3
	), tax_entries AS
	(
		SELECT StartOn, SUM(BusinessTax) AS TaxDue, 0 AS TaxPaid
		FROM period_totals
		WHERE NOT StartOn IS NULL
		GROUP BY StartOn
		
		UNION

		SELECT (SELECT TOP (1) StartOn FROM App.tbYearPeriod WHERE (StartOn <= Cash.tbPayment.PaidOn) ORDER BY StartOn DESC) AS StartOn,
			0 As TaxDue, (Cash.tbPayment.PaidOutValue * -1) + Cash.tbPayment.PaidInValue AS TaxPaid
		FROM Cash.tbPayment 
			JOIN Cash.tbTaxType tt ON Cash.tbPayment.CashCode = tt.CashCode
		WHERE (tt.TaxTypeCode = 0)
	),
	tax_ordered AS
	(
		SELECT ROW_NUMBER() OVER (ORDER BY StartOn, TaxDue) AS RowNumber,
			StartOn, TaxDue, TaxPaid
		FROM tax_entries
	),
	tax_balances AS
	(
		SELECT RowNumber, StartOn, TaxDue, TaxPaid,
			SUM(TaxDue + TaxPaid) OVER (ORDER BY RowNumber ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS Balance
		FROM tax_ordered
	),
	balance_start AS
	(
		SELECT MIN(period.StartOn) AS StartOn
		FROM App.tbYear AS year_definition
			JOIN App.tbYearPeriod AS period
				ON year_definition.YearNumber = period.YearNumber
		WHERE year_definition.CashStatusCode BETWEEN 1 AND 2
	),
	tax_scope AS
	(
		SELECT tax_balances.*,
			balance_start.StartOn AS BalanceStartOn,
			MAX
			(
				CASE
					WHEN tax_balances.StartOn < balance_start.StartOn
						THEN tax_balances.RowNumber
				END
			) OVER () AS PriorRowNumber
		FROM tax_balances
			CROSS JOIN balance_start
	),
	tax_projected AS
	(
		SELECT RowNumber,
			CASE
				WHEN StartOn < BalanceStartOn THEN BalanceStartOn
				ELSE StartOn
			END AS StartOn,
			CAST(TaxDue AS decimal(18, 5)) AS TaxDue,
			CAST(TaxPaid AS decimal(18, 5)) AS TaxPaid,
			CAST(Balance AS decimal(18, 5)) AS Balance
		FROM tax_scope
		WHERE StartOn >= BalanceStartOn
		   OR RowNumber = PriorRowNumber
	),
	tax_statement AS
	(
		SELECT RowNumber, StartOn, TaxDue, TaxPaid, Balance
		FROM
		(
			SELECT tax_projected.*,
				MAX(RowNumber) OVER (PARTITION BY StartOn) AS LastRowNumber
			FROM tax_projected
		) AS tax_period
		WHERE RowNumber = LastRowNumber
	)
	SELECT tax_type.AssetCode, tax_type.AssetName,
		CAST(0 as smallint) CashPolarityCode,
		CAST(1 as smallint) AssetTypeCode,
		StartOn,
		CASE WHEN Balance < 0 THEN 0 ELSE Balance * -1 END Balance
	FROM tax_statement
		CROSS JOIN
		(
			SELECT UPPER(LEFT(TaxType, 3)) AssetCode, UPPER(TaxType) AssetName
			FROM Cash.tbTaxType
			WHERE TaxTypeCode = 0
		) tax_type;
