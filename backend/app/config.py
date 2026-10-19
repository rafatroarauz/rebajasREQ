import os
import re
from pathlib import Path
from typing import Literal

from pydantic import field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BASE_DIR = Path(__file__).resolve().parent.parent

# Nombre SQL de 1 a 4 partes: tabla, dbo.tabla, [srv].[db].[dbo].[tabla]
_OBJETO_SQL = r"(\[[^\]\[]+\]|\w+)(\.(\[[^\]\[]+\]|\w+)){0,3}"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=BASE_DIR / os.getenv("ENV_FILE", ".env"), env_file_encoding="utf-8")

    # SQL Server
    DB_SERVER: str
    DB_PORT: int | None = None  # vacío si se usa instancia con nombre (servidor\instancia)
    DB_NAME: str
    DB_USER: str
    DB_PASSWORD: str
    DB_DRIVER: str = "ODBC Driver 18 for SQL Server"
    DB_ENCRYPT: str = "yes"
    DB_TRUST_SERVER_CERTIFICATE: str = "yes"
    # Cadena ODBC completa; si viene, reemplaza a las variables DB_* de arriba
    DB_CONNECTION_STRING: str = ""

    # Carga del resultado de retiro
    STAGING_TABLA: str  # se vacía y se llena en cada carga
    SP_RETIRO: str  # se ejecuta después de cargar la tabla
    # Columna de la staging con la agencia de cada fila: viene del Excel (obligatoria; un archivo puede traer varias)
    STAGING_COLUMNA_AGENCIA: str = "Agencia"
    # Parámetro del SP con la agencia a procesar; vacío = el SP no recibe parámetro
    SP_RETIRO_PARAM_AGENCIA: str = "@Agencia"
    # Parámetros del SP con el nombre del archivo y el usuario que carga; vacío = el SP no los recibe
    SP_RETIRO_PARAM_ARCHIVO: str = ""
    SP_RETIRO_PARAM_USUARIO: str = ""
    SP_TIMEOUT_SECONDS: int = 0  # 0 = sin límite
    MAX_UPLOAD_MB: int = 25
    MAX_FILAS: int = 200_000

    # Seguridad
    JWT_SECRET: str
    JWT_EXPIRE_MINUTES: int = 480
    COOKIE_SECURE: bool = False
    # Login: tras LOGIN_MAX_INTENTOS fallos (por usuario + IP) se bloquea durante LOGIN_BLOQUEO_MIN minutos
    LOGIN_MAX_INTENTOS: int = 5
    LOGIN_BLOQUEO_MIN: int = 15

    # App
    APP_ENV: Literal["development", "production"] = "development"
    FRONTEND_ORIGIN: str = "http://localhost:5174"

    @field_validator("STAGING_TABLA", "SP_RETIRO")
    @classmethod
    def validar_objeto(cls, v: str, info) -> str:
        if not re.fullmatch(_OBJETO_SQL, v):
            raise ValueError(f"{info.field_name} no es un nombre SQL válido")
        return v

    @field_validator("STAGING_COLUMNA_AGENCIA")
    @classmethod
    def validar_columna(cls, v: str, info) -> str:
        if not re.fullmatch(r"\[[^\]\[]+\]|\w+", v):
            raise ValueError(f"{info.field_name} no es un nombre de columna válido")
        return v.strip("[]")

    @field_validator("SP_RETIRO_PARAM_AGENCIA", "SP_RETIRO_PARAM_ARCHIVO", "SP_RETIRO_PARAM_USUARIO")
    @classmethod
    def validar_param(cls, v: str, info) -> str:
        if not re.fullmatch(r"(@\w+)?", v):
            raise ValueError(f"{info.field_name} debe estar vacío o ser un parámetro como @Agencia")
        return v

    @field_validator("DB_PORT", mode="before")
    @classmethod
    def puerto_vacio(cls, v):
        return None if v == "" else v

    @model_validator(mode="after")
    def validar_produccion(self):
        """Un .env de pruebas copiado por error a producción debe fallar al arrancar, no en silencio."""
        if self.APP_ENV == "production":
            problemas = []
            if not self.COOKIE_SECURE:
                problemas.append("COOKIE_SECURE debe ser true (HTTPS)")
            if len(self.JWT_SECRET) < 32 or self.JWT_SECRET.startswith("cambia-esto"):
                problemas.append("JWT_SECRET debe ser un secreto aleatorio de al menos 32 caracteres")
            if problemas:
                raise ValueError("APP_ENV=production no es seguro: " + "; ".join(problemas))
        return self


settings = Settings()
