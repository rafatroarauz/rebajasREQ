from app.security import verify_password

from .conftest import ADMIN, CLAVE, CLAVE_ADMIN, USUARIO

CLAVE_NUEVA = "otra-clave-larga"


def login(cliente, usuario, clave):
    return cliente.post("/api/auth/login", json={"username": usuario, "password": clave})


# ---- Quién puede ----

def test_sin_sesion_no_hay_acceso(cliente):
    assert cliente.get("/api/usuarios").status_code == 401


def test_un_usuario_normal_no_gestiona_usuarios(sesion):
    assert sesion.get("/api/usuarios").status_code == 403
    assert sesion.post("/api/usuarios", json={"username": "nuevo", "password": CLAVE_NUEVA}).status_code == 403
    assert sesion.post(f"/api/usuarios/{USUARIO}/activo", json={"activo": False}).status_code == 403


def test_me_indica_si_es_admin(sesion_admin):
    assert sesion_admin.get("/api/auth/me").json() == {"username": ADMIN, "admin": True}


def test_admin_sin_importar_mayusculas_y_con_el_nombre_de_la_bd(cliente):
    r = login(cliente, "ADMIN", CLAVE_ADMIN)
    assert r.json() == {"username": ADMIN, "admin": True}
    assert cliente.get("/api/usuarios").status_code == 200


def test_los_post_exigen_x_requested_with(sesion_admin):
    r = sesion_admin.post("/api/usuarios", json={"username": "nuevo", "password": CLAVE_NUEVA},
                          headers={"X-Requested-With": ""})
    assert r.status_code == 403


# ---- Listar y crear ----

def test_listar(sesion_admin):
    r = sesion_admin.get("/api/usuarios")
    assert r.status_code == 200
    assert [(u["username"], u["activo"], u["admin"]) for u in r.json()] == [(ADMIN, True, True), (USUARIO, True, False)]


def test_crear_y_entrar_con_el_usuario_nuevo(sesion_admin, falso):
    r = sesion_admin.post("/api/usuarios", json={"username": " lucia.p ", "password": CLAVE_NUEVA})
    assert r.status_code == 201 and r.json() == {"username": "lucia.p"}
    assert verify_password(CLAVE_NUEVA, falso.usuarios["lucia.p"]["hash"])  # se guarda el hash, no la clave
    sesion_admin.post("/api/auth/logout")
    assert login(sesion_admin, "lucia.p", CLAVE_NUEVA).status_code == 200


def test_crear_repetido_sin_importar_mayusculas(sesion_admin):
    r = sesion_admin.post("/api/usuarios", json={"username": "ANA", "password": CLAVE_NUEVA})
    assert r.status_code == 409


def test_crear_valida_nombre_y_clave(sesion_admin, falso):
    for nombre in ("ab", "con espacio", "tildé", "x" * 51):
        assert sesion_admin.post("/api/usuarios", json={"username": nombre, "password": CLAVE_NUEVA}).status_code == 422
    assert sesion_admin.post("/api/usuarios", json={"username": "nuevo", "password": "corta"}).status_code == 422
    assert sesion_admin.post("/api/usuarios", json={"username": "nuevo", "password": "x" * 73}).status_code == 422
    assert "nuevo" not in falso.usuarios


# ---- Cambiar clave ----

def test_cambiar_clave(sesion_admin, cliente):
    assert sesion_admin.post(f"/api/usuarios/{USUARIO}/clave", json={"password": CLAVE_NUEVA}).status_code == 200
    sesion_admin.post("/api/auth/logout")
    assert login(cliente, USUARIO, CLAVE).status_code == 401
    assert login(cliente, USUARIO, CLAVE_NUEVA).status_code == 200


def test_cambiar_clave_valida_y_exige_que_exista(sesion_admin):
    assert sesion_admin.post(f"/api/usuarios/{USUARIO}/clave", json={"password": "corta"}).status_code == 422
    assert sesion_admin.post("/api/usuarios/nadie/clave", json={"password": CLAVE_NUEVA}).status_code == 404


# ---- Activar y desactivar ----

def test_desactivar_corta_la_sesion_al_instante_y_reactivar_la_devuelve(cliente, falso):
    from fastapi.testclient import TestClient

    from app.main import app
    ana = TestClient(app, headers={"X-Requested-With": "XMLHttpRequest"})
    assert login(ana, USUARIO, CLAVE).status_code == 200
    assert ana.get("/api/carga/historial").status_code == 200

    assert login(cliente, ADMIN, CLAVE_ADMIN).status_code == 200
    assert cliente.post(f"/api/usuarios/{USUARIO}/activo", json={"activo": False}).status_code == 200
    assert ana.get("/api/carga/historial").status_code == 401  # la cookie sigue, pero el usuario ya no está activo
    assert login(ana, USUARIO, CLAVE).status_code == 401

    assert cliente.post(f"/api/usuarios/{USUARIO}/activo", json={"activo": True}).status_code == 200
    assert login(ana, USUARIO, CLAVE).status_code == 200


def test_no_se_puede_desactivar_al_admin(sesion_admin, falso):
    r = sesion_admin.post("/api/usuarios/Admin/activo", json={"activo": False})
    assert r.status_code == 400
    assert falso.usuarios[ADMIN]["activo"]


def test_activar_un_usuario_que_no_existe(sesion_admin):
    assert sesion_admin.post("/api/usuarios/nadie/activo", json={"activo": True}).status_code == 404
