import pytest

from app import excel

from .conftest import COLUMNAS_STAGING, xlsx


def analizar(*encabezados):
    return excel.analizar(list(encabezados), COLUMNAS_STAGING, "AGENCIA")


def test_empareja_sin_importar_mayusculas_acentos_ni_espacios():
    a = analizar(" contrato ", "Tipo", "agencia", "Observación")
    assert a["errores"] == []
    assert [c for _, c in a["usadas"]] == ["CONTRATO", "TIPO", "AGENCIA", "Observacion"]


def test_no_exige_identity_ni_columnas_con_default_ni_opcionales():
    a = analizar("CONTRATO", "TIPO", "AGENCIA")
    assert a["errores"] == []
    assert a["advertencias"] == []


def test_titulos_duplicados_son_error():
    a = analizar("CONTRATO", "contrato ", "TIPO", "AGENCIA")
    assert any("mismo título" in e for e in a["errores"])


def test_falta_columna_obligatoria():
    a = analizar("CONTRATO", "AGENCIA")
    assert any("Faltan estas columnas" in e and "TIPO" in e for e in a["errores"])


def test_falta_agencia_tiene_su_propio_error():
    a = analizar("CONTRATO", "TIPO")
    assert any("Falta la columna «AGENCIA»" in e for e in a["errores"])
    assert not any("Faltan estas columnas" in e for e in a["errores"])  # no se repite en la lista general


def test_columnas_desconocidas_son_advertencia():
    a = analizar("CONTRATO", "TIPO", "AGENCIA", "Abono")
    assert a["errores"] == []
    assert any("Abono" in w for w in a["advertencias"])


def test_ninguna_columna_reconocida():
    a = analizar("foo", "bar")
    assert any("No reconocemos" in e for e in a["errores"])


def test_leer_limpia_valores_y_omite_filas_vacias():
    hoja, encabezados, filas = excel.leer(xlsx(["CONTRATO", "TIPO"], [123.0, "  A  "], [None, None], ["", "B"]))
    assert encabezados == ["CONTRATO", "TIPO"]
    assert filas == [[123, "A"], [None, "B"]]


def test_leer_rechaza_lo_que_no_es_xlsx():
    with pytest.raises(excel.ExcelError, match="no es un Excel"):
        excel.leer(b"CONTRATO,TIPO\n1,A\n")


def test_leer_exige_titulos_en_la_primera_fila():
    with pytest.raises(excel.ExcelError, match="primera fila"):
        excel.leer(xlsx([None, None], [1, "A"]))


def test_leer_respeta_max_filas(monkeypatch):
    monkeypatch.setattr(excel.settings, "MAX_FILAS", 2)
    with pytest.raises(excel.ExcelError, match="demasiadas filas"):
        excel.leer(xlsx(["CONTRATO"], [1], [2], [3]))


def test_agencias_agrupa_sin_mayusculas_y_cuenta_vacias():
    filas = [["SMART LEGAL"], ["smart legal "], ["Otra"], [None]]
    agencias, vacias = excel.agencias(filas, 0)
    assert agencias == {"SMART LEGAL": 2, "Otra": 1}
    assert vacias == 1
