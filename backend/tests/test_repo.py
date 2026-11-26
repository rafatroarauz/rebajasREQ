"""SQL que arma `repo` (con una conexión falsa: sin SQL Server)."""
from contextlib import contextmanager

import pytest

from app import repo


class CursorFalso:
    def __init__(self):
        self.ejecutado = []

    def execute(self, sql, *params):
        self.ejecutado.append((sql, params))
        return self

    def nextset(self):
        return False


class ConexionFalsa:
    def __init__(self):
        self.cur = CursorFalso()

    def cursor(self):
        return self.cur

    def commit(self):
        pass


@pytest.fixture
def conexion(monkeypatch):
    conn = ConexionFalsa()

    @contextmanager
    def get_connection(timeout=0):
        yield conn

    monkeypatch.setattr(repo, "get_connection", get_connection)
    return conn


@pytest.mark.parametrize("agencia, archivo, usuario, sql, params", [
    ("@Agencia", "", "", "EXEC dbo.sp_Retiro @Agencia = ?", ("SMART LEGAL",)),  # como sp_RebajasREQ_Prueba
    ("@Agencia", "@Archivo", "@Usuario", "EXEC dbo.sp_Retiro @Agencia = ?, @Archivo = ?, @Usuario = ?",
     ("SMART LEGAL", "rebajas.xlsx", "ana")),
    ("", "", "", "EXEC dbo.sp_Retiro ", ()),
])
def test_ejecutar_sp_pasa_solo_los_parametros_configurados(conexion, monkeypatch, agencia, archivo, usuario, sql, params):
    monkeypatch.setattr(repo.settings, "SP_RETIRO_PARAM_AGENCIA", agencia)
    monkeypatch.setattr(repo.settings, "SP_RETIRO_PARAM_ARCHIVO", archivo)
    monkeypatch.setattr(repo.settings, "SP_RETIRO_PARAM_USUARIO", usuario)
    repo.ejecutar_sp("SMART LEGAL", "rebajas.xlsx", "ana")
    assert conexion.cur.ejecutado == [("SET NOCOUNT ON; " + sql, params)]
