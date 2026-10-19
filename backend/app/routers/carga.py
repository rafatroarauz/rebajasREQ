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


def _correr(usuario: str, nombre: str, archivo_sp: str, agencias: list[str], columnas: list[str] | None,
            filas: list[list] | None) -> dict:
    """Carga a staging (si hay filas) y ejecuta el SP por agencia, con bitácora (`nombre`); al SP le llega `archivo_sp`.
    Si el SP falla, staging queda cargada y se puede reintentar (el SP reprocesa cada agencia completa)."""
    if not _lock.acquire(blocking=False):
        raise _error(status.HTTP_409_CONFLICT, "Hay otra carga en curso, intenta de nuevo en un momento")
    try:
        id_ = repo.iniciar_carga(usuario, _etiqueta(agencias), nombre, len(filas) if filas is not None else None)
        if filas is not None:
            try:
                repo.cargar_staging(agencias, columnas, filas)
            except Exception as e:
                log.exception("Falló la carga a staging")
                repo.finalizar_carga(id_, f"Carga a staging: {_msg(e)}", None)
                raise _error(500, "No se pudieron guardar los datos. Intenta de nuevo; si sigue fallando, avisa a soporte", [_msg(e)])
        t0 = time.monotonic()
        for agencia in agencias:
            try:
                repo.ejecutar_sp(agencia, archivo_sp, usuario)
            except Exception as e:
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
    return _correr(usuario, nombre, nombre, list(agencias), [c for _, c in a["usadas"]],
                   [[f[i] for i in idx] for f in filas])


@router.post("/reintentar-sp", dependencies=[Depends(require_csrf_header)])
def reintentar_sp(usuario: str = Depends(get_current_user)):
    """Vuelve a ejecutar el SP, por agencia, sobre lo que ya está en staging (tras un fallo del SP)."""
    agencias = repo.agencias_en_staging()
    if not agencias:
        raise _error(status.HTTP_409_CONFLICT, "No hay datos en staging para reintentar")
    # Al SP le llega el archivo de la última carga (no la etiqueta del reintento), para su ArchivoOrigen
    return _correr(usuario, "(reintento del SP)", repo.ultimo_archivo() or "(reintento del SP)", agencias, None, None)


@router.get("/historial")
def historial():
    return repo.historial()
