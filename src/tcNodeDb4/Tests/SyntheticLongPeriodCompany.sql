/*
    Synthetic long-period company regression.

    Run against a completed App.proc_DatasetSyntheticMIS generation created
    with @CompanyIncorporationDate = '2025-06-01' and a July financial year.
    The test is read-only: it does not build or reset the node.
*/
SET NOCOUNT ON;

DECLARE
    @ExpectedIncorporationDate date = '2025-06-01',
    @ExpectedAccountsEnd date = '2026-06-30',
    @SubjectCode nvarchar(50) = (SELECT SubjectCode FROM App.tbOptions),
    @IncorporationDate date;

SELECT @IncorporationDate = setting.DateValue
FROM Cash.tbReportingProfileSetting AS setting
JOIN Cash.tbReportingProfile AS profile
  ON profile.SubjectCode = setting.SubjectCode
 AND profile.ReportingProfileCode = setting.ReportingProfileCode
WHERE profile.SubjectCode = @SubjectCode
  AND profile.ReportingTypeCode = 3
  AND setting.SettingCode = N'COMPANY-INCORPORATION-DATE'
  AND setting.EffectiveTo IS NULL
  AND setting.StatusCode = 1;

IF @IncorporationDate IS NULL
    THROW 52003, 'The synthetic company has no current incorporation date.', 1;

IF @IncorporationDate <> @ExpectedIncorporationDate
    THROW 52004, 'The synthetic company incorporation date is not the long-period fixture date.', 1;

IF NOT EXISTS
(
    SELECT 1
    FROM Cash.tbReportingProfileSetting AS setting
    JOIN Cash.tbReportingProfile AS profile
      ON profile.SubjectCode = setting.SubjectCode
     AND profile.ReportingProfileCode = setting.ReportingProfileCode
    WHERE profile.SubjectCode = @SubjectCode
      AND profile.ReportingTypeCode = 3
      AND setting.SettingCode = N'COMPANY-INCORPORATION-DATE'
      AND setting.EffectiveTo IS NULL
      AND setting.StatusCode = 1
      AND setting.IsReviewed = 1
      AND setting.ValueSourceCode = N'SYNTHETIC'
)
    THROW 52005, 'The incorporation date is not reviewed synthetic statutory evidence.', 1;

IF MONTH((SELECT MIN(StartOn) FROM App.tbYearPeriod)) <> 7
    THROW 52006, 'The long-period fixture does not use a July financial year.', 1;

IF DATEDIFF(month, @IncorporationDate, @ExpectedAccountsEnd) + 1 <= 12
    THROW 52007, 'The fixture does not describe a long first accounts period.', 1;

IF DATEDIFF(month, @IncorporationDate, @ExpectedAccountsEnd) + 1 > 18
    THROW 52008, 'The fixture exceeds the maximum supported first accounts period.', 1;

IF EXISTS
(
    SELECT 1
    FROM Project.tbProject AS project
    WHERE project.CashCode IS NOT NULL
      AND CONVERT(date, project.ActionOn) < @IncorporationDate
)
    THROW 52009, 'The synthetic company has economic Project activity before incorporation.', 1;

IF EXISTS
(
    SELECT 1
    FROM Invoice.tbInvoice AS invoice
    WHERE CONVERT(date, invoice.InvoicedOn) < @IncorporationDate
)
    THROW 52010, 'The synthetic company has invoice activity before incorporation.', 1;

IF EXISTS
(
    SELECT 1
    FROM Cash.tbPayment AS payment
    WHERE CONVERT(date, payment.PaidOn) < @IncorporationDate
)
    THROW 52011, 'The synthetic company has payment activity before incorporation.', 1;

SELECT
    IncorporationDate = @IncorporationDate,
    FirstAccountsEnd = @ExpectedAccountsEnd,
    FirstAccountsMonths = DATEDIFF(month, @IncorporationDate, @ExpectedAccountsEnd) + 1,
    FirstEconomicProjectOn =
    (
        SELECT MIN(CONVERT(date, project.ActionOn))
        FROM Project.tbProject AS project
        WHERE project.CashCode IS NOT NULL
    ),
    FirstInvoiceOn = (SELECT MIN(CONVERT(date, invoice.InvoicedOn)) FROM Invoice.tbInvoice AS invoice),
    FirstPaymentOn = (SELECT MIN(CONVERT(date, payment.PaidOn)) FROM Cash.tbPayment AS payment);
