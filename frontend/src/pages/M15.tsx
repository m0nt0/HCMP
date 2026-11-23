import { useCallback, useEffect, useState } from 'react'
import { notifyError } from '../components/Notice'
import { InfoIcon } from '../components/icons'
import { CrudListPage } from '../components/CrudListPage'
import { DataTable } from '../components/DataTable'
import { ChipList, PageHeader, RelTime, RowMenu } from '../components/ui'
import { Confirm, ErrorBox, Field, H2, YesNo, type Ask } from './pageBits'
import { isYes } from './pageUtil'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { restCrud } from '../lib/crudApis'

const err = (e: unknown) => (e instanceof Error ? e.message : String(e))
const head = (t: string) => <H2>{t}</H2>

function Crumb({ path, title, description }: { path: string; title: string; description: string }) {
  return <PageHeader breadcrumb={path} title={title} description={description} />
}

function Msg({ text, bad }: { text: string | null; bad?: boolean }) {
  if (!text) return null
  if (bad) return <ErrorBox text={text} />
  return (
    <div className="callout" role="status">
      <InfoIcon />
      <span style={{ minWidth: 0, overflowWrap: 'anywhere' }}>{text}</span>
    </div>
  )
}

// ---- Managed File Transfer ----
interface MFT { name: string; service: string; authorized: string }
export function MFTPage() {
  return (
    <CrudListPage<MFT>
      needs="HCMP_Config"
      breadcrumb="Security / Managed File Transfer Connections"
      title="Managed File Transfer Connections"
      description="Box, Dropbox and Kiteworks connections. The client secret is write-only: it is never shown, and leaving it blank on edit keeps the stored one."
      api={restCrud<MFT>('/mft-connections')}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Connection Name', mono: true },
        { key: 'service', label: 'Service' },
        { key: 'authorized', label: 'Status', text: (r) => (isYes(r.authorized) ? 'Authorized' : 'Not authorized'), render: (r) => <YesNo value={r.authorized} yes="Authorized" no="Not authorized" /> },
      ]}
      fields={[
        { key: 'name', label: 'Connection name', onlyOnCreate: true },
        { key: 'service', label: 'Service (Box, Dropbox or Kiteworks)', onlyOnCreate: true },
        { key: 'sslConfiguration', label: 'SSL/TLS configuration', refKind: 'sslConfig' },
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
      needs="HCMP_Config"
      breadcrumb="Configuration / Machine Learning Configurations"
      title="IntegratedML Configurations"
      description="Provider configurations (AutoML, H2O, DataRobot, PMML). The system default cannot be deleted. The DataRobot API token is write-only."
      api={{ ...restCrud<MLConfig>('/ml-configs'), list: () => apiFetch<MLConfig[]>('/ml-configs') }}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'type', label: 'Provider' },
        { key: 'description', label: 'Description' },
        { key: 'owner', label: 'Owner', mono: true },
        { key: 'isDefault', label: 'System default', text: (r) => (isYes(r.isDefault) ? 'Yes' : 'No'), render: (r) => <YesNo value={r.isDefault} /> },
      ]}
      extraRowActions={(row, reload) =>
        Number(row.isDefault) ? null : (
          <button
            role="menuitem"
            onClick={() =>
              apiFetch('/ml-default', { method: 'PUT', body: JSON.stringify({ name: row.name }) }).then(reload, (e) => notifyError(new Error(err(e)), 'Set default failed'))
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
        { key: 'owner', label: 'Owner', refKind: 'user' },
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
  const lockOperate = useLock('HCMP_Operate')
  const [namespaces, setNamespaces] = useState<string[] | null>(null)
  const [ns, setNs] = useState('')
  const [rows, setRows] = useState<XErr[]>([])
  const [error, setError] = useState<string | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)

  const loadNs = useCallback(() => {
    apiFetch<string[]>('/xdbc-errors/namespaces').then((n) => { setNamespaces(n); setNs((cur) => (n.includes(cur) ? cur : n[0] ?? '')) }, (e) => setError(err(e)))
  }, [])
  useEffect(loadNs, [loadNs])
  const loadRows = useCallback(() => {
    if (!ns) return setRows([])
    apiFetch<XErr[]>(`/xdbc-errors?namespace=${encodeURIComponent(ns)}`).then(setRows, (e) => setError(err(e)))
  }, [ns])
  useEffect(loadRows, [loadRows])

  const purge = (pid?: string) =>
    setAsk({
      title: pid ? `Delete the error of process ${pid}?` : `Delete all xDBC errors in ${ns}?`,
      body: pid ? 'This log entry is removed permanently.' : `Every logged xDBC error in namespace ${ns} is removed permanently. This cannot be undone.`,
      label: 'Delete',
      run: () =>
        apiFetch(`/xdbc-errors?namespace=${encodeURIComponent(ns)}${pid ? `&pid=${encodeURIComponent(pid)}` : ''}`, { method: 'DELETE' }).then(() => {
          loadNs()
          loadRows()
        }),
    })

  return (
    <>
      <Crumb path="System Operations / System Logs" title="xDBC Error Log" description="Errors raised on ODBC/JDBC/xDBC connections, per namespace." />
      <Msg text={error} bad />
      {namespaces && namespaces.length === 0 && <Msg text="No namespace has xDBC errors." />}
      {namespaces && namespaces.length > 0 && (
        <div style={{ display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap' }}>
          <Field label="Namespace" id="xe-ns">
            <select id="xe-ns" value={ns} onChange={(e) => setNs(e.target.value)} className="input mono">
              {namespaces.map((n) => <option key={n}>{n}</option>)}
            </select>
          </Field>
          <button className="btn btn-danger" onClick={() => purge()} {...lockOperate}>Delete all in namespace…</button>
        </div>
      )}
      {rows.length > 0 && (
        <DataTable
          columns={[
            { key: 'dateTime', label: 'Date/time', mono: true, text: (r) => r.dateTime, render: (r) => <RelTime value={r.dateTime} /> },
            { key: 'sqlCode', label: 'SQL code', mono: true },
            { key: 'location', label: 'Location', mono: true },
            { key: 'message', label: 'Message' },
            { key: 'connectionInfo', label: 'Connection' },
            { key: 'protocol', label: 'Protocol' },
          ]}
          rows={rows}
          rowKey={(r) => r.processId}
          renderActions={(r) => (
            <RowMenu label={`Actions for process ${r.processId}`}>
              <button role="menuitem" className="menu-danger" onClick={() => purge(r.processId)} {...lockOperate}>Delete…</button>
            </RowMenu>
          )}
        />
      )}
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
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
  const [ask, setAsk] = useState<Ask | null>(null)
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
  const small = { marginRight: 6 }
  const sure = (title: string, body: string, label: string, run: () => Promise<unknown>) => setAsk({ title, body, label, run })
  const fld = (k: string, label: string, type = 'text') => (
    <label style={{ display: 'flex', flexDirection: 'column', gap: 5, fontSize: 13, fontWeight: 500, color: 'var(--text-dim)' }}>
      {label}
      <input type={type} value={f[k] ?? ''} onChange={set(k)} className="input" autoComplete="off" />
    </label>
  )
  const sel = (k: keyof typeof startup, label: string) => (
    <label style={{ display: 'flex', gap: 8, fontSize: 14 }}>
      <input type="checkbox" checked={Boolean(startup[k])} onChange={(e) => setStartup((v) => ({ ...v, [k]: e.target.checked ? 1 : 0 }))} />
      {label}
    </label>
  )

  return (
    <>
      <Crumb path="Security / Encryption" title="Encryption" description="Database and journal encryption keys, key files and startup activation." />
      <Msg text={msg?.text ?? null} bad={msg?.bad} />
      <Msg text="Key files live in the instance's encryption directory (<mgr>/encryption) and are referred to by name. Passwords are sent once and never displayed or stored by HCMP. Encryption keys are node-specific: they are never synchronised between mirror members." />
      {st && (
        <>
          {head('Activated database encryption keys')}
          <DataTable
            columns={[
              { key: 'keyID', label: 'Key ID', mono: true },
              { key: 'keyLength', label: 'Length (bits)' },
              { key: 'role', label: 'Role', render: (r) => <ChipList items={r.role} empty="None" /> },
            ]}
            rows={st.activeKeys.map((k) => ({ ...k, role: [k.keyID === st.defaultKeyID ? 'default' : '', k.keyID === st.journalKeyID ? 'journal' : ''].filter(Boolean).join(', ') }))}
            rowKey={(r) => r.keyID}
            renderActions={(r) => (
              <RowMenu label={`Actions for key ${r.keyID}`}>
                <button role="menuitem" onClick={() => act('/encryption/default-key', 'PUT', { keyID: r.keyID }, 'Default key set.')}>Make default</button>
                <button role="menuitem" onClick={() => act('/encryption/default-key', 'PUT', { keyID: r.keyID, journal: true }, 'Journal key set.')}>Use for journal</button>
                <button role="menuitem" className="menu-danger" onClick={() => sure('Deactivate this key?', 'Databases and journals encrypted with this key become unreadable on this instance until it is activated again.', 'Deactivate key', () => act('/encryption/deactivate', 'POST', { keyID: r.keyID }, 'Key deactivated.'))}>Deactivate…</button>
              </RowMenu>
            )}
          />

          {head('Key files')}
          <DataTable
            columns={[{ key: 'file', label: 'File', mono: true }]}
            rows={st.keyFiles.map((file) => ({ file }))}
            rowKey={(r) => r.file}
            renderActions={(r) => <button className="btn" onClick={() => { setF((v) => ({ ...v, file: r.file })); open(r.file) }}>Manage</button>}
          />

          {kf && (
            <div className="card" style={{ padding: 16, marginTop: 12 }}>
              <strong className="mono">{kf.file}</strong>
              <div style={{ fontSize: 14, margin: '8px 0', display: 'flex', gap: 8, alignItems: 'center' }}>Administrators: <ChipList items={kf.administrators} max={6} /></div>
              {kf.administrators.map((a) => (
                <button key={a} className="btn btn-danger" style={small} onClick={() => sure(`Remove administrator ${a}?`, `${a} can no longer manage the keys in ${kf.file}.`, 'Remove administrator', () => act(`/encryption/key-files/${encodeURIComponent(kf.file)}/admins/${encodeURIComponent(a)}`, 'DELETE', undefined, 'Administrator removed.', () => open(kf.file)))}>Remove {a}…</button>
              ))}
              <DataTable
                columns={[{ key: 'keyID', label: 'Key ID', mono: true }, { key: 'keyLength', label: 'Bits' }, { key: 'description', label: 'Description' }]}
                rows={kf.keys}
                rowKey={(r) => r.keyID}
                renderActions={(r) => <RowMenu label={`Actions for key ${r.keyID}`}><button role="menuitem" className="menu-danger" onClick={() => sure('Remove this key from the file?', `Key ${r.keyID} is deleted from ${kf.file}. Data encrypted with it cannot be read without another copy of the key.`, 'Remove key', () => act(`/encryption/key-files/${encodeURIComponent(kf.file)}/keys/${r.keyID}`, 'DELETE', undefined, 'Key removed.', () => open(kf.file)))}>Remove…</button></RowMenu>}
              />
              <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', alignItems: 'flex-end', marginTop: 12 }}>
                {fld('username', 'Administrator')}
                {fld('password', 'Password', 'password')}
                <button className="btn btn-primary" onClick={() => act('/encryption/activate', 'POST', { file: kf.file, username: f.username, password: f.password }, 'Keys activated.')}>Activate database keys</button>
              </div>
              <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', alignItems: 'flex-end', marginTop: 12 }}>
                {fld('newUsername', 'New administrator')}
                {fld('newPassword', 'New password', 'password')}
                <button className="btn" onClick={() => act(`/encryption/key-files/${encodeURIComponent(kf.file)}/admins`, 'POST', { username: f.username, password: f.password, newUsername: f.newUsername, newPassword: f.newPassword }, 'Administrator added.', () => open(kf.file))}>Add administrator (uses credentials above)</button>
              </div>
              <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', alignItems: 'flex-end', marginTop: 12 }}>
                {fld('keyDesc', 'New key description')}
                <select value={f.addLen ?? '32'} onChange={set('addLen')} className="input"><option value="16">128-bit</option><option value="24">192-bit</option><option value="32">256-bit</option></select>
                <button className="btn" onClick={() => act(`/encryption/key-files/${encodeURIComponent(kf.file)}/keys`, 'POST', { username: f.username, password: f.password, description: f.keyDesc, keyLength: Number(f.addLen ?? 32) }, 'Key added.', () => open(kf.file))}>Add key (uses credentials above)</button>
              </div>
            </div>
          )}

          {head('Create new encryption key file')}
          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', alignItems: 'flex-end' }}>
            {fld('newFile', 'File name (e.g. dbkey.key)')}
            {fld('admName', 'Administrator name')}
            {fld('admPw', 'Password', 'password')}
            <select value={f.keyLength} onChange={set('keyLength')} className="input"><option value="16">128-bit</option><option value="24">192-bit</option><option value="32">256-bit</option></select>
            {fld('desc', 'Description')}
            <button className="btn btn-primary" onClick={() => act('/encryption/key-files', 'POST', { file: f.newFile, username: f.admName, password: f.admPw, keyLength: Number(f.keyLength), description: f.desc }, 'Key file created.')}>Create</button>
          </div>

          {head('Startup and other options')}
          <div className="card" style={{ padding: 16, display: 'flex', flexDirection: 'column', gap: 8 }}>
            <label style={{ fontSize: 14, display: 'flex', alignItems: 'center', gap: 10, flexWrap: 'wrap' }}>
              Key activation at startup
              <select value={startup.mode} onChange={(e) => setStartup((v) => ({ ...v, mode: Number(e.target.value) }))} className="input">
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
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </>
  )
}
