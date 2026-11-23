import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader, RowMenu } from '../components/ui'
import { Confirm, ErrorBox, Field, Loading, YesNo, type Ask } from './pageBits'
import { MONO, errText, isYes } from './pageUtil'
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
/// (%ZHCMP.Portal.Globals — same mechanisms the real portal's global viewer/editor use).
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
      <PageHeader
        breadcrumb="System Explorer / Globals"
        title="Globals"
        description="Browse the globals of a namespace, then open one to view, edit or kill its nodes."
      />

      <form
        className="card"
        style={{ padding: 16, display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap' }}
        onSubmit={(e) => {
          e.preventDefault()
          load()
        }}
      >
        <Field label="Namespace" id="gl-ns">
          <select id="gl-ns" className="input mono" value={namespace} onChange={(e) => setNamespace(e.target.value)}>
            {namespaces.map((ns) => (
              <option key={ns} value={ns}>
                {ns}
              </option>
            ))}
          </select>
        </Field>
        <Field label="Name mask" id="gl-mask" grow>
          <input id="gl-mask" className="input mono" value={mask} onChange={(e) => setMask(e.target.value)} placeholder="* or MyApp*" />
        </Field>
        <button type="submit" className="btn btn-primary">
          Search
        </button>
      </form>

      <ErrorBox text={error} />
      {!rows && !error && <Loading />}
      {rows && (
        <DataTable
          columns={[
            {
              key: 'name',
              label: 'Global',
              mono: true,
              text: (r) => r.name,
              render: (r) => (
                <button className="btn btn-ghost mono" style={{ padding: '0 8px', minHeight: 32, height: 32 }} onClick={() => setBrowsing(r.name)}>
                  {r.name}
                </button>
              ),
            },
            { key: 'hasData', label: 'Has data', text: (r) => (isYes(r.hasData) ? 'Yes' : 'No'), render: (r) => <YesNo value={r.hasData} /> },
            { key: 'hasSubscripts', label: 'Subscripts', text: (r) => (isYes(r.hasSubscripts) ? 'Yes' : 'No'), render: (r) => <YesNo value={r.hasSubscripts} /> },
            { key: 'journal', label: 'Journaled', text: (r) => (isYes(r.journal) ? 'Yes' : 'No'), render: (r) => <YesNo value={r.journal} /> },
          ]}
          rows={rows}
          rowKey={(r) => r.name}
          renderActions={(row) => (
            <RowMenu label={`Actions for ^${row.name}`}>
              <button role="menuitem" onClick={() => setBrowsing(row.name)}>
                Browse
              </button>
            </RowMenu>
          )}
        />
      )}

      {browsing && <GlobalBrowseModal namespace={namespace} globalName={browsing} onClose={() => setBrowsing(null)} />}
    </>
  )
}

function GlobalBrowseModal({ namespace, globalName, onClose }: { namespace: string; globalName: string; onClose: () => void }) {
  const lockOperate = useLock('HCMP_Operate')
  const [nodes, setNodes] = useState<GlobalNode[]>([])
  const [lastNode, setLastNode] = useState('')
  const [atEnd, setAtEnd] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)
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
      setError(errText(err))
    }
  }

  const kill = (ref: string) =>
    setAsk({
      title: 'Kill this node?',
      body: (
        <>
          <span className="mono" style={{ overflowWrap: 'anywhere' }}>{ref}</span> and all of its subnodes are deleted from <span className="mono">{namespace}</span>. This cannot be undone.
        </>
      ),
      label: 'Kill node',
      run: async () => {
        const params = new URLSearchParams({ namespace, ref, killSubtree: '1' })
        await apiFetch(`/globals/node?${params}`, { method: 'DELETE' })
        setNodes([])
        fetchPage('')
      },
    })

  return (
    <>
      <Modal title={`^${globalName}`} onClose={onClose} wide>
        <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          <ErrorBox text={error} />
          <div className="mono" style={{ maxHeight: '50vh', overflow: 'auto', fontSize: 13 }}>
            {nodes.map((n) => (
              <div key={n.ref} style={{ display: 'flex', justifyContent: 'space-between', gap: 8, padding: '6px 0', borderBottom: '1px solid var(--border)', alignItems: 'center' }}>
                <span style={{ overflowWrap: 'anywhere', minWidth: 0 }}>
                  {n.ref} = {n.value}
                </span>
                <span style={{ flex: 'none' }}>
                <RowMenu label={`Actions for ${n.ref}`}>
                  <button role="menuitem" onClick={() => setEditing({ ref: n.ref, value: n.value })} {...lockOperate}>
                    Edit value
                  </button>
                  <button role="menuitem" className="menu-danger" onClick={() => kill(n.ref)} {...lockOperate}>
                    Kill…
                  </button>
                </RowMenu>
                </span>
              </div>
            ))}
            {nodes.length === 0 && !error && <p className="dim">No nodes.</p>}
          </div>
          {!atEnd && (
            <button className="btn" style={{ alignSelf: 'flex-start' }} onClick={() => fetchPage(lastNode)}>
              Load more
            </button>
          )}

          {editing && (
            <div style={{ borderTop: '1px solid var(--border)', paddingTop: 14, display: 'flex', flexDirection: 'column', gap: 10 }}>
              <Field label={editing.ref} id="gl-edit">
                <textarea
                  id="gl-edit"
                  value={editing.value}
                  onChange={(e) => setEditing({ ...editing, value: e.target.value })}
                  rows={3}
                  className="input mono"
                  style={{ ...MONO, height: 'auto', padding: 10 }}
                />
              </Field>
              <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
                <button className="btn" onClick={() => setEditing(null)}>
                  Cancel
                </button>
                <button className="btn btn-primary" onClick={save} {...lockOperate}>
                  Save
                </button>
              </div>
            </div>
          )}
        </div>
      </Modal>
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </>
  )
}
