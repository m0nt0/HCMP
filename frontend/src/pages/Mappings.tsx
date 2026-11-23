import { useEffect, useState, type FormEvent } from 'react'
import { DataTable } from '../components/DataTable'
import { RefInput } from '../components/RefInput'
import { PageHeader, RowMenu } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { MONO } from './pageUtil'
import { Confirm, ErrorBox, Field, H2, type Ask } from './pageBits'
import { errText } from './pageUtil'

interface MappingRow {
  name: string
  database: string
}

type MapType = 'global' | 'routine' | 'package'

const SECTIONS: { type: MapType; label: string; endpoint: string; placeholder: string }[] = [
  { type: 'global', label: 'Global mappings', endpoint: 'globals', placeholder: 'MyGlobal or MyGlobal(*)' },
  { type: 'routine', label: 'Routine mappings', endpoint: 'routines', placeholder: 'MyRoutine' },
  { type: 'package', label: 'Package mappings', endpoint: 'packages', placeholder: 'My.Package' },
]

/// System Administration / Configuration / Mappings, one namespace at a time
/// (%ZHCMP.Portal.Mappings — Config.MapGlobals/MapRoutines/MapPackages).
export function MappingsPage() {
  const [namespace, setNamespace] = useState('USER')
  const [appliedNamespace, setAppliedNamespace] = useState('USER')

  return (
    <>
      <PageHeader
        breadcrumb="System Administration / Configuration / Mappings"
        title="Namespace Mappings"
        description="Which database serves each global, routine and package of one namespace."
      />

      <form
        onSubmit={(e) => {
          e.preventDefault()
          setAppliedNamespace(namespace)
        }}
        className="card"
        style={{ padding: 16, display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap' }}
      >
        <Field label="Namespace" id="mapns">
          <RefInput id="mapns" kind="namespace" value={namespace} onChange={setNamespace} className="input mono" />
        </Field>
        <button type="submit" className="btn btn-primary">
          Load
        </button>
      </form>

      {SECTIONS.map((s) => (
        <MappingSection key={s.type} namespace={appliedNamespace} section={s} />
      ))}
    </>
  )
}

function MappingSection({
  namespace,
  section,
}: {
  namespace: string
  section: { type: MapType; label: string; endpoint: string; placeholder: string }
}) {
  const lockConfig = useLock('HCMP_Config')
  const [rows, setRows] = useState<MappingRow[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [name, setName] = useState('')
  const [database, setDatabase] = useState('')
  const [busy, setBusy] = useState(false)
  const [ask, setAsk] = useState<Ask | null>(null)

  const load = () => {
    setError(null)
    apiFetch<MappingRow[]>(`/mappings/${encodeURIComponent(namespace)}/${section.endpoint}`)
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }

  useEffect(load, [namespace, section.endpoint])

  const add = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    try {
      await apiFetch('/mappings', {
        method: 'POST',
        body: JSON.stringify({ namespace, type: section.type, name, database }),
      })
      setName('')
      setDatabase('')
      load()
    } catch (err) {
      setError(errText(err))
    } finally {
      setBusy(false)
    }
  }

  const remove = (row: MappingRow) =>
    setAsk({
      title: `Remove mapping "${row.name}"?`,
      body: (
        <>
          <span className="mono">{row.name}</span> in <span className="mono">{namespace}</span> stops being served from <span className="mono">{row.database}</span>; the
          namespace falls back to its default database for it. Data is not deleted.
        </>
      ),
      label: 'Remove mapping',
      run: async () => {
        await apiFetch(`/mappings/${section.type}/${encodeURIComponent(namespace)}/${encodeURIComponent(row.name)}`, { method: 'DELETE' })
        load()
      },
    })

  const id = `map-${section.type}`
  return (
    <section style={{ display: 'flex', flexDirection: 'column', gap: 10 }} aria-label={section.label}>
      <H2>{section.label}</H2>
      <ErrorBox text={error} />
      {rows && (
        <DataTable
          columns={[
            { key: 'name', label: 'Name', mono: true },
            { key: 'database', label: 'Database', mono: true },
          ]}
          rows={rows}
          rowKey={(r) => r.name}
          renderActions={(row) => (
            <RowMenu label={`Actions for ${row.name}`}>
              <button role="menuitem" className="menu-danger" onClick={() => remove(row)} {...lockConfig}>
                Remove…
              </button>
            </RowMenu>
          )}
        />
      )}
      <form onSubmit={add} className="card" style={{ display: 'flex', gap: 12, padding: 14, alignItems: 'flex-end', flexWrap: 'wrap' }}>
        <Field label="Name" id={`${id}-name`} grow>
          <input id={`${id}-name`} placeholder={section.placeholder} value={name} onChange={(e) => setName(e.target.value)} required className="input mono" style={MONO} />
        </Field>
        <Field label="Database" id={`${id}-db`}>
          <RefInput id={`${id}-db`} kind="database" value={database} onChange={setDatabase} required className="input mono" />
        </Field>
        <button type="submit" className="btn btn-primary" disabled={busy} {...lockConfig}>
          Add mapping
        </button>
      </form>
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </section>
  )
}
