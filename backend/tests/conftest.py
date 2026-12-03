"""Tests sin SQL Server: se reemplazan las funciones de `app.repo` por un falso en memoria."""
import os
from io import BytesIO

# La configuración se lee al importar app.config: se fija aquí, sin depender de ningún .env real
os.environ.update({
    "ENV_FILE": ".env.tests-no-existe",
    "DB_SERVER": "x", "DB_NAME": "x", "DB_USER": "x", "DB_PASSWORD": "x",
    "STAGING_TABLA": "dbo.Staging", "SP_RETIRO": "dbo.sp_Retiro",
    "STAGING_COLUMNA_AGENCIA": "AGENCIA", "SP_RETIRO_PARAM_AGENCIA": "@Agencia",
    "JWT_SECRET": "secreto-de-tests-" + "x" * 32, "APP_ENV": "development",
    "LOGIN_MAX_INTENTOS": "5", "LOGIN_BLOQUEO_MIN": "15",
})

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402
from openpyxl import Workbook  # noqa: E402

from app import repo  # noqa: E402
from app.routers import auth, carga  # noqa: E402
from app.security import hash_password  # noqa: E402

USUARIO, CLAVE = "ana", "clave-correcta"
ADMIN, CLAVE_ADMIN = "admin", "clave-del-admin"
_HASH = hash_password(CLAVE)  # bcrypt es lento: una sola vez
_HASH_ADMIN = hash_password(CLAVE_ADMIN)

COLUMNAS_STAGING = [
    {"name": "Id", "nullable": False, "identity": True, "computed": False, "default": False},
    {"name": "CONTRATO", "nullable": False, "identity": False, "computed": False, "default": False},
    {"name": "TIPO", "nullable": False, "identity": False, "computed": False, "default": False},
    {"name": "AGENCIA", "nullable": False, "identity": False, "computed": False, "default": False},
    {"name": "Observacion", "nullable": True, "identity": False, "computed": False, "default": False},
    {"name": "Fecha_Carga", "nullable": False, "identity": False, "computed": False, "default": True},
]


class RepoFalso:
    def __init__(self):
        self.cargas: dict[int, dict] = {}
        self.staging: list[tuple[list[str], list[str], list[list]]] = []  # (agencias, columnas, filas)
        self.sp: list[str] = []
        self.sp_args: list[tuple[str, str, str]] = []  # (agencia, archivo, usuario)
        self.sp_falla: set[str] = set()
        self.bd_caida = False
        # {nombre: {"hash", "activo", "creado"}}; la BD real no distingue mayúsculas en Username
        self.usuarios: dict[str, dict] = {
            USUARIO: {"hash": _HASH, "activo": True, "creado": "2026-10-16T00:00:00"},
            ADMIN: {"hash": _HASH_ADMIN, "activo": True, "creado": "2026-12-03T00:00:00"},
        }

    def _buscar(self, username):
        return next((n for n in self.usuarios if n.casefold() == username.casefold()), None)

    def ping(self):
        if self.bd_caida:
            raise RuntimeError("sin conexión")

    def usuario_hash(self, username):
        n = self._buscar(username)
        return self.usuarios[n]["hash"] if n and self.usuarios[n]["activo"] else None

    def usuario_activo(self, username):
        n = self._buscar(username)
        return n if n and self.usuarios[n]["activo"] else None

    def listar_usuarios(self):
        return [{"Username": n, "Activo": u["activo"], "CreadoEn": u["creado"]}
                for n, u in sorted(self.usuarios.items())]

    def crear_usuario(self, username, password_hash):
        if self._buscar(username):
            return False
        self.usuarios[username] = {"hash": password_hash, "activo": True, "creado": "2026-12-04T00:00:00"}
        return True

    def cambiar_clave(self, username, password_hash):
        n = self._buscar(username)
        if n:
            self.usuarios[n]["hash"] = password_hash
        return n is not None

    def cambiar_activo(self, username, activo):
        n = self._buscar(username)
        if n:
            self.usuarios[n]["activo"] = activo
        return n is not None

    def columnas_staging(self):
        return COLUMNAS_STAGING

    def cargar_staging(self, agencias, columnas, filas):
        self.staging.append((agencias, columnas, filas))

    def ejecutar_sp(self, agencia, archivo, usuario):
        self.sp.append(agencia)
        self.sp_args.append((agencia, archivo, usuario))
        if agencia in self.sp_falla:
            raise RuntimeError(f"error del SP con {agencia}")

    def iniciar_carga(self, usuario, agencia, archivo, filas):
        id_ = len(self.cargas) + 1
        self.cargas[id_] = {"Usuario": usuario, "Agencia": agencia, "Archivo": archivo, "Filas": filas,
                            "Estado": "EN_PROCESO", "Error": None}
        return id_

    def finalizar_carga(self, id_, error, duracion_sp_ms):
        self.cargas[id_].update(Estado="ERROR" if error else "OK", Error=error)

    def historial(self, limite=20):
        return [{"Id": k, **v} for k, v in sorted(self.cargas.items(), reverse=True)][:limite]


@pytest.fixture
def falso(monkeypatch):
    f = RepoFalso()
    for nombre in ("ping", "usuario_hash", "usuario_activo", "listar_usuarios", "crear_usuario", "cambiar_clave",
                   "cambiar_activo", "columnas_staging", "cargar_staging", "ejecutar_sp", "iniciar_carga",
                   "finalizar_carga", "historial"):
        monkeypatch.setattr(repo, nombre, getattr(f, nombre))
    auth._fallos.clear()
    carga._pendientes.clear()
    return f


@pytest.fixture
def cliente(falso):
    from app.main import app
    return TestClient(app, headers={"X-Requested-With": "XMLHttpRequest"})


@pytest.fixture
def sesion(cliente):
    r = cliente.post("/api/auth/login", json={"username": USUARIO, "password": CLAVE})
    assert r.status_code == 200
    return cliente


@pytest.fixture
def sesion_admin(cliente):
    r = cliente.post("/api/auth/login", json={"username": ADMIN, "password": CLAVE_ADMIN})
    assert r.status_code == 200
    return cliente


def xlsx(*filas) -> bytes:
    """Excel en memoria: la primera fila son los títulos."""
    wb = Workbook()
    ws = wb.active
    for f in filas:
        ws.append(list(f))
    buf = BytesIO()
    wb.save(buf)
    return buf.getvalue()


def archivo(contenido: bytes, nombre="rebajas.xlsx"):
    return {"archivo": (nombre, contenido, "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")}
