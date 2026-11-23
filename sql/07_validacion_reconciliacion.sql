-- ============================================================================
-- 07_validacion_reconciliacion.sql | Consultas de control SQL para comparar con Power BI
-- RNF-02: diferencia SQL vs DAX = 0%. Compare estos totales con las tarjetas del dashboard.
-- ============================================================================
USE DB_Walmart_Analitica;
GO
-- Conteos y totales globales
SELECT (SELECT COUNT_BIG(*) FROM dbo.Staging_Walmart_Sales) AS Filas_Staging,
       (SELECT COUNT_BIG(*) FROM dbo.Fact_Sales)            AS Filas_Fact,
       (SELECT SUM(Weekly_Sales) FROM dbo.Staging_Walmart_Sales) AS Ventas_Staging,
       (SELECT SUM(Weekly_Sales) FROM dbo.Fact_Sales)            AS Ventas_Fact,
       (SELECT COUNT(*) FROM dbo.Dim_Store)      AS Tiendas,
       (SELECT COUNT(*) FROM dbo.Dim_Department) AS Departamentos,
       (SELECT COUNT(*) FROM dbo.Dim_Calendar)   AS Semanas;

-- Huérfanos (deben ser 0)
SELECT COUNT(*) AS Hechos_sin_Tienda FROM dbo.Fact_Sales f LEFT JOIN dbo.Dim_Store s ON f.Store_Key = s.Store_Key WHERE s.Store_Key IS NULL;

-- Totales por tienda y por año para contrastar con visuales de Power BI
SELECT Store_ID, SUM(Ventas_Totales) AS Ventas_Totales FROM dbo.vw_kpi01_ventas_tienda_periodo GROUP BY Store_ID ORDER BY Store_ID;
SELECT Anio, SUM(Ventas_Totales) AS Ventas_Totales FROM dbo.vw_kpi01_ventas_tienda_periodo GROUP BY Anio ORDER BY Anio;
GO
