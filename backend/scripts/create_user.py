"""Crea o actualiza un usuario de la app.

Uso (desde backend/):  python -m scripts.create_user <usuario> [agencia]
"""
import getpass
import sys

from app.db import get_connection
from app.security import hash_password


def main():
    if len(sys.argv) not in (2, 3):
        sys.exit("Uso: python -m scripts.create_user <usuario> [agencia]")
    username = sys.argv[1]
    agencia = sys.argv[2] if len(sys.argv) == 3 else None
    password = getpass.getpass("Contraseña: ")
    if password != getpass.getpass("Repite la contraseña: "):
        sys.exit("Las contraseñas no coinciden")

    with get_connection() as conn:
        conn.cursor().execute(
            "MERGE dbo.AppUsuarios AS t USING (SELECT ? AS Username, ? AS PasswordHash, ? AS Agencia) AS s "
            "ON t.Username = s.Username "
            "WHEN MATCHED THEN UPDATE SET PasswordHash = s.PasswordHash, Agencia = s.Agencia, Activo = 1 "
            "WHEN NOT MATCHED THEN INSERT (Username, PasswordHash, Agencia) VALUES (s.Username, s.PasswordHash, s.Agencia);",
            username, hash_password(password), agencia,
        )
        conn.commit()
    print(f"Usuario '{username}' guardado" + (f" (agencia {agencia})." if agencia else " (sin agencia: no podrá cargar)."))


if __name__ == "__main__":
    main()
