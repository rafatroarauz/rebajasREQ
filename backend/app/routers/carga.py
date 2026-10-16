import logging
import threading
import time

from fastapi import APIRouter, Depends, HTTPException, UploadFile, status

from .. import excel, repo
from ..config import settings
from ..security import get_agencia, get_current_user, require_csrf_header

log = logging.getLogger(__name__)
router = APIRouter(prefix="/api/carga", tags=["carga"], dependencies=[Depends(get_agencia)])

# Una carga a la vez (el backend corre con un solo worker de uvicorn)
_lock = threading.Lock()
MUESTRA = 20


def _error(codigo: int, mensaje: str, motivos: list[str] | None = None):
    return HTTPException(codigo, {"mensaje": mensaje, "motivos": motivos or []})


def _msg(e: Exception) -> str:
    return str(e.args[1] if len(e.args) > 1 else e)[:1000]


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
    return hoja, filas, analisis


@router.post("/previsualizar", dependencies=[Depends(require_csrf_header)])
def previsualizar(archivo: UploadFile):
    hoja, filas, a = _leer_y_analizar(archivo)
    return {
        "archivo": archivo.filename, "hoja": hoja, "filas": len(filas),
        "mapeo": a["mapeo"], "errores": a["errores"], "advertencias": a["advertencias"],
        "columnas": [c for _, c in a["usadas"]],
        "muestra": [[excel.jsonable(f[i]) for i, _ in a["usadas"]] for f in filas[:MUESTRA]],
        "puede_cargar": not a["errores"] and bool(filas),
    }


def _correr(usuario: str, agencia: str, nombre: str, columnas: list[str] | None, filas: list[list] | None) -> dict:
    """Carga a staging (si hay filas) y ejecuta el SP, con bitácora. Si el SP falla, staging queda cargada."""
    if not _lock.acquire(blocking=False):
        raise _error(status.HTTP_409_CONFLICT, "Hay otra carga en curso, intenta de nuevo en un momento")
    try:
        id_ = repo.iniciar_carga(usuario, agencia, nombre, len(filas) if filas is not None else None)
        if filas is not None:
            try:
                repo.cargar_staging(agencia, columnas, filas)
            except Exception as e:
                log.exception("Falló la carga a staging")
                repo.finalizar_carga(id_, f"Carga a staging: {_msg(e)}", None)
                raise _error(500, "No se pudieron guardar los datos. Intenta de nuevo; si sigue fallando, avisa a soporte", [_msg(e)])
        t0 = time.monotonic()
        try:
            repo.ejecutar_sp(agencia)
        except Exception as e:
            ms = int((time.monotonic() - t0) * 1000)
            log.exception("Falló el SP")
            repo.finalizar_carga(id_, f"SP: {_msg(e)}", ms)
            raise _error(500, "Tus datos se guardaron, pero no se pudo completar la actualización. Puedes reintentar", [_msg(e)])
        ms = int((time.monotonic() - t0) * 1000)
        repo.finalizar_carga(id_, None, ms)
        return {"id": id_, "filas": len(filas) if filas is not None else None, "duracion_sp_ms": ms}
    finally:
        _lock.release()


@router.post("/ejecutar", dependencies=[Depends(require_csrf_header)])
def ejecutar(archivo: UploadFile, usuario: str = Depends(get_current_user), agencia: str = Depends(get_agencia)):
    _, filas, a = _leer_y_analizar(archivo)  # se revalida en el servidor
    if a["errores"] or not filas:
        raise _error(status.HTTP_422_UNPROCESSABLE_CONTENT, "No se puede cargar este archivo",
                     a["errores"] or ["El Excel no tiene filas con datos"])
    idx = [i for i, _ in a["usadas"]]
    return _correr(usuario, agencia, archivo.filename or "archivo.xlsx", [c for _, c in a["usadas"]],
                   [[f[i] for i in idx] for f in filas])


@router.post("/reintentar-sp", dependencies=[Depends(require_csrf_header)])
def reintentar_sp(usuario: str = Depends(get_current_user), agencia: str = Depends(get_agencia)):
    """Vuelve a ejecutar el SP para la agencia sobre lo que ya está en staging (tras un fallo del SP)."""
    return _correr(usuario, agencia, "(reintento del SP)", None, None)


@router.get("/historial")
def historial(agencia: str = Depends(get_agencia)):
    return repo.historial(agencia)
