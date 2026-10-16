import { Loader2Icon } from "lucide-react"
import { ThemeProvider } from "next-themes"

import { AuthProvider, useAuth } from "@/auth/AuthContext"
import { Toaster } from "@/components/ui/sonner"
import { Carga } from "@/pages/Carga"
import { Login } from "@/pages/Login"

function Pantalla() {
  const { user, loading } = useAuth()
  if (loading) {
    return (
      <div className="flex min-h-svh items-center justify-center">
        <Loader2Icon className="size-6 animate-spin text-muted-foreground" />
      </div>
    )
  }
  return user ? <Carga /> : <Login />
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
