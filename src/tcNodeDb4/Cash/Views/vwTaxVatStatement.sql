CREATE VIEW Cash.vwTaxVatStatement
AS
	WITH vat_dates AS
	(
		SELECT PayOn, PayFrom, PayTo FROM Cash.fnTaxTypeDueDates(1, 0)
	),
	vat_periods AS
	(
		SELECT
			period.StartOn,
			(
				SELECT due.PayTo
				FROM vat_dates due
				WHERE period.StartOn >= due.PayFrom
				  AND period.StartOn < due.PayTo
			) AS VatEndOn
		FROM App.tbYearPeriod period
			JOIN App.tbYear year_definition
				ON year_definition.YearNumber = period.YearNumber
		-- Archived VAT remains part of the accounting control balance; forecast
		-- periods do not become liabilities until they are current or closed.
		WHERE year_definition.CashStatusCode BETWEEN 1 AND 3
	),
	vat_codes AS
	(
		SELECT CashCode
		FROM Cash.tbTaxType
		WHERE TaxTypeCode = 1
	),
	vat_results AS
	(
		SELECT period.VatEndOn, SUM(summary.netVatDue) AS netVatDue
		FROM Cash.vwTaxVatSummary summary
			JOIN vat_periods period
				ON period.StartOn = summary.StartOn
		GROUP BY period.VatEndOn
	),
	vat_unordered AS
	(
		SELECT
			vat_dates.PayOn AS StartOn,
			r.netVatDue AS VatDue,
			0 AS VatPaid,
			0 AS EventOrder,
			CAST(N'' AS nvarchar(20)) AS EventCode
		FROM vat_results r
			JOIN vat_dates ON r.VatEndOn = vat_dates.PayTo

		UNION ALL

		SELECT
			Cash.tbPayment.PaidOn AS StartOn,
			0 AS VatDue,
			(Cash.tbPayment.PaidOutValue * -1) + Cash.tbPayment.PaidInValue AS VatPaid,
			1 AS EventOrder,
			Cash.tbPayment.PaymentCode AS EventCode
		FROM Cash.tbPayment
			INNER JOIN vat_codes ON Cash.tbPayment.CashCode = vat_codes.CashCode
	),
	vat_ordered AS
	(
		SELECT
			ROW_NUMBER() OVER (ORDER BY StartOn, EventOrder, EventCode) AS RowNumber,
			StartOn,
			VatDue,
			VatPaid
		FROM vat_unordered
	),
	vat_statement AS
	(
		SELECT
			RowNumber,
			StartOn,
			VatDue,
			VatPaid,
			SUM(VatDue + VatPaid) OVER (ORDER BY RowNumber ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS Balance
		FROM vat_ordered
	)
	SELECT
		RowNumber,
		StartOn,
		VatDue,
		VatPaid,
		CAST(Balance AS decimal(18,5)) AS Balance
	FROM vat_statement
	WHERE StartOn >=
	(
		SELECT MIN(StartOn)
		FROM App.tbYearPeriod p
			JOIN App.tbYear y ON p.YearNumber = y.YearNumber
		WHERE y.CashStatusCode < 3
	);
