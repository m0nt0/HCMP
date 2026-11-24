import { useCallback, useEffect, useMemo, useState, type ReactNode } from 'react'
import { InfoIcon } from '../components/icons'
import { Modal } from '../components/Modal'
import { PageHeader, RelTime, StatusPill } from '../components/ui'
import { apiFetch } from '../lib/apiClient'

// Mirror -> Config Sync (M4): the KeepMirrorConfigInSync toggle, and the baseline scan where the
// PRIMARY is the source and every registered member is a target. Nothing is written until the
// admin ticks items and confirms; "missing" items start ticked, "different" ones (an overwrite) do not.

type Status = 'missing' | 'different' | 'identical' | 'deleted' | 'pending'
interface PendingItem {
  category: string
  key: string
  reason: string
}
interface AutoNode {
  id: string
  hostname: string
  memberName: string
  role: string
  ok: boolean
  applied: number
  failed: number
  extra: number
  extraItems?: { category: string; key: string }[]
  pending?: PendingItem[]
  pendingCount?: number
  errors: string[]
}
interface AutoRun {
  ran?: boolean
  trigger?: string
  startUTC?: string
  endUTC?: string
  ok?: boolean
  applied?: number
  failed?: number
  nodes?: AutoNode[]
  errors?: string[]
}
interface AutoStatus {
  enabled: boolean
  role: string
  activeHere: boolean
  intervalSeconds: number
  minIntervalSeconds: number
  taskExists: boolean
  taskSuspended: boolean | ''
  running: boolean
  lastRun: AutoRun
  pending?: { nodeId: string; hostname: string; memberName: string; count: number; items: PendingItem[] }[]
  nextRunUTC: string
}
interface SyncSettings {
  autoSync?: AutoStatus
  keepMirrorConfigInSync: number
  isMirrorMember: number
  role: string
  isPrimary: number
  memberName: string
  lastFullScanUTC: string
}
interface PreviewNode {
  id: string
  hostname: string
  memberName: string
  role: string
  ok: number
  error?: string
  extra: number
  extraItems?: { category: string; key: string }[]
  pending?: number
}
interface PreviewItem {
  category: string
  key: string
  nodes: Record<string, Status>
  warnings: Record<string, string>
  pending?: Record<string, string>
  actions?: Record<string, string>
}
interface Preview {
  primary: { memberName: string; role: string }
  scannedUTC: string
  nodes: PreviewNode[]
  items: PreviewItem[]
}
interface ApplyResult {
  nodeId: string
  hostname: string
  category: string
  key: string
  ok: number
  pending?: boolean
  error?: string
  warning?: string
  info?: string
}
interface AuditRow {
  whenUTC: string
  actor: string
  category: string
  message: string
  targetNode: string
}

const CATEGORY: Record<string, string> = {
  resource: 'Resources',
  role: 'Roles',
  user: 'Users',
  sslconfig: 'SSL/TLS configurations',
  x509: 'X.509 credentials',
  database: 'Databases (configuration only)',
  namespace: 'Namespaces',
  mapglobal: 'Global mappings',
  maproutine: 'Routine mappings',
  mappackage: 'Package mappings',
  webapp: 'Web applications',
  task: 'Scheduled tasks',
  interop: 'Interoperability default settings',
}
const WARNING_TEXT = 'All the local information on the primary node will be copied to the other ones.'

const keyOf = (nodeId: string, it: PreviewItem) => `${nodeId}\u0001${it.category}\u0001${it.key}`

function Err({ children }: { children: ReactNode }) {
  return (
    <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
      <InfoIcon />
      <span>{children}</span>
    </div>
  )
}

const select = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '6px 8px',
  color: 'var(--text)',
} as const

export function MirrorSyncPage() {
  const [settings, setSettings] = useState<SyncSettings | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [confirmEnable, setConfirmEnable] = useState(false)
  const [preview, setPreview] = useState<Preview | null>(null)
  const [scanning, setScanning] = useState(false)
  const [checked, setChecked] = useState<Set<string>>(new Set())
  const [category, setCategory] = useState('')
  const [statusFilter, setStatusFilter] = useState<'' | 'missing' | 'different' | 'identical' | 'deleted' | 'pending'>('')
  const [search, setSearch] = useState('')
  const [confirmApply, setConfirmApply] = useState(false)
  const [applying, setApplying] = useState(false)
  const [results, setResults] = useState<ApplyResult[] | null>(null)
  const [audit, setAudit] = useState<AuditRow[]>([])
  const [auto, setAuto] = useState<AutoStatus | null>(null)
  const [intervalInput, setIntervalInput] = useState('')
  const [syncingNow, setSyncingNow] = useState(false)

  const loadSettings = useCallback(() => {
    apiFetch<SyncSettings>('/sync/settings')
      .then(setSettings)
      .catch((e: Error) => setError(e.message))
  }, [])
  const loadAudit = useCallback(() => {
    apiFetch<AuditRow[]>('/sync/audit?limit=50').then(setAudit).catch(() => undefined)
  }, [])
  const loadAuto = useCallback(() => {
    apiFetch<AutoStatus>('/sync/auto/status')
      .then((a) => {
        setAuto(a)
        setIntervalInput((cur) => (cur === '' ? String(a.intervalSeconds) : cur))
      })
      .catch(() => undefined)
  }, [])
  useEffect(() => {
    loadSettings()
    loadAudit()
    loadAuto()
  }, [loadSettings, loadAudit, loadAuto])
  // the automatic run happens on the server: keep the status panel fresh while the flag is on
  const keepOn = Boolean(settings?.keepMirrorConfigInSync)
  useEffect(() => {
    if (!keepOn) return
    const t = setInterval(() => {
      loadAuto()
      loadAudit()
    }, 5000)
    return () => clearInterval(t)
  }, [keepOn, loadAuto, loadAudit])

  const saveInterval = async () => {
    try {
      setAuto(await apiFetch<AutoStatus>('/sync/auto/interval', { method: 'PUT', body: JSON.stringify({ seconds: Number(intervalInput) }) }))
      setError(null)
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    }
  }
  const syncNow = async () => {
    setSyncingNow(true)
    try {
      await apiFetch('/sync/auto/run', { method: 'POST', body: '{}' })
      setError(null)
      setTimeout(loadAuto, 1500)
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    } finally {
      setSyncingNow(false)
    }
  }

  const scan = useCallback(async () => {
    setScanning(true)
    setError(null)
    setResults(null)
    try {
      const p = await apiFetch<Preview>('/sync/preview', { method: 'POST', body: '{}' })
      setPreview(p)
      // Default: tick only what is missing on a target. "different" = overwrite, never pre-ticked.
      const init = new Set<string>()
      for (const it of p.items) for (const [nid, st] of Object.entries(it.nodes)) if (st === 'missing') init.add(keyOf(nid, it))
      setChecked(init)
      loadSettings()
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    } finally {
      setScanning(false)
    }
  }, [loadSettings])

  const setKeep = async (on: boolean) => {
    try {
      setSettings(await apiFetch<SyncSettings>('/sync/settings', { method: 'PUT', body: JSON.stringify({ keepMirrorConfigInSync: on, confirm: on }) }))
      setConfirmEnable(false)
      loadAudit()
      loadAuto()
    } catch (e) {
      setConfirmEnable(false)
      setError(e instanceof Error ? e.message : String(e))
    }
  }

  const nodes = useMemo(() => (preview?.nodes ?? []).filter((n) => n.ok), [preview])
  const visible = useMemo(() => {
    const needle = search.toLowerCase()
    return (preview?.items ?? []).filter((it) => {
      if (category && it.category !== category) return false
      if (needle && !it.key.toLowerCase().includes(needle)) return false
      const sts = nodes.map((n) => it.nodes[n.id])
      if (statusFilter) return sts.includes(statusFilter)
      return sts.some((s) => s !== 'identical') // identical everywhere = nothing to decide, hidden unless asked for
    })
  }, [preview, nodes, category, statusFilter, search])

  const counts = useMemo(() => {
    const c: Record<string, Record<Status, number>> = {}
    for (const n of nodes) c[n.id] = { missing: 0, different: 0, identical: 0, deleted: 0, pending: 0 }
    for (const it of preview?.items ?? []) for (const n of nodes) if (it.nodes[n.id]) c[n.id][it.nodes[n.id]]++
    return c
  }, [preview, nodes])

  const selection = useMemo(() => {
    const sel: { nodeId: string; category: string; key: string; status: Status }[] = []
    for (const it of preview?.items ?? [])
      for (const n of nodes) if (it.nodes[n.id] && it.nodes[n.id] !== 'pending' && checked.has(keyOf(n.id, it))) sel.push({ nodeId: n.id, category: it.category, key: it.key, status: it.nodes[n.id] })
    return sel
  }, [preview, nodes, checked])

  const toggle = (k: string, on: boolean) =>
    setChecked((s) => {
      const next = new Set(s)
      if (on) next.add(k)
      else next.delete(k)
      return next
    })
  // select-all for one (target, category) over the rows currently shown
  const toggleColumn = (nodeId: string, cat: string, on: boolean) =>
    setChecked((s) => {
      const next = new Set(s)
      for (const it of visible) {
        if (it.category !== cat || !it.nodes[nodeId] || it.nodes[nodeId] === 'identical' || it.nodes[nodeId] === 'pending') continue
        if (on) next.add(keyOf(nodeId, it))
        else next.delete(keyOf(nodeId, it))
      }
      return next
    })

  const apply = async () => {
    setApplying(true)
    try {
      const r = await apiFetch<{ results: ApplyResult[] }>('/sync/apply', {
        method: 'POST',
        body: JSON.stringify({ confirm: true, items: selection.map(({ nodeId, category, key }) => ({ nodeId, category, key })) }),
      })
      setConfirmApply(false)
      await scan()
      setResults(r.results)
      loadAudit()
    } catch (e) {
      setConfirmApply(false)
      setError(e instanceof Error ? e.message : String(e))
    } finally {
      setApplying(false)
    }
  }

  const header = (
    <PageHeader
      breadcrumb="Mirror / Config Sync"
      title="Mirror Config Sync"
      description="Copy users, roles, web applications, SSL configurations and more from the primary to the other members. Nothing is written until you confirm. What was synced from this primary and has since been deleted here is deleted on the members too; objects only a member has are never touched."
    />
  )
  if (!settings) return <>{header}{error ? <Err>{error}</Err> : <div className="card" style={{ padding: 18, fontSize: 13 }}>Loading…</div>}</>

  const isPrimary = Boolean(settings.isPrimary)
  const overwrites = selection.filter((s) => s.status === 'different').length
  const deletions = selection.filter((s) => s.status === 'deleted').length
  const perNode = (id: string) => selection.filter((s) => s.nodeId === id)
  const shown = visible.slice(0, 500)
  const groups = [...new Set(shown.map((i) => i.category))]

  return (
    <>
      {header}
      {error && <Err>{error}</Err>}

      <div className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 10 }}>
        <label style={{ display: 'flex', gap: 10, alignItems: 'center', fontSize: 14, fontWeight: 500 }}>
          <input
            type="checkbox"
            checked={Boolean(settings.keepMirrorConfigInSync)}
            disabled={!isPrimary && !settings.keepMirrorConfigInSync}
            onChange={(e) => (e.target.checked ? setConfirmEnable(true) : setKeep(false))}
          />
          Keep mirror member configuration up to date
        </label>
        <span style={{ fontSize: 12.5, color: 'var(--text-dim)' }}>
          Off by default. While it is on, the primary copies every new or changed item (users, roles, resources, web applications, SSL/TLS configurations with their certificate files, X.509, namespaces, databases configuration, mappings, tasks) to the other members automatically, without asking again. Nothing is ever deleted on a member.
          {!isPrimary && ` This member is ${settings.role || 'not a mirror member'}: the setting can only be enabled on the mirror primary.`}
        </span>
      </div>

      {settings.keepMirrorConfigInSync ? (
        <div className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 10 }}>
          <div style={{ fontSize: 13.5, fontWeight: 500 }}>Automatic sync</div>
          {auto && !auto.activeHere && (
            <span style={{ fontSize: 13, color: 'var(--text-dim)' }}>
              This member is {auto.role || 'not a mirror member'}: automatic sync only runs on the mirror primary (it takes over here after a failover).
            </span>
          )}
          {auto && (
            <>
              <div style={{ display: 'flex', gap: 14, flexWrap: 'wrap', alignItems: 'center', fontSize: 13 }}>
                <span>
                  Task: {auto.taskExists ? (auto.taskSuspended ? 'suspended' : 'scheduled') : 'not created'}
                  {auto.running && <b> · running now</b>}
                </span>
                <span>Last run: {auto.lastRun.startUTC ? `${auto.lastRun.startUTC} UTC (${auto.lastRun.trigger})` : 'never'}</span>
                <span>Next run: {auto.nextRunUTC ? `${auto.nextRunUTC} UTC` : '-'}</span>
                {auto.lastRun.startUTC && (
                  <span style={{ color: auto.lastRun.ok ? 'var(--accent-text)' : 'var(--danger)' }}>
                    {auto.lastRun.applied} applied, {auto.lastRun.failed} failed
                  </span>
                )}
                <span style={{ flex: 1 }} />
                <label style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
                  Every
                  <input
                    aria-label="Interval in seconds"
                    type="number"
                    min={auto.minIntervalSeconds}
                    value={intervalInput}
                    onChange={(e) => setIntervalInput(e.target.value)}
                    style={{ ...select, width: 80 }}
                  />
                  s
                </label>
                <button className="btn" onClick={saveInterval} disabled={Number(intervalInput) === auto.intervalSeconds}>
                  Save interval
                </button>
                <button className="btn btn-primary" onClick={syncNow} disabled={!auto.activeHere || syncingNow || auto.running}>
                  Sync now
                </button>
              </div>
              {(auto.lastRun.errors ?? []).map((er, i) => (
                <Err key={i}>{er}</Err>
              ))}
              {(auto.lastRun.nodes ?? []).length > 0 && (
                <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12.5 }}>
                  <thead>
                    <tr style={{ textAlign: 'left', color: 'var(--text-dim)' }}>
                      <th style={{ padding: '4px 8px' }}>Member</th>
                      <th style={{ padding: '4px 8px' }}>Last result</th>
                      <th style={{ padding: '4px 8px' }}>Extra on member (not deleted)</th>
                      <th style={{ padding: '4px 8px' }}>Waiting for a database</th>
                    </tr>
                  </thead>
                  <tbody>
                    {(auto.lastRun.nodes ?? []).map((n) => (
                      <tr key={n.id} style={{ borderTop: '1px solid var(--border)', verticalAlign: 'top' }}>
                        <td style={{ padding: '5px 8px' }}>
                          {n.memberName || n.hostname} {n.role && `(${n.role})`}
                        </td>
                        <td style={{ padding: '5px 8px', color: n.ok && n.failed === 0 ? 'var(--accent-text)' : 'var(--danger)' }}>
                          {n.ok ? `${n.applied} applied, ${n.failed} failed` : 'skipped'}
                          {n.errors.map((er, i) => (
                            <div key={i} style={{ color: 'var(--danger)' }}>
                              {er}
                            </div>
                          ))}
                        </td>
                        <td className="mono" style={{ padding: '5px 8px', wordBreak: 'break-all' }}>
                          {(n.extraItems ?? []).length === 0
                            ? '-'
                            : (n.extraItems ?? []).slice(0, 30).map((x) => `${CATEGORY[x.category] ?? x.category}: ${x.key.replace('|', ' › ')}`).join('; ') + ((n.extraItems ?? []).length > 30 ? ` … (+${(n.extraItems ?? []).length - 30})` : '')}
                        </td>
                        <td className="mono" style={{ padding: '5px 8px', wordBreak: 'break-all' }}>
                          {(n.pending ?? []).length === 0
                            ? '-'
                            : (n.pending ?? []).slice(0, 20).map((x, i) => (
                                <div key={i}>
                                  {CATEGORY[x.category] ?? x.category}: {x.key.replace('|', ' › ')} <span style={{ color: 'var(--text-dim)' }}>({x.reason})</span>
                                </div>
                              ))}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              )}
            </>
          )}
        </div>
      ) : null}

      {isPrimary && (
        <div className="card" style={{ padding: 18, display: 'flex', gap: 12, alignItems: 'center', flexWrap: 'wrap' }}>
          <span style={{ fontSize: 13 }}>
            <b>Source:</b> this primary ({settings.memberName}) &rarr; <b>targets:</b> the registered nodes (HCMP / Instances).
          </span>
          <span style={{ flex: 1 }} />
          {settings.lastFullScanUTC && <span style={{ fontSize: 12, color: 'var(--text-faint)' }}>Last scan {settings.lastFullScanUTC} UTC</span>}
          <button className="btn btn-primary" onClick={scan} disabled={scanning}>
            {scanning ? 'Scanning…' : preview ? 'Rescan' : 'Scan and preview'}
          </button>
        </div>
      )}

      {preview && (
        <>
          <div className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 10 }}>
            <div style={{ fontSize: 13.5, fontWeight: 500 }}>
              Source: {preview.primary.memberName} (Primary) &mdash; nothing is ever written to the primary.
            </div>
            {preview.nodes.map((n) => (
              <div key={n.id} style={{ fontSize: 13, display: 'flex', gap: 14, flexWrap: 'wrap' }}>
                <b>
                  Target {n.memberName || n.hostname} ({n.role})
                </b>
                {n.ok ? (
                  <>
                    <StatusPill pill tone="success">{counts[n.id].missing} new</StatusPill>
                    <StatusPill pill tone="warning">{counts[n.id].different} different</StatusPill>
                    <StatusPill pill tone="neutral">{counts[n.id].identical} identical</StatusPill>
                    {counts[n.id].deleted > 0 && <StatusPill pill tone="danger">{counts[n.id].deleted} deleted on primary</StatusPill>}
                    {counts[n.id].pending > 0 && <StatusPill pill tone="neutral">{counts[n.id].pending} waiting for a database</StatusPill>}
                    {n.extra > 0 && <StatusPill pill tone="neutral">{n.extra} extra on target</StatusPill>}
                    <span>{perNode(n.id).length} selected</span>
                  </>
                ) : (
                  <span style={{ color: 'var(--danger)' }}>skipped: {n.error}</span>
                )}
              </div>
            ))}
          </div>

          <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap', alignItems: 'center' }}>
            <select aria-label="Category" value={category} onChange={(e) => setCategory(e.target.value)} style={select}>
              <option value="">All categories</option>
              {Object.entries(CATEGORY).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
            <select aria-label="Status" value={statusFilter} onChange={(e) => setStatusFilter(e.target.value as typeof statusFilter)} style={select}>
              <option value="">Missing and different</option>
              <option value="missing">Missing only</option>
              <option value="different">Different only</option>
              <option value="deleted">Deleted on primary only</option>
              <option value="pending">Waiting for a database only</option>
              <option value="identical">Include identical</option>
            </select>
            <input placeholder="Filter by name…" value={search} onChange={(e) => setSearch(e.target.value)} style={{ ...select, minWidth: 200 }} />
            <span style={{ flex: 1 }} />
            <button
              className="btn"
              onClick={() => {
                const s = new Set<string>()
                for (const it of preview.items) for (const [nid, st] of Object.entries(it.nodes)) if (st === 'missing') s.add(keyOf(nid, it))
                setChecked(s)
              }}
            >
              Select all missing
            </button>
            <button className="btn" onClick={() => setChecked(new Set())}>
              Clear selection
            </button>
          </div>

          <div className="card" style={{ padding: 0, overflow: 'auto' }}>
            {groups.length === 0 && <div style={{ padding: 18, fontSize: 13, color: 'var(--text-dim)' }}>Nothing to show: every member matches the primary for the current filter.</div>}
            {groups.length > 0 && (
              <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 13 }}>
                <thead>
                  <tr style={{ textAlign: 'left', color: 'var(--text-dim)' }}>
                    <th style={{ padding: '10px 14px' }}>Item on the primary</th>
                    {nodes.map((n) => (
                      <th key={n.id} style={{ padding: '10px 14px', whiteSpace: 'nowrap' }}>
                        Write to {n.memberName || n.hostname}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {groups.map((cat) => {
                    const rows = shown.filter((i) => i.category === cat)
                    return [
                      <tr key={cat} style={{ background: 'var(--surface-tint)' }}>
                        <td style={{ padding: '8px 14px', fontWeight: 500 }}>
                          {CATEGORY[cat] ?? cat} <span style={{ color: 'var(--text-faint)', fontWeight: 400 }}>({rows.length})</span>
                        </td>
                        {nodes.map((n) => {
                          const sel = rows.filter((r) => r.nodes[n.id] && r.nodes[n.id] !== 'identical' && r.nodes[n.id] !== 'pending')
                          const all = sel.length > 0 && sel.every((r) => checked.has(keyOf(n.id, r)))
                          return (
                            <td key={n.id} style={{ padding: '8px 14px' }}>
                              {sel.length > 0 && (
                                <label style={{ fontSize: 12, display: 'flex', gap: 6, alignItems: 'center' }}>
                                  <input type="checkbox" checked={all} onChange={(e) => toggleColumn(n.id, cat, e.target.checked)} />
                                  select all ({sel.length})
                                </label>
                              )}
                            </td>
                          )
                        })}
                      </tr>,
                      ...rows.map((it) => (
                        <tr key={cat + it.key} style={{ borderTop: '1px solid var(--border)' }}>
                          <td className="mono" style={{ padding: '8px 14px', wordBreak: 'break-all' }}>
                            {it.key.replace('|', ' › ')}
                          </td>
                          {nodes.map((n) => {
                            const st = it.nodes[n.id]
                            const k = keyOf(n.id, it)
                            return (
                              <td key={n.id} style={{ padding: '8px 14px' }}>
                                {!st ? null : st === 'identical' ? (
                                  <StatusPill tone="neutral">identical</StatusPill>
                                ) : st === 'pending' ? (
                                  <div title={it.pending?.[n.id]}>
                                    <StatusPill tone="neutral">waiting: not applied yet</StatusPill>
                                    <div style={{ fontSize: 11.5, color: 'var(--text-dim)' }}>{it.pending?.[n.id]}</div>
                                  </div>
                                ) : (
                                  <label style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
                                    <input
                                      type="checkbox"
                                      checked={checked.has(k)}
                                      onChange={(e) => toggle(k, e.target.checked)}
                                      aria-label={`${st === 'missing' ? 'Create' : st === 'deleted' ? 'Delete' : 'Overwrite'} ${it.key} on ${n.memberName || n.hostname}`}
                                    />
                                    {st === 'missing' ? <StatusPill tone="success">new: will be created</StatusPill> : st === 'deleted' ? <StatusPill tone="danger">deleted on primary: will be deleted here</StatusPill> : <StatusPill tone="warning">different: will be overwritten</StatusPill>}
                                  </label>
                                )}
                                {it.actions?.[n.id] && (
                                  <div style={{ fontSize: 11.5, color: 'var(--danger)' }} title={it.actions[n.id]}>
                                    Action: {it.actions[n.id]}
                                  </div>
                                )}
                                {it.warnings[n.id] && (
                                  <div style={{ fontSize: 11.5, color: 'var(--text-dim)' }} title={it.warnings[n.id]}>
                                    Certificate/key/CA files differ or are missing: they are copied with the configuration
                                  </div>
                                )}
                              </td>
                            )
                          })}
                        </tr>
                      )),
                    ]
                  })}
                </tbody>
              </table>
            )}
            {visible.length > shown.length && <div style={{ padding: 12, fontSize: 12, color: 'var(--text-dim)' }}>Showing the first {shown.length} of {visible.length} rows: narrow the filters.</div>}
          </div>

          <div className="card" style={{ padding: 14, display: 'flex', gap: 14, alignItems: 'center', flexWrap: 'wrap', position: 'sticky', bottom: 8 }}>
            <span style={{ fontSize: 13 }}>
              {selection.length} selected
              {nodes.map((n) => ` · ${n.memberName || n.hostname}: ${perNode(n.id).length}`)}
              {overwrites > 0 && <b style={{ color: 'var(--danger)' }}> · {overwrites} overwrite existing configuration</b>}
              {deletions > 0 && <b style={{ color: 'var(--danger)' }}> · {deletions} deleted on the members</b>}
            </span>
            <span style={{ flex: 1 }} />
            <button className="btn btn-primary" disabled={selection.length === 0} onClick={() => setConfirmApply(true)}>
              Apply selected…
            </button>
          </div>
        </>
      )}

      {results && (
        <div className="card" style={{ padding: 18 }}>
          <div style={{ fontSize: 13.5, fontWeight: 500, marginBottom: 8 }}>
            Result: {results.filter((r) => r.ok).length} applied, {results.filter((r) => !r.ok && !r.pending).length} failed
            {results.some((r) => r.pending) && `, ${results.filter((r) => r.pending).length} waiting for a database`}
          </div>
          <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12.5 }}>
            <tbody>
              {results.map((r) => (
                <tr key={r.nodeId + r.category + r.key} style={{ borderTop: '1px solid var(--border)' }}>
                  <td style={{ padding: '5px 8px', color: r.ok ? 'var(--accent-text)' : r.pending ? 'var(--text-dim)' : 'var(--danger)' }}>{r.ok ? 'OK' : r.pending ? 'WAITING' : 'ERROR'}</td>
                  <td style={{ padding: '5px 8px' }}>{r.hostname}</td>
                  <td style={{ padding: '5px 8px' }}>{CATEGORY[r.category] ?? r.category}</td>
                  <td className="mono" style={{ padding: '5px 8px' }}>{r.key}</td>
                  <td style={{ padding: '5px 8px', color: 'var(--text-dim)' }}>{r.error ?? ([r.info, r.warning].filter(Boolean).join(' · ') || '')}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <div className="card" style={{ padding: 18 }}>
        <div style={{ fontSize: 13.5, fontWeight: 500, marginBottom: 8 }}>Recent sync activity</div>
        {audit.length === 0 ? (
          <span style={{ fontSize: 13, color: 'var(--text-dim)' }}>No sync activity yet.</span>
        ) : (
          <div className="table-scroll">
          <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12.5 }}>
            <tbody>
              {audit.map((a, i) => (
                <tr key={i} style={{ borderTop: '1px solid var(--border)' }}>
                  <td style={{ padding: '5px 8px', whiteSpace: 'nowrap' }}><RelTime value={a.whenUTC} /></td>
                  <td style={{ padding: '5px 8px', whiteSpace: 'nowrap' }}>{a.actor}</td>
                  <td style={{ padding: '5px 8px', whiteSpace: 'nowrap' }}>{a.message}</td>
                </tr>
              ))}
            </tbody>
          </table>
          </div>
        )}
      </div>

      {confirmEnable && (
        <Modal title="Keep mirror configuration up to date" onClose={() => setConfirmEnable(false)}>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <p style={{ margin: 0, fontSize: 14 }}>{WARNING_TEXT}</p>
            <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
              <button className="btn" onClick={() => setConfirmEnable(false)}>
                Cancel
              </button>
              <button className="btn btn-primary" onClick={() => setKeep(true)}>
                Yes, continue
              </button>
            </div>
          </div>
        </Modal>
      )}

      {confirmApply && (
        <Modal title="Write to the other members?" onClose={() => setConfirmApply(false)}>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12, fontSize: 13 }}>
            <span>
              From the primary <b>{preview?.primary.memberName}</b>, HCMP will write {selection.length} item(s):
            </span>
            {nodes.map((n) => {
              const mine = perNode(n.id)
              return (
                <div key={n.id}>
                  <b>{n.memberName || n.hostname}</b>: {mine.filter((s) => s.status === 'missing').length} created
                  {mine.some((s) => s.status === 'different') && (
                    <b style={{ color: 'var(--danger)' }}>, {mine.filter((s) => s.status === 'different').length} overwritten</b>
                  )}
                  {mine.some((s) => s.status === 'deleted') && (
                    <b style={{ color: 'var(--danger)' }}>, {mine.filter((s) => s.status === 'deleted').length} deleted</b>
                  )}
                </div>
              )
            })}
            {overwrites > 0 && <span style={{ color: 'var(--danger)' }}>Overwritten objects lose their current settings on that member.</span>}
            {deletions > 0 && <span style={{ color: 'var(--danger)' }}>Deleted objects are removed from that member (a database only loses its configuration entry; its file stays; a namespace goes with its web applications).</span>}
            <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
              <button className="btn" onClick={() => setConfirmApply(false)}>
                Cancel
              </button>
              <button className="btn btn-primary" disabled={applying} onClick={apply}>
                {applying ? 'Applying…' : 'Apply'}
              </button>
            </div>
          </div>
        </Modal>
      )}
    </>
  )
}
