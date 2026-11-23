-- ============================================================================
-- 04_seguridad.sql | Usuario lectura/escritura aislado del administrador (informe 3.6)
-- Ejecutar con una cuenta administradora. CAMBIAR la contraseña antes de usar.
-- ============================================================================
USE master;
GO
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = 'walmart_bi_user')
    CREATE LOGIN walmart_bi_user WITH PASSWORD = 'CambiarEstaClave#2026', CHECK_POLICY = ON;
GO
USE DB_Walmart_Analitica;
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = 'walmart_bi_user')
    CREATE USER walmart_bi_user FOR LOGIN walmart_bi_user;
ALTER ROLE db_datareader ADD MEMBER walmart_bi_user;
ALTER ROLE db_datawriter ADD MEMBER walmart_bi_user;
DENY ALTER ANY SCHEMA TO walmart_bi_user;
DENY CREATE TABLE     TO walmart_bi_user;
DENY CREATE VIEW      TO walmart_bi_user;
GO
