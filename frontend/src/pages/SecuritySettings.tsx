import { useEffect, useState } from 'react'
import { ConfigForm, useConfigMeta } from '../components/ConfigForm'
import { InfoIcon } from '../components/icons'
import { PageHeader } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { SECURITY_MAP } from './configMaps'

/// Security / System Security Settings: one system-wide record (Security.System). Typed form from the IRIS class
/// metadata (GET /config-meta/SecuritySettings); only changed fields are PUT.
export function SecuritySettingsPage() {
  const lockSecurity = useLock('IMPHC_Security')
  const [values, setValues] = useState<Record<string, unknown> | null>(null)
  const [error, setError] = useState<string | null>(null)
  const meta = useConfigMeta('SecuritySettings')

  useEffect(() => {
    apiFetch<Record<string, unknown>>('/security-settings')
      .then(setValues)
      .catch((err: Error) => setError(err.message))
  }, [])

  return (
    <>
      <PageHeader
        breadcrumb="Security / System Security Settings"
        title="System Security Settings"
        description="System-wide authentication, password policy, login throttling and two-factor defaults (Security.System). LDAP connection details live under Security / LDAP."
      />
      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>{error}</span>
        </div>
      )}
      {!values && !error && (
        <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 14 }}>
          Loading…
        </div>
      )}
      {values && meta && (
        <ConfigForm
          values={values}
          meta={meta}
          map={SECURITY_MAP}
          lock={lockSecurity}
          idPrefix="sec"
          save={async (changed) => {
            await apiFetch('/security-settings', { method: 'PUT', body: JSON.stringify(changed) })
          }}
        />
      )}
    </>
  )
}
