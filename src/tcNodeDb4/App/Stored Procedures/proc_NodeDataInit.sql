CREATE PROCEDURE App.proc_NodeDataInit
(
	@ClearOperationalHistory bit = 0
)
AS
SET NOCOUNT, XACT_ABORT ON;
BEGIN TRY
	IF EXISTS (SELECT 1 FROM App.tbOptions WHERE IsLive <> 0)
		THROW 51324, 'NodeDataInit: a live tenant cannot be re-initialised.', 1;

	BEGIN TRAN
	DELETE FROM Cash.tbReportingProfileSetting;
	DELETE FROM Cash.tbReportingProfile;
	DELETE FROM Subject.tbRegistration;
	UPDATE Cash.tbTaxType
	SET SubjectCode = null, CashCode = null;

	DELETE FROM App.tbOptions;

	-- A complete node reset deliberately invalidates and removes retained Category Tree history,
	-- including any unfinished submission. Once the active pointer has gone, normalise every
	-- version to mutable Draft state and clear its submission lock so the version-owned integrity
	-- triggers can permit the ordered child-row deletion below.
	UPDATE Cash.tbCategoryVersion
	SET VersionStatusCode = 0,
		EffectiveFromOn = NULL,
		EffectiveToOn = NULL,
		SubmissionLockReference = NULL,
		SubmissionLockSha256 = NULL,
		SubmissionLockedOn = NULL;

	DELETE FROM dbo.AspNetUsers;
	DELETE FROM Cash.tbPayment;
	DELETE FROM Invoice.tbInvoice;

	DELETE FROM Project.tbFlow;
	DELETE FROM Project.tbProject;
	DELETE FROM Object.tbFlow;
	DELETE FROM Object.tbObject;

	-- A demonstration rebuild is itself represented by an active execution, so
	-- ordinary resets must retain operational history. Promotion to live is a
	-- distinct clean-room boundary: remove all demo executions and events, then
	-- restore production numbering without deleting lookup rows referenced by
	-- document templates. Synthetic object references have been removed above,
	-- so their extra Works Order register can now be discarded safely.
	IF @ClearOperationalHistory <> 0
	BEGIN
		DELETE FROM App.tbExecution;
		DELETE FROM App.tbEventLog;

		DELETE FROM App.tbRegister
		WHERE RegisterName NOT IN
		(
			N'Event Log',
			N'Expenses',
			N'Project',
			N'Purchase Order',
			N'Sales Order'
		);

		UPDATE App.tbRegister
		SET NextNumber = CASE RegisterName
			WHEN N'Event Log' THEN 1
			WHEN N'Expenses' THEN 40000
			WHEN N'Project' THEN 30000
			WHEN N'Purchase Order' THEN 20000
			WHEN N'Sales Order' THEN 10000
		END
		WHERE RegisterName IN
		(
			N'Event Log',
			N'Expenses',
			N'Project',
			N'Purchase Order',
			N'Sales Order'
		);

		UPDATE Invoice.tbType
		SET NextNumber = CASE InvoiceTypeCode
			WHEN 0 THEN 10000
			WHEN 1 THEN 20000
			WHEN 2 THEN 30000
			WHEN 3 THEN 40000
		END
		WHERE InvoiceTypeCode IN (0, 1, 2, 3);
	END

	DELETE FROM Subject.tbAccount;
	DELETE FROM Subject.tbVirtual;
	DELETE FROM Subject.tbSubject;
	DELETE FROM Subject.tbAddressType;
	DELETE FROM App.tbYear;
	DELETE FROM App.tbBucket;
	DELETE FROM App.tbUom;
	DELETE FROM Cash.tbCategoryRoot;
	DELETE FROM Cash.tbCategoryTotal;
	DELETE FROM Cash.tbCategoryExp;
	DELETE FROM Cash.tbCategoryCodeMap;
	DELETE FROM Cash.tbCode;
	DELETE FROM App.tbTaxCode;
	DELETE FROM Cash.tbTaxType;
	DELETE FROM Cash.tbCategory;
	DELETE FROM Cash.tbCategoryVersionEvent;
	DELETE FROM Cash.tbCategoryVersion;
	DELETE FROM Usr.tbUser;
	DELETE FROM App.tbCalendar;
	DELETE FROM App.tbTemplate;
    DELETE FROM App.tbSettingDefinition;
    DELETE FROM App.tbReportingTypeRegistrationScheme;
    DELETE FROM App.tbReportingType;
    DELETE FROM App.tbRegistrationScheme;
    DELETE FROM App.tbAuthority;
    DELETE FROM App.tbValueSource;
    DELETE FROM App.tbStatutoryStatus;
    DELETE FROM App.tbValueType;
    DELETE FROM App.tbJurisdiction;
	DELETE FROM Subject.tbExportType;

	IF NOT EXISTS (SELECT * FROM Cash.tbCategoryVersionStatus)
		INSERT INTO Cash.tbCategoryVersionStatus (VersionStatusCode, VersionStatus)
		VALUES (0, N'Draft')
		, (1, N'Published')
		, (2, N'Submitted')
		, (3, N'Archived');

	INSERT INTO Cash.tbCategoryRootType (RootTypeCode, RootType)
	SELECT seed.RootTypeCode, seed.RootType
	FROM (VALUES
		(CAST(0 AS SMALLINT), N'NET_PROFIT'),
		(CAST(1 AS SMALLINT), N'VAT'),
		(CAST(2 AS SMALLINT), N'DISTRIBUTIONS')
	) seed (RootTypeCode, RootType)
	WHERE NOT EXISTS
	(
		SELECT 1
		FROM Cash.tbCategoryRootType existing
		WHERE existing.RootTypeCode = seed.RootTypeCode
	);
	
	IF NOT EXISTS (SELECT * FROM [Cash].[tbChangeType])
		INSERT INTO [Cash].[tbChangeType] ([ChangeTypeCode], [ChangeType])
		VALUES (0, 'Receipt')
		, (1, 'Change')

	IF NOT EXISTS (SELECT * FROM [Cash].[tbChangeStatus])
		INSERT INTO [Cash].[tbChangeStatus] ([ChangeStatusCode], [ChangeStatus])
		VALUES (0, 'Unused')
		, (1, 'Paid')
		, (2, 'Spent')

	IF NOT EXISTS (SELECT * FROM [Cash].[tbTxStatus])
		INSERT INTO [Cash].[tbTxStatus] ([TxStatusCode], [TxStatus])
		VALUES (0, 'Received')
		, (1, 'UTXO')
		, (2, 'Spent')

	IF NOT EXISTS (SELECT * FROM [Subject].[tbTransmitStatus])
		INSERT INTO [Subject].[tbTransmitStatus] ([TransmitStatusCode], [TransmitStatus])
		VALUES (0, 'Disconnected')
		, (1, 'Deploy')
		, (2, 'Update')
		, (3, 'Processed')

	IF NOT EXISTS (SELECT * FROM [Subject].[tbExportType])
		INSERT INTO [Subject].[tbExportType] ([ExportTypeCode], [ExportType])
		VALUES (0, N'Home')
		, (1, N'Export')
		, (2, N'Northern Ireland')

	IF NOT EXISTS (SELECT * FROM [App].[tbTemplate])
        INSERT INTO [App].[tbTemplate]
            ([TemplateCode], [TemplateName], [StoredProcedure], [TemplateDescription], [IsCompany], [IsVatRegistered])
        VALUES
            ('COMIN26',
             'Minimal Micro Company Accounts 2026',
             'App.proc_Template_CO_MICRO_CUR_MIN_2026',
             'Ultra-minimal micro-entity accounting for simple trading companies. One sales code, one cost code, one wages code and one admin code. Statutory mappings are configured separately.',
             1,
             1),

            ('COSTD26',
             'Standard Micro Company Accounts 2026',
             'App.proc_Template_CO_MICRO_CUR_STD_2026',
             'Enhanced micro-entity accounting with sales, direct-cost, administration and depreciation classifications. Statutory mappings are configured separately.',
             1,
             1),
            ('STMIN26',
             'Minimal Sole Trader Accounts 2026 (MTD)',
             'App.proc_Template_ST_SOLE_CUR_MIN_MTD_2026',
             'Minimal sole trader accounting for MTD Income Tax. Statutory mappings are configured separately.',
             0,
             0),

            ('STSTD26',
             'Standard Sole Trader Accounts 2026 (MTD)',
             'App.proc_Template_ST_SOLE_CUR_STD_MTD_2026',
             'Standard sole trader accounting for MTD Income Tax. Statutory mappings are configured separately.',
             0,
             0);

	IF NOT EXISTS (SELECT * FROM [App].[tbTemplateDataset])
		INSERT INTO [App].[tbTemplateDataset]
		(
			[DatasetCode],
			[TemplateCode],
			[DatasetTitle],
			[Notes],
			[IsCompany],
			[IsVatRegistered],
			[UseStdCompanyTemplate],
			[MisOrdersPerMonth],
			[MonthsForward],
			[PriceRatio],
			[QuantityRatio],
			[FloatRatio]
		)
		VALUES
			('COMIPFVT1', 'COMIN26', 'VAT registered profit scenario', 'Generates a VAT-registered synthetic company dataset with profitable trading assumptions.', 1, 1, 0, 2, 3, 3.0000000, 10.0000000, 0.2500000),
			('COMILFVT1', 'COMIN26', 'VAT registered loss scenario', 'Generates a VAT-registered synthetic company dataset with loss-making trading assumptions.', 1, 1, 0, 2, 3, 0.5000000, 10.0000000, 0.2500000),			('COMIPFVT0', 'COMIN26', 'Non-VAT profit scenario', 'Generates a non-VAT synthetic company dataset with profitable trading assumptions.', 1, 0, 0, 2, 3, 3.0000000, 10.0000000, 0.2500000),
			('COMILFVT0', 'COMIN26', 'Non-VAT loss scenario', 'Generates a non-VAT synthetic company dataset with loss-making trading assumptions.', 1, 0, 0, 2, 3, 0.5000000, 10.0000000, 0.2500000),

			('COSIPFVT1', 'COSTD26', 'VAT registered STD profit scenario', 'Generates a VAT-registered synthetic company dataset using the standard template and profitable trading assumptions.', 1, 1, 1, 2, 3, 3.0000000, 10.0000000, 0.2500000),
			('COSILFVT1', 'COSTD26', 'VAT registered STD loss scenario', 'Generates a VAT-registered synthetic company dataset using the standard template and loss-making trading assumptions.', 1, 1, 1, 2, 3, 0.5000000, 10.0000000, 0.2500000),
			('COSIPFVT0', 'COSTD26', 'Non-VAT STD profit scenario', 'Generates a non-VAT synthetic company dataset using the standard template and profitable trading assumptions.', 1, 0, 1, 2, 3, 3.0000000, 10.0000000, 0.2500000),
			('COSILFVT0', 'COSTD26', 'Non-VAT STD loss scenario', 'Generates a non-VAT synthetic company dataset using the standard template and loss-making trading assumptions.', 1, 0, 1, 2, 3, 0.5000000, 10.0000000, 0.2500000),

			('STMIPFVT1', 'STMIN26', 'VAT registered profit scenario', 'Generates a VAT-registered synthetic sole trader dataset using the minimal template and profitable trading assumptions.', 0, 1, 0, 2, 3, 3.0000000, 10.0000000, 0.2500000),
			('STMILFVT1', 'STMIN26', 'VAT registered loss scenario', 'Generates a VAT-registered synthetic sole trader dataset using the minimal template and loss-making trading assumptions.', 0, 1, 0, 2, 3, 0.5000000, 10.0000000, 0.2500000),
			('STMIPFVT0', 'STMIN26', 'Non-VAT profit scenario', 'Generates a non-VAT synthetic sole trader dataset using the minimal template and profitable trading assumptions.', 0, 0, 0, 2, 3, 3.0000000, 10.0000000, 0.2500000),
			('STMILFVT0', 'STMIN26', 'Non-VAT loss scenario', 'Generates a non-VAT synthetic sole trader dataset using the minimal template and loss-making trading assumptions.', 0, 0, 0, 2, 3, 0.5000000, 10.0000000, 0.2500000),

			('STSIPFVT1', 'STSTD26', 'VAT registered profit scenario', 'Generates a VAT-registered synthetic sole trader dataset using the standard template and profitable trading assumptions.', 0, 1, 1, 2, 3, 3.0000000, 10.0000000, 0.2500000),
			('STSILFVT1', 'STSTD26', 'VAT registered loss scenario', 'Generates a VAT-registered synthetic sole trader dataset using the standard template and loss-making trading assumptions.', 0, 1, 1, 2, 3, 0.5000000, 10.0000000, 0.2500000),
			('STSIPFVT0', 'STSTD26', 'Non-VAT profit scenario', 'Generates a non-VAT synthetic sole trader dataset using the standard template and profitable trading assumptions.', 0, 0, 1, 2, 3, 3.0000000, 10.0000000, 0.2500000),
			('STSILFVT0', 'STSTD26', 'Non-VAT loss scenario', 'Generates a non-VAT synthetic sole trader dataset using the standard template and loss-making trading assumptions.', 0, 0, 1, 2, 3, 0.5000000, 10.0000000, 0.2500000);

	IF NOT EXISTS (SELECT * FROM [App].[tbUoc])
		INSERT INTO [App].[tbUoc] ([UnitOfCharge], [UocSymbol], [UocName])
		VALUES
			(N'AED', N'د.إ.‏', N'United Arab Emirates Dirhams')
			,(N'ALL', N'Lek', N'Albania Leke')
			,(N'AMD', N'դր.', N'Armenia Drams')
			,(N'ARS', N'$', N'Argentina Pesos')
			,(N'AUD', N'$', N'Australia Dollars')
			,(N'AZM', N'man.', N'Azerbaijan Manats')
			,(N'BGL', N'лв', N'Bulgaria')
			,(N'BHD', N'د.ب.‏', N'Bahrain Dinars')
			,(N'BND', N'$', N'Brunei Dollars')
			,(N'BOB', N'$b', N'Bolivia Bolivianos')
			,(N'BRL', N'R$ ', N'Brazil Reais')
			,(N'BTC', N'₿', N'Bitcoin')
			,(N'BYB', N'р.', N'Belarus')
			,(N'BZD', N'BZ$', N'Belize Dollars')
			,(N'CAD', N'$', N'Canada Dollars')
			,(N'CHF', N'SFr.', N'Switzerland Francs')
			,(N'CLP', N'$', N'Chile Pesos')
			,(N'CNY', N'￥', N'China Yuan Renminbi')
			,(N'COP', N'$', N'Colombia Pesos')
			,(N'CRC', N'₡', N'Costa Rica Colones')
			,(N'CZK', N'Kč', N'Czech Republic Koruny')
			,(N'DKK', N'kr', N'Denmark Kroner')
			,(N'DOP', N'RD$', N'Dominican Republic Pesos')
			,(N'DZD', N'د.ج.‏', N'Algeria Dinars')
			,(N'EEK', N'kr', N'Estonia Krooni')
			,(N'EGP', N'ج.م.‏', N'Egypt Pounds')
			,(N'EUR', N'€', N'Euro')
			,(N'GBP', N'£', N'UK Pounds')
			,(N'GEL', N'Lari', N'Georgia Lari')
			,(N'GTQ', N'Q', N'Guatemala Quetzales')
			,(N'HKD', N'HK$', N'Hong Kong Dollars')
			,(N'HNL', N'L.', N'Honduras Lempiras')
			,(N'HRK', N'kn', N'Croatia Kuna')
			,(N'HUF', N'Ft', N'Hungary Forint')
			,(N'IDR', N'Rp', N'Indonesia Rupiahs')
			,(N'ILS', N'₪', N'Israel New Shekels')
			,(N'INR', N'रु', N'India Rupees')
			,(N'IQD', N'د.ع.‏', N'Iraq Dinars')
			,(N'IRR', N'ريال', N'Iran Rials')
			,(N'ISK', N'kr.', N'Iceland Kronur')
			,(N'JMD', N'J$', N'Jamaica Dollars')
			,(N'JOD', N'د.ا.‏', N'Jordan Dinars')
			,(N'JPY', N'¥', N'Japan Yen')
			,(N'KES', N'S', N'Kenya Shillings')
			,(N'KGS', N'сом', N'Kyrgyzstan Soms')
			,(N'KRW', N'₩', N'South Korea Won')
			,(N'KWD', N'د.ك.‏', N'Kuwait Dinars')
			,(N'KZT', N'Т', N'Kazakhstan Tenge')
			,(N'LBP', N'ل.ل.‏', N'Lebanon Pounds')
			,(N'LTL', N'Lt', N'Lithuania Litai')
			,(N'LVL', N'Ls', N'Latvia Lati')
			,(N'LYD', N'د.ل.‏', N'Libya Dinars')
			,(N'MAD', N'د.م.‏', N'Morocco Dirhams')
			,(N'MKD', N'ден.', N'Macedonia Denars')
			,(N'MNT', N'₮', N'Mongolia Tugriks')
			,(N'MOP', N'P', N'Macau Patacas')
			,(N'MVR', N'ރ.', N'Maldives Rufiyaa')
			,(N'MXN', N'$', N'Mexico Pesos')
			,(N'MYR', N'R', N'Malaysia Ringgits')
			,(N'NIO', N'C$', N'Nicaragua Cordobas')
			,(N'NOK', N'kr', N'Norway Kroner')
			,(N'NZD', N'$', N'New Zealand Dollars')
			,(N'OMR', N'ر.ع.‏', N'Oman Rials')
			,(N'PAB', N'B/.', N'Panama Balboas')
			,(N'PEN', N'S/.', N'Peru Nuevos Soles')
			,(N'PHP', N'Php', N'Philippines Pesos')
			,(N'PKR', N'Rs', N'Pakistan Rupees')
			,(N'PLN', N'zł', N'Poland Zlotych')
			,(N'PYG', N'Gs', N'Paraguay Guarani')
			,(N'QAR', N'ر.ق.‏', N'Qatar Riyals')
			,(N'ROL', N'lei', N'Romania Lei')
			,(N'RUR', N'р.', N'Russia')
			,(N'SAR', N'ر.س.‏', N'Saudi Arabia Riyals')
			,(N'SEK', N'kr', N'Sweden Kronor')
			,(N'SGD', N'$', N'Singapore Dollars')
			,(N'SIT', N'SIT', N'Slovenia Tolars')
			,(N'SKK', N'Sk', N'Slovakia Koruny')
			,(N'SYP', N'ل.س.‏', N'Syria Pounds')
			,(N'THB', N'฿', N'Thailand Baht')
			,(N'TND', N'د.ت.‏', N'Tunisia Dinars')
			,(N'TRL', N'TL', N'Turkey Liras')
			,(N'TTD', N'TT$', N'Trinidad and Tobago Dollars')
			,(N'TWD', N'NT$', N'Taiwan New Dollars')
			,(N'UAH', N'грн.', N'Ukraine Hryvnia')
			,(N'USD', N'$', N'US Dollars')
			,(N'UYU', N'$U', N'Uruguay Pesos')
			,(N'UZS', N'su''m', N'Uzbekistan Sums')
			,(N'VEB', N'Bs', N'Venezuela Bolivares')
			,(N'VND', N'₫', N'Vietnam Dong')
			,(N'YER', N'ر.ي.‏', N'Yemen Rials')
			,(N'YUN', N'Din.', N'Serbia')
			,(N'ZAR', N'R', N'South Africa Rand')
			,(N'ZWD', N'Z$', N'Zimbabwe Dollar');

    IF NOT EXISTS (SELECT * FROM App.tbJurisdiction)
        INSERT INTO App.tbJurisdiction (JurisdictionCode, JurisdictionName, UocCode)
        VALUES
        ('UK', 'United Kingdom', 'GBP');

    IF NOT EXISTS (SELECT * FROM App.tbValueType)
        INSERT INTO App.tbValueType (ValueTypeCode, ValueTypeName)
        VALUES
            (N'TEXT', N'Text'),
            (N'INTEGER', N'Integer'),
            (N'DECIMAL', N'Decimal'),
            (N'DATE', N'Date'),
            (N'BOOLEAN', N'Boolean');

    IF NOT EXISTS (SELECT * FROM App.tbStatutoryStatus)
        INSERT INTO App.tbStatutoryStatus (StatusCode, StatusName, IsActive)
        VALUES
            (0, N'Draft', 0),
            (1, N'Active', 1),
            (2, N'Inactive', 0),
            (3, N'Expired', 0);

    IF NOT EXISTS (SELECT * FROM App.tbValueSource)
        INSERT INTO App.tbValueSource (ValueSourceCode, ValueSourceName, RequiresReview)
        VALUES
            (N'USER', N'User configured', 1),
            (N'AUTHORITY', N'Authority confirmed', 0),
            (N'IMPORTED', N'Imported', 1),
            (N'SYNTHETIC', N'Synthetic test data', 1);

    IF NOT EXISTS (SELECT * FROM App.tbAuthority)
        INSERT INTO App.tbAuthority (AuthorityCode, JurisdictionCode, AuthorityName)
        VALUES
            (N'HMRC', N'UK', N'HM Revenue and Customs'),
            (N'COMPANIES-HOUSE', N'UK', N'Companies House');

    IF NOT EXISTS (SELECT * FROM App.tbRegistrationScheme)
        INSERT INTO App.tbRegistrationScheme
            (RegistrationSchemeCode, AuthorityCode, SchemeName, ValueTypeCode, ValidationPattern, IsSensitive, IsSingleValue)
        VALUES
            (N'GB-NI', N'HMRC', N'National Insurance number', N'TEXT', N'^[A-Z]{2}[0-9]{6}[A-D]$', 1, 1),
            (N'GB-UTR', N'HMRC', N'Unique Taxpayer Reference', N'TEXT', N'^[0-9]{10}$', 1, 1);

    IF NOT EXISTS (SELECT * FROM App.tbReportingType)
        INSERT INTO App.tbReportingType
            (ReportingTypeCode, AuthorityCode, ReportingTypeName, RequiresTaxSource)
        VALUES
            (0, N'HMRC', N'Indirect tax reporting', 0),
            (1, N'HMRC', N'Self-employment income reporting', 1),
            (2, N'HMRC', N'Company tax reporting', 1),
            (3, N'COMPANIES-HOUSE', N'Statutory accounts reporting', 1);

    INSERT INTO App.tbReportingTypeRegistrationScheme
        (ReportingTypeCode, RegistrationSchemeCode)
    SELECT seed.ReportingTypeCode, seed.RegistrationSchemeCode
    FROM
    (
        VALUES
            (1, N'GB-NI'),
            (1, N'GB-UTR'),
            (2, N'GB-UTR')
    ) seed (ReportingTypeCode, RegistrationSchemeCode)
    WHERE NOT EXISTS
    (
        SELECT 1
        FROM App.tbReportingTypeRegistrationScheme existing
        WHERE existing.ReportingTypeCode = seed.ReportingTypeCode
          AND existing.RegistrationSchemeCode = seed.RegistrationSchemeCode
    );

    INSERT INTO App.tbSettingDefinition
        (SettingCode, SettingName, JurisdictionCode, AuthorityCode, ReportingTypeCode, ValueTypeCode, AllowedValues)
    SELECT seed.SettingCode, seed.SettingName, seed.JurisdictionCode, seed.AuthorityCode,
        seed.ReportingTypeCode, seed.ValueTypeCode, seed.AllowedValues
    FROM (VALUES
            (N'ACCOUNTING-BASIS', N'Accounting basis', N'UK', N'HMRC', 1, N'TEXT', N'["CASH","ACCRUAL"]'),
            (N'QUARTERLY-PERIOD-TYPE', N'Quarterly period type', N'UK', N'HMRC', 1, N'TEXT', N'["STANDARD","CALENDAR"]'),
            (N'PERIODS-OF-ACCOUNT', N'Periods of account choice', N'UK', N'HMRC', 1, N'TEXT', NULL),
            (N'LATE-DATE-ELECTION', N'Late accounting date rule election', N'UK', N'HMRC', 1, N'BOOLEAN', NULL),
            (N'CLASS4-EXEMPTION', N'Class 4 exemption reason', N'UK', N'HMRC', 1, N'TEXT', NULL),
            (N'CT-ASSOCIATED-COMPANIES', N'CT associated companies', N'UK', N'HMRC', 2, N'INTEGER', NULL),
            (N'CT-UK-RESIDENT', N'CT UK resident', N'UK', N'HMRC', 2, N'BOOLEAN', NULL),
            (N'CT-CLOSE-INVESTMENT-HOLDING', N'CT close investment holding company', N'UK', N'HMRC', 2, N'BOOLEAN', NULL),
            (N'CT-RING-FENCE-PROFITS', N'CT ring-fence profits', N'UK', N'HMRC', 2, N'BOOLEAN', NULL),
            (N'ACCOUNTING-STANDARD', N'Accounting standard', N'UK', N'COMPANIES-HOUSE', 3, N'TEXT', N'["FRS-105"]'),
            (N'ACCOUNTS-TYPE', N'Accounts type', N'UK', N'COMPANIES-HOUSE', 3, N'TEXT', N'["MICRO-ENTITY"]'),
            (N'BALANCE-SHEET-FORMAT', N'Balance sheet format', N'UK', N'COMPANIES-HOUSE', 3, N'TEXT', N'["FORMAT-1","FORMAT-2"]'),
            (N'COMPANY-INCORPORATION-DATE', N'Company incorporation date', N'UK', N'COMPANIES-HOUSE', 3, N'DATE', NULL),
            (N'ACCOUNTING-POLICIES', N'Accounting policies narrative', N'UK', N'COMPANIES-HOUSE', 3, N'TEXT', NULL)
    ) seed (SettingCode, SettingName, JurisdictionCode, AuthorityCode, ReportingTypeCode, ValueTypeCode, AllowedValues)
    WHERE NOT EXISTS
    (
        SELECT 1 FROM App.tbSettingDefinition existing
        WHERE existing.SettingCode = seed.SettingCode
    );

	IF NOT EXISTS (SELECT * FROM [Subject].[tbAccountType])
		INSERT INTO [Subject].[tbAccountType] ([AccountTypeCode], [AccountType])
		VALUES
		    (0, 'CASH')
		    , (1, 'DUMMY')
		    , (2, 'ASSET')

    IF NOT EXISTS (SELECT * FROM [Subject].[tbBalanceConstraint])
        INSERT INTO [Subject].[tbBalanceConstraint] ([BalanceConstraintCode], [BalanceConstraint])
        VALUES
            (0, N'Neutral'),
            (1, N'No Negatives'),
            (2, N'No Positives');

	IF NOT EXISTS (SELECT * FROM [App].[tbExecutionStatus])
		INSERT INTO [App].[tbExecutionStatus] ([ExecutionStatusCode], [ExecutionStatus])
		VALUES
			(0, 'Pending')
			, (1, 'Running')
			, (2, 'Succeeded')
			, (3, 'Failed')
			, (4, 'Cancelled')

	IF NOT EXISTS (SELECT * FROM [App].[tbEventType])
		INSERT INTO [App].[tbEventType] ([EventTypeCode], [EventType])
		VALUES
		(0, 'Error')
		, (1, 'Warning')
		, (2, 'Information')
		, (3, 'Price Change')
		, (4, 'Reschedule')
		, (5, 'Delivered')
		, (6, 'Status Change')
		, (7, 'Payment')
		, (8, 'Pay Address')

	IF NOT EXISTS (SELECT * FROM [Cash].[tbAssetType])
		INSERT INTO [Cash].[tbAssetType] ([AssetTypeCode], [AssetType])
		VALUES
		(0, 'DEBTORS')
		, (1, 'CREDITORS')
		, (2, 'BANK')
		, (3, 'CASH')
		, (4, 'CASH ACCOUNTS')
		, (5, 'CAPITAL')

	IF NOT EXISTS (SELECT * FROM [Cash].[tbPaymentStatus])
		INSERT INTO [Cash].[tbPaymentStatus] ([PaymentStatusCode], [PaymentStatus])
		VALUES
		(0, 'Unposted')
		, (1, 'Posted')
		, (2, 'Transfer')

	IF NOT EXISTS (SELECT * FROM [App].[tbMonth])
		INSERT INTO [App].[tbMonth] ([MonthNumber], [MonthName])
		VALUES
		(1, 'JAN')
		, (2, 'FEB')
		, (3, 'MAR')
		, (4, 'APR')
		, (5, 'MAY')
		, (6, 'JUN')
		, (7, 'JUL')
		, (8, 'AUG')
		, (9, 'SEP')
		, (10, 'OCT')
		, (11, 'NOV')
		, (12, 'DEC')

	IF NOT EXISTS (SELECT * FROM [Cash].[tbCoinType])
		INSERT INTO [Cash].[tbCoinType] ([CoinTypeCode], [CoinType])
		VALUES
		(0, 'Main')
		, (1, 'TestNet')
		, (2, 'Fiat')


	IF NOT EXISTS(SELECT * FROM App.tbEventType)
		INSERT INTO App.tbEventType (EventTypeCode, EventType)
		VALUES (0, 'Error')
		, (1, 'Warning')
		, (2, 'Information')
		, (3, 'Price Change')
		, (4, 'Reschedule')
		, (5, 'Delivered')
		, (6, 'Status Change')
		, (7, 'Payment')
		, (8, 'Pay Address');

	IF NOT EXISTS(SELECT * FROM App.tbMonth)
		INSERT INTO App.tbMonth (MonthNumber, MonthName)
		VALUES (1, 'JAN')
		, (2, 'FEB')
		, (3, 'MAR')
		, (4, 'APR')
		, (5, 'MAY')
		, (6, 'JUN')
		, (7, 'JUL')
		, (8, 'AUG')
		, (9, 'SEP')
		, (10, 'OCT')
		, (11, 'NOV')
		, (12, 'DEC');

	IF NOT EXISTS(SELECT * FROM Object.tbAttributeType)
		INSERT INTO Object.tbAttributeType (AttributeTypeCode, AttributeType)
		VALUES (0, 'Order')
		, (1, 'Quote');

	IF NOT EXISTS(SELECT * FROM Object.tbSyncType)
		INSERT INTO Object.tbSyncType (SyncTypeCode, SyncType)
		VALUES (0, 'SYNC')
		, (1, 'ASYNC')
		, (2, 'CALL-OFF');

	IF NOT EXISTS(SELECT * FROM App.tbBucketInterval)
		INSERT INTO App.tbBucketInterval (BucketIntervalCode, BucketInterval)
		VALUES (0, 'Day')
		, (1, 'Week')
		, (2, 'Month');

	IF NOT EXISTS(SELECT * FROM App.tbBucketType)
		INSERT INTO App.tbBucketType (BucketTypeCode, BucketType)
		VALUES (0, 'Default')
		, (1, 'Sunday')
		, (2, 'Monday')
		, (3, 'Tuesday')
		, (4, 'Wednesday')
		, (5, 'Thursday')
		, (6, 'Friday')
		, (7, 'Saturday')
		, (8, 'Month');

	IF NOT EXISTS(SELECT * FROM App.tbCodeExclusion)
		INSERT INTO App.tbCodeExclusion (ExcludedTag)
		VALUES ('Limited')
		, ('Ltd')
		, ('PLC');

	IF NOT EXISTS(SELECT * FROM App.tbDocClass)
		INSERT INTO App.tbDocClass (DocClassCode, DocClass)
		VALUES (0, 'Product')
		, (1, 'Money');

	IF NOT EXISTS(SELECT * FROM App.tbDocType)
		INSERT INTO App.tbDocType (DocTypeCode, DocType, DocClassCode)
		VALUES (0, 'Quotation', 0)
		, (1, 'Sales Order', 0)
		, (2, 'Enquiry', 0)
		, (3, 'Purchase Order', 0)
		, (4, 'Sales Invoice', 1)
		, (5, 'Credit Note', 1)
		, (6, 'Debit Note', 1);

	IF NOT EXISTS(SELECT * FROM App.tbRecurrence)
		INSERT INTO App.tbRecurrence (RecurrenceCode, Recurrence)
		VALUES (0, 'On Demand')
		, (1, 'Monthly')
		, (2, 'Quarterly')
		, (3, 'Bi-annual')
		, (4, 'Yearly');

	IF NOT EXISTS(SELECT * FROM App.tbRounding)
		INSERT INTO App.tbRounding (RoundingCode, Rounding)
		VALUES (0, 'Round')
		, (1, 'Truncate');


	IF NOT EXISTS(SELECT * FROM Cash.tbCategoryType)
		INSERT INTO Cash.tbCategoryType (CategoryTypeCode, CategoryType)
		VALUES (0, 'Nominal')
		, (1, 'Total')
		, (2, 'Expression');

    IF NOT EXISTS(SELECT * FROM Cash.tbCategoryExpSyntax)
        INSERT INTO Cash.tbCategoryExpSyntax (SyntaxTypeCode, SyntaxType)
        VALUES (0, 'Both')
        , (1, 'Libre')
        , (2, 'Excel');

      IF NOT EXISTS(SELECT * FROM Cash.tbCategoryExprFormat)
        INSERT INTO Cash.tbCategoryExprFormat (TemplateCode, Template, TemplateDescription)
        VALUES ('Cash0', '#,##0;[Red](#,##0);_-', 'Accounting style, 0 decimal places')
		, ('Cash2', '#,##0.00;[Red](#,##0.00);_-', 'Accounting style, 2 decimal places')
		, ('Free', 'Excel', 'Free Text Excel Format String')
		, ('Num0', '0', 'Number, 0 decimal places')
		, ('Num1', '0.0', 'Number, 1 decimal place')
		, ('Num2', '0.00', 'Number, 2 decimal places')
		, ('Pct0', '0%', 'Percentage, 0 decimal places')
		, ('Pct1', '0.0%', 'Percentage, 1 decimal place')
		, ('Pct2', '0.00%', 'Percentage, 2 decimal places')
		, ('Text', '@', 'Text format');
        
	IF NOT EXISTS(SELECT * FROM Cash.tbEntryType)
		INSERT INTO Cash.tbEntryType (CashEntryTypeCode, CashEntryType)
		VALUES (0, 'Payment')
		, (1, 'Invoice')
		, (2, 'Order')
		, (3, 'Quote')
		, (4, 'Business Tax')
		, (5, 'Vat')
		, (6, 'Forecast')
		, (7, 'Transfers');

	IF NOT EXISTS(SELECT * FROM Cash.tbPolarity)
		INSERT INTO Cash.tbPolarity (CashPolarityCode, CashPolarity)
		VALUES (0, 'Expense')
		, (1, 'Income')
		, (2, 'Neutral');

	IF NOT EXISTS(SELECT * FROM Cash.tbStatus)
		INSERT INTO Cash.tbStatus (CashStatusCode, CashStatus)
		VALUES (0, 'Forecast')
		, (1, 'Current')
		, (2, 'Closed')
		, (3, 'Archived');

	IF NOT EXISTS(SELECT * FROM Cash.tbTaxType)
		INSERT INTO Cash.tbTaxType (TaxTypeCode, TaxType, MonthNumber, RecurrenceCode, OffsetDays)
		VALUES (0, 'Corporation Tax', 1, 4, 275)
		, (1, 'Vat', 1, 2, 31)
		, (2, 'N.I.', 1, 1, 0)
		, (3, 'General', 1, 0, 0)
        , (4, 'Sole Trader Tax', 1, 4, 300)
        , (5, 'Quarterly Return', 1, 2, 31)
        ;

	IF NOT EXISTS(SELECT * FROM Cash.tbType)
		INSERT INTO Cash.tbType (CashTypeCode, CashType)
		VALUES (0, 'TRADE')
		, (1, 'EXTERNAL')
		, (2, 'MONEY');

	IF NOT EXISTS(SELECT * FROM Invoice.tbStatus)
		INSERT INTO Invoice.tbStatus (InvoiceStatusCode, InvoiceStatus)
		VALUES (1, 'Invoiced')
		, (2, 'Partially Paid')
		, (3, 'Paid')
		, (0, 'Pending');

	IF NOT EXISTS(SELECT * FROM Invoice.tbType)
		INSERT INTO Invoice.tbType (InvoiceTypeCode, InvoiceType, CashPolarityCode, NextNumber)
		VALUES (0, 'Sales Invoice', 1, 10000)
		, (1, 'Credit Note', 0, 20000)
		, (2, 'Purchase Invoice', 0, 30000)
		, (3, 'Debit Note', 1, 40000);

	IF NOT EXISTS (SELECT * FROM Cash.tbPaymentStatus)
		INSERT INTO Cash.tbPaymentStatus (PaymentStatusCode, PaymentStatus)
		VALUES (0, 'Unposted')
		, (1, 'Payment')
		, (2, 'Transfer');

	IF NOT EXISTS(SELECT * FROM Subject.tbStatus)
		INSERT INTO Subject.tbStatus (SubjectStatusCode, SubjectStatus)
		VALUES (0, 'Pending')
		, (1, 'Active')
		, (2, 'Hot')
		, (3, 'Dead');

	IF NOT EXISTS(SELECT * FROM Project.tbOpStatus)
		INSERT INTO Project.tbOpStatus (OpStatusCode, OpStatus)
		VALUES (0, 'Pending')
		, (1, 'In-progress')
		, (2, 'Complete');

	IF NOT EXISTS(SELECT * FROM Project.tbStatus)
		INSERT INTO Project.tbStatus (ProjectStatusCode, ProjectStatus)
		VALUES (0, 'Pending')
		, (1, 'Open')
		, (2, 'Closed')
		, (3, 'Charged')
		, (4, 'Cancelled')
		, (5, 'Archive');

	IF NOT EXISTS(SELECT * FROM App.tbDocOpenMode)
		INSERT INTO App.tbDocOpenMode (OpenMode, OpenModeDescription)
		VALUES (0, 'Normal')
		, (1, 'Datasheet')
		, (2, 'Default Printing')
		, (3, 'Direct Printing')
		, (4, 'Print Preview')
		, (5, 'Email RTF')
		, (6, 'Email HTML')
		, (7, 'Email Snapshot')
		, (8, 'Email PDF');

	IF NOT EXISTS(SELECT * FROM App.tbRegister)
		INSERT INTO App.tbRegister (RegisterName, NextNumber)
		VALUES ('Expenses', 40000)
		, ('Event Log', 1)
		, ('Project', 30000)
		, ('Purchase Order', 20000)
		, ('Sales Order', 10000);

	IF NOT EXISTS (SELECT * FROM Cash.tbTaxTagClass)
		INSERT INTO Cash.tbTaxTagClass (TagClassCode, TagClass)
		VALUES (0, 'Rollup')
		, (1, 'Component')
        , (2, 'Derived');

	IF NOT EXISTS (SELECT * FROM Cash.tbTaxTagMapType)
		INSERT INTO Cash.tbTaxTagMapType (MapTypeCode, MapType)
		VALUES (0, 'Category')
		, (1, 'CashCode');

	IF NOT EXISTS(SELECT * FROM App.tbDoc)
		INSERT INTO App.tbDoc (DocTypeCode, ReportName, OpenMode, Description)
		VALUES (0, 'Project_QuotationStandard', 2, 'Standard Quotation')
		, (0, 'Project_QuotationTextual', 2, 'Textual Quotation')
		, (1, 'Project_SalesOrder', 2, 'Standard Sales Order')
		, (2, 'Project_PurchaseEnquiryDeliveryStandard', 2, 'Standard Transport Enquiry')
		, (2, 'Project_PurchaseEnquiryDeliveryTextual', 2, 'Textual Transport Enquiry')
		, (2, 'Project_PurchaseEnquiryStandard', 2, 'Standard Purchase Enquiry')
		, (2, 'Project_PurchaseEnquiryTextual', 2, 'Textual Purchase Enquiry')
		, (3, 'Project_PurchaseOrder', 2, 'Standard Purchase Order')
		, (3, 'Project_PurchaseOrderDelivery', 2, 'Purchase Order for Delivery')
		, (4, 'Invoice_Sales', 2, 'Standard Sales Invoice')
		, (4, 'Invoice_SalesLetterhead', 2, 'Sales Invoice for Letterhead Paper')
		, (5, 'Invoice_CreditNote', 2, 'Standard Credit Note')
		, (5, 'Invoice_CreditNoteLetterhead', 2, 'Credit Note for Letterhead Paper')
		, (6, 'Invoice_DebitNote', 2, 'Standard Debit Note')
		, (6, 'Invoice_DebitNoteLetterhead', 2, 'Debit Note for Letterhead Paper');

    IF NOT EXISTS(SELECT * FROM Subject.tbClass)
        INSERT INTO Subject.tbClass (SubjectClassCode, SubjectClass)
        VALUES (0, 'Virtual')
        , (1, 'Real')
        , (2, 'Structural');

    IF NOT EXISTS(SELECT * FROM Subject.tbType)
        INSERT INTO Subject.tbType (SubjectTypeCode, CashPolarityCode, SubjectClassCode, SubjectType)
        VALUES (0, 0, 0, 'Supplier')
        , (1, 1, 0, 'Customer')
        , (2, 1, 0, 'Prospect')
        , (4, 1, 0, 'Company')
        , (5, 0, 0, 'Bank')
        , (7, 0, 0, 'Other')
        , (8, 0, 0, 'TBC')
        , (9, 0, 1, 'Employee')
        , (10, 2, 2, 'External');

    IF NOT EXISTS(SELECT * FROM Subject.tbAddressType)
        INSERT INTO Subject.tbAddressType (AddressTypeCode, AddressType)
        VALUES (0, 'Trading')
        , (2, 'Registered')
        , (3, 'Finance');

	IF NOT EXISTS(SELECT * FROM Cash.tbCoinType)
		INSERT INTO Cash.tbCoinType (CoinTypeCode, CoinType)
		VALUES (0, 'Main')
		, (1, 'TestNet')
		, (2, 'Fiat');

	IF NOT EXISTS(SELECT * FROM Cash.tbChangeType)
		INSERT INTO Cash.tbChangeType (ChangeTypeCode, ChangeType) 
		VALUES (0, 'Receipt')
		, (1, 'Change');

	IF NOT EXISTS(SELECT * FROM Cash.tbChangeStatus)
		INSERT INTO Cash.tbChangeStatus (ChangeStatusCode, ChangeStatus) 
		VALUES (0, 'Unused')
		, (1, 'Paid')
		, (2, 'Spent');

	IF NOT EXISTS(SELECT * FROM Subject.tbTransmitStatus)
		INSERT INTO Subject.tbTransmitStatus (TransmitStatusCode, TransmitStatus)
		VALUES (0, 'Disconnected')
		, (1, 'Deploy')
		, (2, 'Update')
		, (3, 'Processed');

	IF NOT EXISTS(SELECT * FROM Subject.tbAccountType)
		INSERT INTO Subject.tbAccountType (AccountTypeCode, AccountType)
		VALUES (0, 'CASH'), (1, 'DUMMY'), (2, 'ASSET');

	IF NOT EXISTS(SELECT * FROM Cash.tbAssetType)
		INSERT INTO Cash.tbAssetType (AssetTypeCode, AssetType)
		VALUES (0, 'DEBTORS')
		, (1, 'CREDITORS')
		, (2, 'BANK')
		, (3, 'CASH')
		, (4, 'CASH ACCOUNTS')
		, (5, 'CAPITAL');

    IF NOT EXISTS(SELECT * FROM Web.tbTemplateStatus)
        INSERT INTO Web.tbTemplateStatus (TemplateStatusCode, TemplateStatus)
        VALUES
            (0, 'Unknown'),
            (1, 'Valid'),
            (2, 'Invalid');

    IF NOT EXISTS (SELECT * FROM Usr.tbTheme)
        INSERT INTO Usr.tbTheme
        (
            ThemeCode,
            ThemeName,
            CssFile
        )
        VALUES
        ('ORANGE', 'Orange', 'theme-orange.css'),
        ('BLUE',   'Blue',   'theme-blue.css'),
        ('GREEN',  'Green',  'theme-green.css'),
        ('DARK',   'Dark',   'theme-dark.css'),
        ('PINK', 'Pink', 'theme-pink.css'),
        ('RED', 'Red', 'theme-red.css');

	INSERT INTO App.tbText (TextId, Message, Arguments)
	SELECT source.TextId, source.Message, source.Arguments
	FROM
	(
		VALUES (1003, 'Enter new menu name', 0)
		, (1004, 'Team Menu', 0)
		, (1005, 'Ok to delete <1>', 1)
		, (1006, 'Documents cannot be converted into folders. Either delete the document or create a new folder elsewhere on the menu. Press esc key to undo changes.', 0)
		, (1007, '<Menu Item Text>', 0)
		, (1008, 'Documents cannot have other menu items added to them. Please select a folder then try again.', 0)
		, (1009, 'The root cannot be deleted. Please modify the text or remove the menu itself.', 0)
		, (1189, 'Error <1>', 1)
		, (1190, '<1> Source: <2>  (err <3>) <4>', 4)
		, (1192, 'Server error listing:', 0)
		, (1193, 'days', 0)
		, (1194, 'Ok to delete the selected task and all tasks upon which it depends?', 0)
		, (1208, 'A/No: <3>, Ref.: <2>, Title: <4>, Status: <6>. Dear <1>, <5> <7>', 7)
		, (1209, 'Yours sincerely, <1> <2> T: <3> M: <4> W: <5>', 5)
		, (1210, 'Okay to cancel invoice <1>?', 1)
		, (1211, 'Invoice <1> cannot be cancelled because there are payments assigned to it.  Use the debit/credit facility if this account is not properly reconciled.', 1)
		, (1212, 'Invoices are outstanding against account <1>.	By specifying a cash code, invoices will not be matched. Cash codes should only be entered for miscellaneous charges.', 1)
		, (1213, 'Account <1> has no invoices outstanding for this payment and therefore cannot be posted. Please specify a cash code so that one can be automatically generated.', 1)
		, (1214, 'Invoiced', 0)
		, (1215, 'Ordered', 0)
		, (1217, 'Order charge differs from the invoice. Reconcile <1>?', 1)
		, (1218, 'Raise invoice and pay expenses now?', 0)
		, (1219, 'Reserve Balance', 0)
		, (1220, 'Invoices deployed to the network cannot be deleted. Add a credit/debit note instead.', 0)
		, (1221, 'Service Log cleared down.', 0)
		, (1222, 'Task Change Log cleared down.', 0)
		, (1223, 'Invoice Change Log cleared down.', 0)
		, (1224, 'Raise corresponding invoices?', 0)
		, (1225, 'Initialising <1>', 1)
        , (1226, 'Tax Type Disabled. Rate must be zero.', 0)
		, (2002, 'Only administrators have access to the system configuration features of this application.', 0)
		, (2003, 'You are not a registered user of this system. Please contact the Administrator if you believe you should have access.', 0)
		, (2004, 'The primary key you have entered contains invalid characters. Digits and letters should be used for these keys. Please amend accordingly or press Esc to cancel.', 0)
		, (2136, 'You have attempted to execute an Application.Run command with an invalid string. The run string is <1>. The error is <2>', 2)
		, (2188, '<1>', 1)
		, (2206, 'Reminder: You are due for a period end close down.  Please follow the relevant procedures to complete this task. Once all financial data has been consolidated, use the Administrator to move onto the next period.', 0)
		, (2312, 'The system is not setup correctly. Make sure you have completed the initialisation procedures then try again.', 0)
		, (3002, 'Periods not generated successfully. Contact support.', 0)
		, (3003, 'Okay to close down the active period? Before proceeding make sure that you have entered and checked your cash details. All invoices and cash transactions will be transferred into the Cash Flow analysis module.', 0)
		, (3004, 'Margin', 0)
		, (3005, 'Opening Balance', 0)
		, (3006, 'Rebuild executed successfully', 0)
		, (3007, 'Ok to rebuild cash accounts? Make sure no transactions are being processed, as this will re-set and update all your invoices.', 0)
		, (3009, 'Charged', 0)
		, (3010, 'Service', 0)
		, (3011, 'Ok to rebuild cash flow history for account <1>? This would normally be required when payments or invoices have been retrospectively revised, or opening balances altered.', 1)
		, (3012, 'Ok to raise an invoice for this task? Use the Invoicing program to create specific invoice types with multiple tasks and additional charges.', 0)
		, (3013, 'Current Balance', 0)
		, (3014, 'This entry cannot be rescheduled', 0)
		, (3015, 'Dummy accounts are retired and cannot be created or modified', 0)
		, (3016, 'Operations cannot end before they have been started', 0)
		, (3017, 'Cash codes must be of catagory type MONEY', 0)
		, (3018, 'The balance for this account is zero. Check for unposted payments.', 0)
	) AS source (TextId, Message, Arguments)
	WHERE NOT EXISTS
	(
		SELECT 1
		FROM App.tbText target
		WHERE target.TextId = source.TextId
	);

	COMMIT TRAN
END TRY
BEGIN CATCH
	EXEC App.proc_ErrorLog;
	THROW;
END CATCH
