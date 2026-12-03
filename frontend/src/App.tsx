import * as React from "react"
import { Loader2Icon } from "lucide-react"
import { ThemeProvider } from "next-themes"

import { AuthProvider, useAuth } from "@/auth/AuthContext"
import { Encabezado, type Vista } from "@/components/Encabezado"
import { Toaster } from "@/components/ui/sonner"
import { Carga } from "@/pages/Carga"
import { Login } from "@/pages/Login"
import { Usuarios } from "@/pages/Usuarios"

function Pantalla() {
  const { user, admin, loading } = useAuth()
  const [vista, setVista] = React.useState<Vista>("carga")
  if (loading) {
    return (
      <div className="flex min-h-svh items-center justify-center">
        <Loader2Icon className="size-6 animate-spin text-muted-foreground" />
      </div>
    )
  }
  if (!user) return <Login />
  return (
    <div className="min-h-svh bg-muted/40">
      <Encabezado vista={vista} onVista={setVista} />
      {admin && vista === "usuarios" ? <Usuarios /> : <Carga />}
    </div>
  )
}

export default function App() {
  return (
    <ThemeProvider attribute="class" defaultTheme="system" enableSystem disableTransitionOnChange>
      <AuthProvider>
        <Pantalla />
      </AuthProvider>
      <Toaster richColors position="top-right" />
    </ThemeProvider>
  )
}
