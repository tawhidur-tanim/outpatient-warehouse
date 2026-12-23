-- The data set comes with its own published monthly figures. The warehouse should give the same numbers.
USE OutpatientWarehouse;
GO
DECLARE @rtt_rows INT, @rtt_same INT, @op_rows INT, @op_same INT;
SELECT @rtt_rows = COUNT(*),
       @rtt_same = SUM(IIF(r.open_pathways = a.incomplete_pathways AND r.within_18_weeks = a.within_18_weeks
                           AND r.over_52_weeks = a.over_52_weeks AND r.over_65_weeks = a.over_65_weeks, 1, 0))
FROM answers.rtt_incomplete AS a
FULL JOIN report.rtt_month_end AS r ON r.month_end = a.month_end AND r.specialty_code = a.specialty_code;

SELECT @op_rows = COUNT(*),
       @op_same = SUM(IIF(r.first_attendances = a.first_attendances AND r.follow_up_attendances = a.follow_up_attendances
                          AND r.telephone_attendances = a.telephone_attendances AND r.did_not_attend = a.dnas
                          AND r.patient_cancellations = a.patient_cancellations AND r.hospital_cancellations = a.hospital_cancellations, 1, 0))
FROM answers.op_monthly AS a
FULL JOIN (SELECT * FROM report.outpatient_monthly WHERE month_start BETWEEN '2023-04-01' AND '2026-03-01') AS r
       ON r.month_start = a.month_start AND r.site_code = a.site_code AND r.specialty_code = a.specialty_code;

SELECT @rtt_rows AS rtt_rows, @rtt_same AS rtt_same, @op_rows AS outpatient_rows, @op_same AS outpatient_same;
IF @rtt_rows <> @rtt_same OR @op_rows <> @op_same THROW 50100, 'Warehouse does not match the published figures.', 1;
GO
