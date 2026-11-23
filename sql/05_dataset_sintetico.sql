-- ============================================================================
-- 05_dataset_sintetico.sql | E-03: dataset sintético para pruebas de estrés
-- Replica Fact_Sales N veces. TODO resultado obtenido con esta tabla es SINTÉTICO (informe 1.6).
-- ============================================================================
USE DB_Walmart_Analitica;
GO
SET NOCOUNT ON;
DECLARE @Factor INT = 10;   -- 10 = ~10x el volumen original

DROP TABLE IF EXISTS dbo.Fact_Sales_Sintetico;
CREATE TABLE dbo.Fact_Sales_Sintetico (
    Sales_Key      BIGINT IDENTITY(1,1),
    Replica_ID     INT NOT NULL,
    Store_Key      INT NOT NULL,
    Department_Key INT NOT NULL,
    Date_Key       INT NOT NULL,
    Weekly_Sales   NUMERIC(15,4) NOT NULL,
    Temperature    NUMERIC(5,2),
    Fuel_Price     NUMERIC(5,3),
    CPI            NUMERIC(12,6),
    Unemployment   NUMERIC(6,4),
    CONSTRAINT PK_Fact_Sales_Sintetico PRIMARY KEY (Sales_Key)
);

INSERT INTO dbo.Fact_Sales_Sintetico WITH (TABLOCK)
    (Replica_ID, Store_Key, Department_Key, Date_Key, Weekly_Sales, Temperature, Fuel_Price, CPI, Unemployment)
SELECT n.n, f.Store_Key, f.Department_Key, f.Date_Key, f.Weekly_Sales, f.Temperature, f.Fuel_Price, f.CPI, f.Unemployment
FROM dbo.Fact_Sales f
CROSS JOIN (SELECT TOP (@Factor) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n FROM sys.all_objects) n;

CREATE INDEX IX_FactSint_Store     ON dbo.Fact_Sales_Sintetico(Store_Key);
CREATE INDEX IX_FactSint_Dept      ON dbo.Fact_Sales_Sintetico(Department_Key);
CREATE INDEX IX_FactSint_Calendar  ON dbo.Fact_Sales_Sintetico(Date_Key);
CREATE INDEX IX_FactSint_Perf      ON dbo.Fact_Sales_Sintetico(Date_Key, Store_Key) INCLUDE (Weekly_Sales);

SELECT 'Fact_Sales' AS Tabla, COUNT_BIG(*) AS Filas FROM dbo.Fact_Sales
UNION ALL
SELECT 'Fact_Sales_Sintetico', COUNT_BIG(*) FROM dbo.Fact_Sales_Sintetico;
GO
