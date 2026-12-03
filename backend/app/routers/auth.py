import time

from fastapi import APIRouter, Depends, HTTPException, Request, Response, status
from fastapi.concurrency import run_in_threadpool
from pydantic import BaseModel

from .. import repo
from ..config import settings
from ..security import (
    clear_auth_cookie,
    create_token,
    es_admin,
    get_current_user,
    require_csrf_header,
    set_auth_cookie,
    verify_password,
)

router = APIRouter(prefix="/api/auth", tags=["auth"])

# Fallos recientes por "usuario|IP" (en memoria: alcanza con un solo worker de uvicorn)
_fallos: dict[str, list[float]] = {}
MAX_CLAVES = 10_000  # tope de memoria ante muchos usuarios inventados


class LoginIn(BaseModel):
    username: str
    password: str


def _recientes(clave: str, ahora: float) -> list[float]:
    ventana = settings.LOGIN_BLOQUEO_MIN * 60
    fallos = [t for t in _fallos.get(clave, []) if ahora - t < ventana]
    if fallos:
        _fallos[clave] = fallos
    else:
        _fallos.pop(clave, None)
    return fallos


def _registrar_fallo(clave: str, ahora: float) -> None:
    if len(_fallos) >= MAX_CLAVES:
        for k in list(_fallos):
            _recientes(k, ahora)
    _fallos.setdefault(clave, []).append(ahora)


@router.post("/login", dependencies=[Depends(require_csrf_header)])
async def login(data: LoginIn, request: Request, response: Response):
    # Detrás del proxy, uvicorn toma la IP real de X-Forwarded-For (confía en 127.0.0.1 por defecto)
    clave = f"{data.username.strip().casefold()}|{request.client.host if request.client else ''}"
    ahora = time.monotonic()
    fallos = _recientes(clave, ahora)
    if len(fallos) >= settings.LOGIN_MAX_INTENTOS:
        espera = int(settings.LOGIN_BLOQUEO_MIN * 60 - (ahora - fallos[0])) + 1
        raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS,
                            f"Demasiados intentos fallidos. Intenta de nuevo en {max(1, espera // 60)} min",
                            headers={"Retry-After": str(espera)})
    hashed = await run_in_threadpool(repo.usuario_hash, data.username)
    if not hashed or not verify_password(data.password, hashed):
        _registrar_fallo(clave, ahora)
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Usuario o contraseña incorrectos")
    _fallos.pop(clave, None)
    nombre = await run_in_threadpool(repo.usuario_activo, data.username) or data.username  # como está en la BD
    set_auth_cookie(response, create_token(nombre))
    return {"username": nombre, "admin": es_admin(nombre)}


@router.post("/logout", dependencies=[Depends(require_csrf_header)])
def logout(response: Response):
    clear_auth_cookie(response)
    return {"ok": True}


@router.get("/me")
def me(username: str = Depends(get_current_user)):
    return {"username": username, "admin": es_admin(username)}
