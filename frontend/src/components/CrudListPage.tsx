import { useCallback, useEffect, useState, type FormEvent, type ReactNode } from 'react'
import { uploadFile } from '../lib/apiClient'
import { type Column, DataTable } from './DataTable'
import { InfoIcon } from './icons'
import { Modal } from './Modal'

export interface FormField {
  key: string
  label: string
  /// 'certFile' uploads to <mgr>/certs (IMPHC.Portal.Certificates:Upload) and stores the resulting
  /// server path — the only way any cert/key/CA field gets a value; no typed-in path is ever
  /// accepted (product decision: everything lives in one place, uploaded, not browsed to).
  type?: 'text' | 'checkbox' | 'number' | 'password' | 'textarea' | 'date' | 'certFile'
  placeholder?: string
  /// Only shown/sent on create (e.g. the identifying Name field, or a password on first creation).
  onlyOnCreate?: boolean
  /// Collected in the form but never sent to the API — for pure client-side checks (e.g. a
  /// "confirm password" field validated against Password via the page's `validate` prop).
  clientOnly?: boolean
}

export interface CrudApi<T> {
  list: () => Promise<T[]>
  /// Omit for a fixed-set area (e.g. Services — you can enable/configure the built-in ones but
  /// not create new ones); the "+ New" button hides itself when this isn't provided.
  create?: (payload: Record<string, unknown>) => Promise<unknown>
  get?: (key: string) => Promise<Record<string, unknown>>
  update?: (key: string, payload: Record<string, unknown>) => Promise<unknown>
  remove?: (key: string) => Promise<unknown>
}

type ListState<T> = { status: 'loading' } | { status: 'error'; error: string } | { status: 'ready'; rows: T[] }
type ModalState = { mode: 'create' } | { mode: 'edit'; key: string } | null

/// Generic CRUD list page: table + "New" button + per-row Edit/Delete, backed by whatever
/// IMPHC.Portal.* REST endpoint `api` points at. Every area wired through this (Users, Roles,
/// Resources, Applications, SSL/TLS Configs, Namespaces, Databases) already has real
/// create/read/update/delete on the backend (doc/plan.md M2) — this is just the one reusable
/// frontend shell for all of them, per the mockup's "same table pattern repeats" design.
export function CrudListPage<T extends object>({
  breadcrumb,
  title,
  description,
  columns,
  rowKey,
  api,
  fields,
  createLabel = '+ New',
  validate,
  extraRowActions,
}: {
  breadcrumb: string
  title: string
  description?: string
  columns: Column<T>[]
  rowKey: (row: T) => string
  api: CrudApi<T>
  fields: FormField[]
  createLabel?: string
  /// Runs before submit; return an error string to block saving (e.g. password confirmation
  /// mismatch), or null/undefined if the form is valid.
  validate?: (values: Record<string, unknown>) => string | null | undefined
  /// Extra buttons per row, rendered before Edit/Delete — for operational actions that aren't a
  /// field edit (e.g. Mount/Dismount on Databases), so those areas don't need a whole bespoke page.
  extraRowActions?: (row: T, reload: () => void) => ReactNode
}) {
  const [state, setState] = useState<ListState<T>>({ status: 'loading' })
  const [modal, setModal] = useState<ModalState>(null)
  const [formValues, setFormValues] = useState<Record<string, unknown>>({})
  const [formError, setFormError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [uploadingKey, setUploadingKey] = useState<string | null>(null)

  const load = useCallback(() => {
    setState({ status: 'loading' })
    api
      .list()
      .then((rows) => setState({ status: 'ready', rows }))
      .catch((err: Error) => setState({ status: 'error', error: err.message }))
  }, [api])

  useEffect(load, [load])

  const openCreate = () => {
    setFormValues(Object.fromEntries(fields.map((f) => [f.key, f.type === 'checkbox' ? false : ''])))
    setFormError(null)
    setModal({ mode: 'create' })
  }

  const openEdit = async (row: T) => {
    const key = rowKey(row)
    setFormError(null)
    if (api.get) {
      try {
        setFormValues(await api.get(key))
      } catch {
        setFormValues(row as Record<string, unknown>)
      }
    } else {
      setFormValues(row as Record<string, unknown>)
    }
    setModal({ mode: 'edit', key })
  }

  const submit = async (e: FormEvent) => {
    e.preventDefault()
    const validationError = validate?.(formValues)
    if (validationError) {
      setFormError(validationError)
      return
    }
    setBusy(true)
    setFormError(null)
    try {
      const sendableFields = fields.filter((f) => !f.clientOnly)
      if (modal?.mode === 'create' && api.create) {
        const payload = Object.fromEntries(sendableFields.map((f) => [f.key, formValues[f.key]]))
        await api.create(payload)
      } else if (modal?.mode === 'edit' && api.update) {
        const editableValues = Object.fromEntries(
          sendableFields.filter((f) => !f.onlyOnCreate).map((f) => [f.key, formValues[f.key]]),
        )
        await api.update(modal.key, editableValues)
      }
      setModal(null)
      load()
    } catch (err) {
      setFormError(err instanceof Error ? err.message : String(err))
    } finally {
      setBusy(false)
    }
  }

  const doDelete = async (row: T) => {
    if (!api.remove) return
    if (!confirm(`Delete "${rowKey(row)}"? This cannot be undone.`)) return
    try {
      await api.remove(rowKey(row))
      load()
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  const visibleFields = modal?.mode === 'edit' ? fields.filter((f) => !f.onlyOnCreate) : fields

  return (
    <>
      <div style={{ display: 'flex', alignItems: 'flex-start', justifyContent: 'space-between' }}>
        <div>
          <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>{breadcrumb}</div>
          <h1 style={{ fontSize: 24 }}>{title}</h1>
          {description && (
            <p style={{ margin: '6px 0 0', fontSize: 13, color: 'var(--text-dim)', maxWidth: 640 }}>{description}</p>
          )}
        </div>
        {api.create && (
          <button className="btn btn-primary" onClick={openCreate}>
            {createLabel}
          </button>
        )}
      </div>

      {state.status === 'loading' && (
        <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 13 }}>
          Loading…
        </div>
      )}
      {state.status === 'error' && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>Could not reach the IMPHC API: {state.error}</span>
        </div>
      )}
      {state.status === 'ready' && (
        <DataTable
          columns={columns}
          rows={state.rows}
          rowKey={rowKey}
          renderActions={(row) => (
            <>
              {extraRowActions?.(row, load)}
              {api.update && (
                <button className="btn" style={{ padding: '4px 10px', fontSize: 12, marginRight: 6 }} onClick={() => openEdit(row)}>
                  Edit
                </button>
              )}
              {api.remove && (
                <button
                  className="btn"
                  style={{ padding: '4px 10px', fontSize: 12, color: 'var(--danger)' }}
                  onClick={() => doDelete(row)}
                >
                  Delete
                </button>
              )}
            </>
          )}
        />
      )}

      {modal && (
        <Modal title={modal.mode === 'create' ? title.replace(/s$/, '') + ' — New' : `Edit ${modal.key}`} onClose={() => setModal(null)}>
          <form onSubmit={submit} style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            {formError && (
              <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
                {formError}
              </div>
            )}
            {visibleFields.map((f) => (
              <div key={f.key} style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
                {f.type === 'checkbox' ? (
                  <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 13 }}>
                    <input
                      type="checkbox"
                      checked={Boolean(formValues[f.key])}
                      onChange={(e) => setFormValues((v) => ({ ...v, [f.key]: e.target.checked }))}
                    />
                    {f.label}
                  </label>
                ) : (
                  <>
                    <label htmlFor={f.key} style={{ fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' }}>
                      {f.label}
                    </label>
                    {f.type === 'textarea' ? (
                      <textarea
                        id={f.key}
                        value={String(formValues[f.key] ?? '')}
                        placeholder={f.placeholder}
                        onChange={(e) => setFormValues((v) => ({ ...v, [f.key]: e.target.value }))}
                        rows={3}
                        style={inputStyle}
                      />
                    ) : f.type === 'certFile' ? (
                      <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                        <div
                          className="mono"
                          style={{ fontSize: 12, color: formValues[f.key] ? 'var(--text)' : 'var(--text-faint)', wordBreak: 'break-all' }}
                        >
                          {String(formValues[f.key] ?? '') || 'No file uploaded'}
                        </div>
                        <input
                          id={f.key}
                          type="file"
                          disabled={uploadingKey === f.key}
                          onChange={async (e) => {
                            const file = e.target.files?.[0]
                            e.target.value = ''
                            if (!file) return
                            setUploadingKey(f.key)
                            try {
                              const res = await uploadFile<{ path: string }>('/certificates/upload', file)
                              setFormValues((v) => ({ ...v, [f.key]: res.path }))
                            } catch (err) {
                              alert(err instanceof Error ? err.message : String(err))
                            } finally {
                              setUploadingKey(null)
                            }
                          }}
                          style={{ fontSize: 12 }}
                        />
                        {uploadingKey === f.key && <span style={{ fontSize: 12, color: 'var(--text-dim)' }}>Uploading…</span>}
                      </div>
                    ) : (
                      <input
                        id={f.key}
                        type={f.type === 'password' ? 'password' : f.type === 'number' ? 'number' : f.type === 'date' ? 'date' : 'text'}
                        value={String(formValues[f.key] ?? '')}
                        placeholder={f.placeholder}
                        disabled={modal.mode === 'edit' && f.onlyOnCreate}
                        onChange={(e) => setFormValues((v) => ({ ...v, [f.key]: e.target.value }))}
                        style={inputStyle}
                      />
                    )}
                  </>
                )}
              </div>
            ))}
            <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 4 }}>
              <button type="button" className="btn" onClick={() => setModal(null)}>
                Cancel
              </button>
              <button type="submit" className="btn btn-primary" disabled={busy}>
                {busy ? 'Saving…' : 'Save'}
              </button>
            </div>
          </form>
        </Modal>
      )}
    </>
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
