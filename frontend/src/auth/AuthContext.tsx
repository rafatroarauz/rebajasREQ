import * as React from "react"

import { api, type Sesion } from "@/lib/api"

type AuthState = {
  user: string | null
  admin: boolean
  loading: boolean
  login: (username: string, password: string) => Promise<void>
  logout: () => Promise<void>
}

const AuthContext = React.createContext<AuthState | null>(null)

export function AuthProvider({ children }: { children: React.ReactNode }) {
  const [sesion, setSesion] = React.useState<Sesion | null>(null)
  const [loading, setLoading] = React.useState(true)

  React.useEffect(() => {
    api
      .me()
      .then(setSesion)
      .catch(() => setSesion(null))
      .finally(() => setLoading(false))
  }, [])

  const login = React.useCallback(async (username: string, password: string) => {
    setSesion(await api.login(username, password))
  }, [])

  const logout = React.useCallback(async () => {
    await api.logout().catch(() => {})
    setSesion(null)
  }, [])

  return (
    <AuthContext.Provider
      value={{ user: sesion?.username ?? null, admin: sesion?.admin ?? false, loading, login, logout }}
    >
      {children}
    </AuthContext.Provider>
  )
}

// eslint-disable-next-line react-refresh/only-export-components
export function useAuth() {
  const ctx = React.useContext(AuthContext)
  if (!ctx) throw new Error("useAuth debe usarse dentro de AuthProvider")
  return ctx
}
