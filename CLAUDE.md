# rebajasREQ — contexto para Claude

Lee primero @documentacion_proyectos.md (ecosistema Asignación + rebajasREQ, flujo y despliegue) y @README.md.

Reglas de trabajo:
- Este repo es solo rebajasREQ (FastAPI + pyodbc + openpyxl; React/TS con Vite). Se procesa `.xlsx`, nunca CSV.
- La agencia de cada fila sale de la columna `AGENCIA` del Excel (no del usuario) y la carga reemplaza solo las agencias del archivo.
- «bajas» = insumo de Asignación; «rebajas» = lo que sube la agencia en rebajasREQ (el front dice «rebajas»).
- No tocar código ni infraestructura de REQ. Pruebas solo sobre objetos `RebajasREQ_Prueba_*`; no correr `backend/sql/pruebas/003_prueba_local.sql` tal cual en la BD de REQ (hace `DROP TABLE`). Todo lo de `sql/pruebas/` es solo para pruebas.
- Tests: `cd backend && .venv/Scripts/python -m pytest tests` (sin BD; `repo` falso en `tests/conftest.py`). Córrelos antes de cada commit de backend.
- `npm start` escucha solo en `127.0.0.1:8001` (detrás del proxy). Para entrar desde otro equipo durante una prueba, usar uvicorn con `--host 0.0.0.0` a mano.
- `backend/.env` vive solo en el servidor; nunca commitearlo ni mostrar credenciales. Los scripts SQL llevan solo placeholders (p. ej. `CAMBIA_ESTA_CLAVE`).
- La app corre con el login `rebajasreq_app` (mínimo privilegio), no con `sa`. Los scripts SQL los ejecuta un admin en SSMS: Claude muestra el SQL y espera el OK, no corre DDL por su cuenta.
- Para retomar el trabajo: sección «Próxima sesión» de `despliegue.md` (estado y siguiente paso exacto).
- Estado de la prueba en el servidor, decisiones y pendientes: sección «Estado de la prueba» de `documentacion_proyectos.md`. Plan ordenado y avance: `despliegue.md` (etapas 1 a 6); preguntas abiertas en `preguntas_req.md`.
- REQ ya tiene su propia carga de rebajas (borra la agencia, inserta y ejecuta `Usp_Aplicar_Rebaja`). No se modifica mientras rebajasREQ esté en pruebas: conviven.
- Claude trabaja solo en el repo local, no en el servidor. Para revisar la BD del servidor, Claude da SQL de solo lectura, el responsable lo corre como `sa` en SSMS y pega el resultado en el chat. Lo que se ejecuta en el servidor (scripts, comandos) lo corre el responsable con lo que Claude deja en el repo. Antes de commitear hallazgos o propuestas en los `.md`, mostrarlos y esperar el OK.
- Git: `origin` es HTTPS (el puerto 22 está bloqueado en el servidor); no usar `--force` ni `git add` de `.env`/`*.xlsx`.
- Servidor: Windows Server, un solo worker de uvicorn, puerto 8001, carpeta `C:\apps\rebajasREQ`.
- Email de commit: noreply de GitHub (si no, GitHub rechaza el push).
- Mantén actualizados `documentacion_proyectos.md` y `README.md` en la misma tarea cuando cambie arquitectura, flujo, formatos o terminología.


<!-- cloude-code-toolbox:mcp-skills-awareness-begin -->

### MCP & Skills awareness (Claude Code ToolBox)

_Last synced: 2026-10-19T20:47:40.819Z._

- **Full report:** `.claude/cloude-code-toolbox-mcp-skills-awareness.md` in this workspace (auto-overwritten on each scan). Use it as ground truth for configured servers and skill folders.
- **MCP:** For **live tools** in Claude Code, enable the matching server via `/mcp`. Servers are configured in `~/.claude.json` (user) and `.mcp.json` (project).
- **When the user’s task matches a server** (e.g. Confluence work and a **Confluence** / **Atlassian** MCP is listed), **prefer that server id** and plan on tool use—not only file search.
- **Skills:** Folders below contain `SKILL.md`; attach or cite paths in chat when relevant.

#### Workspace MCP

- `c:\briefREQ\briefingREQ-main\.mcp.json` _(workspace: briefingREQ-main)_ — _file missing_

_No active workspace servers in mcp.json._

#### User MCP

- `C:\Users\OPCWEB\.claude.json` — _no servers defined_

_No active user-scoped servers in mcp.json._

#### Project skills

_None found (or no workspace open)._

#### User skills

_None found._

<!-- cloude-code-toolbox:mcp-skills-awareness-end -->
