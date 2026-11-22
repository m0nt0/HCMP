import { useEffect, useState, type CSSProperties } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { Modal } from '../components/Modal'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

/// Generic editor for the CPF-file-backed `Config.*` singleton areas (IMPHC.Portal.ConfigSingleton)
/// — Memory and Startup, ECP, Journal, Cluster, the "Advanced" settings bucket, Telnet. Every
/// property comes back from the backend already as a flat key→value object; rather than hand-write
/// a field list per area (a dozen+ properties each, several dozen for the bigger ones), every key
/// gets a text input generically. Boolean/Integer CPF fields are plain 0/1 or numbers here, not
/// JSON booleans, so a text input handles all of them without per-field type metadata.
export function ConfigSingletonPage({ area, title, breadcrumb, description }: { area: string; title: string; breadcrumb: string; description?: string }) {
  const lockConfig = useLock('IMPHC_Config')
  const [values, setValues] = useState<Record<string, unknown> | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [saved, setSaved] = useState(false)

  useEffect(() => {
    apiFetch<Record<string, unknown>>(`/config-singleton/${area}`)
      .then(setValues)
      .catch((err: Error) => setError(err.message))
  }, [area])

  const save = async () => {
    if (!values) return
    setBusy(true)
    setError(null)
    try {
      await apiFetch(`/config-singleton/${area}`, { method: 'PUT', body: JSON.stringify(values) })
      setSaved(true)
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err))
    } finally {
      setBusy(false)
    }
  }

  return (
    <>
      <div style={{ display: 'flex', alignItems: 'flex-start', justifyContent: 'space-between' }}>
        <div>
          <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>{breadcrumb}</div>
          <h1 style={{ fontSize: 24 }}>{title}</h1>
          {description && <p style={{ margin: '6px 0 0', fontSize: 13, color: 'var(--text-dim)', maxWidth: 640 }}>{description}</p>}
        </div>
        <button className="btn btn-primary" disabled={!values || busy} onClick={save} {...lockConfig}>
          {busy ? 'Saving…' : 'Save'}
        </button>
      </div>

      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>{error}</span>
        </div>
      )}
      {saved && <div className="callout">Saved.</div>}
      {!values && !error && (
        <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 13 }}>
          Loading…
        </div>
      )}
      {values && (
        <div className="card" style={{ padding: 18 }}>
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(240px, 1fr))', gap: 14 }}>
            {Object.keys(values).map((key) => (
              <div key={key} style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
                <label style={{ fontSize: 11, fontWeight: 500, color: 'var(--text-dim)' }}>{key}</label>
                <input
                  value={String(values[key] ?? '')}
                  onChange={(e) => {
                    setSaved(false)
                    setValues((v) => (v ? { ...v, [key]: e.target.value } : v))
                  }}
                  style={inputStyle}
                />
              </div>
            ))}
          </div>
        </div>
      )}
    </>
  )
}

interface ConfigListRow {
  name: string
}

/// Generic list editor for the CPF-file-backed `Config.*` keyed areas
/// (IMPHC.Portal.ConfigList) — ECP App/Data Servers, External Language Servers, magnetic tapes,
/// Work Queue Manager, the "Devices" additional-settings area. Same reasoning as
/// ConfigSingletonPage: every property is a generic text field, no per-area field list to maintain.
export function ConfigListPage({ area, title, breadcrumb, description }: { area: string; title: string; breadcrumb: string; description?: string }) {
  const lockConfig = useLock('IMPHC_Config')
  const [rows, setRows] = useState<ConfigListRow[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [modal, setModal] = useState<{ mode: 'create' } | { mode: 'edit'; name: string } | null>(null)
  const [formValues, setFormValues] = useState<Record<string, unknown>>({})
  const [formError, setFormError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)

  const load = () => {
    apiFetch<ConfigListRow[]>(`/config-list/${area}`)
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [area]) // eslint-disable-line react-hooks/exhaustive-deps

  const openCreate = () => {
    setFormValues({ Name: '' })
    setFormError(null)
    setModal({ mode: 'create' })
  }

  const openEdit = async (row: ConfigListRow) => {
    setFormError(null)
    try {
      const detail = await apiFetch<Record<string, unknown>>(`/config-list/${area}/detail?name=${encodeURIComponent(row.name)}`)
      setFormValues(detail)
      setModal({ mode: 'edit', name: row.name })
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  const submit = async () => {
    setBusy(true)
    setFormError(null)
    try {
      if (modal?.mode === 'create') {
        await apiFetch(`/config-list/${area}`, { method: 'POST', body: JSON.stringify(formValues) })
      } else if (modal) {
        await apiFetch(`/config-list/${area}/detail?name=${encodeURIComponent(modal.name)}`, {
          method: 'PUT',
          body: JSON.stringify(formValues),
        })
      }
      setModal(null)
      load()
    } catch (err) {
      setFormError(err instanceof Error ? err.message : String(err))
    } finally {
      setBusy(false)
    }
  }

  const remove = async (row: ConfigListRow) => {
    if (!confirm(`Delete "${row.name}"? This cannot be undone.`)) return
    try {
      await apiFetch(`/config-list/${area}/detail?name=${encodeURIComponent(row.name)}`, { method: 'DELETE' })
      load()
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <>
      <div style={{ display: 'flex', alignItems: 'flex-start', justifyContent: 'space-between' }}>
        <div>
          <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>{breadcrumb}</div>
          <h1 style={{ fontSize: 24 }}>{title}</h1>
          {description && <p style={{ margin: '6px 0 0', fontSize: 13, color: 'var(--text-dim)', maxWidth: 640 }}>{description}</p>}
        </div>
        <button className="btn btn-primary" onClick={openCreate} {...lockConfig}>
          + New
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
          columns={[{ key: 'name', label: 'Name', mono: true }]}
          rows={rows}
          rowKey={(r) => r.name}
          renderActions={(row) => (
            <>
              <button className="btn" style={{ padding: '4px 10px', fontSize: 12, marginRight: 6 }} onClick={() => openEdit(row)} {...lockConfig}>
                Edit
              </button>
              <button className="btn" style={{ padding: '4px 10px', fontSize: 12, color: 'var(--danger)' }} onClick={() => remove(row)} {...lockConfig}>
                Delete
              </button>
            </>
          )}
        />
      )}

      {modal && (
        <Modal title={modal.mode === 'create' ? `${title} — New` : `Edit ${modal.name}`} onClose={() => setModal(null)}>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            {formError && (
              <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
                {formError}
              </div>
            )}
            {Object.keys(formValues).map((key) => (
              <div key={key} style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
                <label style={{ fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' }}>{key}</label>
                <input
                  value={String(formValues[key] ?? '')}
                  disabled={modal.mode === 'edit' && key === 'Name'}
                  onChange={(e) => setFormValues((v) => ({ ...v, [key]: e.target.value }))}
                  style={inputStyle}
                />
              </div>
            ))}
            <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 4 }}>
              <button className="btn" onClick={() => setModal(null)}>
                Cancel
              </button>
              <button className="btn btn-primary" disabled={busy} onClick={submit} {...lockConfig}>
                {busy ? 'Saving…' : 'Save'}
              </button>
            </div>
          </div>
        </Modal>
      )}
    </>
  )
}

const inputStyle: CSSProperties = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '8px 10px',
  color: 'var(--text)',
}
