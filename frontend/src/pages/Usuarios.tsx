import * as React from "react"
import { KeyRoundIcon, Loader2Icon, UserCheckIcon, UserPlusIcon, UserXIcon } from "lucide-react"
import { toast } from "sonner"

import { Alert, AlertDescription } from "@/components/ui/alert"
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
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table"
import { api, ApiError, type Usuario } from "@/lib/api"

const CLAVE_MIN = 10 // igual que el backend (routers/usuarios.py)
const fecha = (iso: string) => new Date(iso).toLocaleDateString("es", { dateStyle: "short" })
const mensaje = (e: unknown) => (e instanceof ApiError ? e.message : "Ocurrió un error inesperado")

export function Usuarios() {
  const [usuarios, setUsuarios] = React.useState<Usuario[]>([])
  const [cargandoLista, setCargandoLista] = React.useState(true)
  const [errorLista, setErrorLista] = React.useState<string | null>(null)

  // Alta
  const [nombre, setNombre] = React.useState("")
  const [clave, setClave] = React.useState("")
  const [creando, setCreando] = React.useState(false)
  const [errorAlta, setErrorAlta] = React.useState<string | null>(null)

  // Diálogos: cambiar clave y desactivar (AlertDialogAction de Base UI no cierra el diálogo por sí solo)
  const [paraClave, setParaClave] = React.useState<Usuario | null>(null)
  const [claveNueva, setClaveNueva] = React.useState("")
  const [errorClave, setErrorClave] = React.useState<string | null>(null)
  const [paraDesactivar, setParaDesactivar] = React.useState<Usuario | null>(null)
  const [ocupado, setOcupado] = React.useState(false)

  const refrescar = React.useCallback(async () => {
    try {
      setUsuarios(await api.usuarios())
      setErrorLista(null)
    } catch (e) {
      setErrorLista(mensaje(e))
    } finally {
      setCargandoLista(false)
    }
  }, [])
  React.useEffect(() => {
    refrescar()
  }, [refrescar])

  async function crear(e: React.FormEvent) {
    e.preventDefault()
    setErrorAlta(null)
    setCreando(true)
    try {
      const r = await api.crearUsuario(nombre, clave)
      toast.success(`Usuario «${r.username}» creado`)
      setNombre("")
      setClave("")
      refrescar()
    } catch (err) {
      setErrorAlta(mensaje(err))
    } finally {
      setCreando(false)
    }
  }

  async function guardarClave() {
    if (!paraClave) return
    setErrorClave(null)
    setOcupado(true)
    try {
      await api.cambiarClave(paraClave.username, claveNueva)
      toast.success(`Contraseña de «${paraClave.username}» cambiada`)
      setParaClave(null)
    } catch (err) {
      setErrorClave(mensaje(err))
    } finally {
      setOcupado(false)
    }
  }

  async function cambiarActivo(u: Usuario, activo: boolean) {
    setOcupado(true)
    try {
      await api.cambiarActivo(u.username, activo)
      toast.success(`«${u.username}» ${activo ? "reactivado" : "desactivado"}`)
      setParaDesactivar(null)
      refrescar()
    } catch (err) {
      toast.error(mensaje(err))
    } finally {
      setOcupado(false)
    }
  }

  return (
    <>
      <main className="mx-auto flex max-w-4xl flex-col gap-6 p-6">
        <Card>
          <CardHeader>
            <CardTitle>Nuevo usuario</CardTitle>
            <CardDescription>
              Entrégale la contraseña inicial por un canal seguro. Todos los usuarios ven el mismo historial y pueden
              cargar cualquier agencia.
            </CardDescription>
          </CardHeader>
          <CardContent>
            <form onSubmit={crear} className="flex flex-col gap-4 sm:flex-row sm:items-end">
              <div className="grid flex-1 gap-2">
                <Label htmlFor="nuevo-usuario">Usuario</Label>
                <Input
                  id="nuevo-usuario"
                  value={nombre}
                  onChange={(e) => setNombre(e.target.value)}
                  autoComplete="off"
                  required
                  minLength={3}
                  maxLength={50}
                  pattern="[A-Za-z0-9._\-]+"
                  title="Letras sin tilde, números, punto o guiones"
                />
              </div>
              <div className="grid flex-1 gap-2">
                <Label htmlFor="nueva-clave">Contraseña inicial</Label>
                <Input
                  id="nueva-clave"
                  type="password"
                  value={clave}
                  onChange={(e) => setClave(e.target.value)}
                  autoComplete="new-password"
                  required
                  minLength={CLAVE_MIN}
                  placeholder={`Al menos ${CLAVE_MIN} caracteres`}
                />
              </div>
              <Button type="submit" disabled={creando}>
                {creando ? <Loader2Icon className="animate-spin" /> : <UserPlusIcon />} Crear
              </Button>
            </form>
            {errorAlta && (
              <Alert variant="destructive" className="mt-4">
                <AlertDescription>{errorAlta}</AlertDescription>
              </Alert>
            )}
          </CardContent>
        </Card>

        <Card>
          <CardHeader>
            <CardTitle>Usuarios</CardTitle>
            <CardDescription>
              Desactivar a un usuario cierra su sesión al instante. No se borran: su nombre sigue en el historial.
            </CardDescription>
          </CardHeader>
          <CardContent>
            {errorLista && (
              <Alert variant="destructive" className="mb-4">
                <AlertDescription>{errorLista}</AlertDescription>
              </Alert>
            )}
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Usuario</TableHead>
                  <TableHead>Estado</TableHead>
                  <TableHead>Creado</TableHead>
                  <TableHead className="text-right">Acciones</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {cargandoLista && (
                  <TableRow>
                    <TableCell colSpan={4} className="text-center text-muted-foreground">
                      <Loader2Icon className="inline size-4 animate-spin" />
                    </TableCell>
                  </TableRow>
                )}
                {usuarios.map((u) => (
                  <TableRow key={u.username}>
                    <TableCell className="font-medium">
                      {u.username}
                      {u.admin && (
                        <Badge variant="outline" className="ml-2">
                          admin
                        </Badge>
                      )}
                    </TableCell>
                    <TableCell>
                      <Badge variant={u.activo ? "secondary" : "destructive"}>
                        {u.activo ? "Activo" : "Desactivado"}
                      </Badge>
                    </TableCell>
                    <TableCell>{fecha(u.creado)}</TableCell>
                    <TableCell className="text-right">
                      <div className="flex justify-end gap-2">
                        <Button
                          size="sm"
                          variant="outline"
                          onClick={() => {
                            setParaClave(u)
                            setClaveNueva("")
                            setErrorClave(null)
                          }}
                        >
                          <KeyRoundIcon /> Contraseña
                        </Button>
                        {!u.admin &&
                          (u.activo ? (
                            <Button size="sm" variant="outline" onClick={() => setParaDesactivar(u)}>
                              <UserXIcon /> Desactivar
                            </Button>
                          ) : (
                            <Button size="sm" variant="outline" disabled={ocupado} onClick={() => cambiarActivo(u, true)}>
                              <UserCheckIcon /> Reactivar
                            </Button>
                          ))}
                      </div>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </CardContent>
        </Card>
      </main>

      <AlertDialog open={paraClave !== null} onOpenChange={(abierto) => !abierto && setParaClave(null)}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>Cambiar contraseña de «{paraClave?.username}»</AlertDialogTitle>
            <AlertDialogDescription>
              Su sesión actual sigue abierta hasta que salga o venza. Para cortarla ya, desactívalo.
            </AlertDialogDescription>
          </AlertDialogHeader>
          <div className="grid gap-2">
            <Label htmlFor="clave-nueva">Contraseña nueva</Label>
            <Input
              id="clave-nueva"
              type="password"
              value={claveNueva}
              onChange={(e) => setClaveNueva(e.target.value)}
              autoComplete="new-password"
              placeholder={`Al menos ${CLAVE_MIN} caracteres`}
            />
            {errorClave && (
              <Alert variant="destructive">
                <AlertDescription>{errorClave}</AlertDescription>
              </Alert>
            )}
          </div>
          <AlertDialogFooter>
            <AlertDialogCancel>Cancelar</AlertDialogCancel>
            <AlertDialogAction disabled={ocupado || claveNueva.length < CLAVE_MIN} onClick={guardarClave}>
              {ocupado && <Loader2Icon className="animate-spin" />} Guardar
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>

      <AlertDialog open={paraDesactivar !== null} onOpenChange={(abierto) => !abierto && setParaDesactivar(null)}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>¿Desactivar a «{paraDesactivar?.username}»?</AlertDialogTitle>
            <AlertDialogDescription>
              No podrá entrar y, si tiene una sesión abierta, se cierra ahora. Puedes reactivarlo después.
            </AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel>Cancelar</AlertDialogCancel>
            <AlertDialogAction
              variant="destructive"
              disabled={ocupado}
              onClick={() => paraDesactivar && cambiarActivo(paraDesactivar, false)}
            >
              Desactivar
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </>
  )
}
