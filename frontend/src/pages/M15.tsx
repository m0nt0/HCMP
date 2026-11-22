import { useCallback, useEffect, useState } from 'react'
import { CrudListPage } from '../components/CrudListPage'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { restCrud } from '../lib/crudApis'

const err = (e: unknown) => (e instanceof Error ? e.message : String(e))
const input = { fontFamily: 'var(--sans)', fontSize: 13, background: 'var(--bg)', border: '1px solid var(--border-strong)', borderRadius: 8, padding: '6px 8px', color: 'var(--text)' }
const head = (t: string) => <h2 style={{ fontSize: 14, fontWeight: 600, margin: '16px 0 8px' }}>{t}</h2>

function Crumb({ path, title }: { path: string; title: string }) {
  return (
    <>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>{path}</div>
      <h1 style={{ fontSize: 24, marginBottom: 16 }}>{title}</h1>
    </>
  )
}

function Msg({ text, bad }: { text: string | null; bad?: boolean }) {
  if (!text) return null
  return (
    <div className="callout" style={bad ? { background: 'var(--danger-soft)', color: 'var(--danger)' } : undefined}>
      <InfoIcon />
      <span>{text}</span>
    </div>
  )
}

// ---- Managed File Transfer ----
interface MFT { name: string; service: string; authorized: string }
export function MFTPage() {
  return (
    <CrudListPage<MFT>
      needs="IMPHC_Config"
      breadcrumb="Security / Managed File Transfer Connections"
      title="Managed File Transfer Connections"
      description="Box, Dropbox and Kiteworks connections. The client secret is write-only: it is never shown, and leaving it blank on edit keeps the stored one."
      api={restCrud<MFT>('/mft-connections')}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Connection Name', mono: true },
        { key: 'service', label: 'Service' },
        { key: 'authorized', label: 'Status' },
      ]}
      fields={[
        { key: 'name', label: 'Connection name', onlyOnCreate: true },
        { key: 'service', label: 'Service (Box, Dropbox or Kiteworks)', onlyOnCreate: true },
        { key: 'sslConfiguration', label: 'SSL/TLS configuration' },
        { key: 'username', label: 'Username' },
        { key: 'url', label: 'URL' },
        { key: 'applicationName', label: 'OAuth2 application name', placeholder: 'defaults to the connection name' },
        { key: 'clientId', label: 'Client ID' },
        { key: 'clientSecret', label: 'Client secret', type: 'password', placeholder: 'write-only; blank keeps the stored secret' },
        { key: 'useSSL', label: 'Redirect uses SSL', type: 'checkbox' },
        { key: 'addr', label: 'Redirect host' },
        { key: 'port', label: 'Redirect port' },
        { key: 'prefix', label: 'Redirect prefix' },
      ]}
    />
  )
}

// ---- IntegratedML configurations ----
interface MLConfig { name: string; type: string; description: string; owner: string; using: string; isDefault: number }
export function MLConfigsPage() {
  return (
    <CrudListPage<MLConfig>
      needs="IMPHC_Config"
      breadcrumb="Configuration / Machine Learning Configurations"
      title="IntegratedML Configurations"
      description="Provider configurations (AutoML, H2O, DataRobot, PMML). The system default cannot be deleted. The DataRobot API token is write-only."
      api={{ ...restCrud<MLConfig>('/ml-configs'), list: () => apiFetch<MLConfig[]>('/ml-configs') }}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'type', label: 'Provider' },
        { key: 'description', label: 'Description' },
        { key: 'owner', label: 'Owner' },
        { key: 'isDefault', label: 'System default (1 = yes)' },
      ]}
      extraRowActions={(row, reload) =>
        Number(row.isDefault) ? null : (
          <button
            className="btn"
            style={{ padding: '4px 10px', fontSize: 12, marginRight: 6 }}
            onClick={() =>
              apiFetch('/ml-default', { method: 'PUT', body: JSON.stringify({ name: row.name }) }).then(reload, (e) => alert(err(e)))
            }
          >
            Make default
          </button>
        )
      }
      fields={[
        { key: 'name', label: 'Name', onlyOnCreate: true },
        { key: 'type', label: 'Provider (AutoML, H2O, DataRobot or PMML)', onlyOnCreate: true },
        { key: 'description', label: 'Description', type: 'textarea' },
        { key: 'using', label: 'Using clause (empty or valid JSON)', type: 'textarea' },
        { key: 'owner', label: 'Owner' },
        { key: 'javaTlsConfigFile', label: 'H2O: TLS configuration file' },
        { key: 'url', label: 'DataRobot: URL' },
        { key: 'apiToken', label: 'DataRobot: API token', type: 'password', placeholder: 'write-only; blank keeps the stored token' },
      ]}
    />
  )
}

// ---- xDBC Error Log ----
interface XErr { dateTime: string; processId: string; sqlCode: string; error: string; location: string; message: string; connectionInfo: string; protocol: string }
export function XdbcErrorsPage() {
  const lockOperate = useLock('IMPHC_Operate')
  const [namespaces, setNamespaces] = useState<string[] | null>(null)
  const [ns, setNs] = useState('')
  const [rows, setRows] = useState<XErr[]>([])
  const [error, setError] = useState<string | null>(null)

  const loadNs = useCallback(() => {
    apiFetch<string[]>('/xdbc-errors/namespaces').then((n) => { setNamespaces(n); setNs((cur) => (n.includes(cur) ? cur : n[0] ?? '')) }, (e) => setError(err(e)))
  }, [])
  useEffect(loadNs, [loadNs])
  const loadRows = useCallback(() => {
    if (!ns) return setRows([])
    apiFetch<XErr[]>(`/xdbc-errors?namespace=${encodeURIComponent(ns)}`).then(setRows, (e) => setError(err(e)))
  }, [ns])
  useEffect(loadRows, [loadRows])

  const purge = (pid?: string) => {
    if (!pid && !confirm(`Delete all xDBC errors in ${ns}?`)) return
    apiFetch(`/xdbc-errors?namespace=${encodeURIComponent(ns)}${pid ? `&pid=${encodeURIComponent(pid)}` : ''}`, { method: 'DELETE' }).then(() => { loadNs(); loadRows() }, (e) => setError(err(e)))
  }

  return (
    <>
      <Crumb path="System Operations / System Logs" title="xDBC Error Log" />
      <Msg text={error} bad />
      {namespaces && namespaces.length === 0 && <Msg text="No namespace has xDBC errors." />}
      {namespaces && namespaces.length > 0 && (
        <div style={{ display: 'flex', gap: 8, alignItems: 'center', marginBottom: 12 }}>
          <label style={{ fontSize: 12 }}>Namespace</label>
          <select value={ns} onChange={(e) => setNs(e.target.value)} style={input}>
            {namespaces.map((n) => <option key={n}>{n}</option>)}
          </select>
          <button className="btn" style={{ color: 'var(--danger)' }} onClick={() => purge()} {...lockOperate}>Delete all in namespace</button>
        </div>
      )}
      {rows.length > 0 && (
        <DataTable
          columns={[
            { key: 'dateTime', label: 'Date/Time', mono: true },
            { key: 'sqlCode', label: 'SQL Code' },
            { key: 'location', label: 'Location' },
            { key: 'message', label: 'Message' },
            { key: 'connectionInfo', label: 'Connection' },
            { key: 'protocol', label: 'Protocol' },
          ]}
          rows={rows}
          rowKey={(r) => r.processId}
          renderActions={(r) => <button className="btn" style={{ padding: '4px 10px', fontSize: 12 }} onClick={() => purge(r.processId)} {...lockOperate}>Delete</button>}
        />
      )}
    </>
  )
}

// ---- Encryption ----
interface EncStatus {
  activeKeys: { keyID: string; keyLength: string }[]
  defaultKeyID: string
  journalKeyID: string
  managedKeyIDs: string[]
  startup: { mode: number; journal: number; irisSecurity: number; irisTemp: number; auditEncrypt: number; keyFile: string }
  keyFiles: string[]
}
interface KeyFile { file: string; administrators: string[]; keys: { keyID: string; keyLength: number; description: string }[] }

export function EncryptionPage() {
  const [st, setSt] = useState<EncStatus | null>(null)
  const [kf, setKf] = useState<KeyFile | null>(null)
  const [msg, setMsg] = useState<{ text: string; bad: boolean } | null>(null)
  const [f, setF] = useState<Record<string, string>>({ keyLength: '32' })
  const [startup, setStartup] = useState<Record<string, number>>({ mode: 0, journal: 0, irisSecurity: 0, irisTemp: 0, auditEncrypt: 0 })
  const set = (k: string) => (e: { target: { value: string } }) => setF((v) => ({ ...v, [k]: e.target.value }))

  const load = useCallback(() => {
    apiFetch<EncStatus>('/encryption').then((s) => { setSt(s); setStartup({ mode: Number(s.startup.mode), journal: Number(s.startup.journal), irisSecurity: Number(s.startup.irisSecurity), irisTemp: Number(s.startup.irisTemp), auditEncrypt: Number(s.startup.auditEncrypt) }) }, (e) => setMsg({ text: err(e), bad: true }))
  }, [])
  useEffect(load, [load])

  // Runs a write call; passwords stay in local form state only and are cleared after every action.
  const act = async (path: string, method: string, body: unknown, ok: string, after?: () => void) => {
    try {
      await apiFetch(path, { method, body: body === undefined ? undefined : JSON.stringify(body) })
      setMsg({ text: ok, bad: false })
      setF((v) => ({ keyLength: v.keyLength ?? '32', file: v.file ?? '' }))
      load()
      after?.()
    } catch (e) {
      setMsg({ text: err(e), bad: true })
    }
  }
  const open = (file: string) => apiFetch<KeyFile>(`/encryption/key-files/${encodeURIComponent(file)}`).then(setKf, (e) => setMsg({ text: err(e), bad: true }))
  const small = { padding: '4px 10px', fontSize: 12, marginRight: 6 }
  const fld = (k: string, label: string, type = 'text') => (
    <label style={{ display: 'flex', flexDirection: 'column', gap: 3, fontSize: 12 }}>
      {label}
      <input type={type} value={f[k] ?? ''} onChange={set(k)} style={input} autoComplete="off" />
    </label>
  )
  const sel = (k: keyof typeof startup, label: string) => (
    <label style={{ display: 'flex', gap: 6, fontSize: 13 }}>
      <input type="checkbox" checked={Boolean(startup[k])} onChange={(e) => setStartup((v) => ({ ...v, [k]: e.target.checked ? 1 : 0 }))} />
      {label}
    </label>
  )

  return (
    <>
      <Crumb path="Security / Encryption" title="Encryption" />
      <Msg text={msg?.text ?? null} bad={msg?.bad} />
      <Msg text="Key files live in the instance's encryption directory (<mgr>/encryption) and are referred to by name. Passwords are sent once and never displayed or stored by IMPHC. Encryption keys are node-specific: they are never synchronised between mirror members." />
      {st && (
        <>
          {head('Activated database encryption keys')}
          <DataTable
            columns={[
              { key: 'keyID', label: 'Key ID', mono: true },
              { key: 'keyLength', label: 'Length (bits)' },
              { key: 'role', label: 'Role' },
            ]}
            rows={st.activeKeys.map((k) => ({ ...k, role: [k.keyID === st.defaultKeyID ? 'default' : '', k.keyID === st.journalKeyID ? 'journal' : ''].filter(Boolean).join(', ') }))}
            rowKey={(r) => r.keyID}
            renderActions={(r) => (
              <>
                <button className="btn" style={small} onClick={() => act('/encryption/default-key', 'PUT', { keyID: r.keyID }, 'Default key set.')}>Make default</button>
                <button className="btn" style={small} onClick={() => act('/encryption/default-key', 'PUT', { keyID: r.keyID, journal: true }, 'Journal key set.')}>Use for journal</button>
                <button className="btn" style={{ ...small, color: 'var(--danger)' }} onClick={() => confirm('Deactivate this key?') && act('/encryption/deactivate', 'POST', { keyID: r.keyID }, 'Key deactivated.')}>Deactivate</button>
              </>
            )}
          />

          {head('Key files')}
          <DataTable
            columns={[{ key: 'file', label: 'File', mono: true }]}
            rows={st.keyFiles.map((file) => ({ file }))}
            rowKey={(r) => r.file}
            renderActions={(r) => <button className="btn" style={small} onClick={() => { setF((v) => ({ ...v, file: r.file })); open(r.file) }}>Manage</button>}
          />

          {kf && (
            <div className="card" style={{ padding: 16, marginTop: 12 }}>
              <strong style={{ fontSize: 13 }}>{kf.file}</strong>
              <div style={{ fontSize: 13, margin: '8px 0' }}>Administrators: {kf.administrators.join(', ')}</div>
              {kf.administrators.map((a) => (
                <button key={a} className="btn" style={{ ...small, color: 'var(--danger)' }} onClick={() => confirm(`Remove administrator ${a}?`) && act(`/encryption/key-files/${encodeURIComponent(kf.file)}/admins/${encodeURIComponent(a)}`, 'DELETE', undefined, 'Administrator removed.', () => open(kf.file))}>Remove {a}</button>
              ))}
              <DataTable
                columns={[{ key: 'keyID', label: 'Key ID', mono: true }, { key: 'keyLength', label: 'Bits' }, { key: 'description', label: 'Description' }]}
                rows={kf.keys}
                rowKey={(r) => r.keyID}
                renderActions={(r) => <button className="btn" style={{ ...small, color: 'var(--danger)' }} onClick={() => confirm('Remove this key from the file?') && act(`/encryption/key-files/${encodeURIComponent(kf.file)}/keys/${r.keyID}`, 'DELETE', undefined, 'Key removed.', () => open(kf.file))}>Remove</button>}
              />
              <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', alignItems: 'flex-end', marginTop: 10 }}>
                {fld('username', 'Administrator')}
                {fld('password', 'Password', 'password')}
                <button className="btn btn-primary" onClick={() => act('/encryption/activate', 'POST', { file: kf.file, username: f.username, password: f.password }, 'Keys activated.')}>Activate database keys</button>
              </div>
              <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', alignItems: 'flex-end', marginTop: 10 }}>
                {fld('newUsername', 'New administrator')}
                {fld('newPassword', 'New password', 'password')}
                <button className="btn" onClick={() => act(`/encryption/key-files/${encodeURIComponent(kf.file)}/admins`, 'POST', { username: f.username, password: f.password, newUsername: f.newUsername, newPassword: f.newPassword }, 'Administrator added.', () => open(kf.file))}>Add administrator (uses credentials above)</button>
              </div>
              <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', alignItems: 'flex-end', marginTop: 10 }}>
                {fld('keyDesc', 'New key description')}
                <select value={f.addLen ?? '32'} onChange={set('addLen')} style={input}><option value="16">128-bit</option><option value="24">192-bit</option><option value="32">256-bit</option></select>
                <button className="btn" onClick={() => act(`/encryption/key-files/${encodeURIComponent(kf.file)}/keys`, 'POST', { username: f.username, password: f.password, description: f.keyDesc, keyLength: Number(f.addLen ?? 32) }, 'Key added.', () => open(kf.file))}>Add key (uses credentials above)</button>
              </div>
            </div>
          )}

          {head('Create new encryption key file')}
          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', alignItems: 'flex-end' }}>
            {fld('newFile', 'File name (e.g. dbkey.key)')}
            {fld('admName', 'Administrator name')}
            {fld('admPw', 'Password', 'password')}
            <select value={f.keyLength} onChange={set('keyLength')} style={input}><option value="16">128-bit</option><option value="24">192-bit</option><option value="32">256-bit</option></select>
            {fld('desc', 'Description')}
            <button className="btn btn-primary" onClick={() => act('/encryption/key-files', 'POST', { file: f.newFile, username: f.admName, password: f.admPw, keyLength: Number(f.keyLength), description: f.desc }, 'Key file created.')}>Create</button>
          </div>

          {head('Startup and other options')}
          <div className="card" style={{ padding: 16, display: 'flex', flexDirection: 'column', gap: 8 }}>
            <label style={{ fontSize: 13 }}>
              Key activation at startup{' '}
              <select value={startup.mode} onChange={(e) => setStartup((v) => ({ ...v, mode: Number(e.target.value) }))} style={input}>
                <option value={0}>None</option><option value={1}>Interactive</option><option value={2}>Unattended (not recommended)</option><option value={3}>KMIP server</option>
              </select>
            </label>
            {startup.mode === 2 && <div style={{ display: 'flex', gap: 8 }}>{fld('suFile', 'Key file')}{fld('suUser', 'Administrator')}{fld('suPw', 'Password', 'password')}</div>}
            {startup.mode === 3 && fld('kmip', 'KMIP server name')}
            {startup.mode !== 0 && <>{sel('journal', 'Encrypt journal files')}{sel('irisSecurity', 'Encrypt IRISSECURITY database')}{sel('irisTemp', 'Encrypt IRISTEMP database')}{sel('auditEncrypt', 'Encrypt audit log')}</>}
            <div>
              <button className="btn btn-primary" onClick={() => act('/encryption/startup', 'PUT', { ...startup, file: f.suFile, username: f.suUser, password: f.suPw, kmipServer: f.kmip }, 'Startup options saved.')}>Save</button>
            </div>
          </div>
        </>
      )}
    </>
  )
}
