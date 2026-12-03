import logging
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles

from . import repo
from .config import settings
from .routers import auth, carga, usuarios

_FORMATO_LOG = "%(asctime)s %(levelname)s %(name)s: %(message)s"
logging.basicConfig(level=logging.INFO, format=_FORMATO_LOG)
# uvicorn trae sus propios handlers (sin fecha): mismo formato, para que el log del servicio (NSSM) sea uniforme
for _nombre in ("uvicorn", "uvicorn.access"):
    for _h in logging.getLogger(_nombre).handlers:
        _h.setFormatter(logging.Formatter(_FORMATO_LOG))
log = logging.getLogger(__name__)


@asynccontextmanager
async def lifespan(_: FastAPI):
    try:
        repo.cerrar_interrumpidas()
    except Exception:
        log.exception("No se pudieron cerrar las cargas interrumpidas")
    yield


# En producción no se publica la documentación de la API
_docs = settings.APP_ENV != "production"
app = FastAPI(title="rebajasREQ", lifespan=lifespan, docs_url="/docs" if _docs else None,
              redoc_url="/redoc" if _docs else None, openapi_url="/openapi.json" if _docs else None)

app.add_middleware(
    CORSMiddleware,
    allow_origins=[settings.FRONTEND_ORIGIN],
    allow_credentials=True,
    allow_methods=["GET", "POST"],
    allow_headers=["Content-Type", "X-Requested-With"],
)

app.include_router(auth.router)
app.include_router(carga.router)
app.include_router(usuarios.router)


@app.get("/api/health", include_in_schema=False)
def health():
    """Para el monitoreo: 200 si la app responde y llega a la BD; 503 si no. Pública y sin datos."""
    try:
        repo.ping()
    except Exception:
        log.exception("Health: no se pudo conectar a la BD")
        return JSONResponse({"ok": False}, status_code=503)
    return {"ok": True}


# En producción FastAPI sirve el build del frontend (mismo origen → cookies sin CORS)
DIST = Path(__file__).resolve().parents[2] / "frontend" / "dist"
if DIST.exists():
    app.mount("/assets", StaticFiles(directory=DIST / "assets"), name="assets")

    @app.get("/{path:path}", include_in_schema=False)
    def spa(path: str):
        file = (DIST / path).resolve()
        if path and file.is_file() and DIST in file.parents:
            return FileResponse(file)
        return FileResponse(DIST / "index.html")
