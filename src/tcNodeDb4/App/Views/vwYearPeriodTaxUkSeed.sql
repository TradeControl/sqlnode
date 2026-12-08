/*
Build-controlled UK Corporation Tax statutory parameter seed ledger.

These rows are provisioning evidence, not a calculation. Each supported UK
financial year must be added deliberately from an authoritative source. Period
generation may inherit an existing configured row or consume an applicable
entry from this ledger; it must not invent fallback rates.

Authoritative rate table:
https://www.gov.uk/government/publications/rates-and-allowances-corporation-tax/rates-and-allowances-corporation-tax
*/
CREATE VIEW App.vwYearPeriodTaxUkSeed
AS
    SELECT
        seed.FinancialYear,
        seed.EffectiveFrom,
        seed.EffectiveTo,
        seed.CorporationTaxMainRate,
        seed.CorporationTaxSmallProfitsRate,
        seed.CorporationTaxMarginalReliefFraction,
        seed.CorporationTaxLowerLimit,
        seed.CorporationTaxUpperLimit,
        seed.IsProvisional,
        SQLDataVersion = CONVERT(real, 4),
        SQLRelease = CONVERT(int, 1),
        SQLBuild = CONVERT(int, 23),
        SourceReference = CONVERT(nvarchar(256),
            N'HMRC Corporation Tax rates and allowances; effective financial year shown')
    FROM
    (
        VALUES
            -- Historic ordinary-company rates. From FY 2015 through FY 2022
            -- the unified rate is represented by equal main/small rates and
            -- zero marginal-relief limits.
            (CONVERT(smallint, 2007), CONVERT(date, '20070401'), CONVERT(date, '20080331'),
             CONVERT(decimal(9,6), 0.30), CONVERT(decimal(9,6), 0.20), CONVERT(decimal(9,6), 0.025),
             CONVERT(decimal(28,5), 300000), CONVERT(decimal(28,5), 1500000), CONVERT(bit, 0)),
            (CONVERT(smallint, 2008), CONVERT(date, '20080401'), CONVERT(date, '20090331'),
             CONVERT(decimal(9,6), 0.28), CONVERT(decimal(9,6), 0.21), CONVERT(decimal(9,6), 0.0175),
             CONVERT(decimal(28,5), 300000), CONVERT(decimal(28,5), 1500000), CONVERT(bit, 0)),
            (CONVERT(smallint, 2009), CONVERT(date, '20090401'), CONVERT(date, '20100331'),
             CONVERT(decimal(9,6), 0.28), CONVERT(decimal(9,6), 0.21), CONVERT(decimal(9,6), 0.0175),
             CONVERT(decimal(28,5), 300000), CONVERT(decimal(28,5), 1500000), CONVERT(bit, 0)),
            (CONVERT(smallint, 2010), CONVERT(date, '20100401'), CONVERT(date, '20110331'),
             CONVERT(decimal(9,6), 0.28), CONVERT(decimal(9,6), 0.21), CONVERT(decimal(9,6), 0.0175),
             CONVERT(decimal(28,5), 300000), CONVERT(decimal(28,5), 1500000), CONVERT(bit, 0)),
            (CONVERT(smallint, 2011), CONVERT(date, '20110401'), CONVERT(date, '20120331'),
             CONVERT(decimal(9,6), 0.26), CONVERT(decimal(9,6), 0.20), CONVERT(decimal(9,6), 0.015),
             CONVERT(decimal(28,5), 300000), CONVERT(decimal(28,5), 1500000), CONVERT(bit, 0)),
            (CONVERT(smallint, 2012), CONVERT(date, '20120401'), CONVERT(date, '20130331'),
             CONVERT(decimal(9,6), 0.24), CONVERT(decimal(9,6), 0.20), CONVERT(decimal(9,6), 0.01),
             CONVERT(decimal(28,5), 300000), CONVERT(decimal(28,5), 1500000), CONVERT(bit, 0)),
            (CONVERT(smallint, 2013), CONVERT(date, '20130401'), CONVERT(date, '20140331'),
             CONVERT(decimal(9,6), 0.23), CONVERT(decimal(9,6), 0.20), CONVERT(decimal(9,6), 0.0075),
             CONVERT(decimal(28,5), 300000), CONVERT(decimal(28,5), 1500000), CONVERT(bit, 0)),
            (CONVERT(smallint, 2014), CONVERT(date, '20140401'), CONVERT(date, '20150331'),
             CONVERT(decimal(9,6), 0.21), CONVERT(decimal(9,6), 0.20), CONVERT(decimal(9,6), 0.0025),
             CONVERT(decimal(28,5), 300000), CONVERT(decimal(28,5), 1500000), CONVERT(bit, 0)),
            (CONVERT(smallint, 2015), CONVERT(date, '20150401'), CONVERT(date, '20160331'),
             CONVERT(decimal(9,6), 0.20), CONVERT(decimal(9,6), 0.20), CONVERT(decimal(9,6), 0),
             CONVERT(decimal(28,5), 0), CONVERT(decimal(28,5), 0), CONVERT(bit, 0)),
            (CONVERT(smallint, 2016), CONVERT(date, '20160401'), CONVERT(date, '20170331'),
             CONVERT(decimal(9,6), 0.20), CONVERT(decimal(9,6), 0.20), CONVERT(decimal(9,6), 0),
             CONVERT(decimal(28,5), 0), CONVERT(decimal(28,5), 0), CONVERT(bit, 0)),
            (CONVERT(smallint, 2017), CONVERT(date, '20170401'), CONVERT(date, '20180331'),
             CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0),
             CONVERT(decimal(28,5), 0), CONVERT(decimal(28,5), 0), CONVERT(bit, 0)),
            (CONVERT(smallint, 2018), CONVERT(date, '20180401'), CONVERT(date, '20190331'),
             CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0),
             CONVERT(decimal(28,5), 0), CONVERT(decimal(28,5), 0), CONVERT(bit, 0)),
            (CONVERT(smallint, 2019), CONVERT(date, '20190401'), CONVERT(date, '20200331'),
             CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0),
             CONVERT(decimal(28,5), 0), CONVERT(decimal(28,5), 0), CONVERT(bit, 0)),
            (CONVERT(smallint, 2020), CONVERT(date, '20200401'), CONVERT(date, '20210331'),
             CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0),
             CONVERT(decimal(28,5), 0), CONVERT(decimal(28,5), 0), CONVERT(bit, 0)),
            (CONVERT(smallint, 2021), CONVERT(date, '20210401'), CONVERT(date, '20220331'),
             CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0),
             CONVERT(decimal(28,5), 0), CONVERT(decimal(28,5), 0), CONVERT(bit, 0)),
            (CONVERT(smallint, 2022), CONVERT(date, '20220401'), CONVERT(date, '20230331'),
             CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0),
             CONVERT(decimal(28,5), 0), CONVERT(decimal(28,5), 0), CONVERT(bit, 0)),
            (CONVERT(smallint, 2023), CONVERT(date, '20230401'), CONVERT(date, '20240331'),
             CONVERT(decimal(9,6), 0.25), CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0.015),
             CONVERT(decimal(28,5), 50000), CONVERT(decimal(28,5), 250000), CONVERT(bit, 0)),
            (CONVERT(smallint, 2024), CONVERT(date, '20240401'), CONVERT(date, '20250331'),
             CONVERT(decimal(9,6), 0.25), CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0.015),
             CONVERT(decimal(28,5), 50000), CONVERT(decimal(28,5), 250000), CONVERT(bit, 0)),
            (CONVERT(smallint, 2025), CONVERT(date, '20250401'), CONVERT(date, '20260331'),
             CONVERT(decimal(9,6), 0.25), CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0.015),
             CONVERT(decimal(28,5), 50000), CONVERT(decimal(28,5), 250000), CONVERT(bit, 0)),
            (CONVERT(smallint, 2026), CONVERT(date, '20260401'), CONVERT(date, '20270331'),
             CONVERT(decimal(9,6), 0.25), CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0.015),
             CONVERT(decimal(28,5), 50000), CONVERT(decimal(28,5), 250000), CONVERT(bit, 0)),
            (CONVERT(smallint, 2027), CONVERT(date, '20270401'), CONVERT(date, '20280331'),
             CONVERT(decimal(9,6), 0.25), CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0.015),
             CONVERT(decimal(28,5), 50000), CONVERT(decimal(28,5), 250000), CONVERT(bit, 1)),
            (CONVERT(smallint, 2028), CONVERT(date, '20280401'), CONVERT(date, '20290331'),
             CONVERT(decimal(9,6), 0.25), CONVERT(decimal(9,6), 0.19), CONVERT(decimal(9,6), 0.015),
             CONVERT(decimal(28,5), 50000), CONVERT(decimal(28,5), 250000), CONVERT(bit, 1))
    ) seed
    (
        FinancialYear, EffectiveFrom, EffectiveTo,
        CorporationTaxMainRate, CorporationTaxSmallProfitsRate,
        CorporationTaxMarginalReliefFraction,
        CorporationTaxLowerLimit, CorporationTaxUpperLimit, IsProvisional
    );
GO
