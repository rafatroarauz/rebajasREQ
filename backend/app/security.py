from datetime import datetime, timedelta, timezone

import bcrypt
import jwt
from fastapi import Depends, HTTPException, Request, Response, status

from . import repo
from .config import settings

COOKIE_NAME = "access_token"
ALGORITHM = "HS256"
ADMIN = "admin"  # único usuario que gestiona usuarios (decisión del 2026-12-03)


def es_admin(username: str) -> bool:
    return username.casefold() == ADMIN


def hash_password(password: str) -> str:
    return bcrypt.hashpw(password.encode(), bcrypt.gensalt()).decode()


def verify_password(password: str, hashed: str) -> bool:
    try:
        return bcrypt.checkpw(password.encode(), hashed.encode())
    except ValueError:
        return False


def create_token(username: str) -> str:
    exp = datetime.now(timezone.utc) + timedelta(minutes=settings.JWT_EXPIRE_MINUTES)
    return jwt.encode({"sub": username, "exp": exp}, settings.JWT_SECRET, algorithm=ALGORITHM)


def set_auth_cookie(response: Response, token: str) -> None:
    # Sin max_age/expires: cookie de sesión, el navegador la borra al cerrarse. El token igual vence a los
    # JWT_EXPIRE_MINUTES (límite del lado del servidor).
    response.set_cookie(
        COOKIE_NAME,
        token,
        httponly=True,
        secure=settings.COOKIE_SECURE,
        samesite="strict",
        path="/",
    )


def clear_auth_cookie(response: Response) -> None:
    response.delete_cookie(COOKIE_NAME, path="/", httponly=True, secure=settings.COOKIE_SECURE, samesite="strict")


def get_current_user(request: Request) -> str:
    token = request.cookies.get(COOKIE_NAME)
    if not token:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "No autenticado")
    try:
        payload = jwt.decode(token, settings.JWT_SECRET, algorithms=[ALGORITHM])
    except jwt.PyJWTError:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Sesión inválida o expirada")
    # Cada petición confirma en la BD que el usuario siga activo: desactivarlo corta su sesión al instante
    usuario = repo.usuario_activo(payload["sub"])
    if not usuario:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Sesión inválida o expirada")
    return usuario


def require_admin(usuario: str = Depends(get_current_user)) -> str:
    if not es_admin(usuario):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Solo el administrador puede hacer esto")
    return usuario


def require_csrf_header(request: Request) -> None:
    """Los POST deben venir con X-Requested-With (un formulario de otro sitio no puede enviarlo)."""
    if request.headers.get("X-Requested-With") != "XMLHttpRequest":
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Solicitud no permitida")
