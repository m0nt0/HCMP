import { createContext, useContext, useEffect, useState, type ReactNode } from 'react'
import { apiFetch } from './apiClient'
import { can, lockProps, type MeInfo, type Permission } from './authzGate'

const MeContext = createContext<MeInfo | null>(null)

/// Mounted inside LoginGate (next to LicenseProvider): one GET /me per login.
export function MeProvider({ children }: { children: ReactNode }) {
  const [me, setMe] = useState<MeInfo | null>(null)
  useEffect(() => {
    apiFetch<MeInfo>('/me').then(setMe).catch(() => setMe(null))
  }, [])
  return <MeContext.Provider value={me}>{children}</MeContext.Provider>
}

export const useMe = () => useContext(MeContext)

/// useCan('IMPHC_Operate') -> boolean (true while /me is loading).
export const useCan = (needs?: Permission) => can(useMe(), needs)

/// Spread on a write button: <button {...useLock('IMPHC_Operate')}>. Disabled + "Requires IMPHC_Operate" tooltip when missing.
export const useLock = (needs?: Permission) => lockProps(useMe(), needs)
