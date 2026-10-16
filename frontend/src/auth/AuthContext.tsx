import * as React from "react"

import { api } from "@/lib/api"

type AuthState = {
  user: string | null
  agencia: string | null
  loading: boolean
  login: (username: string, password: string) => Promise<void>
  logout: () => Promise<void>
}

const AuthContext = React.createContext<AuthState | null>(null)

export function AuthProvider({ children }: { children: React.ReactNode }) {
  const [user, setUser] = React.useState<string | null>(null)
  const [agencia, setAgencia] = React.useState<string | null>(null)
  const [loading, setLoading] = React.useState(true)

  React.useEffect(() => {
    api
      .me()
      .then((r) => {
        setUser(r.username)
        setAgencia(r.agencia)
      })
      .catch(() => setUser(null))
      .finally(() => setLoading(false))
  }, [])

  const login = React.useCallback(async (username: string, password: string) => {
    const r = await api.login(username, password)
    setUser(r.username)
    setAgencia((await api.me()).agencia)
  }, [])

  const logout = React.useCallback(async () => {
    await api.logout().catch(() => {})
    setUser(null)
    setAgencia(null)
  }, [])

  return <AuthContext.Provider value={{ user, agencia, loading, login, logout }}>{children}</AuthContext.Provider>
}

// eslint-disable-next-line react-refresh/only-export-components
export function useAuth() {
  const ctx = React.useContext(AuthContext)
  if (!ctx) throw new Error("useAuth debe usarse dentro de AuthProvider")
  return ctx
}
