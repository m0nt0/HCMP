import { useCallback, useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { Modal } from '../components/Modal'
import { apiFetch } from '../lib/apiClient'
import { useLock } from '../lib/authz'

// M17 node-level sharding (doc/plan.md section 15.13). One page = the stock portal's Sharding
// Configuration (NodelevelConfig) + its Enable / Configure / Rebalance / Settings / TableDetails dialogs.
// Detach acts on THIS instance ($SYSTEM.Cluster.Detach), so open the page on the node to detach.
interface Node {
  nodeId: number
  nodeType: string
  host: string
  port: number
  shardDatabase: string
  local: boolean
  active: boolean
  pendingRemoval: boolean
}
interface Rebalance {
  running: boolean
  status: string
  state: string
  started: string
  finished: string
  message: string
  tables: { name: string; moved: number; toMove: number; operation: string }[]
}
interface Status {
  licensed: boolean
  enabled: boolean
  maxConn: number
  clusterNamespace: string
  masterNamespace: string
  nodes: Node[]
  rebalance: Rebalance
}
interface Table {
  name: string
  owner: string
  last_compiled: string
  shard_key: string
}
const OPTIONS = ['AutoVerify', 'DropIgnoreError', 'MasterIPAddress', 'ConnectTimeout', 'MirrorConnectAttempts'] as const

const input = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '8px 10px',
  color: 'var(--text)',
} as const

function Field({ label, value, onChange, placeholder }: { label: string; value: string; onChange: (v: string) => void; placeholder?: string }) {
  return (
    <label style={{ display: 'flex', flexDirection: 'column', gap: 5, fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' }}>
      {label}
      <input style={input} value={value} placeholder={placeholder} onChange={(e) => onChange(e.target.value)} />
    </label>
  )
}

function Callout({ children, danger }: { children: string; danger?: boolean }) {
  return (
    <div className="callout" style={danger ? { background: 'var(--danger-soft)', color: 'var(--danger)' } : undefined}>
      <InfoIcon />
      <span>{children}</span>
    </div>
  )
}

export function ShardingPage() {
  const [st, setSt] = useState<Status | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [msg, setMsg] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const lock = useLock('IMPHC_Mirror') // cluster topology, same resource as mirror (Authz policy /sharding/*)
  const [tables, setTables] = useState<Table[]>([])
  const [details, setDetails] = useState<{ name: string; shards: { shard: string; rowcount: number }[] } | null>(null)
  const [confirmDetach, setConfirmDetach] = useState(false)
  const [f, setF] = useState({ maxConn: '64', clusterNamespace: 'IRISCLUSTER', masterNamespace: 'IRISDM', hostIPAddress: '', clusterUrl: '', hostName: '', timeLimit: '0' })
  const [settings, setSettings] = useState<Record<string, string>>({})

  const load = useCallback(async () => {
    try {
      const s = await apiFetch<Status>('/sharding/status')
      setSt(s)
      if (s.licensed && s.clusterNamespace) {
        setTables((await apiFetch<{ tables: Table[] }>('/sharding/tables')).tables)
        setSettings(await apiFetch<Record<string, string>>('/sharding/settings'))
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    }
  }, [])
  useEffect(() => {
    void load()
  }, [load])
  // a rebalance runs in a background job on the server: poll until it stops
  const running = st?.rebalance.running
  useEffect(() => {
    if (!running) return
    const t = setInterval(() => void load(), 2000)
    return () => clearInterval(t)
  }, [running, load])

  const act = async (path: string, body: object = {}, method = 'POST', done?: string) => {
    setBusy(true)
    setError(null)
    setMsg(null)
    try {
      await apiFetch(path, { method, body: JSON.stringify(body) })
      setMsg(done ?? 'Done.')
      await load()
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    } finally {
      setBusy(false)
    }
  }
  const set = (k: keyof typeof f) => (v: string) => setF({ ...f, [k]: v })

  const showDetails = async (name: string) => {
    try {
      setDetails({ name, ...(await apiFetch<{ shards: { shard: string; rowcount: number }[] }>('/sharding/table-details?name=' + encodeURIComponent(name))) })
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    }
  }

  const header = (
    <div>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>System Administration / Configuration</div>
      <h1 style={{ fontSize: 24 }}>Sharding</h1>
    </div>
  )
  if (!st) return <>{header}{error ? <Callout danger>{error}</Callout> : <p>Loading…</p>}</>
  if (!st.licensed) return <>{header}<Callout>Sharding is not available with the current license.</Callout></>

  const rb = st.rebalance
  const local = st.nodes.find((n) => n.local)
  const card = { padding: 18, display: 'flex', flexDirection: 'column', gap: 12, maxWidth: 640 } as const
  return (
    <>
      {header}
      {error && <Callout danger>{error}</Callout>}
      {msg && <Callout>{msg}</Callout>}

      {!st.enabled && (
        <div className="card" style={card}>
          <h2 style={{ fontSize: 16 }}>Enable sharding</h2>
          <Callout>Enables the ECP and sharding services and sets the ECP connection limit. The instance must be restarted afterwards.</Callout>
          <Field label="Maximum number of ECP connections (0-254)" value={f.maxConn} onChange={set('maxConn')} />
          <div>
            <button className="btn btn-primary" title={lock.title} disabled={lock.disabled || busy} onClick={() => act('/sharding/enable', { maxConn: +f.maxConn }, 'POST', 'Sharding enabled. Restart the instance to activate it.')}>
              Enable
            </button>
          </div>
        </div>
      )}

      {st.enabled && !st.clusterNamespace && (
        <>
          <Callout>This instance is not part of a node-level cluster. If you just enabled sharding, restart the instance before configuring.</Callout>
          <div className="card" style={card}>
            <h2 style={{ fontSize: 16 }}>Initialize a new cluster on this instance</h2>
            <Field label="Cluster namespace" value={f.clusterNamespace} onChange={set('clusterNamespace')} />
            <Field label="Master namespace" value={f.masterNamespace} onChange={set('masterNamespace')} />
            <Field label="Override hostname with IP address (optional)" value={f.hostIPAddress} onChange={set('hostIPAddress')} />
            <div>
              <button
                className="btn btn-primary"
                title={lock.title} disabled={lock.disabled || busy}
                onClick={() => act('/sharding/initialize', { clusterNamespace: f.clusterNamespace, masterNamespace: f.masterNamespace, hostIPAddress: f.hostIPAddress }, 'POST', 'Cluster initialized.')}
              >
                {busy ? 'Working…' : 'Initialize'}
              </button>
            </div>
          </div>
          <div className="card" style={card}>
            <h2 style={{ fontSize: 16 }}>Add this instance to an existing cluster (data node)</h2>
            <Field label="Cluster URL" value={f.clusterUrl} onChange={set('clusterUrl')} placeholder="IRIS://host:1972/IRISCLUSTER" />
            <Field label="Override hostname with IP address (optional)" value={f.hostName} onChange={set('hostName')} />
            <div>
              <button className="btn btn-primary" title={lock.title} disabled={lock.disabled || busy || !f.clusterUrl} onClick={() => act('/sharding/attach', { clusterUrl: f.clusterUrl, hostName: f.hostName }, 'POST', 'Attached to the cluster.')}>
                {busy ? 'Working…' : 'Attach'}
              </button>
            </div>
          </div>
        </>
      )}

      {st.clusterNamespace && (
        <>
          <div className="card" style={{ ...card, maxWidth: 'none' }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 8 }}>
              <div style={{ fontSize: 13 }}>
                Cluster namespace <b>{st.clusterNamespace}</b> · master namespace <b>{st.masterNamespace}</b> · max ECP connections {st.maxConn}
              </div>
              <div style={{ display: 'flex', gap: 8 }}>
                <button className="btn" title={lock.title} disabled={lock.disabled || busy} onClick={() => act('/sharding/verify', {}, 'POST', 'Verification completed successfully.')}>
                  Verify shards
                </button>
                <button className="btn" disabled={lock.disabled || busy || !local || local.nodeId === 1} title={lock.title ?? (local?.nodeId === 1 ? 'Node 1 cannot be detached' : 'Detach this instance')} onClick={() => setConfirmDetach(true)}>
                  Detach this node
                </button>
              </div>
            </div>
            <DataTable<Node & { status: string }>
              columns={[
                { key: 'nodeId', label: 'Node #' },
                { key: 'nodeType', label: 'Role' },
                { key: 'host', label: 'Host', mono: true },
                { key: 'port', label: 'Port' },
                { key: 'shardDatabase', label: 'Shard database' },
                { key: 'status', label: 'Status' },
              ]}
              rows={st.nodes.map((n) => ({ ...n, status: (n.pendingRemoval ? 'pending removal' : n.active ? 'active' : 'inactive') + (n.local ? ' (this instance)' : '') }))}
              rowKey={(n) => String(n.nodeId)}
            />
          </div>

          <div className="card" style={{ ...card, maxWidth: 'none' }}>
            <h2 style={{ fontSize: 16 }}>Rebalance</h2>
            <div style={{ display: 'flex', gap: 8, alignItems: 'flex-end' }}>
              <Field label="Time limit in seconds (0 = unlimited)" value={f.timeLimit} onChange={set('timeLimit')} />
              <button className="btn btn-primary" title={lock.title} disabled={lock.disabled || busy || rb.running} onClick={() => act('/sharding/rebalance', { timeLimit: +f.timeLimit }, 'POST', 'Rebalance started in the background.')}>
                Rebalance
              </button>
            </div>
            <div style={{ fontSize: 13 }}>
              {rb.running ? 'Running… ' : rb.status ? `Last run: ${rb.status}${rb.finished ? ' at ' + rb.finished : ''}. ` : 'Not run yet. '}
              {rb.state && `State: ${rb.state}.`}
              {rb.message && <span style={{ color: 'var(--danger)' }}> {rb.message}</span>}
            </div>
            {rb.tables.length > 0 && (
              <DataTable<Rebalance['tables'][number]>
                columns={[{ key: 'name', label: 'Table', mono: true }, { key: 'operation', label: 'Operation' }, { key: 'moved', label: 'Buckets moved' }, { key: 'toMove', label: 'Buckets to move' }]}
                rows={rb.tables}
                rowKey={(t) => t.name}
              />
            )}
          </div>

          <div className="card" style={{ ...card, maxWidth: 'none' }}>
            <h2 style={{ fontSize: 16 }}>Sharded tables</h2>
            <DataTable<Table>
              columns={[{ key: 'name', label: 'Table', mono: true }, { key: 'owner', label: 'Owner' }, { key: 'last_compiled', label: 'Last compiled' }, { key: 'shard_key', label: 'Shard key' }]}
              rows={tables}
              rowKey={(t) => t.name}
              renderActions={(t) => (
                <button className="btn" onClick={() => void showDetails(t.name)}>
                  Details
                </button>
              )}
            />
          </div>

          <div className="card" style={card}>
            <h2 style={{ fontSize: 16 }}>Advanced settings</h2>
            {OPTIONS.map((o) => (
              <Field key={o} label={o} value={String(settings[o] ?? '')} onChange={(v) => setSettings({ ...settings, [o]: v })} />
            ))}
            <div>
              <button className="btn btn-primary" title={lock.title} disabled={lock.disabled || busy} onClick={() => act('/sharding/settings', settings, 'PUT', 'Settings saved.')}>
                Save
              </button>
            </div>
          </div>
        </>
      )}

      {details && (
        <Modal title={`Rows per shard: ${details.name}`} onClose={() => setDetails(null)}>
          <DataTable<{ shard: string; rowcount: number }>
            columns={[{ key: 'shard', label: 'Shard' }, { key: 'rowcount', label: 'Rows' }]}
            rows={details.shards}
            rowKey={(r) => r.shard}
          />
        </Modal>
      )}
      {confirmDetach && (
        <Modal title="Detach this node" onClose={() => setConfirmDetach(false)}>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <p style={{ margin: 0, fontSize: 13 }}>
              This instance leaves the cluster. With sharded tables it is only flagged for removal; its data moves to the other shards at the next rebalance run on node 1.
            </p>
            <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
              <button className="btn" onClick={() => setConfirmDetach(false)}>
                Cancel
              </button>
              <button
                className="btn btn-primary"
                title={lock.title} disabled={lock.disabled || busy}
                onClick={() => {
                  setConfirmDetach(false)
                  void act('/sharding/detach', { confirm: true }, 'POST', 'Node detached.')
                }}
              >
                Detach
              </button>
            </div>
          </div>
        </Modal>
      )}
    </>
  )
}
