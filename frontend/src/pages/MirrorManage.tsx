import { useCallback, useEffect, useState, type ReactNode } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { ConfirmDialog } from '../components/ConfirmDialog'
import { Modal } from '../components/Modal'
import { PageHeader, RowMenu, StatusPill, type Tone } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

// Mirror management (M16, doc/plan.md §15): Monitor + Setup pages over /api/hcmp/mirror/*.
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
  label,
  path,
  body,
  typed,
  tone,
  onClose,
  onDone,
}: Exclude<Confirm, null> & { onClose: () => void; onDone: () => void }) {
  const lockMirror = useLock('HCMP_Mirror')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [opts, setOpts] = useState<{ deleteDatabases: boolean; cleanJournal: boolean }>({ deleteDatabases: false, cleanJournal: false })
  const run = async () => {
    setBusy(true)
    try {
      await apiFetch(path, { method: 'POST', body: JSON.stringify({ ...body, ...(path === '/mirror/remove' ? opts : {}), confirm: true }) })
      onDone()
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
      setBusy(false)
    }
  }
  return (
    <ConfirmDialog
      title={title}
      consequence={message}
      confirmLabel={label}
      typeToConfirm={typed}
      tone={tone}
      busy={busy}
      error={error}
      disabled={lockMirror.disabled}
      disabledTitle={lockMirror.title}
      onConfirm={run}
      onClose={onClose}
    >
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
    </ConfirmDialog>
  )
}

type Confirm = { title: string; message: ReactNode; label: string; path: string; body: object; typed?: string; tone?: 'danger' | 'primary' } | null

// member status / latency text from SYS.Mirror -> pill tone (the words stay visible; colour is never the only signal)
const statusTone = (s: string): Tone =>
  /down|stop|not |disconnect|lost|unknown|error|fail/i.test(s) ? 'danger' : /active|connected|async|primary|backup/i.test(s) ? 'success' : 'warning'
const latencyTone = (s: string): Tone => (/behind/i.test(s) ? 'warning' : /caught up|active|source/i.test(s) ? 'success' : 'neutral')

/// "Refresh · updated 4 s ago", ticking on its own so the page does not re-render every second.
function RefreshButton({ at, onClick }: { at: number; onClick: () => void }) {
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), 1000)
    return () => clearInterval(t)
  }, [])
  return (
    <button type="button" className="btn" onClick={onClick}>
      Refresh · updated {Math.max(0, Math.round((now - at) / 1000))} s ago
    </button>
  )
}

export function MirrorMonitorPage() {
  const lockMirror = useLock('HCMP_Mirror')
  const [mon, setMon] = useState<Monitor | null>(null)
  const [self, setSelf] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [confirm, setConfirm] = useState<Confirm>(null)
  const [addDb, setAddDb] = useState<{ local: LocalDb[]; missing?: string } | null>(null)
  const [needs, setNeeds] = useState<Needs | null>(null)
  const [jobs, setJobs] = useState<CopyJob[]>([])
  const [register, setRegister] = useState(false)
  const [updatedAt, setUpdatedAt] = useState(() => Date.now())

  const load = useCallback(() => {
    apiFetch<Monitor>('/mirror/monitor')
      .then((m) => {
        setMon(m)
        setError(null)
        setUpdatedAt(Date.now())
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

  const head = (extra?: { description?: ReactNode; title?: string; actions?: ReactNode }) => (
    <PageHeader breadcrumb="Mirror / Monitor" title={extra?.title ?? 'Mirror Monitor'} description={extra?.description} actions={extra?.actions} />
  )
  if (error && !mon) return <>{head()}<Err>Could not reach the HCMP API: {error}</Err></>
  if (!mon) return <>{head()}<div className="card" style={{ padding: 18, fontSize: 13 }}>Loading…</div></>
  if (!mon.isMember)
    return (
      <>
        {head()}
        <div className="card" style={{ padding: 18, fontSize: 13 }}>
          This instance is not a mirror member. Create or join a mirror under <a href="#/mirror/setup">Mirror / Setup</a>.
        </div>
      </>
    )

  const isPrimary = mon.role === 'Primary'
  const isAsync = mon.role === 'Async'
  const pending = mon.pendingMembers ?? []
  const sectionTitle = (t: string) => <div style={{ padding: '16px 18px 0', fontSize: 13.5, fontWeight: 500 }}>{t}</div>
  const small = { padding: '4px 10px', fontSize: 12 }
  const mirrorName = mon.mirrorName ?? ''
  const status = (m: Row) => (m.CurrentRole === 'Async' ? m.DisplayStatus || m.CurrentStatus : m.CurrentStatus)
  const connected = mon.members.filter((m) => statusTone(status(m)) === 'success').length
  const total = mon.members.length
  const anyDown = mon.members.some((m) => statusTone(status(m)) === 'danger')
  const health: Tone = connected === total ? 'success' : anyDown ? 'danger' : 'warning'

  const dangerItems: { t: string; d: string; b: string; c: Exclude<Confirm, null> }[] = [
    isAsync
      ? {
          t: 'Promote this async member to failover',
          d: 'If two failover members already exist, the current backup is demoted to a DR async member.',
          b: 'Promote…',
          c: {
            title: 'Promote to failover member',
            message: 'Promote this async member to a failover member. If two failover members already exist, the current backup is demoted to a DR async member.',
            label: 'Promote',
            path: '/mirror/promote',
            body: {},
          },
        }
      : {
          t: 'Demote this failover member to DR async',
          d: 'This member stops taking part in automatic failover. It keeps a copy of the data as a disaster-recovery async member.',
          b: 'Demote…',
          c: {
            title: 'Demote to DR async',
            message: 'Demote this failover member to a disaster-recovery async member. It stops taking part in automatic failover.',
            label: 'Demote',
            path: '/mirror/demote',
            body: {},
          },
        },
    {
      t: 'Remove mirror configuration',
      d: `This instance leaves ${mirrorName}. Mirrored databases stay on disk but are no longer kept in sync. You will be asked to type the mirror name.`,
      b: 'Remove…',
      c: {
        title: 'Remove mirror configuration',
        message: (
          <>
            Remove the mirror configuration of <b className="mono">{mirrorName}</b> from THIS instance. Mirrored databases stay unless you choose to delete them
            below. This cannot be undone from here.
          </>
        ),
        label: 'Remove mirror configuration',
        path: '/mirror/remove',
        body: {},
        typed: mirrorName,
      },
    },
  ]

  return (
    <>
      {head({
        title: mirrorName,
        description: (
          <span style={{ display: 'flex', flexWrap: 'wrap', gap: 8, alignItems: 'center' }}>
            <StatusPill tone={health} pill>
              {health === 'success' ? 'Healthy' : health === 'danger' ? 'Member down' : 'Degraded'} - {connected} of {total} members connected
            </StatusPill>
            {mon.useSSL ? <StatusPill tone="neutral" pill>SSL/TLS</StatusPill> : <StatusPill tone="warning" pill>Traffic not encrypted</StatusPill>}
            <span className="badge">You are on {self || 'this instance'} ({String(mon.role).toLowerCase()})</span>
          </span>
        ),
        actions: <RefreshButton at={updatedAt} onClick={load} />,
      })}
      {error && <Err>{error}</Err>}

      {isPrimary && pending.length > 0 && (
        <div role="status" className="callout" style={{ background: 'var(--warning-soft)', borderColor: 'var(--warning)', color: 'var(--text)', alignItems: 'center', flexWrap: 'wrap' }}>
          <InfoIcon />
          <span style={{ flex: '1 1 300px' }}>
            <b>{pending.length} member{pending.length > 1 ? 's' : ''} waiting for authorization</b> to join this SSL mirror:{' '}
            <span className="mono">{pending.map((r) => r.SSLComputerName ?? r.Name ?? '').join('; ')}</span>
          </span>
          <button
            {...lockMirror}
            className="btn btn-primary"
            onClick={() =>
              setConfirm({
                title: 'Authorize new members',
                message: `Authorize ${pending.length} pending member(s) to join the SSL mirror: ${pending.map((r) => r.SSLComputerName ?? r.Name ?? '').join('; ')}`,
                label: 'Authorize',
                tone: 'primary',
                path: '/mirror/members/authorize',
                body: { dns: pending.map((r) => r.SSLComputerName) },
              })
            }
          >
            Authorize
          </button>
        </div>
      )}

      <section aria-label="Members" style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(280px, 1fr))', gap: 16 }}>
        {mon.members.map((r) => {
          const canRemove = r.MemberName !== self && !isAsync && (isPrimary || r.DisplayType !== 'Failover')
          return (
            <article key={r.MemberName} className="card" style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 14, borderColor: r.CurrentRole === 'Primary' ? 'var(--accent)' : undefined }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8 }}>
                <span className="mono" style={{ fontSize: 18, fontWeight: 500 }}>{r.MemberName}</span>
                <span className={r.CurrentRole === 'Primary' ? 'badge badge-accent' : 'badge'}>{r.CurrentRole}</span>
              </div>
              <div className="dim" style={{ fontSize: 14 }}>{r.DisplayType}{r.MemberName === self ? ' · this instance' : ''}</div>
              <dl style={{ margin: 0, display: 'grid', gridTemplateColumns: 'auto 1fr', gap: 8, fontSize: 14, alignItems: 'center' }}>
                <dt className="dim">Status</dt>
                <dd style={{ margin: 0 }}><StatusPill tone={statusTone(status(r))}>{status(r)}</StatusPill></dd>
                <dt className="dim">Journal</dt>
                <dd style={{ margin: 0 }}><StatusPill tone={latencyTone(r.JournalLatency)}>{r.JournalLatency}</StatusPill></dd>
                <dt className="dim">Databases</dt>
                <dd style={{ margin: 0 }}><StatusPill tone={latencyTone(r.DatabaseLatency)}>{r.DatabaseLatency}</StatusPill></dd>
              </dl>
              {canRemove && (
                <div style={{ display: 'flex', alignItems: 'center', gap: 4 }}>
                  <span className="dim" style={{ fontSize: 14 }}>Member actions</span>
                  <RowMenu label={`Member actions for ${r.MemberName}`}>
                    <button
                      type="button"
                      role="menuitem"
                      className="menu-danger"
                      disabled={lockMirror.disabled}
                      title={lockMirror.title}
                      onClick={() =>
                        setConfirm({
                          title: `Remove member ${r.MemberName}`,
                          message: `Remove ${r.DisplayType === 'Failover' ? 'failover' : 'async'} member ${r.MemberName} from the mirror set (as the portal's Remove Other Mirror Member). The removed instance keeps its own copy of the mirror configuration: run Remove mirror configuration on it afterwards.`,
                          label: 'Remove member',
                          path: '/mirror/members/remove',
                          body: { name: r.MemberName },
                          typed: r.MemberName,
                        })
                      }
                    >
                      Remove member…
                    </button>
                  </RowMenu>
                </div>
              )}
            </article>
          )
        })}
      </section>

      <div className="card" style={{ padding: 0, overflow: 'hidden', flexShrink: 0 }}>
        <div style={{ display: 'flex', flexWrap: 'wrap', justifyContent: 'space-between', alignItems: 'center', gap: 12, padding: '16px 18px', borderBottom: '1px solid var(--border)' }}>
          <div>
            <h2 style={{ fontSize: 18 }}>Mirrored databases</h2>
            <p className="dim" style={{ margin: '4px 0 0', fontSize: 14 }}>Data in these databases is copied to every member.</p>
          </div>
          {isPrimary && <button {...lockMirror} className="btn btn-primary" onClick={() => openAdd()}>Add database to mirror</button>}
        </div>
        {mon.databases.length === 0 ? (
          <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 10, padding: '36px 20px', textAlign: 'center' }}>
            <div style={{ fontSize: 16, fontWeight: 500 }}>No database is mirrored yet</div>
            <p className="dim" style={{ margin: 0, maxWidth: 620, fontSize: 14, lineHeight: 1.5 }}>
              When you add one, HCMP can make the first copy on the other members for you (an online backup: a few seconds of write-daemon pauses, whatever the
              size) or show you the steps to do it by hand.
            </p>
          </div>
        ) : (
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
              <RowMenu label={`Actions for ${r.Name}`}>
                <button
                  type="button"
                  role="menuitem"
                  className="menu-danger"
                  disabled={lockMirror.disabled}
                  title={lockMirror.title}
                  onClick={() =>
                    setConfirm({
                      title: `Remove ${r.Name} from mirror`,
                      message: `Remove database ${r.Name} (${r.Directory}) from the mirror on THIS member. Do it on every member; the primary last.`,
                      label: 'Remove from mirror',
                      path: '/mirror/databases/remove',
                      body: { directory: r.Directory },
                    })
                  }
                >
                  Remove from mirror…
                </button>
              </RowMenu>
            )}
          />
        )}
      </div>

      {mon.missingDatabases.length > 0 && (
        <div className="card" style={{ padding: 0, overflow: 'hidden', flexShrink: 0 }}>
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
        <div className="card" style={{ padding: 0, overflow: 'hidden', flexShrink: 0 }}>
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
                label: 'Activate + Catch up', tone: 'primary', path: '/mirror/copy/activate', body: { directory: r.directory },
              })}>Activate + Catch up</button>
            )}
          />
        </div>
      )}

      <CopyStorageCard role={mon.role ?? ''} />

      {jobs.length > 0 && (
        <div className="card" style={{ padding: 0, overflow: 'hidden', flexShrink: 0 }}>
          {sectionTitle('Initial copy jobs (automatic)')}
          {jobs.slice(0, 5).map((j) => (
            <div key={j.id} style={{ padding: '10px 18px', fontSize: 13, borderTop: '1px solid var(--border)' }}>
              <span className="mono">#{j.id} {j.directory}</span> — <b>{j.state}</b>{j.message ? ` (${j.message})` : ''}
              {j.members.map((m) => (
                <div key={m.member} style={{ marginLeft: 16, color: 'var(--text-dim)' }}>
                  <span className="mono">{m.member}</span>: {m.state}{m.message ? ` — ${m.message}` : ''}
                </div>
              ))}
              {(j.state === 'Partial' || j.state === 'Failed') && (
                <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginTop: 8, marginLeft: 16 }}>
                  <button {...lockMirror} className="btn" style={small} onClick={() => setConfirm({
                    title: `Retry the copy of ${j.directory}`,
                    message: 'Copies the database again to the members that did not get it (members where it is already active are skipped).',
                    label: 'Retry copy', tone: 'primary', path: '/mirror/copy', body: { directory: j.directory },
                  })}>Retry copy</button>
                  {j.members.some((m) => (m.message ?? '').includes('non-mirrored database already exists')) && (
                    <button {...lockMirror} className="btn btn-danger" style={small} onClick={() => setConfirm({
                      title: `Replace the members' ${j.directory}`,
                      message: `On the members that already have their own (non-mirrored) database at ${j.directory}, it is replaced by the mirrored copy. Nothing is deleted: each member keeps its old file next to it as IRIS.DAT.pre-mirror-<time>, and gets it back automatically if the copy fails there.`,
                      label: 'Replace and copy', tone: 'danger', path: '/mirror/copy', body: { directory: j.directory, replaceExisting: true },
                    })}>Replace the members' database…</button>
                  )}
                </div>
              )}
            </div>
          ))}
        </div>
      )}
      {register && <RegisterModal onClose={() => setRegister(false)} onDone={() => { setRegister(false); load() }} />}

      {mon.asyncMembers.length > 0 && (
        <div className="card" style={{ padding: 0, overflow: 'hidden', flexShrink: 0 }}>
          {sectionTitle('Async members')}
          <DataTable<Row>
            columns={[{ key: 'Name', label: 'Member', mono: true }, { key: 'Type', label: 'Type' }, { key: 'Status', label: 'Status' }]}
            rows={mon.asyncMembers}
            rowKey={(r) => r.Name}
          />
        </div>
      )}

      {mon.trackedMirrors.length > 0 && (
        <div className="card" style={{ padding: 0, overflow: 'hidden', flexShrink: 0 }}>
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

      <section aria-label="Danger zone" style={{ border: '1px solid var(--danger)', borderRadius: 12, padding: '4px 20px' }}>
        <h2 style={{ fontSize: 18, margin: '16px 0 4px', color: 'var(--danger)' }}>Danger zone</h2>
        {dangerItems.map((d, i) => (
          <div key={d.t} style={{ display: 'flex', flexWrap: 'wrap', justifyContent: 'space-between', alignItems: 'center', gap: 16, padding: '16px 0', borderTop: i ? '1px solid var(--border)' : undefined }}>
            <div style={{ flex: '1 1 380px' }}>
              <div style={{ fontSize: 15, fontWeight: 600 }}>{d.t}</div>
              <div className="dim" style={{ fontSize: 14, lineHeight: 1.45 }}>{d.d}</div>
            </div>
            <button {...lockMirror} type="button" className="btn btn-danger" onClick={() => setConfirm(d.c)}>{d.b}</button>
          </div>
        ))}
      </section>

      {confirm && (
        <ConfirmModal {...confirm} onClose={() => setConfirm(null)} onDone={() => { setConfirm(null); load() }} />
      )}
      {addDb && <AddDbModal {...addDb} isPrimary={isPrimary} onClose={() => setAddDb(null)} onDone={() => { setAddDb(null); load() }} />}
    </>
  )
}

interface PathInfo {
  path: string
  exists: boolean
  freeBytes: number
}
interface CopyStorage {
  backupDir: string
  restoreDir: string
  sharedStorage: boolean
  defaultDir: string
  backup: PathInfo
  restore: PathInfo
}
const mb = (b: number) => (b < 0 ? 'unknown' : `${Math.round(b / 1048576).toLocaleString()} MB`)

/// HCMP settings of THIS node for the automatic initial copy (%ZHCMP.Portal.MirrorCopy Storage / SetStorage).
function CopyStorageCard({ role }: { role: string }) {
  const lockMirror = useLock('HCMP_Mirror')
  const [s, setS] = useState<CopyStorage | null>(null)
  const [form, setForm] = useState({ backupDir: '', restoreDir: '', sharedStorage: false })
  const [error, setError] = useState<string | null>(null)
  const [saved, setSaved] = useState(false)
  const apply = (r: CopyStorage) => {
    setS(r)
    setForm({ backupDir: r.backupDir, restoreDir: r.restoreDir, sharedStorage: r.sharedStorage })
  }
  useEffect(() => {
    apiFetch<CopyStorage>('/mirror/copy/settings').then(apply).catch((e: Error) => setError(e.message))
  }, [])
  const save = async () => {
    try {
      apply(await apiFetch<CopyStorage>('/mirror/copy/settings', { method: 'PUT', body: JSON.stringify(form) }))
      setError(null)
      setSaved(true)
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    }
  }
  if (!s) return error ? <Err>{error}</Err> : null
  const dirty = form.backupDir !== s.backupDir || form.restoreDir !== s.restoreDir || form.sharedStorage !== s.sharedStorage
  const info = (p: PathInfo) => (
    <span style={{ fontSize: 12, color: p.exists && p.freeBytes >= 0 ? 'var(--text-dim)' : 'var(--danger)' }}>
      <span className="mono">{p.path}</span> — {p.exists ? `${mb(p.freeBytes)} free` : 'does not exist yet (created on first use)'}
    </span>
  )
  return (
    <div className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 12, flexShrink: 0 }}>
      <div style={{ fontSize: 13.5, fontWeight: 500 }}>Initial copy storage (this member{role ? `, ${role}` : ''})</div>
      {error && <Err>{error}</Err>}
      <Field label="Backup path (used when this member is the primary)">
        <input style={input} value={form.backupDir} placeholder={s.defaultDir} onChange={(e) => { setForm({ ...form, backupDir: e.target.value }); setSaved(false) }} />
      </Field>
      {info(s.backup)}
      <Field label="Restore path (used when this member receives a copy; empty = the backup path)">
        <input style={input} value={form.restoreDir} placeholder={s.backup.path} onChange={(e) => { setForm({ ...form, restoreDir: e.target.value }); setSaved(false) }} />
      </Field>
      {info(s.restore)}
      <label style={{ display: 'flex', gap: 10, alignItems: 'center', fontSize: 13 }}>
        <input type="checkbox" checked={form.sharedStorage} onChange={(e) => { setForm({ ...form, sharedStorage: e.target.checked }); setSaved(false) }} />
        The backup path is shared storage (e.g. NFS) mounted on every mirror member
      </label>
      <span style={{ fontSize: 12.5, color: 'var(--text-dim)' }}>
        Before the backup HCMP checks that the backup path has room for the database. With shared storage the primary does not send the backup:
        each member checks that every file is visible on <b>its own</b> restore path (set it on each member) and restores from there. Without it
        the files are streamed to each member's restore path. The primary's setting decides; set the paths on every member.
      </span>
      <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, alignItems: 'center' }}>
        {saved && !dirty && <span style={{ fontSize: 12, color: 'var(--accent-text)' }}>Saved</span>}
        <button className="btn btn-primary" disabled={!dirty || lockMirror.disabled} title={lockMirror.title} onClick={save}>Save</button>
      </div>
    </div>
  )
}

/// Primary: pick an existing local DB and name it in the mirror. Other members: the mirrored DB (from the
/// "missing" list) is created locally in a directory and caught up — see MirrorAdmin.AddDatabase.
function AddDbModal({ local, missing, isPrimary, onClose, onDone }: { local: LocalDb[]; missing?: string; isPrimary: boolean; onClose: () => void; onDone: () => void }) {
  const lockMirror = useLock('HCMP_Mirror')
  const candidates = local.filter((d) => !d.mirrored)
  const [dir, setDir] = useState(isPrimary ? (candidates[0]?.directory ?? '') : '/usr/irissys/mgr/' + (missing ?? '').toLowerCase() + '/')
  const [mirName, setMirName] = useState(missing ?? candidates[0]?.name ?? '')
  const [name, setName] = useState(missing ?? '')
  const [copy, setCopy] = useState<'auto' | 'manual'>('auto')
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const sizeMb = candidates.find((d) => d.directory === dir)?.size
  const [storage, setStorage] = useState<CopyStorage | null>(null)
  useEffect(() => {
    if (isPrimary) apiFetch<CopyStorage>('/mirror/copy/settings').then(setStorage).catch(() => undefined)
  }, [isPrimary])
  // same bound as the server's Preflight: IRIS.DAT size + 10%
  const short = copy === 'auto' && storage && sizeMb != null && storage.backup.freeBytes >= 0 && storage.backup.freeBytes < Number(sizeMb) * 1048576 * 1.1
  const submit = async () => {
    setBusy(true)
    try {
      const r = await apiFetch<{ copyError?: string }>('/mirror/databases', { method: 'POST', body: JSON.stringify({ directory: dir, mirrorDBName: mirName, name, ...(isPrimary ? { copy } : {}) }) })
      if (r?.copyError) {
        setError(`The database is now mirrored, but the initial copy did not start: ${r.copyError}`)
        setBusy(false)
        return
      }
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
                <option value="auto">Automatic (HCMP copies the database file)</option>
                <option value="manual">Manual (I copy it myself)</option>
              </select>
            </Field>
            {copy === 'auto' ? (
              <div className="callout">
                <InfoIcon />
                <span>
                  Database size: {sizeMb ?? '?'} MB. Automatic copy takes an <b>online backup</b> of this database on the primary (brief internal write-daemon pauses,
                  a few seconds in total and independent of the database size; IRIS cannot take a consistent copy of a live database with zero pauses; writes keep running),
                  {storage?.sharedStorage
                    ? 'writes it to the shared backup path, lets every member registered under HCMP / Instances check that it sees the whole backup there, and restores it from there.'
                    : 'streams the backup to every member registered under HCMP / Instances and restores it there.'}
                  {storage && <> Backup path: <span className="mono">{storage.backup.path}</span>, {mb(storage.backup.freeBytes)} free.</>} Members that are not registered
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
        {short && storage && (
          <Err>
            Not enough free space in the backup path {storage.backup.path}: the backup of this database needs up to {mb(Number(sizeMb) * 1048576 * 1.1)},{' '}
            {mb(storage.backup.freeBytes)} free. Free some space or change the backup path (Initial copy storage on the Mirror Monitor page), or choose a manual copy.
          </Err>
        )}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <button className="btn" onClick={onClose}>Cancel</button>
          <button className="btn btn-primary" disabled={busy || !dir || !mirName || lockMirror.disabled || Boolean(short)} title={lockMirror.title} onClick={submit}>{busy ? 'Working…' : 'Add'}</button>
        </div>
      </div>
    </Modal>
  )
}

/// Manual mode, member side: the file is already in `directory`; register it if needed, activate and catch up.
function RegisterModal({ onClose, onDone }: { onClose: () => void; onDone: () => void }) {
  const lockMirror = useLock('HCMP_Mirror')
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
  const lockMirror = useLock('HCMP_Mirror')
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
    <PageHeader
      breadcrumb="Mirror / Setup"
      title="Mirror Setup"
      description={mon?.isMember ? 'Tune the settings of the mirror this instance belongs to.' : 'Create a new mirror on this instance, or join one that already exists. Pick a path, fill in the steps, then submit.'}
    />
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
          <div style={{ fontSize: 14, fontWeight: 600 }}>1. Choose what this instance does</div>
          <div role="group" aria-label="Setup action" style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
            {(['create', 'failover', 'async'] as const).map((m) => (
              <button key={m} type="button" aria-pressed={mode === m} className={mode === m ? 'btn btn-primary' : 'btn'} onClick={() => setMode(m)}>
                {m === 'create' ? 'Create mirror' : m === 'failover' ? 'Join as failover' : 'Join as async'}
              </button>
            ))}
          </div>
          <div style={{ fontSize: 14, fontWeight: 600 }}>
            2. {mode === 'create' ? 'Name the mirror and this member' : 'Point to the mirror you are joining'}
          </div>
          {banner}
          <FormFields fields={fields} form={form} setForm={setForm} />
          {mode === 'create' && <FormFields fields={[['QOSTimeout', 'QoS timeout (ms)'], ['ArbiterNode', 'Arbiter (address|port)'], ['VirtualAddress', 'Virtual IP (CIDR)']]} form={form} setForm={setForm} />}
          <div style={{ fontSize: 14, fontWeight: 600 }}>3. Security <span className="dim" style={{ fontWeight: 400 }}>(optional)</span></div>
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
          <div style={{ fontSize: 14, fontWeight: 600 }}>4. {mode === 'create' ? 'Create it' : 'Join it'}</div>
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
