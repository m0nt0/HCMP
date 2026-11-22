import { createContext, useContext, useEffect, useState, type ReactNode } from 'react'
import { apiFetch } from './apiClient'
import type { LicenseInfo } from './licenseGate'

const LicenseContext = createContext<LicenseInfo | null>(null)

/// Mounted inside LoginGate, so this single GET runs once per login.
export function LicenseProvider({ children }: { children: ReactNode }) {
  const [license, setLicense] = useState<LicenseInfo | null>(null)
  useEffect(() => {
    apiFetch<LicenseInfo>('/license/features').then(setLicense).catch(() => setLicense(null))
  }, [])
  return <LicenseContext.Provider value={license}>{children}</LicenseContext.Provider>
}

export function useLicense() {
  return useContext(LicenseContext)
}
