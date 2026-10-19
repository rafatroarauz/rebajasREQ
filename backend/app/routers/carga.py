import logging
import threading
import time

from fastapi import APIRouter, Depends, HTTPException, UploadFile, status

from .. import excel, repo
from ..config import settings
from ..security import get_current_user, require_csrf_header

log = logging.getLogger(__name__)
router = APIRouter(prefix="/api/carga", tags=["carga"], dependencies=[Depends(get_current_user)])

# Una carga a la vez (el backend corre con un solo worker de uvicorn)
_lock = threading.Lock()
# Agencias cuyo SP falló o no llegó a correr: {agencia: archivo}. En memoria (un solo worker); se pierde al reiniciar
_pendientes: dict[str, str] = {}
MUESTRA = 20
MAX_ETIQUETA = 100  # ancho de dbo.AppCargas.Agencia


def _error(codigo: int, mensaje: str, motivos: list[str] | None = None):
    return HTTPException(codigo, {"mensaje": mensaje, "motivos": motivos or []})


def _msg(e: Exception) -> str:
    return str(e.args[1] if len(e.args) > 1 else e)[:1000]


def _etiqueta(agencias: list[str]) -> str:
    """Texto para la bitácora: las agencias del archivo, o cuántas son si no caben."""
    texto = ", ".join(agencias)
    return texto if len(texto) <= MAX_ETIQUETA else f"{len(agencias)} agencias"


def _leer_y_analizar(archivo: UploadFile):
    limite = settings.MAX_UPLOAD_MB * 1024 * 1024
    contenido = archivo.file.read(limite + 1)
    if len(contenido) > limite:
        raise _error(status.HTTP_413_CONTENT_TOO_LARGE, f"El archivo es muy pesado (máximo {settings.MAX_UPLOAD_MB} MB)")
    try:
        hoja, encabezados, filas = excel.leer(contenido)
        analisis = excel.analizar(encabezados, repo.columnas_staging(), settings.STAGING_COLUMNA_AGENCIA)
    except excel.ExcelError as e:
        raise _error(status.HTTP_422_UNPROCESSABLE_CONTENT, str(e))
    except LookupError as e:
        raise _error(status.HTTP_500_INTERNAL_SERVER_ERROR, str(e))

    # La agencia de cada fila sale del Excel: se resumen las agencias y se exige que ninguna fila la deje vacía
    clave = excel.normalizar(settings.STAGING_COLUMNA_AGENCIA)
    agencias: dict[str, int] = {}
    pos = next((k for k, (_, c) in enumerate(analisis["usadas"]) if excel.normalizar(c) == clave), None)
    if pos is not None and filas:
        agencias, vacias = excel.agencias(filas, analisis["usadas"][pos][0])
        if vacias:
            analisis["errores"].append(
                f"{vacias:,} filas no tienen «{settings.STAGING_COLUMNA_AGENCIA}». Todas las filas deben indicar su agencia")
    return hoja, filas, analisis, pos, agencias


@router.post("/previsualizar", dependencies=[Depends(require_csrf_header)])
def previsualizar(archivo: UploadFile):
    hoja, filas, a, _, agencias = _leer_y_analizar(archivo)
    return {
        "archivo": archivo.filename, "hoja": hoja, "filas": len(filas),
        "mapeo": a["mapeo"], "errores": a["errores"], "advertencias": a["advertencias"],
        "agencias": [{"agencia": n, "filas": c} for n, c in agencias.items()],
        "columnas": [c for _, c in a["usadas"]],
        "muestra": [[excel.jsonable(f[i]) for i, _ in a["usadas"]] for f in filas[:MUESTRA]],
        "puede_cargar": not a["errores"] and bool(filas),
    }


def _correr(usuario: str, nombre: str, archivos: dict[str, str] | None, columnas: list[str] | None,
            filas: list[list] | None) -> dict:
    """Carga a staging (si hay filas) y ejecuta el SP por agencia, con bitácora (`nombre`).
    `archivos` es {agencia: archivo que se le pasa al SP}; None = reintentar las agencias pendientes.
    Si el SP falla, la agencia que falló y las que faltaban quedan pendientes para reintentar."""
    if not _lock.acquire(blocking=False):
        raise _error(status.HTTP_409_CONFLICT, "Hay otra carga en curso, intenta de nuevo en un momento")
    try:
        if archivos is None:
            if not _pendientes:
                raise _error(status.HTTP_409_CONFLICT, "No hay nada pendiente de reintentar",
                             ["Si el servidor se reinició después del fallo, vuelve a subir el archivo"])
            archivos = dict(sorted(_pendientes.items()))
        agencias = list(archivos)
        id_ = repo.iniciar_carga(usuario, _etiqueta(agencias), nombre, len(filas) if filas is not None else None)
        if filas is not None:
            try:
                repo.cargar_staging(agencias, columnas, filas)
            except Exception as e:
                log.exception("Falló la carga a staging")
                repo.finalizar_carga(id_, f"Carga a staging: {_msg(e)}", None)
                raise _error(500, "No se pudieron guardar los datos. Intenta de nuevo; si sigue fallando, avisa a soporte", [_msg(e)])
        t0 = time.monotonic()
        for k, agencia in enumerate(agencias):
            try:
                repo.ejecutar_sp(agencia, archivos[agencia], usuario)
                _pendientes.pop(agencia, None)
            except Exception as e:
                _pendientes.update({a: archivos[a] for a in agencias[k:]})
                ms = int((time.monotonic() - t0) * 1000)
                log.exception("Falló el SP (%s)", agencia)
                repo.finalizar_carga(id_, f"SP ({agencia}): {_msg(e)}"[:1000], ms)
                raise _error(500, "Los datos se guardaron, pero no se pudo completar la actualización. Puedes reintentar", [_msg(e)])
        ms = int((time.monotonic() - t0) * 1000)
        repo.finalizar_carga(id_, None, ms)
        return {"id": id_, "filas": len(filas) if filas is not None else None, "duracion_sp_ms": ms}
    finally:
        _lock.release()


@router.post("/ejecutar", dependencies=[Depends(require_csrf_header)])
def ejecutar(archivo: UploadFile, usuario: str = Depends(get_current_user)):
    _, filas, a, pos, agencias = _leer_y_analizar(archivo)  # se revalida en el servidor
    if a["errores"] or not filas:
        raise _error(status.HTTP_422_UNPROCESSABLE_CONTENT, "No se puede cargar este archivo",
                     a["errores"] or ["El Excel no tiene filas con datos"])
    idx = [i for i, _ in a["usadas"]]
    nombre = archivo.filename or "archivo.xlsx"
    return _correr(usuario, nombre, dict.fromkeys(agencias, nombre), [c for _, c in a["usadas"]],
                   [[f[i] for i in idx] for f in filas])


@router.post("/reintentar-sp", dependencies=[Depends(require_csrf_header)])
def reintentar_sp(usuario: str = Depends(get_current_user)):
    """Vuelve a ejecutar el SP solo para las agencias cuyo SP falló (o no llegó a correr), con su archivo original.
    No toca otras agencias de staging: con el SP real las reaplicaría y pisaría cargas hechas después por REQ."""
    return _correr(usuario, "(reintento del SP)", None, None, None)


@router.get("/historial")
def historial():
    return repo.historial()
