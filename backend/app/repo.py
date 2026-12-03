"""Único módulo que escribe SQL. Los nombres de tabla/SP vienen de .env (validados en config.py)."""
from .config import settings
from .db import get_connection

LOTE = 5000


def _q(nombre: str) -> str:
    return "[" + nombre.replace("]", "]]") + "]"


def ping() -> None:
    with get_connection() as conn:
        conn.cursor().execute("SELECT 1").fetchone()


def usuario_hash(username: str) -> str | None:
    with get_connection() as conn:
        row = conn.cursor().execute(
            "SELECT PasswordHash FROM dbo.AppUsuarios WHERE Username = ? AND Activo = 1", username
        ).fetchone()
    return row[0] if row else None


def usuario_activo(username: str) -> str | None:
    """El nombre tal como está en la BD si el usuario existe y está activo (la intercalación no distingue mayúsculas)."""
    with get_connection() as conn:
        row = conn.cursor().execute(
            "SELECT Username FROM dbo.AppUsuarios WHERE Username = ? AND Activo = 1", username
        ).fetchone()
    return row[0] if row else None


# ---- Gestión de usuarios (solo el admin; nunca se borran: el historial los nombra) ----

def listar_usuarios() -> list[dict]:
    with get_connection() as conn:
        cur = conn.cursor()
        cur.execute("SELECT Username, Activo, CreadoEn FROM dbo.AppUsuarios ORDER BY Username")
        cols = [c[0] for c in cur.description]
        return [dict(zip(cols, r)) for r in cur.fetchall()]


def crear_usuario(username: str, password_hash: str) -> bool:
    """False si ya existe un usuario con ese nombre (sin importar mayúsculas)."""
    with get_connection() as conn:
        cur = conn.cursor()
        cur.execute(
            "IF NOT EXISTS (SELECT 1 FROM dbo.AppUsuarios WITH (UPDLOCK, HOLDLOCK) WHERE Username = ?) "
            "INSERT INTO dbo.AppUsuarios (Username, PasswordHash) VALUES (?, ?)",
            username, username, password_hash)
        creado = cur.rowcount == 1
        conn.commit()
    return creado


def cambiar_clave(username: str, password_hash: str) -> bool:
    with get_connection() as conn:
        cur = conn.cursor()
        cur.execute("UPDATE dbo.AppUsuarios SET PasswordHash = ? WHERE Username = ?", password_hash, username)
        ok = cur.rowcount == 1
        conn.commit()
    return ok


def cambiar_activo(username: str, activo: bool) -> bool:
    with get_connection() as conn:
        cur = conn.cursor()
        cur.execute("UPDATE dbo.AppUsuarios SET Activo = ? WHERE Username = ?", activo, username)
        ok = cur.rowcount == 1
        conn.commit()
    return ok


def columnas_staging() -> list[dict]:
    with get_connection() as conn:
        rows = conn.cursor().execute(
            "SELECT name, is_nullable, is_identity, is_computed, default_object_id "
            "FROM sys.columns WHERE object_id = OBJECT_ID(?) ORDER BY column_id",
            settings.STAGING_TABLA,
        ).fetchall()
    if not rows:
        raise LookupError(f"No se encontró la tabla de staging {settings.STAGING_TABLA}")
    return [{"name": r[0], "nullable": bool(r[1]), "identity": bool(r[2]), "computed": bool(r[3]),
             "default": bool(r[4])} for r in rows]


def cargar_staging(agencias: list[str], columnas: list[str], filas: list[list]) -> None:
    """Reemplaza SOLO lo de las agencias que trae el Excel (la columna de agencia viene en `columnas`),
    en UNA transacción: o queda la carga nueva o la anterior."""
    col = _q(settings.STAGING_COLUMNA_AGENCIA)
    sql = (f"INSERT INTO {settings.STAGING_TABLA} ({','.join(_q(c) for c in columnas)}) "
           f"VALUES ({','.join('?' * len(columnas))})")
    with get_connection() as conn:
        cur = conn.cursor()
        cur.fast_executemany = True
        for agencia in agencias:
            cur.execute(f"DELETE FROM {settings.STAGING_TABLA} WHERE {col} = ?", agencia)
        for i in range(0, len(filas), LOTE):
            cur.executemany(sql, filas[i:i + LOTE])
        conn.commit()


def ejecutar_sp(agencia: str, archivo: str, usuario: str) -> None:
    """Solo se pasan los parámetros que tienen nombre en .env (los vacíos el SP no los recibe)."""
    pares = [(p, v) for p, v in ((settings.SP_RETIRO_PARAM_AGENCIA, agencia),
                                 (settings.SP_RETIRO_PARAM_ARCHIVO, archivo),
                                 (settings.SP_RETIRO_PARAM_USUARIO, usuario)) if p]
    args = ", ".join(f"{p} = ?" for p, _ in pares)
    with get_connection(settings.SP_TIMEOUT_SECONDS) as conn:
        cur = conn.cursor()
        cur.execute(f"SET NOCOUNT ON; EXEC {settings.SP_RETIRO} {args}", *[v for _, v in pares])
        while cur.nextset():  # consumir resultados para que un error del SP se propague
            pass
        conn.commit()


# ---- Bitácora ----

def iniciar_carga(usuario: str, agencia: str, archivo: str, filas: int | None) -> int:
    with get_connection() as conn:
        cur = conn.cursor()
        cur.execute(
            "INSERT INTO dbo.AppCargas (Usuario, Agencia, Archivo, Filas, Estado) OUTPUT INSERTED.Id "
            "VALUES (?, ?, ?, ?, 'EN_PROCESO')", usuario, agencia, archivo[:260], filas)
        id_ = cur.fetchone()[0]
        conn.commit()
    return id_


def finalizar_carga(id_: int, error: str | None, duracion_sp_ms: int | None) -> None:
    with get_connection() as conn:
        conn.cursor().execute(
            "UPDATE dbo.AppCargas SET Estado = ?, Error = ?, Fin = SYSDATETIME(), DuracionSpMs = ? WHERE Id = ?",
            "ERROR" if error else "OK", error[:1000] if error else None, duracion_sp_ms, id_)
        conn.commit()


def cerrar_interrumpidas() -> None:
    with get_connection() as conn:
        conn.cursor().execute(
            "UPDATE dbo.AppCargas SET Estado = 'ERROR', Error = 'Interrumpida por reinicio del servidor', "
            "Fin = SYSDATETIME() WHERE Estado = 'EN_PROCESO'")
        conn.commit()


def historial(limite: int = 20) -> list[dict]:
    with get_connection() as conn:
        cur = conn.cursor()
        cur.execute(
            "SELECT TOP (?) Id, Usuario, Agencia, Archivo, Filas, Estado, Error, Inicio, Fin, DuracionSpMs "
            "FROM dbo.AppCargas ORDER BY Id DESC", limite)
        cols = [c[0] for c in cur.description]
        return [dict(zip(cols, r)) for r in cur.fetchall()]
