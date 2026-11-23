-- ============================================================================
-- 01_DDL.sql | Modelo dimensional (Star Schema) - SQL Server
-- EVIDENCIA: E-02 / Infraestructura relacional
-- Granularidad de Fact_Sales: Tienda x Departamento x Semana (informe 3.4.2)
-- ============================================================================
USE DB_Walmart_Analitica;
GO

-- 1. LIMPIEZA (orden inverso a las dependencias)
DROP TABLE IF EXISTS dbo.Fact_Sales_Sintetico;   -- E-03 (se crea en 06)
DROP TABLE IF EXISTS dbo.Fact_Sales;
DROP TABLE IF EXISTS dbo.Dim_Calendar;
DROP TABLE IF EXISTS dbo.Dim_Department;
DROP TABLE IF EXISTS dbo.Dim_Store;
DROP TABLE IF EXISTS dbo.Staging_Walmart_Sales;
GO

-- 2. STAGING (capa Bronce/Raw; recibe el CSV procesado por Python)
CREATE TABLE dbo.Staging_Walmart_Sales (
    Store         INT,
    Dept          INT,
    [Date]        DATE,
    Weekly_Sales  NUMERIC(15,4),
    IsHoliday     BIT,
    Temperature   NUMERIC(5,2),
    Fuel_Price    NUMERIC(5,3),
    MarkDown1     NUMERIC(15,4),
    MarkDown2     NUMERIC(15,4),
    MarkDown3     NUMERIC(15,4),
    MarkDown4     NUMERIC(15,4),
    MarkDown5     NUMERIC(15,4),
    CPI           NUMERIC(12,6),
    Unemployment  NUMERIC(6,4),
    [Type]        VARCHAR(5),
    Size          INT
);
GO

-- 3. DIMENSIONES (capa Plata)
CREATE TABLE dbo.Dim_Store (
    Store_Key  INT IDENTITY(1,1),
    Store_ID   INT        NOT NULL,
    [Type]     VARCHAR(5) NOT NULL,
    Size       INT        NOT NULL,
    CONSTRAINT PK_Dim_Store PRIMARY KEY (Store_Key),
    CONSTRAINT UQ_Dim_Store_ID UNIQUE (Store_ID)
);

CREATE TABLE dbo.Dim_Department (
    Department_Key INT IDENTITY(1,1),
    Dept_ID        INT NOT NULL,
    CONSTRAINT PK_Dim_Department PRIMARY KEY (Department_Key),
    CONSTRAINT UQ_Dim_Department_ID UNIQUE (Dept_ID)
);

CREATE TABLE dbo.Dim_Calendar (
    Date_Key     INT  NOT NULL,          -- YYYYMMDD (nombre alineado con el informe 3.4.2)
    Date_Actual  DATE NOT NULL,
    [Year]       INT  NOT NULL,
    [Quarter]    INT  NOT NULL,
    [Month]      INT  NOT NULL,
    Week_of_Year INT  NOT NULL,          -- semana ISO (independiente de DATEFIRST)
    IsHoliday    BIT  NOT NULL,
    CONSTRAINT PK_Dim_Calendar PRIMARY KEY (Date_Key),
    CONSTRAINT UQ_Dim_Calendar_Date UNIQUE (Date_Actual)
);

-- 4. HECHOS (capa Oro). Sin ON DELETE CASCADE: borrar una dimensión no debe borrar ventas.
CREATE TABLE dbo.Fact_Sales (
    Sales_Key      BIGINT IDENTITY(1,1),
    Store_Key      INT NOT NULL,
    Department_Key INT NOT NULL,
    Date_Key       INT NOT NULL,
    Weekly_Sales   NUMERIC(15,4) NOT NULL,
    Temperature    NUMERIC(5,2),
    Fuel_Price     NUMERIC(5,3),
    CPI            NUMERIC(12,6),
    Unemployment   NUMERIC(6,4),
    CONSTRAINT PK_Fact_Sales PRIMARY KEY (Sales_Key),
    CONSTRAINT FK_Fact_Sales_Store      FOREIGN KEY (Store_Key)      REFERENCES dbo.Dim_Store(Store_Key),
    CONSTRAINT FK_Fact_Sales_Department FOREIGN KEY (Department_Key) REFERENCES dbo.Dim_Department(Department_Key),
    CONSTRAINT FK_Fact_Sales_Calendar   FOREIGN KEY (Date_Key)       REFERENCES dbo.Dim_Calendar(Date_Key),
    -- Garantiza la granularidad: recargar el DML no puede duplicar ventas
    CONSTRAINT UQ_Fact_Sales_Grain UNIQUE (Store_Key, Department_Key, Date_Key)
);
GO

-- 5. ÍNDICES B-Tree (nivel "Con Índices" de la variable independiente, Tabla 6)
CREATE INDEX IX_Fact_Sales_Store      ON dbo.Fact_Sales(Store_Key);
CREATE INDEX IX_Fact_Sales_Department ON dbo.Fact_Sales(Department_Key);
CREATE INDEX IX_Fact_Sales_Calendar   ON dbo.Fact_Sales(Date_Key);
CREATE INDEX IX_Fact_Sales_Perf_Composite ON dbo.Fact_Sales(Date_Key, Store_Key) INCLUDE (Weekly_Sales);
GO
