import importlib

from app import main
from app.routers import carga

from .conftest import CLAVE, USUARIO, archivo, xlsx

TITULOS = ["CONTRATO", "TIPO", "AGENCIA", "Observación"]


def login(cliente, clave):
    return cliente.post("/api/auth/login", json={"username": USUARIO, "password": clave})


# ---- Login ----

def test_login_correcto_e_incorrecto(cliente):
    assert login(cliente, "mala").status_code == 401
    assert login(cliente, CLAVE).status_code == 200
    assert cliente.get("/api/auth/me").json() == {"username": USUARIO, "admin": False}


def test_login_se_bloquea_tras_los_intentos_fallidos(cliente):
    for _ in range(5):
        assert login(cliente, "mala").status_code == 401
    r = login(cliente, CLAVE)  # bloqueado aunque ahora la clave sea correcta
    assert r.status_code == 429
    assert int(r.headers["Retry-After"]) > 0


def test_login_correcto_reinicia_el_contador(cliente):
    for _ in range(4):
        login(cliente, "mala")
    assert login(cliente, CLAVE).status_code == 200
    for _ in range(4):
        assert login(cliente, "mala").status_code == 401


def test_post_sin_x_requested_with_se_rechaza(cliente):
    r = cliente.post("/api/auth/login", json={"username": USUARIO, "password": CLAVE},
                     headers={"X-Requested-With": ""})
    assert r.status_code == 403


def test_carga_exige_sesion(cliente):
    assert cliente.get("/api/carga/historial").status_code == 401


# ---- Health y documentación ----

def test_health(cliente, falso):
    assert cliente.get("/api/health").json() == {"ok": True}
    falso.bd_caida = True
    assert cliente.get("/api/health").status_code == 503


def test_produccion_no_publica_la_documentacion(monkeypatch):
    monkeypatch.setattr(main.settings, "APP_ENV", "production")
    try:
        app = importlib.reload(main).app
        assert app.docs_url is None and app.redoc_url is None and app.openapi_url is None
    finally:
        monkeypatch.undo()
        importlib.reload(main)


# ---- Carga ----

def test_previsualizar_resume_agencias_sin_escribir(sesion, falso):
    contenido = xlsx(TITULOS, [1, "A", "SMART LEGAL", None], [2, "B", "Otra", "x"], [3, "A", "smart legal", None])
    r = sesion.post("/api/carga/previsualizar", files=archivo(contenido))
    body = r.json()
    assert r.status_code == 200 and body["puede_cargar"]
    assert body["agencias"] == [{"agencia": "SMART LEGAL", "filas": 2}, {"agencia": "Otra", "filas": 1}]
    assert falso.staging == [] and falso.sp == [] and falso.cargas == {}


def test_fila_sin_agencia_bloquea_la_carga(sesion, falso):
    contenido = xlsx(TITULOS, [1, "A", "SMART LEGAL", None], [2, "B", None, None])
    r = sesion.post("/api/carga/ejecutar", files=archivo(contenido))
    assert r.status_code == 422
    assert any("no tienen «AGENCIA»" in m for m in r.json()["detail"]["motivos"])
    assert falso.staging == [] and falso.sp == []


def test_varias_agencias_reemplaza_solo_esas_y_ejecuta_el_sp_por_cada_una(sesion, falso):
    contenido = xlsx(TITULOS, [1, "A", "SMART LEGAL", None], [2, "B", "Otra", "x"])
    r = sesion.post("/api/carga/ejecutar", files=archivo(contenido))
    assert r.status_code == 200, r.text
    agencias, columnas, filas = falso.staging[0]
    assert agencias == ["SMART LEGAL", "Otra"]
    assert columnas == ["CONTRATO", "TIPO", "AGENCIA", "Observacion"]
    assert filas == [[1, "A", "SMART LEGAL", None], [2, "B", "Otra", "x"]]  # la agencia va tal cual del Excel
    assert falso.sp_args == [("SMART LEGAL", "rebajas.xlsx", USUARIO), ("Otra", "rebajas.xlsx", USUARIO)]
    assert falso.cargas[1]["Estado"] == "OK"
    assert falso.cargas[1]["Agencia"] == "SMART LEGAL, Otra"


def test_fallo_del_sp_queda_en_error_y_se_puede_reintentar(sesion, falso):
    falso.sp_falla = {"Otra"}
    contenido = xlsx(TITULOS, [1, "A", "SMART LEGAL", None], [2, "B", "Otra", None])
    r = sesion.post("/api/carga/ejecutar", files=archivo(contenido))
    assert r.status_code == 500
    assert falso.cargas[1]["Estado"] == "ERROR" and "Otra" in falso.cargas[1]["Error"]

    falso.sp_falla = set()
    falso.sp_args.clear()
    r = sesion.post("/api/carga/reintentar-sp")
    assert r.status_code == 200
    # solo la agencia que falló (SMART LEGAL ya se aplicó), con el archivo original y no la etiqueta del reintento
    assert falso.sp_args == [("Otra", "rebajas.xlsx", USUARIO)]
    assert falso.cargas[2]["Archivo"] == "(reintento del SP)"
    assert len(falso.staging) == 1  # el reintento no vuelve a cargar staging
    assert falso.cargas[2]["Estado"] == "OK"
    assert sesion.post("/api/carga/reintentar-sp").status_code == 409  # ya no queda nada pendiente


def test_reintentar_incluye_las_agencias_que_no_llegaron_a_correr(sesion, falso):
    falso.sp_falla = {"A"}
    contenido = xlsx(TITULOS, [1, "x", "A", None], [2, "x", "B", None])
    assert sesion.post("/api/carga/ejecutar", files=archivo(contenido)).status_code == 500
    assert falso.sp == ["A"]  # B no llegó a correr

    falso.sp_falla = set()
    falso.sp.clear()
    assert sesion.post("/api/carga/reintentar-sp").status_code == 200
    assert falso.sp == ["A", "B"]


def test_reintentar_no_toca_agencias_de_otras_cargas(sesion, falso):
    # Una carga OK de VIEJA deja sus filas en staging; reaplicarla pisaría lo que REQ haya cargado después
    assert sesion.post("/api/carga/ejecutar", files=archivo(xlsx(TITULOS, [1, "x", "VIEJA", None]))).status_code == 200
    falso.sp_falla = {"NUEVA"}
    r = sesion.post("/api/carga/ejecutar", files=archivo(xlsx(TITULOS, [2, "x", "NUEVA", None]), "nueva.xlsx"))
    assert r.status_code == 500

    falso.sp_falla = set()
    falso.sp_args.clear()
    assert sesion.post("/api/carga/reintentar-sp").status_code == 200
    assert falso.sp_args == [("NUEVA", "nueva.xlsx", USUARIO)]


def test_una_carga_nueva_ok_resuelve_lo_pendiente_de_esa_agencia(sesion, falso):
    falso.sp_falla = {"A"}
    assert sesion.post("/api/carga/ejecutar", files=archivo(xlsx(TITULOS, [1, "x", "A", None]))).status_code == 500
    falso.sp_falla = set()
    assert sesion.post("/api/carga/ejecutar", files=archivo(xlsx(TITULOS, [1, "x", "A", None]))).status_code == 200
    assert sesion.post("/api/carga/reintentar-sp").status_code == 409


def test_reintentar_sin_nada_pendiente(sesion):
    r = sesion.post("/api/carga/reintentar-sp")
    assert r.status_code == 409
    assert "pendiente" in r.json()["detail"]["mensaje"]


def test_una_carga_a_la_vez(sesion, falso):
    contenido = xlsx(TITULOS, [1, "A", "SMART LEGAL", None])
    assert carga._lock.acquire(blocking=False)
    try:
        r = sesion.post("/api/carga/ejecutar", files=archivo(contenido))
    finally:
        carga._lock.release()
    assert r.status_code == 409
    assert falso.cargas == {}


def test_archivo_demasiado_pesado(sesion, monkeypatch):
    monkeypatch.setattr(carga.settings, "MAX_UPLOAD_MB", 0)
    r = sesion.post("/api/carga/previsualizar", files=archivo(xlsx(TITULOS)))
    assert r.status_code == 413


def test_historial_comun(sesion, falso):
    sesion.post("/api/carga/ejecutar", files=archivo(xlsx(TITULOS, [1, "A", "SMART LEGAL", None])))
    r = sesion.get("/api/carga/historial")
    assert [c["Agencia"] for c in r.json()] == ["SMART LEGAL"]
