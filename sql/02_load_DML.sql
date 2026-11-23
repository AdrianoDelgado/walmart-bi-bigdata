-- ============================================================================
-- 02_load_DML.sql | Carga: Staging -> Dimensiones -> Hechos (idempotente)
-- EVIDENCIA: E-03 / Procesamiento e integración
-- ============================================================================
USE DB_Walmart_Analitica;
GO
SET NOCOUNT ON;

-- 0. EXTRACCIÓN (equivalente a COPY de PostgreSQL). Ajustar la ruta del CSV procesado (E-02).
--    El script Python debe exportar IsHoliday como 0/1 y fechas ISO YYYY-MM-DD.
/*
TRUNCATE TABLE dbo.Staging_Walmart_Sales;
BULK INSERT dbo.Staging_Walmart_Sales
FROM 'C:\walmart\processed\walmart_clean.csv'
WITH (FORMAT = 'CSV', FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '0x0a',
      CODEPAGE = '65001', TABLOCK);
*/
-- Alternativa: SSMS > clic derecho en la BD > Tasks > Import Flat File.

-- 1. CONTROL DE CALIDAD PREVIO
IF NOT EXISTS (SELECT 1 FROM dbo.Staging_Walmart_Sales)
    THROW 50000, 'Staging vacío: cargue el CSV procesado antes de ejecutar este script.', 1;

IF EXISTS (SELECT Store, Dept, [Date] FROM dbo.Staging_Walmart_Sales
           GROUP BY Store, Dept, [Date] HAVING COUNT(*) > 1)
    THROW 50001, 'Staging contiene duplicados en (Store, Dept, Date). Revisar la limpieza en Python.', 1;

-- 2. DIMENSIONES
INSERT INTO dbo.Dim_Store (Store_ID, [Type], Size)
SELECT Store, MAX([Type]), MAX(Size)
FROM dbo.Staging_Walmart_Sales
WHERE Store IS NOT NULL
  AND Store NOT IN (SELECT Store_ID FROM dbo.Dim_Store)
GROUP BY Store;

INSERT INTO dbo.Dim_Department (Dept_ID)
SELECT DISTINCT Dept
FROM dbo.Staging_Walmart_Sales
WHERE Dept IS NOT NULL
  AND Dept NOT IN (SELECT Dept_ID FROM dbo.Dim_Department);

INSERT INTO dbo.Dim_Calendar (Date_Key, Date_Actual, [Year], [Quarter], [Month], Week_of_Year, IsHoliday)
SELECT CAST(CONVERT(VARCHAR(8), [Date], 112) AS INT),
       [Date],
       YEAR([Date]),
       DATEPART(QUARTER, [Date]),
       MONTH([Date]),
       DATEPART(ISO_WEEK, [Date]),
       CAST(MAX(CAST(IsHoliday AS INT)) AS BIT)
FROM dbo.Staging_Walmart_Sales
WHERE [Date] IS NOT NULL
  AND CAST(CONVERT(VARCHAR(8), [Date], 112) AS INT) NOT IN (SELECT Date_Key FROM dbo.Dim_Calendar)
GROUP BY [Date];

-- 3. HECHOS (solo inserta lo que aún no existe)
INSERT INTO dbo.Fact_Sales (Store_Key, Department_Key, Date_Key, Weekly_Sales, Temperature, Fuel_Price, CPI, Unemployment)
SELECT s.Store_Key, d.Department_Key, c.Date_Key,
       stg.Weekly_Sales, stg.Temperature, stg.Fuel_Price, stg.CPI, stg.Unemployment
FROM dbo.Staging_Walmart_Sales stg
JOIN dbo.Dim_Store      s ON stg.Store = s.Store_ID
JOIN dbo.Dim_Department d ON stg.Dept  = d.Dept_ID
JOIN dbo.Dim_Calendar   c ON stg.[Date] = c.Date_Actual
WHERE NOT EXISTS (SELECT 1 FROM dbo.Fact_Sales f
                  WHERE f.Store_Key = s.Store_Key AND f.Department_Key = d.Department_Key AND f.Date_Key = c.Date_Key);

-- 4. CRITERIO DE ÉXITO (informe 3.7): conteo de staging = conteo de hechos
DECLARE @stg BIGINT = (SELECT COUNT_BIG(*) FROM dbo.Staging_Walmart_Sales);
DECLARE @fct BIGINT = (SELECT COUNT_BIG(*) FROM dbo.Fact_Sales);
PRINT CONCAT('Filas staging: ', @stg, ' | Filas Fact_Sales: ', @fct);
IF @stg <> @fct
    THROW 50002, 'El conteo de Fact_Sales no coincide con Staging: hubo filas sin cruzar con alguna dimensión.', 1;
PRINT 'Carga verificada: conteos coinciden.';
GO
