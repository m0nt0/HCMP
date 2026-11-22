import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { apiFetch } from '../lib/apiClient'
import { MirrorIcon } from '../components/icons'
import { useLicense } from '../lib/license'
import { isEnabled } from '../lib/licenseGate'

interface Health {
  status: string
  app: string
  version: string
}

/// Minimal real landing page — fetches GET /health to prove the REST/SPA wiring end to end,
/// same as every other page. Full dashboard (license usage, recent activity, ...) is a later
/// milestone; this exists so "/" isn't a stub.
export function HomePage() {
  const [health, setHealth] = useState<Health | 'loading' | 'error'>('loading')
  const license = useLicense()

  useEffect(() => {
    apiFetch<Health>('/health')
      .then(setHealth)
      .catch(() => setHealth('error'))
  }, [])

  return (
    <>
      <div>
        <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>Overview</div>
        <h1 style={{ fontSize: 24 }}>
          {health === 'loading' ? 'Connecting…' : health === 'error' ? 'IMPHC' : health.app}
        </h1>
        <p style={{ margin: '6px 0 0', fontSize: 13, color: 'var(--text-dim)' }}>
          {health === 'loading' && 'Contacting the IMPHC API…'}
          {health === 'error' && 'Could not reach the IMPHC API — is scripts/load.sh up to date?'}
          {typeof health === 'object' && health.version}
        </p>
      </div>

      {isEnabled(license, 'mirror') && (
      <Link to="/mirror" className="card" style={{ padding: 18, display: 'flex', gap: 14, alignItems: 'center', width: 'fit-content' }}>
        <div className="cardicon">
          <MirrorIcon />
        </div>
        <div>
          <div style={{ fontSize: 13.5, fontWeight: 500 }}>Mirror status</div>
          <div style={{ fontSize: 12.5, color: 'var(--text-dim)' }}>View this instance's mirror membership →</div>
        </div>
      </Link>
      )}
    </>
  )
}
