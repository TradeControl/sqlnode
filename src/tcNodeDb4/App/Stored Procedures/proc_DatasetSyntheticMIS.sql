CREATE PROCEDURE App.proc_DatasetSyntheticMIS
(
	@IsCompany bit = 1,
	@IsVatRegistered bit = NULL,

	@MisOrdersPerMonth int = 2,
	@MonthsForward int = 3,    

    -- ratios
    @PriceRatio decimal(18,7) = 1.0000000,
    -- Optional multiplier applied only to sales projects in the first generated
    -- financial year. 1.0 preserves the established synthetic dataset exactly.
    @FirstYearPriceRatio decimal(18,7) = 1.0000000,
    @QuantityRatio decimal(18,7) = 1.0000000,
	@FloatRatio decimal(18,7) = 0.25,

	-- execution switches
	@EnableProjects bit = 1,
	@EnableInvoices bit = 1,
	@EnableProjectPayments bit = 1,
	@EnablePayables bit = 1,
	@EnableMiscPayments bit = 1,
	@EnableWages bit = 1,
	@EnableExpenses bit = 1,
    @EnableAssets bit = 1,
    @EnableDividends bit = 1,
    @EnableTax bit = 1,
	@EnableTransfers bit = 1,
    @EnableOpeningBalance bit = 0,

	@UseStdCompanyTemplate bit = 0,
	@CompletedYearCount smallint = 2,
	@FinancialMonth smallint = NULL,

	-- Test-only temporal anchors for disposable synthetic nodes. NULL preserves ordinary behaviour.
	@AsOfDate date = NULL,
	@CompanyIncorporationDate date = NULL
)
AS
	SET NOCOUNT, XACT_ABORT ON;

	BEGIN TRY
		IF (SELECT COUNT_BIG(*) FROM App.tbOptions) <> 1
			OR EXISTS (SELECT 1 FROM App.tbOptions WHERE IsLive <> 0)
			THROW 51321, 'DatasetSyntheticMIS: synthetic generation is permitted only for a commissioned demonstration tenant.', 1;

		IF @FirstYearPriceRatio IS NULL OR @FirstYearPriceRatio <= 0
			THROW 51320, 'DatasetSyntheticMIS: @FirstYearPriceRatio must be greater than zero.', 1;

		BEGIN TRAN;

		DECLARE @TemplateCode nvarchar(10) =
			CASE
				WHEN @IsCompany = 1 AND @UseStdCompanyTemplate <> 0
					THEN N'COSTD26'
				WHEN @IsCompany = 1
					THEN N'COMIN26'
				WHEN @UseStdCompanyTemplate <> 0
					THEN N'STSTD26'
				ELSE N'STMIN26'
			END;

		-- A synthetic company cannot transact before it exists. Begin its
		-- deterministic economic activity on the first day of the following
		-- month so backward-scheduled purchase components also remain after
		-- incorporation. NULL preserves the established generator timeline
		-- for every existing caller.
		DECLARE @EconomicStartOn date = CASE
			WHEN @IsCompany = 0 OR @CompanyIncorporationDate IS NULL THEN NULL
			ELSE DATEADD(day, 1, EOMONTH(@CompanyIncorporationDate))
		END;

		-- If caller didn't specify VAT setting, inherit from template default.
		IF @IsVatRegistered IS NULL
		BEGIN
			SELECT @IsVatRegistered = IsVatRegistered
			FROM App.tbTemplate
			WHERE TemplateCode = @TemplateCode;
		END

		---------------------------------------------------------------------
		-- Shared lookup table for the whole run (visible to nested procs)
		---------------------------------------------------------------------
		IF OBJECT_ID('tempdb..#DatasetCodes') IS NOT NULL
			DROP TABLE #DatasetCodes;

		CREATE TABLE #DatasetCodes
		(
			CodeType nvarchar(20) NOT NULL,        -- 'SUBJECT' | 'OBJECT' | 'LINK' | 'PROJECT' etc
			CodeName nvarchar(100) NOT NULL,       -- logical name (unique within CodeType)
			CodeValue nvarchar(50) NOT NULL,       -- SubjectCode (10) or ObjectCode (50) or ProjectCode (20) etc
			RelatedName nvarchar(100) NULL,
			Notes nvarchar(255) NULL,
			PRIMARY KEY (CodeType, CodeName)
		);

		---------------------------------------------------------------------
		-- 1) Bootstrap (ALWAYS resets node inside the proc)
		---------------------------------------------------------------------
        EXEC App.proc_DatasetSyntheticMIS_Bootstrap
	        @TemplateCode = @TemplateCode,
	        @IsVatRegistered = @IsVatRegistered,
            @EnableOpeningBalance = @EnableOpeningBalance,
			@CompletedYearCount = @CompletedYearCount,
			@FinancialMonth = @FinancialMonth,
			@AsOfDate = @AsOfDate;

		IF (SELECT COUNT_BIG(*) FROM App.tbOptions) <> 1
			OR EXISTS (SELECT 1 FROM App.tbOptions WHERE IsLive <> 0)
			THROW 51322, 'DatasetSyntheticMIS: demonstration tenant classification was not preserved during bootstrap.', 1;

        EXEC App.proc_DatasetSyntheticMIS_StatutoryProfile
			@AsOfDate = @AsOfDate,
			@CompanyIncorporationDate = @CompanyIncorporationDate;

		---------------------------------------------------------------------
		-- 2) Project side
		---------------------------------------------------------------------
		IF @EnableProjects <> 0
		BEGIN
			EXEC App.proc_DatasetSyntheticMIS_ProjectInit
				@IsCompany = @IsCompany,
				@IsVatRegistered = @IsVatRegistered,
            @EnableOpeningBalance = @EnableOpeningBalance;

			EXEC App.proc_DatasetSyntheticMIS_ProjectTemplates
				@IsCompany = @IsCompany,
				@IsVatRegistered = @IsVatRegistered,
                @PriceRatio = @PriceRatio,
                @QuantityRatio = @QuantityRatio;

			EXEC App.proc_DatasetSyntheticMIS_ProjectTran
				@IsCompany = @IsCompany,
				@IsVatRegistered = @IsVatRegistered,
				@MisOrdersPerMonth = @MisOrdersPerMonth,
				@MonthsForward = @MonthsForward,
				@FirstYearPriceRatio = @FirstYearPriceRatio,
				@EconomicStartOn = @EconomicStartOn;

		    IF @EnableInvoices <> 0
		    BEGIN
			    EXEC App.proc_DatasetSyntheticMIS_ProjectInvoice
				    @IsCompany = @IsCompany,
				    @IsVatRegistered = @IsVatRegistered;
		    END

		    IF @EnableProjectPayments <> 0 
		    BEGIN
			    EXEC App.proc_DatasetSyntheticMIS_ProjectPay
				    @IsCompany = @IsCompany,
				    @IsVatRegistered = @IsVatRegistered,
				    @EconomicStartOn = @EconomicStartOn;
		    END
		END

		---------------------------------------------------------------------
		-- 3a) Payables side (Accounts mode)
		---------------------------------------------------------------------
		IF @EnablePayables <> 0
		BEGIN
			EXEC App.proc_DatasetSyntheticMIS_PayInit
				@IsCompany = @IsCompany,
				@IsVatRegistered = @IsVatRegistered,
				@EconomicStartOn = @EconomicStartOn;

		    IF @EnableMiscPayments <> 0
		    BEGIN
			    EXEC App.proc_DatasetSyntheticMIS_PayMisc
				    @IsCompany = @IsCompany,
				    @IsVatRegistered = @IsVatRegistered,
				    @EconomicStartOn = @EconomicStartOn;
		    END

		    -- company-only behavior (typical): wages/NI should not run for sole trader
		    IF @EnableWages <> 0 AND @IsCompany <> 0
		    BEGIN
			    EXEC App.proc_DatasetSyntheticMIS_PayWages
				    @IsCompany = @IsCompany,
				    @IsVatRegistered = @IsVatRegistered,
				    @EconomicStartOn = @EconomicStartOn;
		    END

		    IF @EnableExpenses <> 0
		    BEGIN
			    EXEC App.proc_DatasetSyntheticMIS_Expenses
				    @IsCompany = @IsCompany,
				    @IsVatRegistered = @IsVatRegistered,
				    @EconomicStartOn = @EconomicStartOn;
		    END
		END

		---------------------------------------------------------------------
		-- 3b) Sole Trader owner movements
		---------------------------------------------------------------------
		IF @IsCompany = 0
		BEGIN
			EXEC App.proc_DatasetSyntheticMIS_SoleTraderCapitalIntroduced
				@IsCompany = @IsCompany;

			EXEC App.proc_DatasetSyntheticMIS_SoleTraderDrawings
				@IsCompany = @IsCompany;

			EXEC App.proc_DatasetSyntheticMIS_SoleTraderPersonalTaxRate
				@IsCompany = @IsCompany;
		END

		---------------------------------------------------------------------
		-- 3c) Company Assets
		---------------------------------------------------------------------        
        IF @IsCompany <> 0 AND @EnableAssets <> 0
        BEGIN
	        EXEC App.proc_DatasetSyntheticMIS_Assets
		        @IsCompany = @IsCompany,
		        @IsVatRegistered = @IsVatRegistered,
		        @EconomicStartOn = @EconomicStartOn;

            EXEC App.proc_DatasetSyntheticMIS_CompanyLoanPayback
		        @IsCompany = @IsCompany,
		        @EconomicStartOn = @EconomicStartOn;
        END

		---------------------------------------------------------------------
		-- 3d) Company received dividends (non-VAT Account-mode transactions)
		---------------------------------------------------------------------
        IF @IsCompany <> 0 AND @EnableDividends <> 0
        BEGIN
            EXEC App.proc_DatasetSyntheticMIS_DividendsReceived
		        @IsCompany = @IsCompany,
		        @EconomicStartOn = @EconomicStartOn;
        END

		---------------------------------------------------------------------
		-- 4) Tax
		---------------------------------------------------------------------        
        IF @IsVatRegistered != 0 AND @EnableTax != 0
        BEGIN
            EXEC App.proc_DatasetSyntheticMIS_TaxVat
		        @IsCompany = @IsCompany,
		        @IsVatRegistered = @IsVatRegistered;
        END

		---------------------------------------------------------------------
		-- 5) Transfers (Current -> Reserve sweep)
		---------------------------------------------------------------------
		IF @EnableTransfers <> 0
		BEGIN
			EXEC App.proc_DatasetSyntheticMIS_Transfers
				@FloatRatio = @FloatRatio,
				@EconomicStartOn = @EconomicStartOn;
		END

		---------------------------------------------------------------------
		-- 6) Corporation Tax (annual; paid from Reserve via transfer to Current)
		---------------------------------------------------------------------
		IF @IsCompany <> 0 AND @EnableTax <> 0
		BEGIN
			EXEC App.proc_DatasetSyntheticMIS_TaxOnProfit
				@IsCompany = @IsCompany;
		END

        EXEC App.proc_SystemRebuild;

		DECLARE
			@CategoryVersionId NVARCHAR(10) = (SELECT CategoryVersionId FROM App.tbOptions),
			@CategoryVersionSha256 BINARY(32),
			@CategoryVersionByteLength BIGINT;

		EXEC Cash.proc_CategoryVersionCanonicalise
			@VersionId = @CategoryVersionId,
			@CanonicalSha256 = @CategoryVersionSha256 OUTPUT,
			@CanonicalByteLength = @CategoryVersionByteLength OUTPUT;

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
		SELECT
			@CategoryVersionId,
			2,
			1,
			1,
			UserId,
			UserName,
			N'Synthetic dataset generation validated the commissioned Category Tree.',
			@CategoryVersionSha256
		FROM Usr.vwCredentials;

		COMMIT TRAN;
	END TRY
	BEGIN CATCH
		EXEC App.proc_ErrorLog;
		THROW;
	END CATCH
