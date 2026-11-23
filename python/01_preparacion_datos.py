# %% [markdown]
# # E-02 | Preparación de datos (Capa Bronce -> Plata)
# **Proyecto:** BI y Big Data - Walmart Store Sales | **Curso:** Base de Datos Avanzadas y Big Data - UPN
#
# Este notebook cubre RF-01 (ingesta y perfilado automatizado) y produce `data/processed/walmart_clean.csv`
# con las columnas exactas de `Staging_Walmart_Sales` (SQL Server).
#
# Pasos: (1) hash de los CSV originales (E-01) -> (2) ingesta por trozos (chunksize) + unión train/features/stores
# -> (3) perfilado de calidad -> (4) limpieza documentada -> (5) exportación + hash SHA-256 (E-02) -> (6) gráficos.
#
# Regla del informe: no se elimina ni se corrige nada sin dejarlo registrado en el log.

# %%
import os, json, hashlib, logging, getpass, platform, sys
from datetime import datetime
from pathlib import Path

import numpy as np
import pandas as pd
import psutil

# %% [markdown]
# ## Configuración (parametrizable)

# %%
def encontrar_raiz() -> Path:
    """Raíz del repositorio: variable WALMART_ROOT o la carpeta que contenga data/raw."""
    env = os.environ.get("WALMART_ROOT")
    if env:
        return Path(env)
    inicio = Path(__file__).resolve().parent if "__file__" in globals() else Path.cwd()
    for p in [inicio, *inicio.parents]:
        if (p / "data" / "raw").exists():
            return p
    raise FileNotFoundError("No se encontró data/raw. Ejecute desde dentro del repositorio.")

ROOT = encontrar_raiz()
RAW, PROC, LOGS, DOCS = ROOT / "data" / "raw", ROOT / "data" / "processed", ROOT / "logs", ROOT / "docs"
for d in (PROC, LOGS, DOCS, DOCS / "figs"):
    d.mkdir(parents=True, exist_ok=True)

CHUNKSIZE = 100_000
SALIDA = PROC / "walmart_clean.csv"
COLS_SALIDA = ["Store", "Dept", "Date", "Weekly_Sales", "IsHoliday", "Temperature", "Fuel_Price",
               "MarkDown1", "MarkDown2", "MarkDown3", "MarkDown4", "MarkDown5",
               "CPI", "Unemployment", "Type", "Size"]
COLS_MACRO = ["Temperature", "Fuel_Price", "CPI", "Unemployment"]   # se imputan con mediana por departamento
COLS_MARKDOWN = [f"MarkDown{i}" for i in range(1, 6)]               # se conservan como NULL (ver nota abajo)

# %%
sello = datetime.now().strftime("%Y%m%d_%H%M%S")
log = logging.getLogger("preparacion")
log.setLevel(logging.INFO)
log.handlers.clear()
fmt = logging.Formatter("%(asctime)s | %(levelname)s | %(message)s")
for h in (logging.FileHandler(LOGS / f"01_preparacion_{sello}.log", encoding="utf-8"), logging.StreamHandler(sys.stdout)):
    h.setFormatter(fmt)
    log.addHandler(h)

proc = psutil.Process()
def recursos(etapa: str):
    log.info("RECURSOS [%s] RAM proceso: %.0f MB | CPU sistema: %.0f%%",
             etapa, proc.memory_info().rss / 1e6, psutil.cpu_percent(interval=0.2))

log.info("Responsable: %s | Python %s | pandas %s | %s", getpass.getuser(), platform.python_version(), pd.__version__, platform.platform())
log.info("Repositorio: %s", ROOT)
recursos("inicio")

# %% [markdown]
# ## 1. Integridad de los archivos originales (evidencia E-01)

# %%
def sha256_archivo(ruta: Path) -> str:
    h = hashlib.sha256()
    with open(ruta, "rb") as f:
        for bloque in iter(lambda: f.read(1024 * 1024), b""):
            h.update(bloque)
    return h.hexdigest()

fuentes = ["train.csv", "features.csv", "stores.csv"]
faltan = [f for f in fuentes if not (RAW / f).exists()]
if faltan:
    raise FileNotFoundError(f"Faltan archivos en data/raw: {faltan}")

hashes_raw = {f: sha256_archivo(RAW / f) for f in fuentes}
for f, h in hashes_raw.items():
    log.info("SHA-256 original %s = %s", f, h)
pd.Series(hashes_raw, name="sha256").to_csv(DOCS / "E-01_sha256_csv_originales.csv", header=True)

# %% [markdown]
# ## 2. Ingesta por trozos y unión de fuentes
# `features` y `stores` son pequeños y se cargan completos. `train` se lee en trozos (`chunksize`) para
# proteger la memoria; cada trozo se une con `features` (Store, Date) y `stores` (Store).
# Un error en un trozo se registra sin ocultarse; si hubo fallas el proceso termina con error al final.

# %%
def a_fecha(serie: pd.Series, nombre: str) -> pd.Series:
    f = pd.to_datetime(serie, errors="coerce", format="%Y-%m-%d")
    if f.isna().any():
        raise ValueError(f"{nombre}: {int(f.isna().sum())} fechas inválidas (se esperaba YYYY-MM-DD)")
    return f

stores = pd.read_csv(RAW / "stores.csv")
features = pd.read_csv(RAW / "features.csv")
features["Date"] = a_fecha(features["Date"], "features.Date")
assert not features.duplicated(["Store", "Date"]).any(), "features tiene claves (Store, Date) repetidas"
assert not stores.duplicated(["Store"]).any(), "stores tiene tiendas repetidas"
features_sin_hol = features.drop(columns=["IsHoliday"])   # se usa IsHoliday de train
log.info("stores: %d filas | features: %d filas", len(stores), len(features))

def procesar_trozo(trozo: pd.DataFrame) -> pd.DataFrame:
    trozo = trozo.copy()
    trozo["Date"] = a_fecha(trozo["Date"], "train.Date")
    m = trozo.merge(features_sin_hol, on=["Store", "Date"], how="left", validate="m:1")
    m = m.merge(stores, on="Store", how="left", validate="m:1")
    return m

partes, filas_train, fallas = [], 0, []
for i, trozo in enumerate(pd.read_csv(RAW / "train.csv", chunksize=CHUNKSIZE), start=1):
    try:
        partes.append(procesar_trozo(trozo))
        filas_train += len(trozo)
        log.info("Trozo %d procesado: %d filas", i, len(trozo))
    except Exception as e:                      # intercepta la falla, la registra y continúa
        fallas.append(i)
        log.error("Trozo %d FALLÓ (%d filas): %s", i, len(trozo), e)

if fallas:
    log.critical("Trozos con error: %s. Corrija y vuelva a ejecutar.", fallas)
    raise SystemExit(1)

df = pd.concat(partes, ignore_index=True)
del partes
assert len(df) == filas_train, "La unión cambió el número de filas (claves repetidas en features/stores)"
log.info("Unión completa: %d filas (train original: %d)", len(df), filas_train)
recursos("tras unión")

# %% [markdown]
# ## 3. Perfilado de calidad (antes de limpiar)

# %%
def perfil(d: pd.DataFrame) -> dict:
    return {
        "filas": int(len(d)),
        "tiendas": int(d["Store"].nunique()),
        "departamentos": int(d["Dept"].nunique()),
        "fecha_min": str(d["Date"].min().date()),
        "fecha_max": str(d["Date"].max().date()),
        "semanas": int(d["Date"].nunique()),
        "duplicados_clave_store_dept_date": int(d.duplicated(["Store", "Dept", "Date"]).sum()),
        "ventas_negativas": int((d["Weekly_Sales"] < 0).sum()),
        "ventas_cero": int((d["Weekly_Sales"] == 0).sum()),
        "nulos_por_columna": {c: int(v) for c, v in d.isna().sum().items() if v > 0},
        "semanas_festivas": int(d.loc[d["IsHoliday"], "Date"].nunique()) if d["IsHoliday"].dtype == bool else None,
    }

perfil_antes = perfil(df)
log.info("PERFIL ANTES: %s", json.dumps(perfil_antes, ensure_ascii=False))

# %% [markdown]
# ## 4. Limpieza (cada decisión queda en el log)
# 1. Duplicados en (Store, Dept, Date): se elimina la repetición conservando la primera.
# 2. `Weekly_Sales` nula: no se puede imputar (la tabla de hechos es NOT NULL); se excluye y se cuenta.
# 3. Variables macro (Temperature, Fuel_Price, CPI, Unemployment) nulas: mediana del departamento
#    (si un departamento no tiene ningún valor, mediana global).
# 4. `MarkDown1..5` nulas: **se conservan como NULL**. Un NULL en MarkDown significa "sin promoción registrada";
#    imputar una mediana inventaría descuentos. Estas columnas no se usan en `Fact_Sales`.
# 5. Ventas negativas: se **conservan** (devoluciones/ajustes reales del dataset) y solo se cuentan.

# %%
acciones = {}

n = int(df.duplicated(["Store", "Dept", "Date"]).sum())
if n:
    df = df.drop_duplicates(["Store", "Dept", "Date"], keep="first")
acciones["duplicados_eliminados"] = n

n = int(df["Weekly_Sales"].isna().sum())
if n:
    df = df[df["Weekly_Sales"].notna()]
acciones["ventas_nulas_excluidas"] = n

for c in ("Type", "Size"):
    if df[c].isna().any():
        raise ValueError(f"{c} tiene nulos: hay tiendas de train sin registro en stores.csv")

for c in COLS_MACRO:
    nulos = int(df[c].isna().sum())
    if nulos:
        df[c] = df[c].fillna(df.groupby("Dept")[c].transform("median"))
        restantes = int(df[c].isna().sum())
        if restantes:
            df[c] = df[c].fillna(df[c].median())
    acciones[f"imputados_{c}"] = nulos
acciones["markdown_nulos_conservados"] = {c: int(df[c].isna().sum()) for c in COLS_MARKDOWN}
acciones["ventas_negativas_conservadas"] = int((df["Weekly_Sales"] < 0).sum())

df["IsHoliday"] = df["IsHoliday"].astype(bool).astype(int)    # 0/1 para BIT en SQL Server
df = df.sort_values(["Store", "Dept", "Date"]).reset_index(drop=True)
log.info("ACCIONES DE LIMPIEZA: %s", json.dumps(acciones, ensure_ascii=False))

# validación posterior
assert not df.duplicated(["Store", "Dept", "Date"]).any()
assert df[["Store", "Dept", "Date", "Weekly_Sales", "IsHoliday", "Type", "Size"] + COLS_MACRO].notna().all().all()
recursos("tras limpieza")

# %% [markdown]
# ## 5. Exportación y hash SHA-256 (evidencia E-02)
# Fechas ISO `YYYY-MM-DD`, `IsHoliday` en 0/1 y fin de línea `\n` (compatible con `BULK INSERT` de SQL Server).

# %%
salida = df[COLS_SALIDA].copy()
salida["Date"] = salida["Date"].dt.strftime("%Y-%m-%d")
salida.to_csv(SALIDA, index=False, encoding="utf-8", lineterminator="\n", float_format="%.6f")

hash_salida = sha256_archivo(SALIDA)
perfil_despues = perfil(df.assign(IsHoliday=df["IsHoliday"].astype(bool)))
log.info("Exportado %s | filas: %d | SHA-256: %s", SALIDA.name, len(salida), hash_salida)

(DOCS / "E-02_sha256.txt").write_text(
    f"archivo: {SALIDA.name}\nsha256: {hash_salida}\nfilas: {len(salida)}\n"
    f"fecha_ejecucion: {datetime.now().isoformat(timespec='seconds')}\nresponsable: {getpass.getuser()}\n"
    f"python: {platform.python_version()}\npandas: {pd.__version__}\n", encoding="utf-8")
(DOCS / "E-02_perfilado.json").write_text(
    json.dumps({"antes": perfil_antes, "acciones": acciones, "despues": perfil_despues,
                "sha256_originales": hashes_raw}, ensure_ascii=False, indent=2), encoding="utf-8")
recursos("fin")
print(f"\nListo: {len(salida):,} filas -> {SALIDA}")

# %% [markdown]
# ## 6. Visualizaciones de validación previas a Power BI (Seaborn / Matplotlib)

# %%
import matplotlib
matplotlib.use("Agg") if "ipykernel" not in sys.modules else None
import matplotlib.pyplot as plt
import seaborn as sns

sns.set_theme(style="whitegrid")
semanal = df.groupby("Date")["Weekly_Sales"].sum().reset_index()
fig, ax = plt.subplots(figsize=(11, 4))
sns.lineplot(data=semanal, x="Date", y="Weekly_Sales", ax=ax)
for fecha in df.loc[df["IsHoliday"] == 1, "Date"].unique():
    ax.axvline(fecha, color="tomato", alpha=0.25)
ax.set_title("Ventas semanales totales (líneas rojas = semanas festivas)")
ax.set_ylabel("Ventas (USD)")
fig.tight_layout()
fig.savefig(DOCS / "figs" / "E-02_ventas_semanales.png", dpi=150)

top = df.groupby("Dept")["Weekly_Sales"].sum().nlargest(10).reset_index()
fig, ax = plt.subplots(figsize=(8, 4))
sns.barplot(data=top, x="Dept", y="Weekly_Sales", order=top["Dept"], ax=ax)
ax.set_title("Top 10 departamentos por ventas acumuladas")
ax.set_ylabel("Ventas (USD)")
fig.tight_layout()
fig.savefig(DOCS / "figs" / "E-02_top10_departamentos.png", dpi=150)
log.info("Gráficos guardados en docs/figs")
