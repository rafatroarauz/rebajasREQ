# briefingREQ — contexto para Claude

Lee primero @documentacion_proyectos.md (ecosistema Asignación + Briefing, flujo y despliegue) y @README.md.

Reglas de trabajo:
- Este repo es solo Briefing (FastAPI + pyodbc + openpyxl; React/TS con Vite). Se procesa `.xlsx`, nunca CSV.
- «bajas» = insumo de Asignación; «rebajas» = lo que sube la agencia en Briefing (el front dice «rebajas»).
- No tocar código ni infraestructura de REQ. Pruebas solo sobre objetos `Briefing_Prueba_*`; no correr `backend/sql/003_prueba_local.sql` tal cual en la BD de REQ (hace `DROP TABLE`).
- `backend/.env` vive solo en el servidor; nunca commitearlo ni mostrar credenciales.
- Servidor: Windows Server, un solo worker de uvicorn, puerto 8001, carpeta `C:\apps\briefingREQ`.
- Email de commit: noreply de GitHub (si no, GitHub rechaza el push).
- Mantén actualizados `documentacion_proyectos.md` y `README.md` en la misma tarea cuando cambie arquitectura, flujo, formatos o terminología.
