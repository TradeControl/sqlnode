CREATE VIEW Cash.vwBalanceSheetAccounts
AS
	WITH cash_accounts AS
	(
		SELECT AccountCode, CashCode 
		FROM Subject.tbAccount
		WHERE AccountTypeCode = 0
	)
	, account_periods AS
	(
		SELECT AccountCode AS AccountCode, CashCode, App.tbYear.YearNumber, App.tbYearPeriod.StartOn
		FROM App.tbYearPeriod 
			JOIN App.tbYear ON App.tbYearPeriod.YearNumber = App.tbYear.YearNumber
			CROSS JOIN  cash_accounts
		WHERE (App.tbYear.CashStatusCode BETWEEN 1 AND 2)
	)
	, last_entries AS
	(
		SELECT
			account_statement.AccountCode,
			CASE
				WHEN account_statement.StartOn < account_statement.VisibleStartOn
					THEN account_statement.VisibleStartOn
				ELSE account_statement.StartOn
			END AS StartOn,
			MAX(account_statement.EntryNumber) AS EntryNumber
		FROM
		(
			SELECT
				statement.*,
				visible_period.StartOn AS VisibleStartOn,
				MAX
				(
					CASE
						WHEN statement.StartOn < visible_period.StartOn
							THEN statement.EntryNumber
					END
				) OVER (PARTITION BY statement.AccountCode) AS PriorEntryNumber
			FROM Cash.vwAccountStatement AS statement
				CROSS JOIN
				(
					SELECT MIN(period.StartOn) AS StartOn
					FROM App.tbYear AS year_definition
						JOIN App.tbYearPeriod AS period
							ON year_definition.YearNumber = period.YearNumber
					WHERE year_definition.CashStatusCode BETWEEN 1 AND 2
				) AS visible_period
		) AS account_statement
			JOIN cash_accounts
				ON account_statement.AccountCode = cash_accounts.AccountCode
		WHERE account_statement.StartOn >= account_statement.VisibleStartOn
		   OR account_statement.EntryNumber = account_statement.PriorEntryNumber
		GROUP BY
			account_statement.AccountCode,
			CASE
				WHEN account_statement.StartOn < account_statement.VisibleStartOn
					THEN account_statement.VisibleStartOn
				ELSE account_statement.StartOn
			END
	)
	, closing_balance AS
	(
		SELECT account_statement.AccountCode, last_entries.StartOn, account_statement.PaidBalance
		FROM last_entries 
			JOIN Cash.vwAccountStatement account_statement ON last_entries.AccountCode = account_statement.AccountCode
				AND last_entries.EntryNumber = account_statement.EntryNumber

		UNION ALL

		-- Ensure OpeningBalance exists in the first period only when there is no statement row for that period.
		SELECT
			a.AccountCode,
			fp.StartOn,
			CAST(a.OpeningBalance AS float) AS PaidBalance
		FROM Subject.tbAccount a
		CROSS JOIN (SELECT MIN(StartOn) AS StartOn FROM App.tbYearPeriod) fp
		WHERE a.AccountTypeCode = 0
		  AND a.AccountClosed = 0
		  AND COALESCE(a.OpeningBalance, 0) <> 0
		  AND NOT EXISTS
		  (
			  SELECT 1
			  FROM Cash.vwAccountStatement acs
			  WHERE acs.AccountCode = a.AccountCode
			    AND acs.StartOn = fp.StartOn
		  )
	)
	, statement_ordered AS
	(
		SELECT 
			account_periods.AccountCode, account_periods.CashCode,
			ROW_NUMBER() OVER (PARTITION BY account_periods.AccountCode ORDER BY account_periods.StartOn) EntryNumber,
			account_periods.YearNumber, account_periods.StartOn, CAST(COALESCE(closing_balance.PaidBalance, 0) as float) Balance,
			CASE WHEN closing_balance.AccountCode IS NULL THEN CAST(0 as bit) ELSE CAST(1 as bit) END IsEntry
		FROM account_periods
			LEFT OUTER JOIN closing_balance 
				ON account_periods.AccountCode = closing_balance.AccountCode AND account_periods.StartOn = closing_balance.StartOn
	)
	, statement_ranked AS
	(
		SELECT *,
			RANK() OVER (PARTITION BY AccountCode ORDER BY EntryNumber) RNK
		FROM statement_ordered
	)
	, statement_grouped AS
	(
		SELECT EntryNumber, AccountCode, CashCode, YearNumber, StartOn, Balance, IsEntry,
			MAX(CASE IsEntry WHEN 0 THEN 0 ELSE RNK END) OVER (PARTITION BY AccountCode ORDER BY EntryNumber) RNK
		FROM statement_ranked
	)
	, account_balances AS
	(
		SELECT AccountCode, CashCode, StartOn, 
			CASE IsEntry WHEN 0 THEN
				MAX(Balance) OVER (PARTITION BY AccountCode, RNK ORDER BY EntryNumber) +
				MIN(Balance) OVER (PARTITION BY AccountCode, RNK ORDER BY EntryNumber) 
			ELSE
				Balance
			END
			AS Balance		
		FROM statement_grouped
	)
	, account_polarity AS
	(
		SELECT CashCode, StartOn, SUM(Balance) Balance
		FROM account_balances
		GROUP BY CashCode, StartOn
	)
	, account_base AS
	(
		SELECT 
			CASE WHEN NOT (CashCode IS NULL) 
				THEN (SELECT AccountCode FROM Cash.vwCurrentAccount) 
				ELSE (SELECT AccountCode FROM Cash.vwReserveAccount) 
			END AS AssetCode,
			1 CashPolarityCode,
			CASE WHEN (CashCode IS NULL) THEN 2 ELSE 3 END AssetTypeCode, StartOn, Balance
		FROM account_polarity
	)
	SELECT AssetCode, asset_type.AssetType AssetName, CashPolarityCode, asset_type.AssetTypeCode, StartOn, Balance
	FROM account_base
		JOIN Cash.tbAssetType asset_type ON account_base.AssetTypeCode = asset_type.AssetTypeCode;

