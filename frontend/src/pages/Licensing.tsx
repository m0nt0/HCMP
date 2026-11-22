import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader, StatusPill } from '../components/ui'
import { daysToExpiry, type LicenseInfo } from '../lib/licenseGate'
import { Confirm, ErrorBox, H2, Loading, type Ask } from './pageBits'
import { errText } from './pageUtil'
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
  const [note, setNote] = useState<{ text: string; bad: boolean } | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)

  const onFile = async (file?: File) => {
    if (!file) return
    setNote(null)
    setUpload(null)
    try {
      setUpload(await uploadFile('/licensing/key/upload', file))
    } catch (e) {
      setNote({ text: errText(e), bad: true })
    }
  }
  const activate = () => {
    if (!upload) return
    const red = upload.validation.reductions
    setAsk({
      title: 'Activate this license key?',
      body: red.length ? (
        <>
          The new key reduces the current license:
          <ul style={{ margin: '8px 0 0', paddingLeft: 20 }}>
            {red.map((r) => (
              <li key={r}>{r}</li>
            ))}
          </ul>
        </>
      ) : (
        'It replaces the license key file currently in use.'
      ),
      label: 'Activate key',
      run: async () => {
        await apiFetch('/licensing/key/activate', { method: 'POST', body: JSON.stringify({ filename: upload.filename, confirm: red.length > 0 }) })
        setNote({ text: 'License key activated.', bad: false })
        setUpload(null)
        apiFetch<LicenseKey>('/licensing/key').then(setKey)
      },
    })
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

  const days = daysToExpiry(key ? ({ expirationDate: String(key.expirationDate) } as LicenseInfo) : null)
  return (
    <>
      <PageHeader
        breadcrumb="System Operations / Licensing"
        title="Licensing"
        description="The license key in use, who is consuming it, and activation of a new key."
      />

      <ErrorBox text={error} />
      {!key && !error && <Loading />}

      {key && (
        <div className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 14 }}>
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 8 }}>
            <H2>License key</H2>
            {days !== null && (
              <StatusPill pill tone={days < 0 ? 'danger' : days <= 30 ? 'warning' : 'success'}>
                {days < 0 ? 'Expired' : days === 0 ? 'Expires today' : `Expires in ${days} days`}
              </StatusPill>
            )}
          </div>
          <dl style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(200px, 1fr))', gap: 16, margin: 0 }}>
            <Field label="Customer" value={key.customerName} />
            <Field label="Product" value={key.product} />
            <Field label="License type" value={key.licenseType} />
            <Field label="Order number" value={key.orderNumber} mono />
            <Field label="Expiration" value={String(key.expirationDate)} mono />
            <Field label="Machine ID" value={key.machineId} mono />
            <Field label="Licensed units" value={String(key.licenseUnits)} mono />
            <Field label="Enforced units" value={String(key.enforcedUnits)} mono />
            <Field label="Units available" value={String(key.unitsAvailable)} mono />
            <Field label="Units consumed" value={String(key.unitsConsumed)} mono />
            <Field label="Max consumed" value={String(key.unitsMaxConsumed)} mono />
          </dl>
        </div>
      )}

      <div className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 12 }}>
        <H2>Activate a new license key</H2>
        <label htmlFor="lic-file" className="dim" style={{ fontSize: 13 }}>
          Key file (iris.key)
        </label>
        <input id="lic-file" type="file" className="input" style={{ padding: '8px 12px', height: 'auto', maxWidth: 420 }} onChange={(e) => { const f = e.target.files?.[0]; e.target.value = ''; onFile(f) }} />
        {upload && (
          <div style={{ fontSize: 14, display: 'flex', flexDirection: 'column', gap: 10, alignItems: 'flex-start' }}>
            <div>
              <span className="mono">{upload.filename}</span>: valid key file.
              {upload.validation.reductions.length > 0 && ` Would reduce: ${upload.validation.reductions.join('; ')}.`}
              {upload.validation.restartReason && ` Restart required: ${upload.validation.restartReason}`}
            </div>
            <button className="btn btn-primary" onClick={activate} {...lockSecurity}>
              Activate…
            </button>
          </div>
        )}
        {note && (note.bad ? <ErrorBox text={note.text} /> : <div role="status" style={{ fontSize: 14, color: 'var(--success)' }}>{note.text}</div>)}
      </div>
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}

      {connections && (
        <>
          <H2>Active connections</H2>
          {connections.length === 0 ? <p className="dim" style={{ margin: 0 }}>No active connections.</p> : (
          <DataTable
            columns={[
              { key: 'userId', label: 'User ID', mono: true },
              { key: 'licenseUnits', label: 'License units', mono: true },
              { key: 'connections', label: 'Connections', mono: true },
              { key: 'serverIP', label: 'Server IP', mono: true },
              { key: 'instance', label: 'Instance', mono: true },
            ]}
            rows={connections}
            rowKey={(r) => r.userId}
          />
          )}
        </>
      )}

      {servers && servers.length > 0 && (
        <>
          <H2>License servers</H2>
          <DataTable
            columns={[
              { key: 'address', label: 'Address', mono: true },
              { key: 'instanceName', label: 'Instance', mono: true },
              { key: 'orderNumber', label: 'Order number', mono: true },
            ]}
            rows={servers}
            rowKey={(r) => r.address}
          />
        </>
      )}
    </>
  )
}

function Field({ label, value, mono }: { label: string; value: string; mono?: boolean }) {
  return (
    <div style={{ minWidth: 0 }}>
      <dt className="dim" style={{ fontSize: 13 }}>{label}</dt>
      <dd className={mono ? 'mono' : undefined} style={{ margin: '2px 0 0', overflowWrap: 'anywhere' }}>{value || '—'}</dd>
    </div>
  )
}
