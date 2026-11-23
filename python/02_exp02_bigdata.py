# %% [markdown]
# # EXP-02 | Big Data: agrupación multivariada en Python sobre el dataset original (E-01)
# Mide **tiempo de procesamiento (s)** y **uso de RAM** (informe, Tabla 8). Protocolo del informe 4.6:
# 5 corridas consecutivas; la primera (calentamiento) se registra pero se descarta del resumen.
# Controles: hardware fijo y sin procesos en segundo plano (cierre navegadores, Power BI, SSMS, etc.).

# %%
import os, gc, time, getpass, platform, threading, sys
from datetime import datetime
from pathlib import Path

import numpy as np
import pandas as pd
import psutil

def encontrar_raiz() -> Path:
    env = os.environ.get("WALMART_ROOT")
    if env:
        return Path(env)
    inicio = Path(__file__).resolve().parent if "__file__" in globals() else Path.cwd()
    for p in [inicio, *inicio.parents]:
        if (p / "data" / "raw").exists():
            return p
    raise FileNotFoundError("No se encontró data/raw.")

ROOT = encontrar_raiz()
RAW, LOGS = ROOT / "data" / "raw", ROOT / "logs"
LOGS.mkdir(exist_ok=True)
ITERACIONES = 5
proc = psutil.Process()

# %% [markdown]
# ## Funciones parametrizadas

# %%
def cargar_original() -> pd.DataFrame:
    """Une train + features + stores SIN limpieza (dataset original, E-01)."""
    train = pd.read_csv(RAW / "train.csv", parse_dates=["Date"])
    feats = pd.read_csv(RAW / "features.csv", parse_dates=["Date"]).drop(columns=["IsHoliday"])
    stores = pd.read_csv(RAW / "stores.csv")
    return train.merge(feats, on=["Store", "Date"], how="left").merge(stores, on="Store", how="left")

def agrupacion_multivariada(df: pd.DataFrame) -> dict:
    """Agregaciones por varias dimensiones + correlaciones ventas vs variables macro (informe 3.5.1)."""
    df = df.assign(Year=df["Date"].dt.year, Month=df["Date"].dt.month)
    g1 = df.groupby(["Store", "Dept", "Year", "IsHoliday"]).agg(
        Ventas_Sum=("Weekly_Sales", "sum"), Ventas_Mean=("Weekly_Sales", "mean"),
        Ventas_Std=("Weekly_Sales", "std"), N=("Weekly_Sales", "size")).reset_index()
    g2 = df.groupby(["Type", "Year", "Month", "IsHoliday"])["Weekly_Sales"].agg(["sum", "mean", "median"]).reset_index()
    corr = df[["Weekly_Sales", "Fuel_Price", "Unemployment", "CPI", "Temperature"]].corr()
    return {"g1": g1, "g2": g2, "corr": corr}

class MuestreoRAM:
    """Registra el pico de RAM (RSS) del proceso durante un bloque de código."""
    def __enter__(self):
        self.pico, self._run = proc.memory_info().rss, True
        self._t = threading.Thread(target=self._loop, daemon=True)
        self._t.start()
        return self
    def _loop(self):
        while self._run:
            self.pico = max(self.pico, proc.memory_info().rss)
            time.sleep(0.02)
    def __exit__(self, *a):
        self._run = False
        self._t.join()
        self.pico = max(self.pico, proc.memory_info().rss)

# %% [markdown]
# ## Ejecución (5 corridas)

# %%
registros = []
print(f"Responsable: {getpass.getuser()} | Python {platform.python_version()} | pandas {pd.__version__}")
for i in range(1, ITERACIONES + 1):
    gc.collect()
    ram_base = proc.memory_info().rss
    with MuestreoRAM() as m:
        t0 = time.perf_counter()
        df = cargar_original()
        t1 = time.perf_counter()
        res = agrupacion_multivariada(df)
        t2 = time.perf_counter()
    registros.append({
        "Exp_ID": "EXP-02", "Iteracion": i, "Es_Calentamiento": int(i == 1),
        "Tiempo_total_s": round(t2 - t0, 3), "Tiempo_carga_s": round(t1 - t0, 3), "Tiempo_agrupacion_s": round(t2 - t1, 3),
        "RAM_pico_MB": round(m.pico / 1e6, 1), "RAM_incremento_MB": round((m.pico - ram_base) / 1e6, 1),
        "Filas_entrada": len(df), "Grupos_g1": len(res["g1"]),
        "Fecha_Ejecucion": datetime.now().isoformat(timespec="seconds"), "Responsable": getpass.getuser(),
        "Python": platform.python_version(), "pandas": pd.__version__,
        "CPU_nucleos": psutil.cpu_count(logical=True), "RAM_total_GB": round(psutil.virtual_memory().total / 1e9, 1)})
    print(f"Corrida {i}: {registros[-1]['Tiempo_total_s']} s | pico RAM {registros[-1]['RAM_pico_MB']} MB")
    del df, res

# %% [markdown]
# ## Resultados y resumen (corridas 2 a 5)

# %%
res_df = pd.DataFrame(registros)
res_df.to_csv(LOGS / "EXP-02_resultados.csv", index=False)
validas = res_df[res_df["Es_Calentamiento"] == 0]
resumen = pd.DataFrame({
    "Metrica": ["Tiempo_total_s", "RAM_pico_MB"],
    "Promedio": [validas["Tiempo_total_s"].mean(), validas["RAM_pico_MB"].mean()],
    "Desv_Estandar": [validas["Tiempo_total_s"].std(), validas["RAM_pico_MB"].std()]})
resumen["Variabilidad_%"] = 100 * resumen["Desv_Estandar"] / resumen["Promedio"]   # control del informe: <= 5%
resumen.round(3).to_csv(LOGS / "EXP-02_resumen.csv", index=False)
print(resumen.round(3).to_string(index=False))
