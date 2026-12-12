CREATE PROCEDURE App.proc_DatasetSyntheticMIS_Bootstrap
(
	@TemplateCode nvarchar(10) = N'COMIN26',
	@IsVatRegistered bit = NULL,
    @EnableOpeningBalance bit = 1,
	@ExpectedAnnualProfit decimal(18, 2) = 50000,
	@CompletedYearCount smallint = 2,
	@FinancialMonth smallint = NULL,
	@AsOfDate date = NULL
)
AS
	SET NOCOUNT, XACT_ABORT ON;

	IF (SELECT COUNT_BIG(*) FROM App.tbOptions) <> 1
		OR EXISTS (SELECT 1 FROM App.tbOptions WHERE IsLive <> 0)
		THROW 51323, 'DatasetSyntheticMIS bootstrap is permitted only for a commissioned demonstration tenant.', 1;

	IF @CompletedYearCount NOT BETWEEN 1 AND 10
		THROW 51006, 'DatasetSyntheticMIS: @CompletedYearCount must be between 1 and 10.', 1;

	IF @FinancialMonth IS NOT NULL AND @FinancialMonth NOT BETWEEN 1 AND 12
		THROW 51007, 'DatasetSyntheticMIS: @FinancialMonth must be between 1 and 12.', 1;

	DECLARE
		@GovAccountName nvarchar(255) = NULL,
		@BankName nvarchar(255) = NULL,
		@BankAddress nvarchar(max) = NULL,
		@DummyAccount nvarchar(50) = NULL,
		@CurrentAccount nvarchar(50) = NULL,
		@CA_SortCode nvarchar(10) = NULL,
		@CA_AccountNumber nvarchar(20) = NULL,
		@ReserveAccount nvarchar(50) = NULL,
		@RA_SortCode nvarchar(10) = NULL,
		@RA_AccountNumber nvarchar(20) = NULL;

	IF @TemplateCode IS NULL OR NOT EXISTS (SELECT 1 FROM App.tbTemplate WHERE TemplateCode = @TemplateCode)
		THROW 51001, 'DatasetSyntheticMIS: @TemplateCode not found in App.tbTemplate.', 1;

	IF @IsVatRegistered IS NULL
	BEGIN
		SELECT @IsVatRegistered = IsVatRegistered
		FROM App.tbTemplate
		WHERE TemplateCode = @TemplateCode;
	END

	DECLARE
		@SubjectCode nvarchar(50) = NULL,
		@BusinessName nvarchar(255) = NULL,
		@FullName nvarchar(100) = NULL,
		@BusinessAddress nvarchar(max) = NULL,
		@BusinessEmailAddress nvarchar(255) = NULL,
		@UserEmailAddress nvarchar(255) = NULL,
		@PhoneNumber nvarchar(50) = NULL,
		@CompanyNumber nvarchar(20) = NULL,
		@VatNumber nvarchar(20) = NULL,
		@CalendarCode nvarchar(10) = NULL,
		@JurisdictionCode nvarchar(10) = NULL,
		@UnitOfCharge nvarchar(5) = NULL;

	DECLARE
		@NodeSubjectCode nvarchar(50) = (SELECT TOP (1) SubjectCode FROM App.tbOptions),
		@CoinTypeCode smallint = (SELECT TOP (1) CoinTypeCode FROM App.tbOptions);

	IF NOT EXISTS (SELECT 1 FROM App.tbOptions)
		THROW 51000, 'DatasetSyntheticMIS: App.tbOptions is empty. Configure a node once via the UI, then rerun.', 1;

	SELECT TOP (1)
		@SubjectCode = opt.SubjectCode,
		@JurisdictionCode = opt.JurisdictionCode,
		@UnitOfCharge = opt.UnitOfCharge
	FROM App.tbOptions opt;

	IF EXISTS (SELECT 1 FROM Usr.vwDoc)
	BEGIN
		SELECT TOP (1)
			@BusinessName = CompanyName,
			@BusinessAddress = CompanyAddress,
			@BusinessEmailAddress = CompanyEmailAddress,
			@PhoneNumber = CompanyPhoneNumber,
			@CompanyNumber = CompanyNumber,
			@VatNumber = VatNumber,
			@BankName = BankName,
			@BankAddress = BankAddress,
			@CurrentAccount = CurrentAccountName,
			@CA_AccountNumber = BankAccountNumber,
			@CA_SortCode = BankSortCode
		FROM Usr.vwDoc;
	END

	-- The copied node identity may pre-date the nine-digit VAT constraint. The
	-- synthetic rebuild must carry a valid test identity into BasicSetup, which
	-- creates the indirect-tax reporting profile before the statutory-profile
	-- normalisation step runs.
	IF @IsVatRegistered <> 0
		AND
		(
			LEN(LTRIM(RTRIM(COALESCE(@VatNumber, N'')))) <> 9
			OR LTRIM(RTRIM(COALESCE(@VatNumber, N''))) LIKE N'%[^0-9]%'
		)
		SET @VatNumber = N'999000001';

	-- Background execution must not infer the commissioning identity from the
	-- SQL connection principal. Hosted tenants share that principal, and a
	-- recently recommissioned browser can also hold a stale authentication
	-- cookie. Select an enabled business profile that is durably linked to an
	-- Identity row, preferring an administrator.
	DECLARE @IdentityUserId nvarchar(450);

	SELECT TOP (1)
		@IdentityUserId = asp.Id,
		@FullName = u.UserName,
		@UserEmailAddress = u.EmailAddress
	FROM Usr.tbUser u
		JOIN dbo.AspNetUsers asp
			ON asp.UserName = u.EmailAddress
			OR asp.Email = u.EmailAddress
	WHERE u.IsEnabled <> 0
	ORDER BY u.IsAdministrator DESC, u.UserId, asp.Id;

	IF @IdentityUserId IS NULL
		THROW 51004, 'DatasetSyntheticMIS: no enabled business profile is linked to an Identity user.', 1;

	SELECT TOP (1)
		@CalendarCode = CalendarCode
	FROM Usr.tbUser
	ORDER BY UserId;

	IF @FinancialMonth IS NULL
		SET @FinancialMonth = (SELECT TOP (1) StartMonth FROM App.tbYear ORDER BY YearNumber DESC);

	IF @FinancialMonth IS NULL
		SET @FinancialMonth = 4;

	IF @GovAccountName IS NULL
		SELECT TOP (1) @GovAccountName = s.SubjectName
		FROM Cash.tbTaxType t
			JOIN Subject.tbSubject s ON t.SubjectCode = s.SubjectCode
		ORDER BY t.SubjectCode;

	IF EXISTS (SELECT 1 FROM Subject.tbAccount WHERE AccountTypeCode = 1)
		SELECT TOP (1) @DummyAccount = AccountCode
		FROM Subject.tbAccount
		WHERE AccountTypeCode = 1
		ORDER BY AccountCode;

	IF EXISTS (SELECT 1 FROM Cash.vwReserveAccount)
		SELECT
			@ReserveAccount = ra.AccountName,
			@RA_SortCode = ra.SortCode,
			@RA_AccountNumber = ra.AccountNumber
		FROM Cash.vwReserveAccount ra;

	IF @SubjectCode IS NULL OR @BusinessName IS NULL OR @BusinessAddress IS NULL OR @FullName IS NULL OR @CalendarCode IS NULL OR @JurisdictionCode IS NULL OR @UnitOfCharge IS NULL
		THROW 51002, 'DatasetSyntheticMIS: unable to reverse engineer required node configuration.', 1;

	DECLARE
		@KeepDomainUserCount int = (SELECT COUNT(*) FROM Usr.tbUser),
		@KeepIdentityUserCount int = (SELECT COUNT(*) FROM dbo.AspNetUsers),
		@KeepIdentityRoleCount int = (SELECT COUNT(*) FROM dbo.AspNetUserRoles),
		@KeepIdentityClaimCount int = (SELECT COUNT(*) FROM dbo.AspNetUserClaims),
		@KeepIdentityLoginCount int = (SELECT COUNT(*) FROM dbo.AspNetUserLogins),
		@KeepIdentityTokenCount int = (SELECT COUNT(*) FROM dbo.AspNetUserTokens),
		@KeepRoleCatalogueCount int = (SELECT COUNT(*) FROM dbo.AspNetRoles),
		@KeepRoleClaimCount int = (SELECT COUNT(*) FROM dbo.AspNetRoleClaims);

	-- Recommissioning replaces the accounting dataset, not the tenant's user
	-- directory. Preserve every approved business profile and every ASP.NET
	-- Identity record so additional registrations remain usable afterwards.
	SELECT
		UserId,
		UserName,
		LogonName,
		CalendarCode,
		PhoneNumber,
		MobileNumber,
		EmailAddress,
		Address,
		Avatar,
		Signature,
		IsAdministrator,
		IsEnabled,
		NextProjectNumber,
		ThemeCode,
		InsertedBy,
		InsertedOn,
		UpdatedBy,
		UpdatedOn
	INTO #Keep_UsrUsers
	FROM Usr.tbUser;

	SELECT * INTO #Keep_AspNetUsers FROM dbo.AspNetUsers;
	SELECT * INTO #Keep_AspNetUserRoles FROM dbo.AspNetUserRoles;
	SELECT * INTO #Keep_AspNetUserClaims FROM dbo.AspNetUserClaims;
	SELECT * INTO #Keep_AspNetUserLogins FROM dbo.AspNetUserLogins;
	SELECT * INTO #Keep_AspNetUserTokens FROM dbo.AspNetUserTokens;

	EXEC App.proc_NodeDataInit;

	EXEC App.proc_NodeBusinessInit
		@SubjectCode = @SubjectCode,
		@BusinessName = @BusinessName,
		@FullName = @FullName,
		@BusinessAddress = @BusinessAddress,
		@BusinessEmailAddress = @BusinessEmailAddress,
		@UserEmailAddress = @UserEmailAddress,
		@PhoneNumber = @PhoneNumber,
		@CompanyNumber = @CompanyNumber,
		@VatNumber = @VatNumber,
		@CalendarCode = @CalendarCode,
		@JurisdictionCode = @JurisdictionCode,
		@UnitOfCharge = @UnitOfCharge,
		@IsLive = 0;

	-- NodeBusinessInit creates the administrator needed by a new node. Replace
	-- that bootstrap row with the complete pre-existing business directory.
	DELETE FROM Usr.tbUser;

	INSERT INTO Usr.tbUser
	(
		UserId,
		UserName,
		LogonName,
		CalendarCode,
		PhoneNumber,
		MobileNumber,
		EmailAddress,
		Address,
		Avatar,
		Signature,
		IsAdministrator,
		IsEnabled,
		NextProjectNumber,
		ThemeCode,
		InsertedBy,
		InsertedOn,
		UpdatedBy,
		UpdatedOn
	)
	SELECT
		UserId,
		UserName,
		LogonName,
		CalendarCode,
		PhoneNumber,
		MobileNumber,
		EmailAddress,
		Address,
		Avatar,
		Signature,
		IsAdministrator,
		IsEnabled,
		NextProjectNumber,
		ThemeCode,
		InsertedBy,
		InsertedOn,
		UpdatedBy,
		UpdatedOn
	FROM #Keep_UsrUsers;

	-- Restore Identity only after Usr.tbUser. AspNetUsers_TriggerInsert uses the
	-- business profiles to decide administrator membership; restoring earlier
	-- would incorrectly promote every identity in an empty node.
	INSERT INTO dbo.AspNetUsers
	(
		Id,
		UserName,
		NormalizedUserName,
		Email,
		NormalizedEmail,
		EmailConfirmed,
		PasswordHash,
		SecurityStamp,
		ConcurrencyStamp,
		PhoneNumber,
		PhoneNumberConfirmed,
		TwoFactorEnabled,
		LockoutEnd,
		LockoutEnabled,
		AccessFailedCount
	)
	SELECT
		Id,
		UserName,
		NormalizedUserName,
		Email,
		NormalizedEmail,
		EmailConfirmed,
		PasswordHash,
		SecurityStamp,
		ConcurrencyStamp,
		PhoneNumber,
		PhoneNumberConfirmed,
		TwoFactorEnabled,
		LockoutEnd,
		LockoutEnabled,
		AccessFailedCount
	FROM #Keep_AspNetUsers;

	-- AspNetUsers_TriggerInsert may synchronise administrator and phone fields.
	-- Reapply the snapshot so recommissioning preserves the complete Identity
	-- record, including confirmation and lockout state, byte for byte.
	UPDATE target
	SET
		UserName = source.UserName,
		NormalizedUserName = source.NormalizedUserName,
		Email = source.Email,
		NormalizedEmail = source.NormalizedEmail,
		EmailConfirmed = source.EmailConfirmed,
		PasswordHash = source.PasswordHash,
		SecurityStamp = source.SecurityStamp,
		ConcurrencyStamp = source.ConcurrencyStamp,
		PhoneNumber = source.PhoneNumber,
		PhoneNumberConfirmed = source.PhoneNumberConfirmed,
		TwoFactorEnabled = source.TwoFactorEnabled,
		LockoutEnd = source.LockoutEnd,
		LockoutEnabled = source.LockoutEnabled,
		AccessFailedCount = source.AccessFailedCount
	FROM dbo.AspNetUsers target
		JOIN #Keep_AspNetUsers source ON source.Id = target.Id;

	-- Remove any role rows added by the insert trigger, then restore the exact
	-- pre-recommissioning security assignments.
	DELETE r
	FROM dbo.AspNetUserRoles r
		JOIN #Keep_AspNetUsers u ON u.Id = r.UserId;

	INSERT INTO dbo.AspNetUserRoles (UserId, RoleId)
	SELECT UserId, RoleId
	FROM #Keep_AspNetUserRoles;

	INSERT INTO dbo.AspNetUserClaims (UserId, ClaimType, ClaimValue)
	SELECT UserId, ClaimType, ClaimValue
	FROM #Keep_AspNetUserClaims;

	INSERT INTO dbo.AspNetUserLogins (LoginProvider, ProviderKey, ProviderDisplayName, UserId)
	SELECT LoginProvider, ProviderKey, ProviderDisplayName, UserId
	FROM #Keep_AspNetUserLogins;

	INSERT INTO dbo.AspNetUserTokens (UserId, LoginProvider, Name, Value)
	SELECT UserId, LoginProvider, Name, Value
	FROM #Keep_AspNetUserTokens;

	IF (SELECT COUNT(*) FROM Usr.tbUser) <> @KeepDomainUserCount
		OR (SELECT COUNT(*) FROM dbo.AspNetUsers) <> @KeepIdentityUserCount
		OR (SELECT COUNT(*) FROM dbo.AspNetUserRoles) <> @KeepIdentityRoleCount
		OR (SELECT COUNT(*) FROM dbo.AspNetUserClaims) <> @KeepIdentityClaimCount
		OR (SELECT COUNT(*) FROM dbo.AspNetUserLogins) <> @KeepIdentityLoginCount
		OR (SELECT COUNT(*) FROM dbo.AspNetUserTokens) <> @KeepIdentityTokenCount
		OR (SELECT COUNT(*) FROM dbo.AspNetRoles) <> @KeepRoleCatalogueCount
		OR (SELECT COUNT(*) FROM dbo.AspNetRoleClaims) <> @KeepRoleClaimCount
		THROW 51008, 'DatasetSyntheticMIS: tenant user directory was not restored exactly.', 1;

	DROP TABLE #Keep_UsrUsers;
	DROP TABLE #Keep_AspNetUsers;
	DROP TABLE #Keep_AspNetUserRoles;
	DROP TABLE #Keep_AspNetUserClaims;
	DROP TABLE #Keep_AspNetUserLogins;
	DROP TABLE #Keep_AspNetUserTokens;

	EXEC App.proc_BasicSetup
		@TemplateCode = @TemplateCode,
		@FinancialMonth = @FinancialMonth,
		@CoinTypeCode = @CoinTypeCode,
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
		@IsVatRegistered = @IsVatRegistered,
		@ExpectedAnnualProfit = @ExpectedAnnualProfit,
		@AsOfDate = @AsOfDate;

	DECLARE @ExternalRootCode nvarchar(50) = NULL;

	EXEC App.proc_DefaultCodeGenerator
		@Description = N'External',
		@CheckSql = N'SELECT @cnt = COUNT(*) FROM Subject.tbSubject WHERE SubjectCode = @Code;',
		@UseWholeWords = 1,
		@Code = @ExternalRootCode OUTPUT;

	IF @ExternalRootCode IS NULL
		THROW 51005, 'DatasetSyntheticMIS: failed to generate SubjectCode for External root.', 1;

	IF NOT EXISTS (SELECT 1 FROM Subject.tbSubject WHERE SubjectCode = @ExternalRootCode)
	BEGIN
		INSERT INTO Subject.tbSubject
		(
			SubjectCode,
			SubjectName,
			SubjectTypeCode,
			SubjectStatusCode,
			TransmitStatusCode,
			TaxCode,
			AddressCode,
			AreaCode,
			PhoneNumber,
			EmailAddress
		)
		VALUES
		(
			@ExternalRootCode,
			N'External',
			10,
			1,
			0,
			N'N/A',
			NULL,
			NULL,
			NULL,
			NULL
		);

		INSERT INTO Subject.tbStructural
		(
			SubjectCode,
			Notes
		)
		VALUES
		(
			@ExternalRootCode,
			N'Dataset root for external trading partners'
		);
	END

	MERGE #DatasetCodes AS t
	USING
	(
		SELECT
			N'SUBJECT' AS CodeType,
			N'ExternalRoot' AS CodeName,
			@ExternalRootCode AS CodeValue,
			NULL AS RelatedName,
			N'External structural root' AS Notes
	) AS s
		ON t.CodeType = s.CodeType
		AND t.CodeName = s.CodeName
	WHEN NOT MATCHED THEN
		INSERT (CodeType, CodeName, CodeValue, RelatedName, Notes)
		VALUES (s.CodeType, s.CodeName, s.CodeValue, s.RelatedName, s.Notes)
	WHEN MATCHED THEN
		UPDATE SET
			CodeValue = s.CodeValue,
			RelatedName = s.RelatedName,
			Notes = s.Notes;

	DECLARE
		@ExistingMinYear smallint = (SELECT MIN(YearNumber) FROM App.tbYear),
		@ExistingStartMonth smallint = (SELECT TOP (1) StartMonth FROM App.tbYear WHERE YearNumber = (SELECT MIN(YearNumber) FROM App.tbYear)),
		@ExistingCompletedYearCount smallint = (SELECT COUNT(*) FROM App.tbYear WHERE CashStatusCode = 2),
		@PriorYear smallint;

	IF @ExistingMinYear IS NULL
		THROW 51003, 'DatasetSyntheticMIS: App.tbYear is empty after App.proc_BasicSetup.', 1;

	IF @ExistingStartMonth IS NULL
		SET @ExistingStartMonth = @FinancialMonth;

	-- App.proc_BasicSetup creates the ordinary current horizon. Extend only the
	-- closed historical edge required by the deterministic synthetic scenario.
	-- The default of two completed years preserves the original generator span.
	WHILE @ExistingCompletedYearCount < @CompletedYearCount
	BEGIN
		SET @PriorYear = @ExistingMinYear - 1;

		INSERT INTO App.tbYear (YearNumber, StartMonth, CashStatusCode, Description)
		VALUES
		(
			@PriorYear,
			@ExistingStartMonth,
			2,
			CASE WHEN @ExistingStartMonth > 1
				THEN CONCAT(@PriorYear, '-', @PriorYear - ROUND(@PriorYear, -2) + 1)
				ELSE CONCAT(@PriorYear, '.')
			END
		);

		UPDATE App.tbYear
		SET CashStatusCode = 0
		WHERE YearNumber = @PriorYear;

		EXEC Cash.proc_GeneratePeriods;

		UPDATE App.tbYearPeriod
		SET CashStatusCode = 2
		WHERE YearNumber = @PriorYear;

		UPDATE App.tbYear
		SET CashStatusCode = 2
		WHERE YearNumber = @PriorYear;

		SET @ExistingMinYear = @PriorYear;
		SET @ExistingCompletedYearCount += 1;
	END

    UPDATE App.tbYearPeriod
    SET BusinessTaxRate = 0.19;

	DECLARE
		@CurrentAccountCode nvarchar(10),
		@ReserveAccountCode nvarchar(10);

	SELECT @CurrentAccountCode = AccountCode FROM Cash.vwCurrentAccount;
	SELECT @ReserveAccountCode = AccountCode FROM Cash.vwReserveAccount;

	IF @CurrentAccountCode IS NULL
	BEGIN
		SET @CurrentAccountCode = N'DSCA01';

		IF NOT EXISTS (SELECT 1 FROM Subject.tbAccount WHERE AccountCode = @CurrentAccountCode)
		BEGIN
			INSERT INTO Subject.tbAccount (AccountCode, SubjectCode, AccountName, SortCode, AccountNumber, CashCode, OpeningBalance, CoinTypeCode, AccountTypeCode, LiquidityLevel)
			VALUES (@CurrentAccountCode, @NodeSubjectCode, N'Dataset Current Account', N'00-00-00', N'00000000',
					'CC-BANK', 0, @CoinTypeCode, 0, 0);
		END
	END

	IF @ReserveAccountCode IS NULL
	BEGIN
		SET @ReserveAccountCode = N'DSRA01';

		IF NOT EXISTS (SELECT 1 FROM Subject.tbAccount WHERE AccountCode = @ReserveAccountCode)
		BEGIN
			INSERT INTO Subject.tbAccount (AccountCode, SubjectCode, AccountName, SortCode, AccountNumber, CashCode, OpeningBalance, CoinTypeCode, AccountTypeCode, LiquidityLevel)
			VALUES (@ReserveAccountCode, @NodeSubjectCode, N'Dataset Reserve Account', N'00-00-00', N'00000000',
					NULL, 0, @CoinTypeCode, 0, 1);
		END
	END

	DECLARE
		@OpeningCurrentCash decimal(18,5) = (CASE @EnableOpeningBalance WHEN 1 THEN 25000.00000 ELSE 0 END),
		@OpeningReserveCash decimal(18,5) = (CASE @EnableOpeningBalance WHEN 1 THEN 10000.00000 ELSE 0 END);

	UPDATE Subject.tbAccount
	SET OpeningBalance = @OpeningCurrentCash
	WHERE AccountCode = (SELECT AccountCode FROM Cash.vwCurrentAccount);

	UPDATE Subject.tbAccount
	SET OpeningBalance = @OpeningReserveCash
	WHERE AccountCode = (SELECT AccountCode FROM Cash.vwReserveAccount);

	DECLARE
		@BuyerRootCode nvarchar(50) = NULL,
		@SellerRootCode nvarchar(50) = NULL,
		@StateRootCode nvarchar(50) = NULL;

	EXEC Subject.proc_AddNamespace
		@RootSubjectCode = @ExternalRootCode,
		@SubjectName = N'Buyer',
		@SubjectTypeCode = 10,
		@SubjectCode = @BuyerRootCode OUTPUT;

	EXEC Subject.proc_AddNamespace
		@RootSubjectCode = @ExternalRootCode,
		@SubjectName = N'Seller',
		@SubjectTypeCode = 10,
		@SubjectCode = @SellerRootCode OUTPUT;

	EXEC Subject.proc_AddNamespace
		@RootSubjectCode = @ExternalRootCode,
		@SubjectName = N'State',
		@SubjectTypeCode = 10,
		@SubjectCode = @StateRootCode OUTPUT;

	MERGE #DatasetCodes AS t
	USING
	(
		SELECT N'SUBJECT' AS CodeType, N'BuyerRoot' AS CodeName, @BuyerRootCode AS CodeValue, N'ExternalRoot' AS RelatedName, N'Buyer structural root' AS Notes
		UNION ALL
		SELECT N'SUBJECT', N'SellerRoot', @SellerRootCode, N'ExternalRoot', N'Seller structural root'
		UNION ALL
		SELECT N'SUBJECT', N'StateRoot', @StateRootCode, N'ExternalRoot', N'State structural root'
	) AS s
		ON t.CodeType = s.CodeType
		AND t.CodeName = s.CodeName
	WHEN NOT MATCHED THEN
		INSERT (CodeType, CodeName, CodeValue, RelatedName, Notes)
		VALUES (s.CodeType, s.CodeName, s.CodeValue, s.RelatedName, s.Notes)
	WHEN MATCHED THEN
		UPDATE SET
			CodeValue = s.CodeValue,
			RelatedName = s.RelatedName,
			Notes = s.Notes;
GO
