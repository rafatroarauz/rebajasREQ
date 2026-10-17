# Ecosistema Asignación + Briefing

Documento de contexto de los dos proyectos que conectan **Cobranza** con la app de **Retiro de Equipos**.
Se mantiene actualizado junto con los README de cada proyecto.

| Proyecto | Carpeta | Documentación |
|---|---|---|
| Asignación | `Front_Asig_REQ/` | `Front_Asig_REQ/README.md` |
| Briefing | `briefingREQ/` | `briefingREQ/README.md` |

Ambos usan el mismo stack (FastAPI + pyodbc + SQL Server, React + Vite + Tailwind + shadcn) y el mismo patrón de login.
**Todo el intercambio de archivos es en Excel (`.xlsx`)**; no hay CSV en ningún punto.

## Contexto y problema

Por seguridad, la base de datos del servidor de **Cobranza** está aislada y **no puede comunicarse directamente** con el
servidor que aloja la aplicación de **Retiro de Equipos**. Esta última es una aplicación externa, ajena a estos dos
proyectos; solo se le toca su base de datos desde Briefing.

Al no haber canal directo, la información viaja de forma manual: un usuario de Cobranza extrae un Excel, lo comparte con
las agencias, y las agencias devuelven un Excel con las actualizaciones. Asignación cubre el viaje de ida y Briefing el de
vuelta.

> **Terminología**: en Asignación, **«Bajas»** es un insumo propio (viene de una BD externa y alimenta la asignación
> mensual). En Briefing se habla de **«rebajas»**: las actualizaciones que las agencias envían. No son lo mismo.

## Aplicación Asignación

**Objetivo**: resolver la desconexión inicial. Permite a un agente de cobranza generar y extraer las asignaciones en un
Excel para compartirlas manualmente con las agencias.

- La **asignación** es la base mensual de equipos a retirar; se genera con el SP `SP_ASIGNACION` en SQL Server.
- Depende de 3 insumos: **Bajas**, **Cambio de tecnología** y **Mora**.
- Periodos con formato `YYYYMM`: periodo de la asignación = mes en curso; periodo de los insumos = mes anterior.

Flujo:
1. Extraer los insumos del periodo (a la vez) y validar que sean del mes correcto.
2. Generar la asignación (automática si Bajas y Mora están OK).
3. Equipos sin agencia: el usuario les asigna una agencia a mano.
4. Exportar a Excel (`Asignacion_YYYYMM.xlsx`); al exportar se completa el periodo. Ese archivo es el que se comparte con
   las agencias.

## Aplicación Briefing

**Objetivo**: aplicar rebajas y actualizaciones (p. ej. un cliente ya pagó y hay que cancelar el retiro de su equipo).
A las agencias se les envía un Excel con estas actualizaciones; ellas lo suben en formato **`.xlsx`** a Briefing, y la
app actualiza directamente la base de datos de **Retiro de Equipos**.

- La agencia sale de la **columna `AGENCIA` del propio Excel** (obligatoria en todas las filas; un archivo puede traer
  varias). Los usuarios ya no están ligados a una agencia: cualquiera puede cargar cualquier agencia y el historial es
  común (decisión del 2026-10-16; `dbo.AppUsuarios.Agencia` quedó sin uso).
- Al elegir el archivo se analiza (sin escribir nada): las columnas se emparejan por nombre (sin importar mayúsculas,
  acentos ni espacios) y se muestran errores, advertencias y las agencias del archivo.
- Al confirmar, en una transacción se borran **solo las filas de las agencias del Excel** en la tabla de staging
  (`STAGING_TABLA`) y se insertan las nuevas tal cual vienen; después se ejecuta el SP (`SP_RETIRO`, con la agencia como
  parámetro) una vez por agencia, que actualiza la BD de Retiro de Equipos.
- Cada carga queda en `dbo.AppCargas`. Si el SP falla, los datos quedan en staging y se puede **reintentar** (el SP se
  vuelve a ejecutar por cada agencia presente en staging).
- Una carga a la vez en todo el sistema (`409`) y un solo worker de uvicorn.
- Tipos y reglas de negocio viven en el SP, no en la app.

## Flujo de operación

```
Cobranza (BD aislada)
   │ 1. Asignación extrae insumos y genera la asignación
   ▼
Asignación ──► Excel (.xlsx) ──► [entrega manual] ──► Agencias
                                                         │ 2. Cobranza envía a cada agencia el Excel
                                                         │    con las rebajas/actualizaciones
                                                         ▼
                                      Agencia sube el .xlsx en Briefing (la agencia va en el Excel)
                                                         │ 3. Vista previa → confirmar
                                                         ▼
                                      Staging (reemplaza solo las agencias del Excel)
                                                         │ 4. EXEC SP_RETIRO @Agencia (por agencia)
                                                         ▼
                                      BD de Retiro de Equipos actualizada
```

1. Cobranza (vía **Asignación**) extrae los insumos, genera la asignación y la exporta a Excel.
2. El Excel se comparte manualmente con las agencias (único puente entre servidores).
3. Cuando hay rebajas o actualizaciones, se envía a cada agencia su Excel.
4. La agencia inicia sesión en **Briefing** y sube el `.xlsx`; revisa los avisos y confirma.
5. Briefing reemplaza en staging las filas de las agencias del Excel y ejecuta el SP por cada una.
6. El SP actualiza la base de **Retiro de Equipos**; el resultado queda en la bitácora y, si falla, se reintenta.

## Repositorio y despliegue de Briefing

- Repo propio de `briefingREQ/` (solo Briefing): https://github.com/rafatroarauz/briefingREQ.git, rama `main`. El git de
  `Documents\Claro` es aparte y no se sube. En este repo el email de commit es el noreply de GitHub (GitHub bloquea
  pushes que expongan el correo real).
- Destino: servidor **Windows Server** que aloja REQ, en carpeta propia (`C:\apps\briefingREQ`). No se toca código ni
  infraestructura de REQ. El `.env` vive solo en el servidor (nunca en git).
- Pruebas contra la BD de REQ con login de REQ pero sobre objetos ficticios con nombres propios (`Briefing_Prueba_*`).
  No ejecutar `003_prueba_local.sql` tal cual en esa BD (hace `DROP TABLE`). Los scripts 001/002/004 crean
  `AppUsuarios`/`AppCargas` en la BD: confirmar antes de correrlos.
