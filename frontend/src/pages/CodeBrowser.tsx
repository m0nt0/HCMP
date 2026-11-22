import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader, RelTime, RowMenu } from '../components/ui'
import { Confirm, ErrorBox, Field, Loading, type Ask } from './pageBits'
import { errText } from './pageUtil'
import { Modal } from '../components/Modal'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

interface Item {
  name: string
  size: string
  date: string
}

interface NamespaceRow {
  name: string
}

/// Shared shell for System Explorer's Classes and Routines browsers — same
/// %Library.RoutineMgr:StudioOpenDialog mechanism underneath (IMPHC.Portal.Classes/Routines),
/// same namespace+filter+list+view-source+delete interaction, differing only in API base and copy.
function CodeBrowserPage({ area, apiBase, breadcrumb, title, description }: {
  area: string
  apiBase: string
  breadcrumb: string
  title: string
  description: string
}) {
  const lockOperate = useLock('IMPHC_Operate')
  const [namespaces, setNamespaces] = useState<string[]>([])
  const [namespace, setNamespace] = useState('USER')
  const [filter, setFilter] = useState('')
  const [rows, setRows] = useState<Item[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)
  const [source, setSource] = useState<{ name: string; text: string } | null>(null)

  useEffect(() => {
    apiFetch<NamespaceRow[]>('/namespaces')
      .then((ns) => setNamespaces(ns.map((r) => r.name)))
      .catch(() => setNamespaces([]))
  }, [])

  const load = () => {
    setError(null)
    const params = new URLSearchParams({ namespace, filter })
    apiFetch<Item[]>(`${apiBase}?${params}`)
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [namespace]) // eslint-disable-line react-hooks/exhaustive-deps

  const viewSource = async (row: Item) => {
    try {
      const params = new URLSearchParams({ namespace, name: row.name })
      const res = await apiFetch<{ name: string; source: string }>(`${apiBase}/detail?${params}`)
      setSource({ name: res.name, text: res.source })
    } catch (err) {
      setError(errText(err))
    }
  }

  const remove = (row: Item) =>
    setAsk({
      title: `Delete ${row.name}?`,
      body: (
        <>
          <span className="mono">{row.name}</span> is permanently deleted from namespace <span className="mono">{namespace}</span>. This cannot be undone.
        </>
      ),
      label: 'Delete',
      run: async () => {
        const params = new URLSearchParams({ namespace, name: row.name })
        await apiFetch(`${apiBase}/detail?${params}`, { method: 'DELETE' })
        load()
      },
    })

  return (
    <>
      <PageHeader breadcrumb={breadcrumb} title={title} description={description} />

      <form
        className="card"
        style={{ padding: 16, display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap' }}
        onSubmit={(e) => {
          e.preventDefault()
          load()
        }}
      >
        <Field label="Namespace" id={`${area}-ns`}>
          <select id={`${area}-ns`} className="input mono" value={namespace} onChange={(e) => setNamespace(e.target.value)}>
            {namespaces.map((ns) => (
              <option key={ns} value={ns}>
                {ns}
              </option>
            ))}
          </select>
        </Field>
        <Field label={namespace === '%SYS' ? 'Filter (required in %SYS: too many to list)' : 'Filter'} id={`${area}-filter`} grow>
          <input id={`${area}-filter`} className="input mono" value={filter} onChange={(e) => setFilter(e.target.value)} placeholder={`e.g. MyApp.${area}`} />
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
            { key: 'name', label: 'Name', mono: true },
            { key: 'size', label: 'Size (bytes)', mono: true },
            { key: 'date', label: 'Last modified', text: (r) => r.date || 'never', render: (r) => <RelTime value={r.date} /> },
          ]}
          rows={rows}
          rowKey={(r) => r.name}
          renderActions={(row) => (
            <RowMenu label={`Actions for ${row.name}`}>
              <button role="menuitem" onClick={() => viewSource(row)}>
                View source
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => remove(row)} {...lockOperate}>
                Delete…
              </button>
            </RowMenu>
          )}
        />
      )}
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}

      {source && (
        <Modal title={source.name} onClose={() => setSource(null)}>
          <pre className="mono" style={{ fontSize: 13, lineHeight: 1.5, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere', margin: 0, maxHeight: '60vh', overflow: 'auto' }}>
            {source.text}
          </pre>
        </Modal>
      )}
    </>
  )
}

export function ClassesPage() {
  return (
    <CodeBrowserPage
      area="Classes"
      apiBase="/classes"
      breadcrumb="System Explorer / Classes"
      title="Classes"
      description="Browse the compiled classes of a namespace and read their source."
    />
  )
}

export function RoutinesPage() {
  return (
    <CodeBrowserPage
      area="Routines"
      apiBase="/routines"
      breadcrumb="System Explorer / Routines"
      title="Routines"
      description="Browse the .mac, .int and .inc routines of a namespace, including generated code."
    />
  )
}
