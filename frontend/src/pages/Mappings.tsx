import { useEffect, useState, type FormEvent } from 'react'
import { InfoIcon } from '../components/icons'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

interface MappingRow {
  name: string
  database: string
}

type MapType = 'global' | 'routine' | 'package'

const SECTIONS: { type: MapType; label: string; endpoint: string; placeholder: string }[] = [
  { type: 'global', label: 'Global Mappings', endpoint: 'globals', placeholder: 'MyGlobal or MyGlobal(*)' },
  { type: 'routine', label: 'Routine Mappings', endpoint: 'routines', placeholder: 'MyRoutine' },
  { type: 'package', label: 'Package Mappings', endpoint: 'packages', placeholder: 'My.Package' },
]

/// System Administration / Configuration / Mappings, one namespace at a time
/// (IMPHC.Portal.Mappings — Config.MapGlobals/MapRoutines/MapPackages).
export function MappingsPage() {
  const [namespace, setNamespace] = useState('USER')
  const [appliedNamespace, setAppliedNamespace] = useState('USER')

  return (
    <>
      <div>
        <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>
          System Administration / Configuration / Mappings
        </div>
        <h1 style={{ fontSize: 24 }}>Namespace Mappings</h1>
        <p style={{ margin: '6px 0 0', fontSize: 13, color: 'var(--text-dim)', maxWidth: 640 }}>
          Global, routine, and package mappings for a single namespace at a time.
        </p>
      </div>

      <form
        onSubmit={(e) => {
          e.preventDefault()
          setAppliedNamespace(namespace)
        }}
        className="card"
        style={{ padding: 16, display: 'flex', gap: 12, alignItems: 'flex-end', width: 'fit-content' }}
      >
        <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
          <label htmlFor="mapns" style={{ fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' }}>
            Namespace
          </label>
          <input id="mapns" value={namespace} onChange={(e) => setNamespace(e.target.value)} style={inputStyle} className="mono" />
        </div>
        <button type="submit" className="btn">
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
  const lockConfig = useLock('IMPHC_Config')
  const [rows, setRows] = useState<MappingRow[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [name, setName] = useState('')
  const [database, setDatabase] = useState('')
  const [busy, setBusy] = useState(false)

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
      setError(err instanceof Error ? err.message : String(err))
    } finally {
      setBusy(false)
    }
  }

  const remove = async (row: MappingRow) => {
    if (!confirm(`Remove mapping "${row.name}"?`)) return
    try {
      await apiFetch(`/mappings/${section.type}/${encodeURIComponent(namespace)}/${encodeURIComponent(row.name)}`, {
        method: 'DELETE',
      })
      load()
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
      <div style={{ padding: '14px 18px', fontSize: 13.5, fontWeight: 500 }}>{section.label}</div>
      {error && (
        <div className="callout" style={{ margin: '0 18px 14px', background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>{error}</span>
        </div>
      )}
      {rows && (
        <table>
          <thead>
            <tr>
              <th>Name</th>
              <th>Database</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.name}>
                <td className="mono">{r.name}</td>
                <td className="mono">{r.database}</td>
                <td style={{ textAlign: 'right' }}>
                  <button className="btn" style={{ padding: '4px 10px', fontSize: 12, color: 'var(--danger)' }} onClick={() => remove(r)} {...lockConfig}>
                    Delete
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <form onSubmit={add} style={{ display: 'flex', gap: 8, padding: 14, borderTop: '0.5px solid var(--border)' }}>
        <input
          placeholder={section.placeholder}
          value={name}
          onChange={(e) => setName(e.target.value)}
          required
          className="mono"
          style={{ ...inputStyle, flex: 1 }}
        />
        <input
          placeholder="Database"
          value={database}
          onChange={(e) => setDatabase(e.target.value)}
          required
          className="mono"
          style={{ ...inputStyle, width: 160 }}
        />
        <button type="submit" className="btn btn-primary" disabled={busy} {...lockConfig}>
          Add
        </button>
      </form>
    </div>
  )
}

const inputStyle = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '8px 10px',
  color: 'var(--text)',
}
