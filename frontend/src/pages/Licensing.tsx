import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { useLock } from '../lib/authz'
import { apiFetch, uploadFile } from '../lib/apiClient'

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
/// (doc/plan.md M9), plus key activation (M15: upload → validate → activate).
export function LicensingPage() {
  const lockSecurity = useLock('IMPHC_Security')
  const [key, setKey] = useState<LicenseKey | null>(null)
  const [connections, setConnections] = useState<Connection[] | null>(null)
  const [servers, setServers] = useState<LicenseServer[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [upload, setUpload] = useState<{ filename: string; validation: { reductions: string[]; requiresRestart: number; restartReason: string } } | null>(null)
  const [note, setNote] = useState<string | null>(null)

  const onFile = async (file?: File) => {
    if (!file) return
    setNote(null)
    setUpload(null)
    try {
      setUpload(await uploadFile('/licensing/key/upload', file))
    } catch (e) {
      setNote(e instanceof Error ? e.message : String(e))
    }
  }
  const activate = async () => {
    if (!upload) return
    const red = upload.validation.reductions
    if (!confirm(red.length ? `Activating this key will reduce the current license:\n${red.join('\n')}\nContinue?` : 'Activate this license key? It replaces the key file in use.')) return
    try {
      await apiFetch('/licensing/key/activate', { method: 'POST', body: JSON.stringify({ filename: upload.filename, confirm: red.length > 0 }) })
      setNote('License key activated.')
      setUpload(null)
      apiFetch<LicenseKey>('/licensing/key').then(setKey)
    } catch (e) {
      setNote(e instanceof Error ? e.message : String(e))
    }
  }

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

      <div className="card" style={{ padding: 18, marginBottom: 16 }}>
        <h2 style={{ fontSize: 14, fontWeight: 600, margin: '0 0 12px' }}>Activate a new license key</h2>
        <input type="file" onChange={(e) => { const f = e.target.files?.[0]; e.target.value = ''; onFile(f) }} style={{ fontSize: 12 }} />
        {upload && (
          <div style={{ fontSize: 13, marginTop: 10 }}>
            <div>{upload.filename}: valid key file.{upload.validation.reductions.length > 0 && ` Would reduce: ${upload.validation.reductions.join('; ')}.`}{upload.validation.restartReason && ` Restart required: ${upload.validation.restartReason}`}</div>
            <button className="btn btn-primary" style={{ marginTop: 8 }} onClick={activate} {...lockSecurity}>Activate</button>
          </div>
        )}
        {note && <div style={{ fontSize: 13, marginTop: 10 }}>{note}</div>}
      </div>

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
