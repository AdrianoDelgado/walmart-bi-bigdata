-- ============================================================================
-- 00_create_db.sql | Creación de la base de datos (SQL Server)
-- CURSO: Base de Datos Avanzadas y Big Data - UPN | CASO: Walmart Store Sales
-- ATENCIÓN: elimina y recrea DB_Walmart_Analitica. Ejecutar solo en entorno de pruebas.
-- ============================================================================
USE master;
GO
IF EXISTS (SELECT name FROM sys.databases WHERE name = 'DB_Walmart_Analitica')
BEGIN
    ALTER DATABASE DB_Walmart_Analitica SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE DB_Walmart_Analitica;
END
GO
CREATE DATABASE DB_Walmart_Analitica;
GO
