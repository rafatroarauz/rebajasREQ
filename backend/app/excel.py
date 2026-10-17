"""Lectura del Excel y mapeo flexible de sus columnas contra la tabla de staging (sin tocar la BD)."""
import re
import unicodedata
from datetime import date, datetime
from io import BytesIO
from zipfile import BadZipFile

from openpyxl import load_workbook
from openpyxl.utils.exceptions import InvalidFileException

from .config import settings


class ExcelError(ValueError):
    pass


def normalizar(nombre) -> str:
    """'Estado Retiro ' → 'estado_retiro' (sin acentos ni símbolos) para comparar encabezados con columnas."""
    s = unicodedata.normalize("NFKD", str(nombre).strip().lower())
    s = "".join(c for c in s if not unicodedata.combining(c))
    return re.sub(r"[^a-z0-9]+", "_", s).strip("_")


def _limpiar(v):
    if isinstance(v, str):
        v = v.strip()
        return v or None
    if isinstance(v, float) and v.is_integer():
        return int(v)  # 123.0 → 123 (identificadores que Excel guarda como número)
    return v


def leer(contenido: bytes) -> tuple[str, list[str | None], list[list]]:
    """Primera hoja: la fila 1 son los encabezados; se omiten las filas totalmente vacías."""
    try:
        wb = load_workbook(BytesIO(contenido), read_only=True, data_only=True)
    except (BadZipFile, InvalidFileException, KeyError, OSError):
        raise ExcelError("El archivo no es un Excel (.xlsx) válido")
    try:
        ws = wb.worksheets[0]
        filas_iter = ws.iter_rows(values_only=True)
        cabecera = next(filas_iter, None)
        if not cabecera or all(c is None or str(c).strip() == "" for c in cabecera):
            raise ExcelError("La primera fila del Excel debe tener los títulos de las columnas")
        encabezados = [None if c is None or str(c).strip() == "" else str(c).strip() for c in cabecera]
        n = len(encabezados)
        filas = []
        for r in filas_iter:
            fila = [_limpiar(v) for v in r[:n]]
            fila += [None] * (n - len(fila))
            if any(v is not None for v in fila):
                filas.append(fila)
                if len(filas) > settings.MAX_FILAS:
                    raise ExcelError(f"El Excel tiene demasiadas filas (máximo {settings.MAX_FILAS:,})")
        return ws.title, encabezados, filas
    finally:
        wb.close()


def analizar(encabezados: list[str | None], columnas_staging: list[dict], columna_agencia: str) -> dict:
    """Cruza encabezados del Excel con las columnas de staging.

    `columnas_staging`: dicts con name, nullable, identity, computed, default (de repo.columnas_staging).
    Devuelve el mapeo y la lista de errores/advertencias; `usadas` = [(índice en el Excel, columna staging)].
    """
    # La agencia sale del propio Excel: es una columna más (obligatoria) y se carga tal cual viene
    clave_agencia = normalizar(columna_agencia)
    cargables = {normalizar(c["name"]): c for c in columnas_staging if not (c["identity"] or c["computed"])}
    errores: list[str] = []
    advertencias: list[str] = []
    usadas: list[tuple[int, str]] = []
    mapeo: list[dict] = []
    vistos: dict[str, str] = {}

    for i, enc in enumerate(encabezados):
        if enc is None:
            continue
        clave = normalizar(enc)
        if clave in vistos:
            errores.append(f"Hay dos columnas con el mismo título: «{vistos[clave]}» y «{enc}»")
            continue
        vistos[clave] = enc
        col = cargables.get(clave)
        mapeo.append({"excel": enc, "staging": col["name"] if col else None})
        if col:
            usadas.append((i, col["name"]))

    if not usadas:
        errores.append("No reconocemos las columnas de este Excel. Revisa que los títulos estén en la primera fila")
    usadas_set = {c for _, c in usadas}
    if usadas and not any(normalizar(c) == clave_agencia for c in usadas_set):
        errores.append(f"Falta la columna «{columna_agencia}»: indica a qué agencia pertenece cada fila")
    faltan = [c["name"] for c in cargables.values() if c["name"] not in usadas_set]
    obligatorias = [c["name"] for c in cargables.values()
                    if c["name"] in faltan and not c["nullable"] and not c["default"]
                    and normalizar(c["name"]) != clave_agencia]  # la agencia ya tiene su propio error
    if obligatorias:
        errores.append("Faltan estas columnas en tu Excel: " + ", ".join(o.replace("_", " ") for o in obligatorias))
    ignoradas = [m["excel"] for m in mapeo if m["staging"] is None]
    if ignoradas:
        advertencias.append("Estas columnas no se usarán: " + ", ".join(ignoradas))

    return {"usadas": usadas, "mapeo": mapeo, "errores": errores, "advertencias": advertencias}


def agencias(filas: list[list], idx: int) -> tuple[dict[str, int], int]:
    """Agencias distintas del Excel (sin distinguir mayúsculas; queda la primera grafía) con su n.º de filas,
    y cuántas filas no traen agencia."""
    cuenta: dict[str, list] = {}
    vacias = 0
    for f in filas:
        v = f[idx]
        if v is None:
            vacias += 1
            continue
        nombre = str(v).strip()
        cuenta.setdefault(nombre.casefold(), [nombre, 0])[1] += 1
    return {n: c for n, c in cuenta.values()}, vacias


def jsonable(v):
    return v.isoformat() if isinstance(v, (datetime, date)) else v
