CREATE PROCEDURE App.proc_BasicSetup
(
	@TemplateCode NVARCHAR(10),
	@FinancialMonth SMALLINT = 4,
	@CoinTypeCode SMALLINT,
	@GovAccountName NVARCHAR(255),
	@BankName NVARCHAR(255) = null,
	@BankAddress NVARCHAR(MAX) = null,
	@DummyAccount NVARCHAR(50) = null, 
	@CurrentAccount NVARCHAR(50) = null,
	@CA_SortCode NVARCHAR(10) = null,
	@CA_AccountNumber NVARCHAR(20) = null,
	@ReserveAccount NVARCHAR(50) = null, 
	@RA_SortCode NVARCHAR(10) = null,
	@RA_AccountNumber NVARCHAR(20) = null,
	@IsVatRegistered BIT = 0,
	@ExpectedAnnualProfit DECIMAL(18, 2) = NULL,
	@AsOfDate DATE = NULL
)
AS
	SET @AsOfDate = COALESCE(@AsOfDate, CONVERT(DATE, CURRENT_TIMESTAMP));

	DECLARE 
		@FinancialYear SMALLINT = DATEPART(YEAR, @AsOfDate),
		@IsCompany bit;

	SELECT @IsCompany = IsCompany
	FROM App.tbTemplate
	WHERE TemplateCode = @TemplateCode;

	IF @IsCompany IS NULL
		THROW 51001, 'BasicSetup: template was not found in App.tbTemplate.', 1;

	IF @IsCompany = 0 AND (@ExpectedAnnualProfit IS NULL OR @ExpectedAnnualProfit <= 0)
		THROW 51002, 'BasicSetup: expected annual profit must be greater than zero for a sole trader.', 1;

	IF EXISTS (SELECT 1 FROM App.tbOptions WHERE UnitOfCharge <> 'BTC')
		AND NULLIF(LTRIM(RTRIM(@BankName)), '') IS NULL
		THROW 51003, 'BasicSetup: bank name is required for a fiat-currency node.', 1;

	IF EXISTS (SELECT 1 FROM App.tbOptions WHERE UnitOfCharge <> 'BTC')
		AND NULLIF(LTRIM(RTRIM(@CurrentAccount)), '') IS NULL
		THROW 51004, 'BasicSetup: current account name is required for a fiat-currency node.', 1;

	IF EXISTS (SELECT 1 FROM App.tbOptions WHERE UnitOfCharge <> 'BTC')
		AND NULLIF(LTRIM(RTRIM(@BankAddress)), '') IS NULL
		THROW 51009, 'BasicSetup: bank address is required for a fiat-currency node.', 1;

		IF EXISTS (SELECT * FROM App.tbOptions WHERE UnitOfCharge <> 'BTC') AND (@CoinTypeCode <> 2)
			SET @CoinTypeCode = 2;

		IF DATEPART(MONTH, @AsOfDate) < @FinancialMonth
			 SET @FinancialYear -= 1;
		
	DECLARE 
		@Year SMALLINT = @FinancialYear - 1;

	SET NOCOUNT, XACT_ABORT ON;

	BEGIN TRY
		BEGIN TRAN
		
		UPDATE App.tbOptions
		SET CoinTypeCode = @CoinTypeCode;

		IF EXISTS (SELECT 1 FROM Cash.tbCategoryVersion)
			THROW 51005, 'BasicSetup: a Category Tree version already exists.', 1;

		DECLARE
			@CategoryVersionId NVARCHAR(10),
			@CreatedByUserId NVARCHAR(10),
			@CreatedByUserName NVARCHAR(50),
			@CategoryVersionDescription NVARCHAR(100);

		SELECT
			@CreatedByUserId = UserId,
			@CreatedByUserName = UserName
		FROM Usr.vwCredentials;

		IF @CreatedByUserId IS NULL
			THROW 51006, 'BasicSetup: no current application user was found.', 1;

		SELECT @CategoryVersionDescription = LEFT(TemplateName, 100)
		FROM App.tbTemplate
		WHERE TemplateCode = @TemplateCode;

		EXEC Cash.proc_CategoryVersionIdNext @VersionId = @CategoryVersionId OUTPUT;

		INSERT INTO Cash.tbCategoryVersion
		(
			VersionId,
			VersionStatusCode,
			Description,
			CreatedByUserId
		)
		VALUES
		(
			@CategoryVersionId,
			0,
			@CategoryVersionDescription,
			@CreatedByUserId
		);

		INSERT INTO Cash.tbCategoryVersionEvent
		(
			VersionId,
			EventTypeCode,
			ToStatusCode,
			UserId,
			UserName,
			ChangeNote
		)
		VALUES
		(
			@CategoryVersionId,
			0,
			0,
			@CreatedByUserId,
			@CreatedByUserName,
			N'Initial Category Tree version created by node commissioning.'
		);

		DECLARE @ProcName nvarchar(100) =
			(SELECT StoredProcedure FROM App.tbTemplate WHERE TemplateCode = @TemplateCode);

		EXEC @ProcName
				@CategoryVersionId = @CategoryVersionId,
				@FinancialMonth = @FinancialMonth,
				@GovAccountName = @GovAccountName, 
				@BankName = @BankName, 
				@BankAddress = @BankAddress, 
				@DummyAccount = @DummyAccount, 
				@CurrentAccount = @CurrentAccount, 
				@CA_SortCode = @CA_SortCode, 
				@CA_AccountNumber = @CA_AccountNumber, 
				@ReserveAccount = @ReserveAccount, 
				@RA_SortCode = @RA_SortCode, 
				@RA_AccountNumber = @RA_AccountNumber,
				@IsVATRegistered = @IsVatRegistered;

		--TIME PERIODS
		WHILE (@Year < DATEPART(YEAR, @AsOfDate) + 2)
		BEGIN
		
			INSERT INTO App.tbYear (YearNumber, StartMonth, CashStatusCode, Description)
			VALUES (@Year, @FinancialMonth, 0, 
						CASE WHEN @FinancialMonth > 1 THEN CONCAT(@Year, '-', @Year - ROUND(@Year, -2) + 1) ELSE CONCAT(@Year, '.') END
					);
			SET @Year += 1;
		END

		EXEC Cash.proc_GeneratePeriods;

		UPDATE App.tbYearPeriod
		SET BusinessTaxRate = CASE
			WHEN @IsCompany <> 0 THEN CAST(0.19 AS decimal(9, 6))
			ELSE CAST(Cash.fnPersonalEffectiveRateCalculator(@ExpectedAnnualProfit) AS decimal(9, 6))
		END;

		UPDATE App.tbYearPeriod
		SET CashStatusCode = 2
		WHERE StartOn < DATEADD(MONTH, -1, @AsOfDate)

		IF EXISTS(SELECT * FROM App.tbYearPeriod WHERE CashStatusCode = 3)
			WITH current_month AS
			(
				SELECT MAX(StartOn) AS StartOn
				FROM App.tbYearPeriod
				WHERE CashStatusCode = 2
			)
			UPDATE App.tbYearPeriod
			SET CashStatusCode = 1
			FROM App.tbYearPeriod JOIN current_month ON App.tbYearPeriod.StartOn = current_month.StartOn;	
		ELSE
			WITH current_month AS
			(
				SELECT MIN(StartOn) AS StartOn
				FROM App.tbYearPeriod
				WHERE CashStatusCode = 0
			)
			UPDATE App.tbYearPeriod
			SET CashStatusCode = 1
			FROM App.tbYearPeriod JOIN current_month ON App.tbYearPeriod.StartOn = current_month.StartOn;
	
	
		WITH current_month AS
		(
			SELECT YearNumber
			FROM App.tbYearPeriod
			WHERE CashStatusCode = 1
		)
		UPDATE App.tbYear
		SET CashStatusCode = 1
		FROM App.tbYear JOIN current_month ON App.tbYear.YearNumber = current_month.YearNumber;

		UPDATE App.tbYear
		SET CashStatusCode = 2
		WHERE YearNumber < 	(SELECT YearNumber FROM App.tbYear	WHERE CashStatusCode = 1);

		IF EXISTS
		(
			SELECT 1
			FROM Cash.tbCode AS code
			LEFT JOIN Cash.tbCategoryCodeMap AS map
			  ON map.VersionId = @CategoryVersionId
			 AND map.CashCode = code.CashCode
			WHERE map.CashCode IS NULL
		)
			THROW 51007, 'BasicSetup: one or more Cash Codes lack a shadow Category mapping.', 1;

		IF (SELECT COUNT(*) FROM Cash.tbCategoryRoot WHERE VersionId = @CategoryVersionId) NOT BETWEEN 2 AND 3
		   OR EXISTS
		   (
				SELECT required.RootTypeCode
				FROM (VALUES (CAST(0 AS SMALLINT)), (CAST(1 AS SMALLINT))) required (RootTypeCode)
				EXCEPT
				SELECT RootTypeCode FROM Cash.tbCategoryRoot WHERE VersionId = @CategoryVersionId
		   )
			THROW 51008, 'BasicSetup: the Category Tree requires Net Profit and VAT roots and may include Relevant Distributions.', 1;

		DECLARE
			@CategoryVersionSha256 BINARY(32),
			@CategoryVersionByteLength BIGINT;

		EXEC Cash.proc_CategoryVersionCanonicalise
			@VersionId = @CategoryVersionId,
			@CanonicalSha256 = @CategoryVersionSha256 OUTPUT,
			@CanonicalByteLength = @CategoryVersionByteLength OUTPUT;

		UPDATE Cash.tbCategoryVersion
		SET VersionStatusCode = 1,
			EffectiveFromOn = @AsOfDate
		WHERE VersionId = @CategoryVersionId;

		UPDATE App.tbOptions
		SET CategoryVersionId = @CategoryVersionId;

		INSERT INTO Cash.tbCategoryVersionEvent
		(
			VersionId,
			EventTypeCode,
			FromStatusCode,
			ToStatusCode,
			UserId,
			UserName,
			ChangeNote,
			ContentSha256
		)
		VALUES
		(
			@CategoryVersionId,
			3,
			0,
			1,
			@CreatedByUserId,
			@CreatedByUserName,
			N'Initial Category Tree version captured from the commissioned template.',
			@CategoryVersionSha256
		);

		COMMIT TRAN
	END TRY
	BEGIN CATCH
		EXEC App.proc_ErrorLog
	END CATCH
