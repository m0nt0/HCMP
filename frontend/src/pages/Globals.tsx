import { useEffect, useState, type CSSProperties } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { Modal } from '../components/Modal'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

interface GlobalRow {
  name: string
  hasData: string
  hasSubscripts: string
  journal: string
  location: string
}

interface NamespaceRow {
  name: string
}

interface GlobalNode {
  ref: string
  value: string
}

interface BrowseResult {
  nodes: GlobalNode[]
  lastNode: string
  atEnd: boolean
}

/// System Explorer / Globals. List via %SYS.GlobalQuery:NameSpaceList; drill into a global to
/// browse/edit/kill its nodes via %Library.Global:Get and %Studio.Global:Set/Kill
/// (IMPHC.Portal.Globals — same mechanisms the real portal's global viewer/editor use).
export function GlobalsPage() {
  const [namespaces, setNamespaces] = useState<string[]>([])
  const [namespace, setNamespace] = useState('USER')
  const [mask, setMask] = useState('*')
  const [rows, setRows] = useState<GlobalRow[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [browsing, setBrowsing] = useState<string | null>(null)

  useEffect(() => {
    apiFetch<NamespaceRow[]>('/namespaces')
      .then((ns) => setNamespaces(ns.map((r) => r.name)))
      .catch(() => setNamespaces([]))
  }, [])

  const load = () => {
    setError(null)
    const params = new URLSearchParams({ namespace, mask })
    apiFetch<GlobalRow[]>(`/globals?${params}`)
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [namespace]) // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>System Explorer / Globals</div>
      <h1 style={{ fontSize: 24, marginBottom: 6 }}>Globals</h1>
      <p style={{ margin: '0 0 16px', fontSize: 13, color: 'var(--text-dim)', maxWidth: 640 }}>
        Browse globals by namespace, then drill into one to view, edit or kill individual nodes.
      </p>

      <div className="card" style={{ padding: 14, marginBottom: 14, display: 'flex', gap: 10, alignItems: 'flex-end' }}>
        <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
          <label style={{ fontSize: 11, color: 'var(--text-dim)' }}>Namespace</label>
          <select value={namespace} onChange={(e) => setNamespace(e.target.value)} style={inputStyle}>
            {namespaces.map((ns) => (
              <option key={ns} value={ns}>
                {ns}
              </option>
            ))}
          </select>
        </div>
        <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
          <label style={{ fontSize: 11, color: 'var(--text-dim)' }}>Name mask</label>
          <input value={mask} onChange={(e) => setMask(e.target.value)} placeholder="* or MyApp*" style={{ ...inputStyle, width: 200 }} />
        </div>
        <button className="btn btn-primary" onClick={load}>
          Search
        </button>
      </div>

      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>{error}</span>
        </div>
      )}
      {rows && (
        <DataTable
          columns={[
            { key: 'name', label: 'Global', mono: true },
            { key: 'hasData', label: 'Has Data' },
            { key: 'hasSubscripts', label: 'Has Subscripts' },
            { key: 'journal', label: 'Journaled' },
          ]}
          rows={rows}
          rowKey={(r) => r.name}
          renderActions={(row) => (
            <button className="btn" style={{ padding: '4px 10px', fontSize: 12 }} onClick={() => setBrowsing(row.name)}>
              Browse
            </button>
          )}
        />
      )}

      {browsing && <GlobalBrowseModal namespace={namespace} globalName={browsing} onClose={() => setBrowsing(null)} />}
    </>
  )
}

function GlobalBrowseModal({ namespace, globalName, onClose }: { namespace: string; globalName: string; onClose: () => void }) {
  const lockOperate = useLock('IMPHC_Operate')
  const [nodes, setNodes] = useState<GlobalNode[]>([])
  const [lastNode, setLastNode] = useState('')
  const [atEnd, setAtEnd] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [editing, setEditing] = useState<{ ref: string; value: string } | null>(null)

  const fetchPage = (from: string) => {
    const params = new URLSearchParams({ namespace, ref: from || `^${globalName}`, lastNode: from, maxRows: '50' })
    apiFetch<BrowseResult>(`/globals/browse?${params}`)
      .then((res) => {
        setNodes((prev) => (from ? [...prev, ...res.nodes] : res.nodes))
        setLastNode(res.lastNode)
        setAtEnd(res.atEnd)
      })
      .catch((err: Error) => setError(err.message))
  }
  useEffect(() => fetchPage(''), []) // eslint-disable-line react-hooks/exhaustive-deps

  const save = async () => {
    if (!editing) return
    try {
      const params = new URLSearchParams({ namespace, ref: editing.ref })
      await apiFetch(`/globals/node?${params}`, { method: 'PUT', body: JSON.stringify({ value: editing.value }) })
      setEditing(null)
      setNodes([])
      fetchPage('')
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  const kill = async (ref: string) => {
    if (!confirm(`Kill node "${ref}" (and any subnodes)? This cannot be undone.`)) return
    try {
      const params = new URLSearchParams({ namespace, ref, killSubtree: '1' })
      await apiFetch(`/globals/node?${params}`, { method: 'DELETE' })
      setNodes([])
      fetchPage('')
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <Modal title={`^${globalName}`} onClose={onClose}>
      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          {error}
        </div>
      )}
      <div style={{ maxHeight: '50vh', overflow: 'auto', fontFamily: 'var(--mono)', fontSize: 12 }}>
        {nodes.map((n) => (
          <div
            key={n.ref}
            style={{ display: 'flex', justifyContent: 'space-between', gap: 8, padding: '4px 0', borderBottom: '1px solid var(--border)' }}
          >
            <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{n.ref} = {n.value}</span>
            <span style={{ flexShrink: 0, display: 'flex', gap: 6 }}>
              <button className="btn" style={{ padding: '2px 8px', fontSize: 11 }} onClick={() => setEditing({ ref: n.ref, value: n.value })} {...lockOperate}>
                Edit
              </button>
              <button className="btn" style={{ padding: '2px 8px', fontSize: 11, color: 'var(--danger)' }} onClick={() => kill(n.ref)} {...lockOperate}>
                Kill
              </button>
            </span>
          </div>
        ))}
        {nodes.length === 0 && !error && <p style={{ color: 'var(--text-dim)' }}>No nodes.</p>}
      </div>
      {!atEnd && (
        <button className="btn" style={{ marginTop: 10 }} onClick={() => fetchPage(lastNode)}>
          Load more
        </button>
      )}

      {editing && (
        <div style={{ marginTop: 14, borderTop: '1px solid var(--border)', paddingTop: 14 }}>
          <label style={{ fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' }}>{editing.ref}</label>
          <textarea
            value={editing.value}
            onChange={(e) => setEditing({ ...editing, value: e.target.value })}
            rows={3}
            style={{ ...inputStyle, width: '100%', marginTop: 6, fontFamily: 'var(--mono)' }}
          />
          <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 8 }}>
            <button className="btn" onClick={() => setEditing(null)}>
              Cancel
            </button>
            <button className="btn btn-primary" onClick={save} {...lockOperate}>
              Save
            </button>
          </div>
        </div>
      )}
    </Modal>
  )
}

const inputStyle: CSSProperties = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '7px 9px',
  color: 'var(--text)',
}
