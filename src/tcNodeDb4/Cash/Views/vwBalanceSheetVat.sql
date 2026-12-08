

CREATE VIEW [Cash].[vwBalanceSheetVat]
AS
	WITH vat_due AS
	(
		SELECT StartOn, SUM(netVatDue) AS VatDue
		FROM Cash.vwTaxVatSummary
		GROUP BY StartOn
	)
	, vat_paid AS
	(
		SELECT vat_due.StartOn, VatDue, 0 VatPaid
		FROM vat_due
			JOIN App.tbYearPeriod year_period ON vat_due.StartOn = year_period.StartOn

		UNION

		SELECT
			(SELECT TOP (1) StartOn FROM App.tbYearPeriod WHERE (StartOn <= Cash.tbPayment.PaidOn) ORDER BY StartOn DESC) AS StartOn,
			0 AS VatDue,
			(Cash.tbPayment.PaidOutValue * -1) + Cash.tbPayment.PaidInValue AS VatPaid
		FROM Cash.tbPayment
			JOIN Cash.tbTaxType vat_codes ON Cash.tbPayment.CashCode = vat_codes.CashCode
		WHERE (vat_codes.TaxTypeCode = 1)
	), vat_unordered AS
	(
		SELECT StartOn, SUM(VatDue) AS VatDue, SUM(VatPaid) AS VatPaid
		FROM vat_paid
		GROUP BY StartOn
	), vat_ordered AS
	(
		SELECT ROW_NUMBER() OVER (ORDER BY StartOn, VatDue) AS RowNumber,
			StartOn, VatDue, VatPaid
		FROM vat_unordered
	), vat_balance AS
	(
		SELECT RowNumber, StartOn, VatDue, VatPaid,
			SUM(VatDue + VatPaid) OVER (ORDER BY RowNumber ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS Balance
		FROM vat_ordered
	)
	, balance_start AS
	(
		SELECT MIN(period.StartOn) AS StartOn
		FROM App.tbYear AS year_definition
			JOIN App.tbYearPeriod AS period
				ON year_definition.YearNumber = period.YearNumber
		WHERE year_definition.CashStatusCode BETWEEN 1 AND 2
	)
	, vat_scope AS
	(
		SELECT
			vat_balance.*,
			balance_start.StartOn AS BalanceStartOn,
			MAX
			(
				CASE
					WHEN vat_balance.StartOn < balance_start.StartOn
						THEN vat_balance.RowNumber
				END
			) OVER () AS PriorRowNumber
		FROM vat_balance
			CROSS JOIN balance_start
	)
	, vat_projected AS
	(
		SELECT
			RowNumber,
			CASE
				WHEN StartOn < BalanceStartOn THEN BalanceStartOn
				ELSE StartOn
			END AS StartOn,
			CAST(VatDue AS float) AS VatDue,
			CAST(VatPaid AS float) AS VatPaid,
			CAST(Balance AS decimal(18,5)) AS Balance
		FROM vat_scope
		WHERE StartOn >= BalanceStartOn
		   OR RowNumber = PriorRowNumber
	)
	, vat_statement AS
	(
		SELECT RowNumber, StartOn, VatDue, VatPaid, Balance
		FROM
		(
			SELECT
				vat_projected.*,
				MAX(RowNumber) OVER (PARTITION BY StartOn) AS LastRowNumber
			FROM vat_projected
		) AS vat_period
		WHERE RowNumber = LastRowNumber
	)
	SELECT
		tax_type.AssetCode,
		tax_type.AssetName,
		CAST(0 AS smallint) AS CashPolarityCode,
		CAST(1 AS smallint) AS AssetTypeCode,
		StartOn,
		Balance * -1 AS Balance
	FROM vat_statement
		CROSS JOIN
		(
			SELECT UPPER(LEFT(TaxType, 3)) AS AssetCode, UPPER(TaxType) AS AssetName
			FROM Cash.tbTaxType
			WHERE TaxTypeCode = 1
		) tax_type;
