import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { apiFetch } from '../lib/apiClient'

interface LicenseKey {
  customerName: string
  product: string
  licenseType: string
  licenseUnits: number
  enforcedUnits: number
  expirationDate: string
  orderNumber: string
  machineId: string
  unitsAvailable: number
  unitsConsumed: number
  unitsMaxConsumed: number
}

interface Connection {
  userId: string
  licenseUnits: string
  connections: string
  serverIP: string
  instance: string
}

interface LicenseServer {
  address: string
  instanceName: string
  orderNumber: string
}

/// System Operations → Licensing. Key details + live connection/server lists from $SYSTEM.License
/// (doc/plan.md M9). Activation (uploading a new key file) isn't here — same file-upload scope cut
/// as SSL/TLS certs.
export function LicensingPage() {
  const [key, setKey] = useState<LicenseKey | null>(null)
  const [connections, setConnections] = useState<Connection[] | null>(null)
  const [servers, setServers] = useState<LicenseServer[] | null>(null)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    Promise.all([
      apiFetch<LicenseKey>('/licensing/key'),
      apiFetch<Connection[]>('/licensing/connections'),
      apiFetch<LicenseServer[]>('/licensing/servers'),
    ])
      .then(([k, c, s]) => {
        setKey(k)
        setConnections(c)
        setServers(s)
      })
      .catch((err: Error) => setError(err.message))
  }, [])

  return (
    <>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>System Operations / Licensing</div>
      <h1 style={{ fontSize: 24, marginBottom: 16 }}>Licensing</h1>

      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>{error}</span>
        </div>
      )}
      {!key && !error && (
        <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 13 }}>
          Loading…
        </div>
      )}

      {key && (
        <div className="card" style={{ padding: 18, marginBottom: 16 }}>
          <h2 style={{ fontSize: 14, fontWeight: 600, margin: '0 0 12px' }}>License Key</h2>
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(200px, 1fr))', gap: 12, fontSize: 13 }}>
            <Field label="Customer" value={key.customerName} />
            <Field label="Product" value={key.product} />
            <Field label="License Type" value={key.licenseType} />
            <Field label="Order Number" value={key.orderNumber} />
            <Field label="Expiration" value={String(key.expirationDate)} />
            <Field label="Machine ID" value={key.machineId} />
            <Field label="Licensed Units" value={String(key.licenseUnits)} />
            <Field label="Enforced Units" value={String(key.enforcedUnits)} />
            <Field label="Units Available" value={String(key.unitsAvailable)} />
            <Field label="Units Consumed" value={String(key.unitsConsumed)} />
            <Field label="Max Consumed" value={String(key.unitsMaxConsumed)} />
          </div>
        </div>
      )}

      {connections && (
        <>
          <h2 style={{ fontSize: 14, fontWeight: 600, margin: '0 0 8px' }}>Active Connections</h2>
          <DataTable
            columns={[
              { key: 'userId', label: 'User ID' },
              { key: 'licenseUnits', label: 'License Units' },
              { key: 'connections', label: 'Connections' },
              { key: 'serverIP', label: 'Server IP' },
              { key: 'instance', label: 'Instance' },
            ]}
            rows={connections}
            rowKey={(r) => r.userId}
          />
        </>
      )}

      {servers && servers.length > 0 && (
        <>
          <h2 style={{ fontSize: 14, fontWeight: 600, margin: '16px 0 8px' }}>License Servers</h2>
          <DataTable
            columns={[
              { key: 'address', label: 'Address' },
              { key: 'instanceName', label: 'Instance' },
              { key: 'orderNumber', label: 'Order Number' },
            ]}
            rows={servers}
            rowKey={(r) => r.address}
          />
        </>
      )}
    </>
  )
}

function Field({ label, value }: { label: string; value: string }) {
  return (
    <div>
      <div style={{ fontSize: 11, color: 'var(--text-faint)' }}>{label}</div>
      <div>{value || '—'}</div>
    </div>
  )
}
