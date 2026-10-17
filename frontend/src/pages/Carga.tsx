import * as React from "react"
import {
  AlertTriangleIcon,
  CheckCircle2Icon,
  FileSpreadsheetIcon,
  Loader2Icon,
  LogOutIcon,
  RotateCcwIcon,
  UploadIcon,
} from "lucide-react"
import { toast } from "sonner"

import { useAuth } from "@/auth/AuthContext"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from "@/components/ui/alert-dialog"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table"
import { api, ApiError, type Carga, type Previsualizacion } from "@/lib/api"

const fecha = (iso: string) => new Date(iso).toLocaleString("es", { dateStyle: "short", timeStyle: "short" })
const segundos = (ms: number | null) => (ms == null ? "—" : `${(ms / 1000).toFixed(1)} s`)

function mensajeError(e: unknown) {
  if (!(e instanceof ApiError)) return "Ocurrió un error inesperado"
  // el detalle técnico (SQL) no se muestra: solo los motivos de validación del archivo
  return e.status === 422 ? [e.message, ...e.motivos].join(": ") : e.message
}

export function Carga() {
  const { user, logout } = useAuth()
  const [archivo, setArchivo] = React.useState<File | null>(null)
  const [vista, setVista] = React.useState<Previsualizacion | null>(null)
  const [error, setError] = React.useState<string | null>(null)
  const [analizando, setAnalizando] = React.useState(false)
  const [confirmar, setConfirmar] = React.useState(false)
  const [cargando, setCargando] = React.useState(false)
  const [historial, setHistorial] = React.useState<Carga[]>([])
  const [arrastrando, setArrastrando] = React.useState(false)
  const input = React.useRef<HTMLInputElement>(null)

  const refrescar = React.useCallback(() => api.historial().then(setHistorial).catch(() => {}), [])
  React.useEffect(() => {
    refrescar()
  }, [refrescar])

  async function elegir(f: File | undefined) {
    if (!f) return
    setArchivo(f)
    setVista(null)
    setError(null)
    if (!f.name.toLowerCase().endsWith(".xlsx")) {
      setError("Sube un archivo de Excel (.xlsx)")
      return
    }
    setAnalizando(true)
    try {
      setVista(await api.previsualizar(f))
    } catch (e) {
      setError(mensajeError(e))
    } finally {
      setAnalizando(false)
    }
  }

  // AlertDialogAction (Base UI) no cierra el diálogo por sí solo
  async function ejecutar(accion: () => Promise<{ duracion_sp_ms: number }>, ok: string) {
    setConfirmar(false)
    setCargando(true)
    setError(null)
    try {
      const r = await accion()
      toast.success(`${ok} (${segundos(r.duracion_sp_ms)})`)
      setArchivo(null)
      setVista(null)
    } catch (e) {
      setError(mensajeError(e))
    } finally {
      setCargando(false)
      refrescar()
    }
  }

  const ultimaOk = historial.find((c) => c.Estado === "OK" && c.Filas != null)
  const ultima = historial[0]
  const spFallo = ultima?.Estado === "ERROR" && ultima.Error?.startsWith("SP:")

  return (
    <div className="min-h-svh bg-muted/40">
      <header className="flex items-center justify-between border-b bg-background px-6 py-3">
        <span className="font-semibold">briefingREQ</span>
        <div className="flex items-center gap-3 text-sm text-muted-foreground">
          {user}
          <Button variant="outline" size="sm" onClick={logout}>
            <LogOutIcon /> Salir
          </Button>
        </div>
      </header>

      <main className="mx-auto flex max-w-4xl flex-col gap-6 p-6">
        <Card>
          <CardHeader>
            <CardTitle>Actualizar rebajas</CardTitle>
            <CardDescription>
              Sube el Excel con las rebajas actualizadas. La agencia de cada fila sale de la columna AGENCIA y
              reemplaza lo que se había subido antes de esas agencias.
            </CardDescription>
          </CardHeader>
          <CardContent className="flex flex-col gap-4">
            <p className="text-sm text-muted-foreground">
              {ultimaOk
                ? `Última actualización: ${fecha(ultimaOk.Inicio)} · ${ultimaOk.Filas?.toLocaleString("es")} filas · ${ultimaOk.Agencia ?? "—"} · ${ultimaOk.Usuario}`
                : "Aún no hay actualizaciones."}
            </p>
            <div
              role="button"
              tabIndex={0}
              onClick={() => input.current?.click()}
              onKeyDown={(e) => (e.key === "Enter" || e.key === " ") && input.current?.click()}
              onDragOver={(e) => {
                e.preventDefault()
                setArrastrando(true)
              }}
              onDragLeave={() => setArrastrando(false)}
              onDrop={(e) => {
                e.preventDefault()
                setArrastrando(false)
                elegir(e.dataTransfer.files[0])
              }}
              className={`flex cursor-pointer flex-col items-center gap-2 rounded-lg border-2 border-dashed p-8 text-center transition-colors hover:bg-muted ${
                arrastrando ? "border-primary bg-muted" : ""
              }`}
            >
              {archivo ? <FileSpreadsheetIcon className="size-8" /> : <UploadIcon className="size-8" />}
              <span className="text-sm">
                {archivo ? archivo.name : "Arrastra tu Excel aquí o haz clic para elegirlo"}
              </span>
              <input
                ref={input}
                type="file"
                accept=".xlsx"
                hidden
                onChange={(e) => {
                  elegir(e.target.files?.[0])
                  e.target.value = ""
                }}
              />
            </div>

            {analizando && (
              <p className="flex items-center gap-2 text-sm text-muted-foreground">
                <Loader2Icon className="size-4 animate-spin" /> Revisando tu archivo…
              </p>
            )}

            {error && (
              <Alert variant="destructive">
                <AlertTriangleIcon />
                <AlertDescription>{error}</AlertDescription>
              </Alert>
            )}

            {spFallo && (
              <Alert>
                <AlertTriangleIcon />
                <AlertTitle>La última actualización no se completó</AlertTitle>
                <AlertDescription>
                  Tus datos se guardaron, pero falta completar la actualización.{" "}
                  <Button
                    size="xs"
                    variant="outline"
                    disabled={cargando}
                    onClick={() => ejecutar(api.reintentarSp, "Proceso ejecutado")}
                  >
                    <RotateCcwIcon /> Reintentar
                  </Button>
                </AlertDescription>
              </Alert>
            )}
          </CardContent>
        </Card>

        {vista && (
          <Card>
            <CardContent className="flex flex-col gap-4">
              {vista.errores.map((t) => (
                <Alert key={t} variant="destructive">
                  <AlertTriangleIcon />
                  <AlertDescription>{t}</AlertDescription>
                </Alert>
              ))}
              {vista.advertencias.map((t) => (
                <Alert key={t}>
                  <AlertTriangleIcon />
                  <AlertDescription>{t}</AlertDescription>
                </Alert>
              ))}
              {vista.agencias.length > 0 && (
                <p className="text-sm text-muted-foreground">
                  Agencias en el archivo:{" "}
                  {vista.agencias.map((a) => `${a.agencia} (${a.filas.toLocaleString("es")} filas)`).join(", ")}
                </p>
              )}

              <div className="flex justify-end">
                <Button disabled={!vista.puede_cargar || cargando} onClick={() => setConfirmar(true)}>
                  {cargando ? <Loader2Icon className="animate-spin" /> : <CheckCircle2Icon />}
                  {cargando ? "Actualizando…" : "Actualizar rebajas"}
                </Button>
              </div>
            </CardContent>
          </Card>
        )}

        <Card>
          <CardHeader>
            <CardTitle>Historial</CardTitle>
          </CardHeader>
          <CardContent>
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Fecha</TableHead>
                  <TableHead>Usuario</TableHead>
                  <TableHead>Agencia</TableHead>
                  <TableHead>Archivo</TableHead>
                  <TableHead className="text-right">Filas</TableHead>
                  <TableHead className="text-right">Duración</TableHead>
                  <TableHead>Resultado</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {historial.length === 0 && (
                  <TableRow>
                    <TableCell colSpan={7} className="text-center text-muted-foreground">
                      Sin cargas todavía
                    </TableCell>
                  </TableRow>
                )}
                {historial.map((c) => (
                  <TableRow key={c.Id}>
                    <TableCell>{fecha(c.Inicio)}</TableCell>
                    <TableCell>{c.Usuario}</TableCell>
                    <TableCell>{c.Agencia ?? "—"}</TableCell>
                    <TableCell className="max-w-48 truncate" title={c.Archivo}>
                      {c.Archivo}
                    </TableCell>
                    <TableCell className="text-right">{c.Filas?.toLocaleString("es") ?? "—"}</TableCell>
                    <TableCell className="text-right">{segundos(c.DuracionSpMs)}</TableCell>
                    <TableCell>
                      <Badge variant={c.Estado === "ERROR" ? "destructive" : c.Estado === "OK" ? "secondary" : "outline"}>
                        {c.Estado === "EN_PROCESO" ? "En proceso" : c.Estado === "OK" ? "Listo" : "Con error"}
                      </Badge>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </CardContent>
        </Card>
      </main>

      <AlertDialog open={confirmar} onOpenChange={setConfirmar}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>¿Actualizar las rebajas?</AlertDialogTitle>
            <AlertDialogDescription>
              Se reemplazarán las rebajas anteriores de {vista?.agencias.map((a) => a.agencia).join(", ")} por{" "}
              {vista?.filas.toLocaleString("es")} filas de «{archivo?.name}».
            </AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel>Cancelar</AlertDialogCancel>
            <AlertDialogAction
              onClick={() => archivo && ejecutar(() => api.ejecutar(archivo), "Rebajas actualizadas")}
            >
              Actualizar rebajas
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </div>
  )
}
