-- ============================================================================
-- 06_experimento.sql | EXP-01 y EXP-03 (informe 4.5 a 4.7)
-- Requiere permisos de administrador (DBCC DROPCLEANBUFFERS / FREEPROCCACHE).
-- Usar SOLO en un entorno de pruebas. EXP-02 (Python) se mide en el notebook, no aquí.
-- Procedimiento: 5 corridas por escenario; la 1.ª (calentamiento) se registra pero se descarta.
-- Limitación: la PK clustered siempre existe, así que "Sin índices" = sin índices no agrupados
-- ni restricción UQ (la tabla no queda como heap). Documentarlo en el informe.
-- ============================================================================
USE DB_Walmart_Analitica;
GO

IF OBJECT_ID('dbo.Exp_Resultados') IS NULL
CREATE TABLE dbo.Exp_Resultados (
    Id              INT IDENTITY(1,1) PRIMARY KEY,
    Exp_ID          VARCHAR(10)   NOT NULL,
    Escenario       VARCHAR(100)  NOT NULL,
    Iteracion       INT           NOT NULL,
    Es_Calentamiento BIT          NOT NULL,
    Latencia_ms     DECIMAL(12,3) NOT NULL,
    Filas_Resultado INT           NULL,
    Fecha_Ejecucion DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    Ejecutado_Por   SYSNAME       NOT NULL DEFAULT SUSER_SNAME()
);
GO

-- Alterna el nivel de la variable independiente: 'SIN' o 'CON' índices
CREATE OR ALTER PROCEDURE dbo.usp_Exp_Indices @Modo VARCHAR(3) AS
BEGIN
    SET NOCOUNT ON;
    IF @Modo = 'SIN'
    BEGIN
        IF EXISTS (SELECT 1 FROM sys.key_constraints WHERE name = 'UQ_Fact_Sales_Grain')
            ALTER TABLE dbo.Fact_Sales DROP CONSTRAINT UQ_Fact_Sales_Grain;
        DROP INDEX IF EXISTS IX_Fact_Sales_Store          ON dbo.Fact_Sales;
        DROP INDEX IF EXISTS IX_Fact_Sales_Department     ON dbo.Fact_Sales;
        DROP INDEX IF EXISTS IX_Fact_Sales_Calendar       ON dbo.Fact_Sales;
        DROP INDEX IF EXISTS IX_Fact_Sales_Perf_Composite ON dbo.Fact_Sales;
        IF OBJECT_ID('dbo.Fact_Sales_Sintetico') IS NOT NULL
        BEGIN
            DROP INDEX IF EXISTS IX_FactSint_Store    ON dbo.Fact_Sales_Sintetico;
            DROP INDEX IF EXISTS IX_FactSint_Dept     ON dbo.Fact_Sales_Sintetico;
            DROP INDEX IF EXISTS IX_FactSint_Calendar ON dbo.Fact_Sales_Sintetico;
            DROP INDEX IF EXISTS IX_FactSint_Perf     ON dbo.Fact_Sales_Sintetico;
        END
    END
    ELSE IF @Modo = 'CON'
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE name = 'UQ_Fact_Sales_Grain')
            ALTER TABLE dbo.Fact_Sales ADD CONSTRAINT UQ_Fact_Sales_Grain UNIQUE (Store_Key, Department_Key, Date_Key);
        IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_Fact_Sales_Store' AND object_id=OBJECT_ID('dbo.Fact_Sales'))
            CREATE INDEX IX_Fact_Sales_Store ON dbo.Fact_Sales(Store_Key);
        IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_Fact_Sales_Department' AND object_id=OBJECT_ID('dbo.Fact_Sales'))
            CREATE INDEX IX_Fact_Sales_Department ON dbo.Fact_Sales(Department_Key);
        IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_Fact_Sales_Calendar' AND object_id=OBJECT_ID('dbo.Fact_Sales'))
            CREATE INDEX IX_Fact_Sales_Calendar ON dbo.Fact_Sales(Date_Key);
        IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_Fact_Sales_Perf_Composite' AND object_id=OBJECT_ID('dbo.Fact_Sales'))
            CREATE INDEX IX_Fact_Sales_Perf_Composite ON dbo.Fact_Sales(Date_Key, Store_Key) INCLUDE (Weekly_Sales);
        IF OBJECT_ID('dbo.Fact_Sales_Sintetico') IS NOT NULL
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_FactSint_Store' AND object_id=OBJECT_ID('dbo.Fact_Sales_Sintetico'))
                CREATE INDEX IX_FactSint_Store ON dbo.Fact_Sales_Sintetico(Store_Key);
            IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_FactSint_Dept' AND object_id=OBJECT_ID('dbo.Fact_Sales_Sintetico'))
                CREATE INDEX IX_FactSint_Dept ON dbo.Fact_Sales_Sintetico(Department_Key);
            IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_FactSint_Calendar' AND object_id=OBJECT_ID('dbo.Fact_Sales_Sintetico'))
                CREATE INDEX IX_FactSint_Calendar ON dbo.Fact_Sales_Sintetico(Date_Key);
            IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_FactSint_Perf' AND object_id=OBJECT_ID('dbo.Fact_Sales_Sintetico'))
                CREATE INDEX IX_FactSint_Perf ON dbo.Fact_Sales_Sintetico(Date_Key, Store_Key) INCLUDE (Weekly_Sales);
        END
    END
    ELSE THROW 50010, 'Modo inválido: use SIN o CON.', 1;
END
GO

-- Ejecuta una consulta N veces con caché limpia y registra la latencia
CREATE OR ALTER PROCEDURE dbo.usp_Exp_Ejecutar
    @Exp_ID VARCHAR(10), @Escenario VARCHAR(100), @Consulta NVARCHAR(MAX), @Iteraciones INT = 5
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @i INT = 1, @t0 DATETIME2, @t1 DATETIME2, @n INT;
    DECLARE @sql NVARCHAR(MAX) = N'SELECT @n = COUNT(*) FROM (' + @Consulta + N') AS q';
    WHILE @i <= @Iteraciones
    BEGIN
        CHECKPOINT;
        DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
        DBCC FREEPROCCACHE    WITH NO_INFOMSGS;
        SET @t0 = SYSDATETIME();
        EXEC sp_executesql @sql, N'@n INT OUTPUT', @n = @n OUTPUT;
        SET @t1 = SYSDATETIME();
        INSERT INTO dbo.Exp_Resultados (Exp_ID, Escenario, Iteracion, Es_Calentamiento, Latencia_ms, Filas_Resultado)
        VALUES (@Exp_ID, @Escenario, @i, CASE WHEN @i = 1 THEN 1 ELSE 0 END,
                DATEDIFF_BIG(MICROSECOND, @t0, @t1) / 1000.0, @n);
        SET @i += 1;
    END
END
GO

-- ------------------------- EJECUCIÓN ----------------------------------------
-- Consultas (sin ORDER BY; {FACT} se reemplaza por la tabla de hechos a medir)
DECLARE @Q_EXP01 NVARCHAR(MAX) = N'
SELECT ds.Store_ID, dc.Date_Actual, SUM(f.Weekly_Sales) AS Ventas
FROM dbo.{FACT} f
JOIN dbo.Dim_Store ds ON f.Store_Key = ds.Store_Key
JOIN dbo.Dim_Calendar dc ON f.Date_Key = dc.Date_Key
GROUP BY ds.Store_ID, dc.Date_Actual';

DECLARE @Q_EXP03 NVARCHAR(MAX) = N'
SELECT ds.Store_ID, dc.[Year], dc.IsHoliday, SUM(f.Weekly_Sales) AS Ventas, AVG(f.Weekly_Sales) AS Prom
FROM dbo.{FACT} f
JOIN dbo.Dim_Store ds ON f.Store_Key = ds.Store_Key
JOIN dbo.Dim_Calendar dc ON f.Date_Key = dc.Date_Key
WHERE dc.[Year] = 2011
GROUP BY ds.Store_ID, dc.[Year], dc.IsHoliday';

DECLARE @q NVARCHAR(MAX);

-- EXP-01: agregación básica semanal, SIN índices (y CON índices como contraste)
EXEC dbo.usp_Exp_Indices 'SIN';
SET @q = REPLACE(@Q_EXP01, '{FACT}', 'Fact_Sales');
EXEC dbo.usp_Exp_Ejecutar 'EXP-01', 'Fact_Sales | SIN indices', @q;

EXEC dbo.usp_Exp_Indices 'CON';
EXEC dbo.usp_Exp_Ejecutar 'EXP-01', 'Fact_Sales | CON indices', @q;

-- EXP-03: KPI crítico cruzando dimensiones, tabla indexada, original y sintético (SINTÉTICO = estrés)
SET @q = REPLACE(@Q_EXP03, '{FACT}', 'Fact_Sales');
EXEC dbo.usp_Exp_Ejecutar 'EXP-03', 'Fact_Sales | CON indices', @q;

IF OBJECT_ID('dbo.Fact_Sales_Sintetico') IS NOT NULL
BEGIN
    SET @q = REPLACE(@Q_EXP03, '{FACT}', 'Fact_Sales_Sintetico');
    EXEC dbo.usp_Exp_Ejecutar 'EXP-03', 'Fact_Sales_Sintetico (SINTETICO) | CON indices', @q;
END
GO

-- ------------------------- RESUMEN (corridas 2 a 5) -------------------------
SELECT Exp_ID, Escenario,
       COUNT(*)                                   AS Corridas_Validas,
       CAST(AVG(Latencia_ms) AS DECIMAL(12,3))    AS Latencia_Promedio_ms,
       CAST(STDEV(Latencia_ms) AS DECIMAL(12,3))  AS Desv_Estandar_ms,
       CAST(100.0 * STDEV(Latencia_ms) / NULLIF(AVG(Latencia_ms),0) AS DECIMAL(8,2)) AS Variabilidad_Pct   -- control: <= 5%
FROM dbo.Exp_Resultados
WHERE Es_Calentamiento = 0
GROUP BY Exp_ID, Escenario
ORDER BY Exp_ID, Escenario;
GO
