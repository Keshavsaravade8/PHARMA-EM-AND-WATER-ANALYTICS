
/*==============================================================
  PHARMACEUTICAL EM & WATER MONITORING ANALYTICS
  SQL SERVER PROJECT
==============================================================*/


/*==============================================================
  STEP 1: INITIAL DATA EXPLORATION
==============================================================*/

-- View Environmental Monitoring data
SELECT * FROM EM_Raw;

-- Count EM records
SELECT COUNT(*) AS Total_EM_Records
FROM EM_Raw;


-- View Water Monitoring data
SELECT * FROM Water_Raw;

-- Count Water records
SELECT COUNT(*) AS Total_Water_Records
FROM Water_Raw;


-- Count CAPA records
SELECT COUNT(*) AS Total_CAPA_Records
FROM CAPA_Log;


/*==============================================================
  STEP 2: DATA QUALITY VALIDATION
  Orphan CAPA references should ideally be zero
==============================================================*/

SELECT COUNT(*) AS Orphan_CAPA_References
FROM Water_Raw w
LEFT JOIN CAPA_Log c
    ON w.CAPA_Ref = c.CAPA_Ref
WHERE w.CAPA_Ref IS NOT NULL
  AND c.CAPA_Ref IS NULL;


/*==============================================================
  STEP 3: CHECK STATUS RELATIONSHIP WITH WATER LIMITS
==============================================================*/

SELECT
    Water_Type,
    Alert_Limit_CFU,
    Action_Limit_CFU,
    Status,
    COUNT(*) AS Total_Samples,
    MIN(TMC_CFU_per_100mL) AS Min_TMC,
    MAX(TMC_CFU_per_100mL) AS Max_TMC
FROM Water_Raw
GROUP BY
    Water_Type,
    Alert_Limit_CFU,
    Action_Limit_CFU,
    Status
ORDER BY
    Water_Type,
    Status;


/*==============================================================
  Q4: OBJECTIONABLE ORGANISMS IN WATER
==============================================================*/

SELECT
    Water_Type,
    Organism_Isolated,
    COUNT(*) AS Total_Isolates
FROM Water_Raw
WHERE Organism_Isolated IN (
    'E. coli',
    'Ralstonia pickettii',
    'Pseudomonas spp.',
    'Enterobacteriaceae'
)
GROUP BY
    Water_Type,
    Organism_Isolated
ORDER BY
    Water_Type,
    Total_Isolates DESC;


/*==============================================================
  Q5: WATER EXCURSIONS BY SHIFT AND ANALYST
==============================================================*/

SELECT
    Shift,
    Analyst_ID,
    COUNT(*) AS Total_Samples,
    SUM(
        CASE
            WHEN Status <> 'Pass' THEN 1
            ELSE 0
        END
    ) AS Total_Excursions
FROM Water_Raw
GROUP BY
    Shift,
    Analyst_ID
ORDER BY
    Total_Excursions DESC;


/*==============================================================
  Q6: EM EARLY-WARNING ANALYSIS
  Passing samples close to the alert limit (80% or above)
==============================================================*/

SELECT
    Zone_Name,
    Grade,
    COUNT(*) AS Near_Limit_Samples
FROM EM_Raw
WHERE Status = 'Pass'
  AND Colony_Count_CFU >= 0.8 * Alert_Limit
GROUP BY
    Zone_Name,
    Grade
ORDER BY
    Near_Limit_Samples DESC;


/*==============================================================
  Q7: WATER EXCURSIONS LINKED TO CAPA ROOT CAUSE
==============================================================*/

SELECT
    c.Root_Cause,
    w.Point_Name,
    COUNT(*) AS Total_Excursions
FROM Water_Raw w
INNER JOIN CAPA_Log c
    ON w.CAPA_Ref = c.CAPA_Ref
GROUP BY
    c.Root_Cause,
    w.Point_Name
ORDER BY
    Total_Excursions DESC;


/*==============================================================
  Q8: OPEN CAPA AGEING ANALYSIS
==============================================================*/

SELECT
    CAPA_Ref,
    Root_Cause,
    Department,
    Assigned_To,
    DATEDIFF(
        DAY,
        Opened_Date,
        '2024-12-31'
    ) AS Days_Open
FROM CAPA_Log
WHERE Status = 'Open'
ORDER BY
    Days_Open DESC;


/*==============================================================
  Q9: YEAR-OVER-YEAR WATER EXCURSION RATE
==============================================================*/

WITH Yearly AS (
    SELECT
        Water_Type,
        [Year],
        CAST(
            100.0 * SUM(
                CASE
                    WHEN Status <> 'Pass' THEN 1
                    ELSE 0
                END
            ) / COUNT(*) AS DECIMAL(5,2)
        ) AS Excursion_Rate
    FROM Water_Raw
    GROUP BY
        Water_Type,
        [Year]
)

SELECT
    Water_Type,
    [Year],
    Excursion_Rate,
    Excursion_Rate -
        LAG(Excursion_Rate) OVER (
            PARTITION BY Water_Type
            ORDER BY [Year]
        ) AS YoY_Change_pts
FROM Yearly
ORDER BY
    Water_Type,
    [Year];


/*==============================================================
  Q10: SEASONALITY OF WATER EXCURSIONS
==============================================================*/

SELECT
    [Month],
    Month_Name,
    COUNT(*) AS Total_Samples,
    SUM(
        CASE
            WHEN Status <> 'Pass' THEN 1
            ELSE 0
        END
    ) AS Total_Excursions,
    CAST(
        100.0 * SUM(
            CASE
                WHEN Status <> 'Pass' THEN 1
                ELSE 0
            END
        ) / COUNT(*) AS DECIMAL(5,2)
    ) AS Excursion_Rate
FROM Water_Raw
GROUP BY
    [Month],
    Month_Name
ORDER BY
    [Month];


/*==============================================================
  Q11: RECURRING WATER EXCURSIONS WITHIN 7 DAYS
==============================================================*/

WITH Ex AS (
    SELECT
        Point_Name,
        Sample_Date,
        LAG(Sample_Date) OVER (
            PARTITION BY Point_Name
            ORDER BY Sample_Date, Record_ID
        ) AS Prev_Excursion
    FROM Water_Raw
    WHERE Status <> 'Pass'
)

SELECT
    Point_Name,
    COUNT(*) AS Total_Excursions,
    SUM(
        CASE
            WHEN DATEDIFF(
                DAY,
                Prev_Excursion,
                Sample_Date
            ) <= 7
            THEN 1
            ELSE 0
        END
    ) AS Repeat_Within_7_Days
FROM Ex
GROUP BY
    Point_Name
ORDER BY
    Repeat_Within_7_Days DESC;


/*==============================================================
  Q12: EM AVERAGE CFU AS % OF ALERT LIMIT
  Analysis by zone, grade and quarter
==============================================================*/

SELECT
    Zone_Name,
    Grade,
    [Year],
    Quarter,
    CAST(
        AVG(Colony_Count_CFU * 1.0)
        AS DECIMAL(8,2)
    ) AS Avg_CFU,
    MAX(Alert_Limit) AS Alert_Limit,
    CAST(
        100.0 * AVG(Colony_Count_CFU * 1.0)
        / MAX(Alert_Limit)
        AS DECIMAL(5,1)
    ) AS Pct_Of_Alert_Limit
FROM EM_Raw
GROUP BY
    Zone_Name,
    Grade,
    [Year],
    Quarter
ORDER BY
    Pct_Of_Alert_Limit DESC;


/*==============================================================
  Q13: WFI CHEMICAL AND ENDOTOXIN COMPLIANCE
  Maximum observed values against limits
==============================================================*/

SELECT
    Point_Name,
    MAX(Endotoxin_EU_mL) AS Max_Endotoxin,
    MAX(Endotoxin_Limit) AS Endotoxin_Limit,
    MAX(TOC_ppm) AS Max_TOC,
    MAX(TOC_Limit_ppm) AS TOC_Limit,
    MAX(Conductivity_uS_cm) AS Max_Conductivity,
    MAX(Conductivity_Limit) AS Conductivity_Limit
FROM Water_Raw
WHERE Water_Type = 'WFI'
GROUP BY
    Point_Name;


/*==============================================================
  Q14: INVESTIGATION COVERAGE
  Deviation and CAPA references by sample status
==============================================================*/

SELECT
    Status,
    COUNT(*) AS Total_Samples,
    SUM(
        CASE
            WHEN Deviation_Ref IS NOT NULL THEN 1
            ELSE 0
        END
    ) AS Samples_With_Deviation,
    SUM(
        CASE
            WHEN CAPA_Ref IS NOT NULL THEN 1
            ELSE 0
        END
    ) AS Samples_With_CAPA
FROM Water_Raw
GROUP BY
    Status;


/*==============================================================
  Q15: STORED PROCEDURE
  REUSABLE WATER EXCURSION REPORT
==============================================================*/

CREATE OR ALTER PROCEDURE sp_Water_Excursion_Report
    @Year INT,
    @Water_Type VARCHAR(30) = NULL
AS
BEGIN

    SET NOCOUNT ON;

    SELECT
        Point_Name,
        Water_Type,
        COUNT(*) AS Total_Samples,

        SUM(
            CASE
                WHEN Status = 'Alert' THEN 1
                ELSE 0
            END
        ) AS Total_Alerts,

        SUM(
            CASE
                WHEN Status = 'OOS' THEN 1
                ELSE 0
            END
        ) AS Total_OOS

    FROM Water_Raw

    WHERE [Year] = @Year
      AND (
          @Water_Type IS NULL
          OR Water_Type = @Water_Type
      )

    GROUP BY
        Point_Name,
        Water_Type

    ORDER BY
        Total_OOS DESC,
        Total_Alerts DESC;

END;
GO


/*==============================================================
  EXECUTE STORED PROCEDURE
==============================================================*/

EXEC sp_Water_Excursion_Report
    @Year = 2024,
    @Water_Type = 'WFI';
