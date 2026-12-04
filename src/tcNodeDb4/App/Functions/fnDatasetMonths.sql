CREATE FUNCTION App.fnDatasetMonths
(
	@LastClosedStartOn date,
	@EconomicStartOn date
)
RETURNS TABLE
AS
RETURN
(
	WITH anchors AS
	(
		SELECT
			CAST(DATEADD
			(
				month,
				1,
				(
					SELECT MIN(CAST(StartOn AS date))
					FROM App.tbYearPeriod
					WHERE YearNumber = (SELECT MIN(YearNumber) FROM App.tbYear)
				)
			) AS date) AS CalendarStartOn,
			CAST(EOMONTH(@LastClosedStartOn) AS date) AS EndOn
	),
	bounded_anchors AS
	(
		SELECT
			CASE
				WHEN @EconomicStartOn IS NOT NULL AND @EconomicStartOn > CalendarStartOn
					THEN @EconomicStartOn
				ELSE CalendarStartOn
			END AS StartOn,
			EndOn
		FROM anchors
	),
	m AS
	(
		SELECT a.StartOn AS MonthStartOn
		FROM bounded_anchors a

		UNION ALL

		SELECT DATEADD(month, 1, MonthStartOn)
		FROM m
		CROSS JOIN bounded_anchors a
		WHERE DATEADD(month, 1, MonthStartOn) <= a.EndOn
	)
	SELECT
		CAST(MonthStartOn AS date) AS MonthStartOn,
		CAST(DATEADD(day, -1, DATEADD(month, 1, MonthStartOn)) AS date) AS MonthEndOn,
		ROW_NUMBER() OVER (ORDER BY MonthStartOn) AS MonthIndex
	FROM m
);
