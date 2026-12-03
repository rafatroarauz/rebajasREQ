export class ApiError extends Error {
  status: number
  motivos: string[]
  constructor(status: number, message: string, motivos: string[] = []) {
    super(message)
    this.status = status
    this.motivos = motivos
  }
}

async function lanzarError(res: Response): Promise<never> {
  const data = await res.json().catch(() => null)
  const detail = data?.detail
  if (detail && typeof detail === "object" && "mensaje" in detail) {
    throw new ApiError(res.status, detail.mensaje, detail.motivos ?? [])
  }
  throw new ApiError(res.status, typeof detail === "string" ? detail : `Error ${res.status}`)
}

/** `body` puede ser JSON (objeto) o FormData (el navegador pone el Content-Type con el boundary). */
async function request<T>(method: "GET" | "POST", url: string, body?: unknown): Promise<T> {
  const esForm = body instanceof FormData
  let res: Response
  try {
    res = await fetch(url, {
      method,
      credentials: "include", // envía la cookie httpOnly
      headers: {
        "X-Requested-With": "XMLHttpRequest",
        ...(body !== undefined && !esForm && { "Content-Type": "application/json" }),
      },
      body: body === undefined ? undefined : esForm ? body : JSON.stringify(body),
    })
  } catch {
    throw new ApiError(0, "Sin conexión con el servidor")
  }
  if (!res.ok) await lanzarError(res)
  return res.json()
}

export type Previsualizacion = {
  archivo: string
  hoja: string
  filas: number
  mapeo: { excel: string; staging: string | null }[]
  errores: string[]
  advertencias: string[]
  agencias: { agencia: string; filas: number }[]
  columnas: string[]
  muestra: (string | number | boolean | null)[][]
  puede_cargar: boolean
}

export type Carga = {
  Id: number
  Usuario: string
  Agencia: string | null
  Archivo: string
  Filas: number | null
  Estado: "EN_PROCESO" | "OK" | "ERROR"
  Error: string | null
  Inicio: string
  Fin: string | null
  DuracionSpMs: number | null
}

export type Sesion = { username: string; admin: boolean }

export type Usuario = { username: string; activo: boolean; creado: string; admin: boolean }

const urlUsuario = (username: string, accion: string) => `/api/usuarios/${encodeURIComponent(username)}/${accion}`

const conArchivo = (archivo: File) => {
  const f = new FormData()
  f.append("archivo", archivo)
  return f
}

export const api = {
  login: (username: string, password: string) => request<Sesion>("POST", "/api/auth/login", { username, password }),
  logout: () => request<{ ok: boolean }>("POST", "/api/auth/logout"),
  me: () => request<Sesion>("GET", "/api/auth/me"),
  previsualizar: (archivo: File) => request<Previsualizacion>("POST", "/api/carga/previsualizar", conArchivo(archivo)),
  ejecutar: (archivo: File) =>
    request<{ id: number; filas: number; duracion_sp_ms: number }>("POST", "/api/carga/ejecutar", conArchivo(archivo)),
  reintentarSp: () =>
    request<{ id: number; duracion_sp_ms: number }>("POST", "/api/carga/reintentar-sp"),
  historial: () => request<Carga[]>("GET", "/api/carga/historial"),
  // Solo el admin
  usuarios: () => request<Usuario[]>("GET", "/api/usuarios"),
  crearUsuario: (username: string, password: string) =>
    request<{ username: string }>("POST", "/api/usuarios", { username, password }),
  cambiarClave: (username: string, password: string) =>
    request<{ ok: boolean }>("POST", urlUsuario(username, "clave"), { password }),
  cambiarActivo: (username: string, activo: boolean) =>
    request<{ ok: boolean }>("POST", urlUsuario(username, "activo"), { activo }),
}
