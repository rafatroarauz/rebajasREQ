"""Gestión de usuarios de la app. Solo el usuario `admin` (security.ADMIN), validado en cada petición.
Los usuarios no se borran: se desactivan (el historial de cargas los nombra y la app no tiene permiso de DELETE)."""
import re

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel

from .. import repo
from ..security import es_admin, hash_password, require_admin, require_csrf_header

router = APIRouter(prefix="/api/usuarios", tags=["usuarios"], dependencies=[Depends(require_admin)])

NOMBRE = re.compile(r"[A-Za-z0-9._-]{3,50}")
CLAVE_MIN = 10
CLAVE_MAX_BYTES = 72  # bcrypt no admite más


class NuevoUsuario(BaseModel):
    username: str
    password: str


class Clave(BaseModel):
    password: str


class Estado(BaseModel):
    activo: bool


def _validar_clave(password: str) -> None:
    if len(password) < CLAVE_MIN:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT,
                            f"La contraseña debe tener al menos {CLAVE_MIN} caracteres")
    if len(password.encode()) > CLAVE_MAX_BYTES:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT,
                            f"La contraseña es demasiado larga (máximo {CLAVE_MAX_BYTES} caracteres)")


@router.get("")
def listar():
    return [{"username": u["Username"], "activo": bool(u["Activo"]), "creado": u["CreadoEn"],
             "admin": es_admin(u["Username"])} for u in repo.listar_usuarios()]


@router.post("", status_code=status.HTTP_201_CREATED, dependencies=[Depends(require_csrf_header)])
def crear(data: NuevoUsuario):
    nombre = data.username.strip()
    if not NOMBRE.fullmatch(nombre):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT,
                            "El usuario debe tener de 3 a 50 caracteres: letras sin tilde, números, punto o guiones")
    _validar_clave(data.password)
    if not repo.crear_usuario(nombre, hash_password(data.password)):
        raise HTTPException(status.HTTP_409_CONFLICT, "Ya existe un usuario con ese nombre")
    return {"username": nombre}


@router.post("/{username}/clave", dependencies=[Depends(require_csrf_header)])
def cambiar_clave(username: str, data: Clave):
    _validar_clave(data.password)
    if not repo.cambiar_clave(username, hash_password(data.password)):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "No existe ese usuario")
    return {"ok": True}


@router.post("/{username}/activo", dependencies=[Depends(require_csrf_header)])
def cambiar_activo(username: str, data: Estado):
    if es_admin(username) and not data.activo:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "No se puede desactivar al administrador")
    if not repo.cambiar_activo(username, data.activo):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "No existe ese usuario")
    return {"ok": True}
