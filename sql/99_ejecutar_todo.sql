-- ============================================================================
-- 99_ejecutar_todo.sql | "Un solo clic" (informe 3.4.3). Requiere SSMS > Query > SQLCMD Mode.
-- Ajuste la ruta base. Antes del paso 02 debe cargarse el CSV a Staging (ver 02_load_DML.sql).
-- ============================================================================
:setvar RUTA "C:\Users\UPN\Documents\walmart-bi-bigdata\sql"
:r $(RUTA)\00_create_db.sql
:r $(RUTA)\01_DDL.sql
:r $(RUTA)\02_load_DML.sql
:r $(RUTA)\03_views_kpi.sql
:r $(RUTA)\04_seguridad.sql
:r $(RUTA)\05_dataset_sintetico.sql
-- Experimento (opcional, tarda y limpia cachés):  :r $(RUTA)\06_experimento.sql
:r $(RUTA)\07_validacion_reconciliacion.sql
