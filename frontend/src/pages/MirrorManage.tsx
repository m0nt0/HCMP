import { useCallback, useEffect, useState, type ReactNode } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { Modal } from '../components/Modal'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

// Mirror management (M16, doc/plan.md §15): Monitor + Setup pages over /api/imphc/mirror/*.
// Row keys are the SYS.Mirror query column names, passed through unchanged by the backend.

interface Row {
  [k: string]: string
}
interface Monitor {
  isMember: boolean
  mirrorName?: string
  role?: string
  info?: string
  useSSL?: number
  members: Row[]
  databases: Row[]
  missingDatabases: Row[]
  asyncMembers: Row[]
  trackedMirrors: Row[]
  pendingMembers: Row[]
}
interface LocalDb {
  name: string
  directory: string
  mirrored: number
  mirrorDBName: string
  size?: number
}
interface Needs {
  missing: Row[]
  local: { name: string; directory: string; mirrorDBName: string; kind: 'activate' | 'catchup'; mounted: boolean }[]
}
interface CopyJob {
  id: number
  state: string
  directory: string
  message?: string
  bytes?: number
  members: { member: string; state: string; message: string }[]
}
type Settings = Record<string, string | number>

const input = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '8px 10px',
  color: 'var(--text)',
} as const

function Err({ children }: { children: ReactNode }) {
  return (
    <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
      <InfoIcon />
      <span>{children}</span>
    </div>
  )
}

function Field({ label, children }: { label: string; children: ReactNode }) {
  return (
    <label style={{ display: 'flex', flexDirection: 'column', gap: 5, fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' }}>
      {label}
      {children}
    </label>
  )
}

/// POSTs `body` plus confirm:true — the backend refuses destructive topology calls without it.
/// Shown for every promote/demote/remove action; nothing destructive is sent before the click.
function ConfirmModal({
  title,
  message,
  path,
  body,
  extra,
  onClose,
  onDone,
}: {
  title: string
  message: string
  path: string
  body: object
  extra?: ReactNode
  onClose: () => void
  onDone: () => void
}) {
  const lockMirror = useLock('IMPHC_Mirror')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const run = async (extraBody: object) => {
    setBusy(true)
    try {
      await apiFetch(path, { method: 'POST', body: JSON.stringify({ ...body, ...extraBody, confirm: true }) })
      onDone()
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
      setBusy(false)
    }
  }
  const [opts, setOpts] = useState<{ deleteDatabases: boolean; cleanJournal: boolean }>({ deleteDatabases: false, cleanJournal: false })
  return (
    <Modal title={title} onClose={onClose}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
        {error && <Err>{error}</Err>}
        <p style={{ margin: 0, fontSize: 13 }}>{message}</p>
        {path === '/mirror/remove' && (
          <>
            <label style={{ fontSize: 13, display: 'flex', gap: 8 }}>
              <input type="checkbox" checked={opts.deleteDatabases} onChange={(e) => setOpts({ ...opts, deleteDatabases: e.target.checked })} />
              Also delete the mirrored database files
            </label>
            <label style={{ fontSize: 13, display: 'flex', gap: 8 }}>
              <input type="checkbox" checked={opts.cleanJournal} onChange={(e) => setOpts({ ...opts, cleanJournal: e.target.checked })} />
              Also clean up mirror journal files
            </label>
          </>
        )}
        {extra}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <button className="btn" onClick={onClose}>
            Cancel
          </button>
          <button className="btn btn-primary" disabled={busy || lockMirror.disabled} title={lockMirror.title} onClick={() => run(path === '/mirror/remove' ? opts : {})}>
            {busy ? 'Working…' : 'Confirm'}
          </button>
        </div>
      </div>
    </Modal>
  )
}

type Confirm = { title: string; message: string; path: string; body: object } | null

export function MirrorMonitorPage() {
  const lockMirror = useLock('IMPHC_Mirror')
  const [mon, setMon] = useState<Monitor | null>(null)
  const [self, setSelf] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [confirm, setConfirm] = useState<Confirm>(null)
  const [addDb, setAddDb] = useState<{ local: LocalDb[]; missing?: string } | null>(null)
  const [needs, setNeeds] = useState<Needs | null>(null)
  const [jobs, setJobs] = useState<CopyJob[]>([])
  const [register, setRegister] = useState(false)

  const load = useCallback(() => {
    apiFetch<Monitor>('/mirror/monitor')
      .then((m) => {
        setMon(m)
        setError(null)
        if (m.isMember) apiFetch<Settings>('/mirror/config').then((s) => setSelf(String(s.memberSystemName ?? ''))).catch(() => undefined)
        if (m.isMember) apiFetch<Needs>('/mirror/copy/needs').then(setNeeds).catch(() => undefined)
        if (m.isMember) apiFetch<CopyJob[]>('/mirror/copy').then(setJobs).catch(() => undefined)
      })
      .catch((e: Error) => setError(e.message))
  }, [])
  useEffect(() => {
    load()
    const t = setInterval(load, 10000)
    return () => clearInterval(t)
  }, [load])

  const openAdd = async (missing?: string) => {
    try {
      setAddDb({ local: await apiFetch<LocalDb[]>('/mirror/databases'), missing })
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    }
  }

  const header = (
    <div>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>Mirror / Monitor</div>
      <h1 style={{ fontSize: 24 }}>Mirror Monitor</h1>
    </div>
  )
  if (error && !mon) return <>{header}<Err>Could not reach the IMPHC API: {error}</Err></>
  if (!mon) return <>{header}<div className="card" style={{ padding: 18, fontSize: 13 }}>Loading…</div></>
  if (!mon.isMember)
    return (
      <>
        {header}
        <div className="card" style={{ padding: 18, fontSize: 13 }}>
          This instance is not a mirror member. Create or join a mirror under <a href="#/mirror/setup">Mirror / Setup</a>.
        </div>
      </>
    )

  const isPrimary = mon.role === 'Primary'
  const isAsync = mon.role === 'Async'
  const sectionTitle = (t: string) => <div style={{ padding: '16px 18px 0', fontSize: 13.5, fontWeight: 500 }}>{t}</div>
  const small = { padding: '4px 10px', fontSize: 12 }

  return (
    <>
      {header}
      {error && <Err>{error}</Err>}
      <div className="card" style={{ padding: 18, display: 'flex', gap: 24, alignItems: 'center', flexWrap: 'wrap' }}>
        <span className="mono">{mon.mirrorName}</span>
        <span className="badge badge-accent"><span className="dot" />{mon.role?.toUpperCase()}</span>
        <span className="mono" style={{ fontSize: 12, color: 'var(--text-dim)' }}>{/* $SYSTEM.Mirror.GetStatus flags come as ",DEFINED,ACTIVE,PRIMARY," */}
          {String(mon.info ?? '').split(',').filter(Boolean).join(' · ')}</span>
        <span className="badge">{mon.useSSL ? 'SSL/TLS' : 'No SSL/TLS'}</span>
        {isPrimary && (mon.pendingMembers ?? []).length > 0 && (
          <button {...lockMirror} className="btn btn-primary" onClick={() => setConfirm({
            title: 'Authorize new members',
            message: `Authorize ${(mon.pendingMembers ?? []).length} pending member(s) to join the SSL mirror: ${(mon.pendingMembers ?? []).map((r) => r.SSLComputerName ?? r.Name ?? '').join('; ')}`,
            path: '/mirror/members/authorize', body: { dns: (mon.pendingMembers ?? []).map((r) => r.SSLComputerName) },
          })}>Authorize pending members</button>
        )}
        <span style={{ flex: 1 }} />
        <button className="btn" onClick={load}>Refresh</button>
        {isAsync && (
          <button {...lockMirror} className="btn" onClick={() => setConfirm({
            title: 'Promote to failover member',
            message: 'Promote this async member to a failover member. If two failover members already exist, the current backup is demoted to a DR async member.',
            path: '/mirror/promote', body: {},
          })}>Promote to failover</button>
        )}
        {!isAsync && (
          <button {...lockMirror} className="btn" onClick={() => setConfirm({
            title: 'Demote to DR async',
            message: 'Demote this failover member to a disaster-recovery async member. It stops taking part in automatic failover.',
            path: '/mirror/demote', body: {},
          })}>Demote to DR async</button>
        )}
        <button {...lockMirror} className="btn" style={{ color: 'var(--danger)' }} onClick={() => setConfirm({
          title: 'Leave mirror',
          message: `Remove the mirror configuration of "${mon.mirrorName}" from THIS instance. Mirrored databases stay unless you choose to delete them below.`,
          path: '/mirror/remove', body: {},
        })}>Remove mirror configuration</button>
      </div>

      <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
        {sectionTitle('Members')}
        <DataTable<Row>
          columns={[
            { key: 'MemberName', label: 'Member', mono: true },
            { key: 'DisplayType', label: 'Type' },
            { key: 'CurrentRole', label: 'Role' },
            { key: 'CurrentStatus', label: 'Status' },
            { key: 'JournalLatency', label: 'Journal latency' },
            { key: 'DatabaseLatency', label: 'Dejournal latency' },
          ]}
          rows={mon.members}
          rowKey={(r) => r.MemberName}
          renderActions={(r) =>
            r.MemberName !== self && !isAsync && (isPrimary || r.DisplayType !== 'Failover') ? (
              <button {...lockMirror} className="btn" style={small} onClick={() => setConfirm({
                title: `Remove member ${r.MemberName}`,
                message: `Remove ${r.DisplayType === 'Failover' ? 'failover' : 'async'} member ${r.MemberName} from the mirror set (as the portal's Remove Other Mirror Member). The removed instance keeps its own copy of the mirror configuration: run Remove mirror configuration on it afterwards.`,
                path: '/mirror/members/remove', body: { name: r.MemberName },
              })}>Remove</button>
            ) : null
          }
        />
      </div>

      <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
        <div style={{ display: 'flex', alignItems: 'center', paddingRight: 18 }}>
          <div style={{ flex: 1 }}>{sectionTitle('Mirrored databases')}</div>
          {isPrimary && <button {...lockMirror} className="btn" style={{ ...small, marginTop: 14 }} onClick={() => openAdd()}>Add database to mirror</button>}
        </div>
        <DataTable<Row>
          columns={[
            { key: 'Name', label: 'Name', mono: true },
            { key: 'Directory', label: 'Directory', mono: true },
            { key: 'MirrorStatus', label: 'Status' },
            { key: 'Latency', label: 'Latency' },
          ]}
          rows={mon.databases}
          rowKey={(r) => r.Directory}
          renderActions={(r) => (
            <button {...lockMirror} className="btn" style={small} onClick={() => setConfirm({
              title: `Remove ${r.Name} from mirror`,
              message: `Remove database ${r.Name} (${r.Directory}) from the mirror on THIS member. Do it on every member; the primary last.`,
              path: '/mirror/databases/remove', body: { directory: r.Directory },
            })}>Remove from mirror</button>
          )}
        />
      </div>

      {mon.missingDatabases.length > 0 && (
        <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
          {sectionTitle('Mirrored databases missing on this member')}
          <DataTable<Row>
            columns={[{ key: 'Name', label: 'Mirror database' }]}
            rows={mon.missingDatabases}
            rowKey={(r) => r.Name}
            renderActions={(r) => (
              <>
                <button {...lockMirror} className="btn" style={small} onClick={() => openAdd(r.Name.split(':').pop())}>Create here</button>{' '}
                <button {...lockMirror} className="btn" style={small} onClick={() => setRegister(true)}>I copied the file…</button>
              </>
            )}
          />
          <div style={{ padding: '0 18px 14px', fontSize: 12, color: 'var(--text-dim)' }}>
            "Create here" makes an empty copy (only right for a database that was empty when mirrored). Otherwise copy the database file from the
            primary (online backup there, Backup.Online.Restore + FinishRestore here, into the same directory), then use "I copied the file…".
          </div>
        </div>
      )}

      {needs && needs.local.length > 0 && (
        <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
          {sectionTitle('Mirrored databases waiting for activation / catch-up on this member')}
          <DataTable<Row>
            columns={[
              { key: 'name', label: 'Name', mono: true },
              { key: 'directory', label: 'Directory', mono: true },
              { key: 'kind', label: 'Needs' },
              { key: 'mounted', label: 'Mounted' },
            ]}
            rows={needs.local.map((l) => ({ ...l, mounted: l.mounted ? 'yes' : 'no' }))}
            rowKey={(r) => r.directory}
            renderActions={(r) => (
              <button {...lockMirror} className="btn" style={small} onClick={() => setConfirm({
                title: `Activate + catch up ${r.name}`,
                message: `${r.kind === 'activate' ? 'Mark the copied database as active in the mirror, then' : 'Mount if needed and'} catch it up from the mirror journals.`,
                path: '/mirror/copy/activate', body: { directory: r.directory },
              })}>Activate + Catch up</button>
            )}
          />
        </div>
      )}

      {jobs.length > 0 && (
        <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
          {sectionTitle('Initial copy jobs (automatic)')}
          {jobs.slice(0, 5).map((j) => (
            <div key={j.id} style={{ padding: '10px 18px', fontSize: 13, borderTop: '1px solid var(--border)' }}>
              <span className="mono">#{j.id} {j.directory}</span> — <b>{j.state}</b>{j.message ? ` (${j.message})` : ''}
              {j.members.map((m) => (
                <div key={m.member} style={{ marginLeft: 16, color: 'var(--text-dim)' }}>
                  <span className="mono">{m.member}</span>: {m.state}{m.message ? ` — ${m.message}` : ''}
                </div>
              ))}
            </div>
          ))}
        </div>
      )}
      {register && <RegisterModal onClose={() => setRegister(false)} onDone={() => { setRegister(false); load() }} />}

      {mon.asyncMembers.length > 0 && (
        <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
          {sectionTitle('Async members')}
          <DataTable<Row>
            columns={[{ key: 'Name', label: 'Member', mono: true }, { key: 'Type', label: 'Type' }, { key: 'Status', label: 'Status' }]}
            rows={mon.asyncMembers}
            rowKey={(r) => r.Name}
          />
        </div>
      )}

      {mon.trackedMirrors.length > 0 && (
        <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
          {sectionTitle('Mirrors tracked by this async member')}
          <DataTable<Row>
            columns={[
              { key: 'Name', label: 'Mirror', mono: true },
              { key: 'AgentAddress', label: 'Agent', mono: true },
              { key: 'Status', label: 'Status' },
              { key: 'JournalLatency', label: 'Journal latency' },
              { key: 'DatabaseLatency', label: 'Dejournal latency' },
            ]}
            rows={mon.trackedMirrors}
            rowKey={(r) => r.Name}
          />
        </div>
      )}

      {confirm && (
        <ConfirmModal {...confirm} onClose={() => setConfirm(null)} onDone={() => { setConfirm(null); load() }} />
      )}
      {addDb && <AddDbModal {...addDb} isPrimary={isPrimary} onClose={() => setAddDb(null)} onDone={() => { setAddDb(null); load() }} />}
    </>
  )
}

/// Primary: pick an existing local DB and name it in the mirror. Other members: the mirrored DB (from the
/// "missing" list) is created locally in a directory and caught up — see MirrorAdmin.AddDatabase.
function AddDbModal({ local, missing, isPrimary, onClose, onDone }: { local: LocalDb[]; missing?: string; isPrimary: boolean; onClose: () => void; onDone: () => void }) {
  const lockMirror = useLock('IMPHC_Mirror')
  const candidates = local.filter((d) => !d.mirrored)
  const [dir, setDir] = useState(isPrimary ? (candidates[0]?.directory ?? '') : '/usr/irissys/mgr/' + (missing ?? '').toLowerCase() + '/')
  const [mirName, setMirName] = useState(missing ?? candidates[0]?.name ?? '')
  const [name, setName] = useState(missing ?? '')
  const [copy, setCopy] = useState<'auto' | 'manual'>('auto')
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const sizeMb = candidates.find((d) => d.directory === dir)?.size
  const submit = async () => {
    setBusy(true)
    try {
      await apiFetch('/mirror/databases', { method: 'POST', body: JSON.stringify({ directory: dir, mirrorDBName: mirName, name, ...(isPrimary ? { copy } : {}) }) })
      onDone()
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
      setBusy(false)
    }
  }
  return (
    <Modal title={isPrimary ? 'Add database to mirror' : 'Create mirrored database here'} onClose={onClose}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
        {error && <Err>{error}</Err>}
        {isPrimary ? (
          <Field label="Local database">
            <select
              style={input}
              value={dir}
              onChange={(e) => {
                setDir(e.target.value)
                setMirName(candidates.find((d) => d.directory === e.target.value)?.name ?? '')
              }}
            >
              {candidates.map((d) => <option key={d.directory} value={d.directory}>{d.name} — {d.directory}</option>)}
            </select>
          </Field>
        ) : (
          <>
            <Field label="Directory on this member"><input style={input} value={dir} onChange={(e) => setDir(e.target.value)} /></Field>
            <Field label="Local database name"><input style={input} value={name} onChange={(e) => setName(e.target.value)} /></Field>
          </>
        )}
        <Field label="Mirror database name"><input style={input} value={mirName} readOnly={!isPrimary} onChange={(e) => setMirName(e.target.value)} /></Field>
        {isPrimary && (
          <>
            <Field label="Initial copy to the other members">
              <select style={input} value={copy} onChange={(e) => setCopy(e.target.value as 'auto' | 'manual')}>
                <option value="auto">Automatic (IMPHC copies the database file)</option>
                <option value="manual">Manual (I copy it myself)</option>
              </select>
            </Field>
            {copy === 'auto' ? (
              <div className="callout">
                <InfoIcon />
                <span>
                  Database size: {sizeMb ?? '?'} MB. Automatic copy takes an <b>online backup</b> of this database on the primary (brief internal write-daemon pauses,
                  a few seconds in total and independent of the database size; IRIS cannot take a consistent copy of a live database with zero pauses; writes keep running),
                  streams the backup to every member registered under Mirror / Nodes and restores it there. Members that are not registered
                  stay "manual needed". Afterwards give this database a new full backup in your regular backup chain, because a full online backup can affect its incremental tracking.
                </span>
              </div>
            ) : (
              <div className="callout">
                <InfoIcon />
                <span>
                  Manual: on the primary take an online backup of just this database (Backup.Online.Run), copy the backup directory to each member and run
                  Backup.Online.Restore for this database into the same directory plus Backup.Online.FinishRestore; then on that
                  member open Mirror / Monitor and use "Activate + Catch up" (or "I copied the file…" if the database is not configured there yet).
                </span>
              </div>
            )}
          </>
        )}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <button className="btn" onClick={onClose}>Cancel</button>
          <button className="btn btn-primary" disabled={busy || !dir || !mirName || lockMirror.disabled} title={lockMirror.title} onClick={submit}>{busy ? 'Working…' : 'Add'}</button>
        </div>
      </div>
    </Modal>
  )
}

/// Manual mode, member side: the file is already in `directory`; register it if needed, activate and catch up.
function RegisterModal({ onClose, onDone }: { onClose: () => void; onDone: () => void }) {
  const lockMirror = useLock('IMPHC_Mirror')
  const [dir, setDir] = useState('')
  const [name, setName] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const submit = async () => {
    setBusy(true)
    try {
      await apiFetch('/mirror/copy/activate', { method: 'POST', body: JSON.stringify({ directory: dir, name }) })
      onDone()
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
      setBusy(false)
    }
  }
  return (
    <Modal title="Activate + catch up a copied database" onClose={onClose}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
        {error && <Err>{error}</Err>}
        <Field label="Directory holding the copied IRIS.DAT"><input style={input} value={dir} onChange={(e) => setDir(e.target.value)} /></Field>
        <Field label="Local database name (used when the directory is not configured yet)"><input style={input} value={name} onChange={(e) => setName(e.target.value)} /></Field>
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <button className="btn" onClick={onClose}>Cancel</button>
          <button className="btn btn-primary" disabled={busy || !dir || lockMirror.disabled} title={lockMirror.title} onClick={submit}>{busy ? 'Working…' : 'Activate + Catch up'}</button>
        </div>
      </div>
    </Modal>
  )
}

type Form = Record<string, string | boolean>

function FormFields({ fields, form, setForm }: { fields: [string, string, string?][]; form: Form; setForm: (f: Form) => void }) {
  return (
    <>
      {fields.map(([key, label, ph]) => (
        <Field key={key} label={label}>
          <input style={input} placeholder={ph} value={String(form[key] ?? '')} onChange={(e) => setForm({ ...form, [key]: e.target.value })} />
        </Field>
      ))}
    </>
  )
}

const COMMON: [string, string, string?][] = [
  ['systemName', 'This member name', 'e.g. NODE1'],
  ['ECPAddress', 'This instance ECP / superserver address'],
  ['MirrorAddress', 'Mirror private address (optional)'],
  ['AgentAddress', 'ISC agent address (optional)'],
]
const REMOTE: [string, string, string?][] = [
  ['mirrorName', 'Mirror name'],
  ['remoteAgentAddress', 'Other member agent address', 'host name or IP'],
  ['remoteAgentPort', 'Other member agent port', '2188'],
  ['instanceName', 'Other member instance name', 'IRIS'],
]
// SSL/TLS for the mirror: server-side file paths (e.g. uploaded under Security / SSL), used for both the %MirrorServer and
// %MirrorClient SSL configurations. Leave empty to use the configurations already present.
const SSL_FIELDS: [string, string, string?][] = [
  ['ssl_CertificateFile', 'Certificate file', '/usr/irissys/mgr/certs/node.pem'],
  ['ssl_PrivateKeyFile', 'Private key file', '/usr/irissys/mgr/certs/node.key'],
  ['ssl_CAFile', 'CA file (trusted CAs)', '/usr/irissys/mgr/certs/ca.pem'],
  ['ssl_PrivateKeyPassword', 'Private key password (optional)'],
]
const SETTINGS: [string, string][] = [
  ['QOSTimeout', 'QoS timeout (ms)'],
  ['ArbiterNode', 'Arbiter (address|port)'],
  ['VirtualAddress', 'Virtual IP (CIDR)'],
  ['CompressionForFailoverMembers', 'Compression for failover members (0 system, 1 uncompressed, 2 compressed)'],
  ['CompressionForAsyncMembers', 'Compression for async members'],
  ['AllowParallelDejournaling', 'Parallel dejournaling (0/1)'],
]

export function MirrorSetupPage() {
  const lockMirror = useLock('IMPHC_Mirror')
  const [mon, setMon] = useState<Monitor | null>(null)
  const [mode, setMode] = useState<'create' | 'failover' | 'async'>('create')
  const [form, setForm] = useState<Form>({ asyncType: '0', QOSTimeout: '8000' })
  const [settings, setSettings] = useState<Settings | null>(null)
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null)
  const [busy, setBusy] = useState(false)

  const load = useCallback(() => {
    apiFetch<Monitor>('/mirror/monitor').then(setMon).catch((e: Error) => setMsg({ ok: false, text: e.message }))
    apiFetch<Settings>('/mirror/config').then(setSettings).catch(() => setSettings(null))
  }, [])
  useEffect(load, [load])

  const send = async (method: string, path: string, body: object, okText: string) => {
    setBusy(true)
    setMsg(null)
    try {
      await apiFetch(path, { method, body: JSON.stringify(body) })
      setMsg({ ok: true, text: okText })
      load()
    } catch (e) {
      setMsg({ ok: false, text: e instanceof Error ? e.message : String(e) })
    }
    setBusy(false)
  }

  // drop empty strings so the backend keeps IRIS defaults; numeric-looking values go as numbers
  const clean = (o: Form) =>
    Object.fromEntries(Object.entries(o).filter(([k, v]) => v !== '' && v !== false && !k.startsWith('ssl_')).map(([k, v]) => [k, typeof v === 'string' && /^\d+$/.test(v) ? Number(v) : v]))
  // UseSSL on create; the ssl object (if any file given) is passed on create and on both joins
  const withSSL = (o: Form) => {
    const body: Record<string, unknown> = clean(o)
    if (o.useSSL) {
      if (mode === 'create') body.UseSSL = 1
      const ssl = Object.fromEntries(Object.entries(o).filter(([k, v]) => k.startsWith('ssl_') && v !== '').map(([k, v]) => [k.slice(4), v]))
      if (Object.keys(ssl).length) body.ssl = ssl
    }
    return body
  }

  const header = (
    <div>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>Mirror / Setup</div>
      <h1 style={{ fontSize: 24 }}>Mirror Setup</h1>
    </div>
  )
  if (!mon) return <>{header}{msg && <Err>{msg.text}</Err>}</>

  const banner = msg && (msg.ok ? <div className="callout"><InfoIcon /><span>{msg.text}</span></div> : <Err>{msg.text}</Err>)

  if (!mon.isMember) {
    const fields = mode === 'create' ? [['mirrorName', 'Mirror name'] as [string, string], ...COMMON] : [...REMOTE, ...COMMON]
    const path = mode === 'create' ? '/mirror/create' : mode === 'failover' ? '/mirror/join/failover' : '/mirror/join/async'
    return (
      <>
        {header}
        <div className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 14, maxWidth: 560 }}>
          <div style={{ display: 'flex', gap: 8 }}>
            {(['create', 'failover', 'async'] as const).map((m) => (
              <button key={m} className={mode === m ? 'btn btn-primary' : 'btn'} onClick={() => setMode(m)}>
                {m === 'create' ? 'Create mirror' : m === 'failover' ? 'Join as failover' : 'Join as async'}
              </button>
            ))}
          </div>
          {banner}
          <FormFields fields={fields} form={form} setForm={setForm} />
          {mode === 'create' && <FormFields fields={[['QOSTimeout', 'QoS timeout (ms)'], ['ArbiterNode', 'Arbiter (address|port)'], ['VirtualAddress', 'Virtual IP (CIDR)']]} form={form} setForm={setForm} />}
          <label style={{ display: 'flex', gap: 8, alignItems: 'center', fontSize: 13 }}>
            <input type="checkbox" checked={!!form.useSSL} onChange={(e) => setForm({ ...form, useSSL: e.target.checked })} />
            Use SSL/TLS (creates/updates the %MirrorServer and %MirrorClient SSL configurations)
          </label>
          {form.useSSL && <FormFields fields={SSL_FIELDS} form={form} setForm={setForm} />}
          {mode === 'async' && (
            <Field label="Async member type">
              <select style={input} value={String(form.asyncType)} onChange={(e) => setForm({ ...form, asyncType: e.target.value })}>
                <option value="0">Disaster recovery (DR)</option>
                <option value="1">Read-only reporting</option>
                <option value="2">Read-write reporting</option>
              </select>
            </Field>
          )}
          <div>
            <button className="btn btn-primary" disabled={busy || lockMirror.disabled} title={lockMirror.title} onClick={() => send('POST', path, withSSL(form), mode === 'create' ? 'Done.' : form.useSSL ? 'Done. On an SSL mirror the primary must authorize this member (Mirror / Monitor).' : 'Done.')}>
              {mode === 'create' ? 'Create mirror' : 'Join mirror'}
            </button>
          </div>
        </div>
      </>
    )
  }

  const set = settings ?? {}
  const edit = (k: string, v: string) => setSettings({ ...set, [k]: v })
  return (
    <>
      {header}
      <div className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 14, maxWidth: 560 }}>
        <div style={{ fontSize: 13.5, fontWeight: 500 }}>
          Settings of <span className="mono">{mon.mirrorName}</span> ({mon.role}) · {mon.useSSL ? 'SSL/TLS on' : 'no SSL/TLS'}
        </div>
        {banner}
        {SETTINGS.map(([k, label]) => (
          <Field key={k} label={label}>
            <input style={input} value={String(set[k] ?? '')} onChange={(e) => edit(k, e.target.value)} />
          </Field>
        ))}
        {mon.role === 'Async' && (
          <Field label="Async member type (0 DR, 1 read-only, 2 read-write)">
            <input style={input} value={String(set.memberAsyncMemberType ?? '')} onChange={(e) => edit('memberAsyncMemberType', e.target.value)} />
          </Field>
        )}
        <div>
          <button
            className="btn btn-primary"
            disabled={busy}
            onClick={() => {
              const body: Record<string, string | number> = {}
              for (const [k] of SETTINGS) if (set[k] !== undefined) body[k] = set[k]
              if (mon.role === 'Async') body.AsyncMemberType = set.memberAsyncMemberType
              send('PUT', '/mirror/config', body, 'Saved.')
            }}
          >
            Save
          </button>
        </div>
      </div>
    </>
  )
}
