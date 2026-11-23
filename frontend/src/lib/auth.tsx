import { createContext, useContext, useEffect, useState, type ReactNode } from 'react'
import { clearRemoteAuth, setAuthHeader, setUnauthorizedHandler } from './apiClient'

// The API (doc/plan.md §4, AutheEnabled=Password) returns a clean 401 for missing/bad
// credentials, but confirmed live this environment never sends a WWW-Authenticate header on it
// — for neither %CSP.Page nor %CSP.REST apps — so no native browser Basic-Auth popup ever
// appears. Rather than depend on that, the SPA collects credentials itself and attaches an
// explicit `Authorization: Basic ...` header to every API call (lib/apiClient.ts).
const STORAGE_KEY = 'hcmp-auth'

interface Credentials {
  username: string
  password: string
}

interface AuthState {
  credentials: Credentials | null
  error: boolean
  login: (username: string, password: string) => void
  logout: () => void
}

const AuthContext = createContext<AuthState | null>(null)

function loadStored(): Credentials | null {
  try {
    const raw = sessionStorage.getItem(STORAGE_KEY)
    return raw ? (JSON.parse(raw) as Credentials) : null
  } catch {
    return null
  }
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const [credentials, setCredentials] = useState<Credentials | null>(loadStored)
  const [error, setError] = useState(false)

  useEffect(() => {
    setAuthHeader(credentials ? `Basic ${btoa(`${credentials.username}:${credentials.password}`)}` : null)
  }, [credentials])

  useEffect(() => {
    setUnauthorizedHandler(() => {
      sessionStorage.removeItem(STORAGE_KEY)
      setCredentials(null)
      setError(true)
    })
    return () => setUnauthorizedHandler(null)
  }, [])

  const login = (username: string, password: string) => {
    setError(false)
    const creds = { username, password }
    sessionStorage.setItem(STORAGE_KEY, JSON.stringify(creds))
    setCredentials(creds)
  }

  const logout = () => {
    sessionStorage.removeItem(STORAGE_KEY)
    clearRemoteAuth() // the per-instance logins end with the session
    setCredentials(null)
  }

  return <AuthContext.Provider value={{ credentials, error, login, logout }}>{children}</AuthContext.Provider>
}

export function useAuth() {
  const ctx = useContext(AuthContext)
  if (!ctx) throw new Error('useAuth must be used within AuthProvider')
  return ctx
}
