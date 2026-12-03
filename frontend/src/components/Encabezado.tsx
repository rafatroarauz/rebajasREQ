import { FileSpreadsheetIcon, LogOutIcon, UsersIcon } from "lucide-react"

import { useAuth } from "@/auth/AuthContext"
import { Button } from "@/components/ui/button"

export type Vista = "carga" | "usuarios"

export function Encabezado({ vista, onVista }: { vista: Vista; onVista: (v: Vista) => void }) {
  const { user, admin, logout } = useAuth()
  return (
    <header className="flex items-center justify-between border-b bg-background px-6 py-3">
      <div className="flex items-center gap-4">
        <span className="font-semibold">rebajasREQ</span>
        {admin && (
          <nav className="flex gap-1">
            <Button variant={vista === "carga" ? "secondary" : "ghost"} size="sm" onClick={() => onVista("carga")}>
              <FileSpreadsheetIcon /> Rebajas
            </Button>
            <Button
              variant={vista === "usuarios" ? "secondary" : "ghost"}
              size="sm"
              onClick={() => onVista("usuarios")}
            >
              <UsersIcon /> Usuarios
            </Button>
          </nav>
        )}
      </div>
      <div className="flex items-center gap-3 text-sm text-muted-foreground">
        {user}
        <Button variant="outline" size="sm" onClick={logout}>
          <LogOutIcon /> Salir
        </Button>
      </div>
    </header>
  )
}
