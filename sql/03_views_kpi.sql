-- ============================================================================
-- 03_views_kpi.sql | Vistas de KPI para Power BI (informe 3.3, 3.4.1, RF-03)
-- Las vistas no llevan ORDER BY: el orden se aplica en Power BI o al consultarlas.
-- ============================================================================
USE DB_Walmart_Analitica;
GO

-- KPI 01: Ventas totales y promedio por tienda y periodo (Año/Mes)
CREATE OR ALTER VIEW dbo.vw_kpi01_ventas_tienda_periodo AS
SELECT ds.Store_ID,
       dc.[Year]  AS Anio,
       dc.[Month] AS Mes,
       SUM(fs.Weekly_Sales)                                   AS Ventas_Totales,
       AVG(fs.Weekly_Sales)                                   AS Ventas_Promedio_Registro,   -- Promedio(Weekly_Sales) del informe
       COUNT(DISTINCT fs.Date_Key)                            AS Semanas_Registradas,
       SUM(fs.Weekly_Sales) / NULLIF(COUNT(DISTINCT fs.Date_Key), 0) AS Ventas_Promedio_Semanal_Tienda
FROM dbo.Fact_Sales fs
JOIN dbo.Dim_Store    ds ON fs.Store_Key = ds.Store_Key
JOIN dbo.Dim_Calendar dc ON fs.Date_Key  = dc.Date_Key
GROUP BY ds.Store_ID, dc.[Year], dc.[Month];
GO

-- Ranking de tiendas (pregunta de negocio: tiendas con mayor volumen de venta)
CREATE OR ALTER VIEW dbo.vw_ranking_tiendas AS
SELECT ds.Store_ID, ds.[Type], ds.Size,
       SUM(fs.Weekly_Sales) AS Ventas_Totales,
       RANK() OVER (ORDER BY SUM(fs.Weekly_Sales) DESC) AS Ranking,
       SUM(fs.Weekly_Sales) / NULLIF(ds.Size, 0)        AS Ventas_por_pie2
FROM dbo.Fact_Sales fs
JOIN dbo.Dim_Store ds ON fs.Store_Key = ds.Store_Key
GROUP BY ds.Store_ID, ds.[Type], ds.Size;
GO

-- Concentración de ventas por departamento
CREATE OR ALTER VIEW dbo.vw_kpi02_ventas_departamento AS
SELECT dd.Dept_ID,
       SUM(fs.Weekly_Sales) AS Ventas_Totales,
       CAST(100.0 * SUM(fs.Weekly_Sales) / NULLIF(SUM(SUM(fs.Weekly_Sales)) OVER (), 0) AS NUMERIC(9,4)) AS Participacion_Pct
FROM dbo.Fact_Sales fs
JOIN dbo.Dim_Department dd ON fs.Department_Key = dd.Department_Key
GROUP BY dd.Dept_ID;
GO

-- KPI 03: Impacto festivo global (semana festiva vs regular)
CREATE OR ALTER VIEW dbo.vw_kpi03_impacto_festivo AS
WITH base AS (
    SELECT dc.IsHoliday,
           COUNT(DISTINCT fs.Date_Key) AS Semanas,
           SUM(fs.Weekly_Sales)        AS Ventas,
           AVG(fs.Weekly_Sales)        AS Prom_Registro
    FROM dbo.Fact_Sales fs
    JOIN dbo.Dim_Calendar dc ON fs.Date_Key = dc.Date_Key
    GROUP BY dc.IsHoliday
)
SELECT CASE WHEN b.IsHoliday = 1 THEN 'Semana Festiva (Holiday)' ELSE 'Semana Regular' END AS Tipo_Semana,
       b.Semanas                                        AS Total_Semanas_Evaluadas,
       b.Ventas                                         AS Monto_Ventas_Globales,
       b.Prom_Registro                                  AS Rendimiento_Promedio_Registro,
       b.Ventas / NULLIF(b.Semanas, 0)                  AS Ventas_Totales_Promedio_por_Semana,
       CAST(100.0 * (b.Prom_Registro - r.Prom_Registro) / NULLIF(r.Prom_Registro, 0) AS NUMERIC(9,2)) AS Variacion_vs_Regular_Pct,
       CAST(100.0 * (b.Ventas / NULLIF(b.Semanas,0) - r.Ventas / NULLIF(r.Semanas,0))
                  / NULLIF(r.Ventas / NULLIF(r.Semanas,0), 0) AS NUMERIC(9,2)) AS Variacion_Total_Semanal_Pct
FROM base b
CROSS JOIN (SELECT Semanas, Ventas, Prom_Registro FROM base WHERE IsHoliday = 0) r;
GO

-- KPI 03b: Impacto festivo POR DEPARTAMENTO (pregunta de negocio, informe 3.4.1)
CREATE OR ALTER VIEW dbo.vw_kpi03b_impacto_festivo_departamento AS
WITH d AS (
    SELECT dd.Dept_ID, dc.IsHoliday, AVG(fs.Weekly_Sales) AS Prom, SUM(fs.Weekly_Sales) AS Ventas
    FROM dbo.Fact_Sales fs
    JOIN dbo.Dim_Department dd ON fs.Department_Key = dd.Department_Key
    JOIN dbo.Dim_Calendar   dc ON fs.Date_Key = dc.Date_Key
    GROUP BY dd.Dept_ID, dc.IsHoliday
)
SELECT h.Dept_ID,
       h.Prom AS Promedio_Festivo,
       r.Prom AS Promedio_Regular,
       CAST(100.0 * (h.Prom - r.Prom) / NULLIF(ABS(r.Prom), 0) AS NUMERIC(9,2)) AS Impacto_Festivo_Pct
FROM d h
JOIN d r ON r.Dept_ID = h.Dept_ID AND r.IsHoliday = 0
WHERE h.IsHoliday = 1;
GO

-- Evolución semanal (RF-03)
CREATE OR ALTER VIEW dbo.vw_evolucion_semanal AS
SELECT dc.Date_Actual, dc.[Year] AS Anio, dc.Week_of_Year, dc.IsHoliday,
       SUM(fs.Weekly_Sales)         AS Ventas_Totales,
       COUNT(DISTINCT fs.Store_Key) AS Tiendas_Activas
FROM dbo.Fact_Sales fs
JOIN dbo.Dim_Calendar dc ON fs.Date_Key = dc.Date_Key
GROUP BY dc.Date_Actual, dc.[Year], dc.Week_of_Year, dc.IsHoliday;
GO

-- Complementario (NO está entre los 3 KPI del informe 3.4.1: agregarlo al informe o no usarlo)
-- Unemployment ya viene en porcentaje en el dataset: no se multiplica por 100.
CREATE OR ALTER VIEW dbo.vw_kpi_complementario_macro AS
SELECT dc.[Year] AS Anio, dc.[Quarter] AS Trimestre,
       SUM(fs.Weekly_Sales)                            AS Ventas_Totales,
       CAST(AVG(fs.CPI)          AS NUMERIC(10,2))     AS CPI_Promedio,
       CAST(AVG(fs.Unemployment) AS NUMERIC(6,2))      AS Desempleo_Promedio_Pct,
       CAST(AVG(fs.Fuel_Price)   AS NUMERIC(6,3))      AS Combustible_Promedio_USD
FROM dbo.Fact_Sales fs
JOIN dbo.Dim_Calendar dc ON fs.Date_Key = dc.Date_Key
GROUP BY dc.[Year], dc.[Quarter];
GO
