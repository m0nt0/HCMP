import { useCallback, useEffect, useState, type FormEvent, type ReactNode } from 'react'
import { uploadFile } from '../lib/apiClient'
import { useLock } from '../lib/authz'
import type { Permission } from '../lib/authzGate'
import { type Column, DataTable } from './DataTable'
import { InfoIcon } from './icons'
import { ConfirmDialog } from './ConfirmDialog'
import { Modal } from './Modal'
import { RefInput, invalidateRefs } from './RefInput'
import type { RefKind } from '../lib/refKinds'
import { PageHeader, RowMenu } from './ui'

export interface FormField {
  key: string
  label: string
  /// 'certFile' uploads to <mgr>/certs (%ZHCMP.Portal.Certificates:Upload) and stores the resulting
  /// server path — the only way any cert/key/CA field gets a value; no typed-in path is ever
  /// accepted (product decision: everything lives in one place, uploaded, not browsed to).
  type?: 'text' | 'checkbox' | 'number' | 'password' | 'textarea' | 'date' | 'certFile' | 'select'
  /// type 'select': the options as [value, label] pairs
  choices?: [string, string][]
  /// Start value of the field when the form opens (arg = the loaded object, or the blank form on create).
  initial?: (values: Record<string, unknown>) => unknown
  /// Hide the field while this returns false (re-evaluated as other fields change).
  show?: (values: Record<string, unknown>) => boolean
  placeholder?: string
  /// Only shown/sent on create (e.g. the identifying Name field, or a password on first creation).
  onlyOnCreate?: boolean
  /// Collected in the form but never sent to the API — for pure client-side checks (e.g. a
  /// "confirm password" field validated against Password via the page's `validate` prop).
  clientOnly?: boolean
  /// The value names an existing object of this kind: a search dropdown over that kind's list (components/RefInput.tsx).
  refKind?: RefKind
  /// comma-separated list of such names (chips); `refPerm` = tokens are NAME:PERM with this default permission
  refMulti?: boolean
  refPerm?: string
  /// the list of THIS instance even while another one is selected
  refLocal?: boolean
  /// scope values of a scoped kind (e.g. remoteDirectory: [the chosen ECP server])
  refScope?: (values: Record<string, unknown>) => string[]
  /// noun of what gets created when the typed name is new (only where creation really happens)
  refCreate?: (values: Record<string, unknown>) => string | undefined
}

export interface CrudApi<T> {
  list: () => Promise<T[]>
  /// Omit for a fixed-set area (e.g. Services — you can enable/configure the built-in ones but
  /// not create new ones); the "+ New" button hides itself when this isn't provided.
  create?: (payload: Record<string, unknown>) => Promise<unknown>
  get?: (key: string) => Promise<Record<string, unknown>>
  update?: (key: string, payload: Record<string, unknown>) => Promise<unknown>
  /// `extra` is the state of the page's `deleteOption` checkbox (e.g. Databases: also delete the file).
  remove?: (key: string, extra?: boolean) => Promise<unknown>
}

type ListState<T> = { status: 'loading' } | { status: 'error'; error: string } | { status: 'ready'; rows: T[] }
type ModalState = { mode: 'create' } | { mode: 'edit'; key: string } | null

/// Generic CRUD list page: table + "New" button + per-row Edit/Delete, backed by whatever
/// %ZHCMP.Portal.* REST endpoint `api` points at. Every area wired through this (Users, Roles,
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
  deleteOption,
  needs,
  canDelete,
  isProtected,
  summary,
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
  /// Optional opt-in checkbox shown in a delete confirmation dialog (instead of the plain confirm()),
  /// default unchecked; its state is passed to `api.remove` as the 2nd argument.
  deleteOption?: { label: string }
  /// HCMP resource needed for New/Edit/Delete (GET /me); without it those buttons are disabled with a "Requires <resource>" tooltip.
  needs?: Permission
  /// Hide the Delete button for rows where this returns false (e.g. system databases; the backend refuses anyway).
  canDelete?: (row: T) => boolean
  /// System objects (built-in users/roles/databases): tagged "system" and never offered Delete.
  isProtected?: (row: T) => boolean
  /// Description line computed from the loaded rows (e.g. "10 users · 3 disabled"); shown instead of `description` once loaded.
  summary?: (rows: T[]) => string
}) {
  const lock = useLock(needs)
  const [state, setState] = useState<ListState<T>>({ status: 'loading' })
  const [modal, setModal] = useState<ModalState>(null)
  const [formValues, setFormValues] = useState<Record<string, unknown>>({})
  const [formError, setFormError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [uploadingKey, setUploadingKey] = useState<string | null>(null)
  const [deleting, setDeleting] = useState<{ row: T; extra: boolean } | null>(null)
  const [deleteBusy, setDeleteBusy] = useState(false)
  const [deleteError, setDeleteError] = useState('')

  const load = useCallback(() => {
    setState({ status: 'loading' })
    api
      .list()
      .then((rows) => setState({ status: 'ready', rows }))
      .catch((err: Error) => setState({ status: 'error', error: err.message }))
  }, [api])

  useEffect(load, [load])

  const withInitial = (v: Record<string, unknown>) => {
    const out = { ...v }
    for (const f of fields) if (f.initial) out[f.key] = f.initial(v)
    return out
  }

  const openCreate = () => {
    setFormValues(withInitial(Object.fromEntries(fields.map((f) => [f.key, f.type === 'checkbox' ? false : '']))))
    setFormError(null)
    setModal({ mode: 'create' })
  }

  const openEdit = async (row: T) => {
    const key = rowKey(row)
    setFormError(null)
    if (api.get) {
      try {
        setFormValues(withInitial(await api.get(key)))
      } catch {
        setFormValues(withInitial(row as Record<string, unknown>))
      }
    } else {
      setFormValues(withInitial(row as Record<string, unknown>))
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
      invalidateRefs()
      load()
    } catch (err) {
      setFormError(err instanceof Error ? err.message : String(err))
    } finally {
      setBusy(false)
    }
  }

  // every delete goes through the ConfirmDialog (no window.confirm/alert); the API error stays inside it
  const doDelete = (row: T) => {
    if (!api.remove) return
    setDeleteError('')
    setDeleting({ row, extra: false })
  }
  const performDelete = async () => {
    if (!api.remove || !deleting) return
    setDeleteBusy(true)
    try {
      await api.remove(rowKey(deleting.row), deleteOption ? deleting.extra : undefined)
      setDeleting(null)
      invalidateRefs()
      load()
    } catch (err) {
      setDeleteError(err instanceof Error ? err.message : String(err))
    } finally {
      setDeleteBusy(false)
    }
  }

  const canRemove = (row: T) => (canDelete?.(row) ?? true) && !isProtected?.(row)

  const visibleFields = (modal?.mode === 'edit' ? fields.filter((f) => !f.onlyOnCreate) : fields).filter((f) => !f.show || f.show(formValues))

  return (
    <>
      <PageHeader
        breadcrumb={breadcrumb}
        title={title}
        description={state.status === 'ready' && summary ? summary(state.rows) : description}
        actions={
          api.create && (
            <button className="btn btn-primary" onClick={openCreate} {...lock}>
              {createLabel}
            </button>
          )
        }
      />

      {state.status === 'loading' && (
        <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 13 }}>
          Loading…
        </div>
      )}
      {state.status === 'error' && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>Could not reach the HCMP API: {state.error}</span>
        </div>
      )}
      {state.status === 'ready' && (
        <DataTable
          columns={columns}
          rows={state.rows}
          rowKey={rowKey}
          isProtected={isProtected}
          renderActions={(row) =>
            (api.update || (api.remove && canRemove(row)) || extraRowActions) && (
              <RowMenu label={`Actions for ${rowKey(row)}`}>
                {extraRowActions?.(row, load)}
                {api.update && (
                  <button role="menuitem" onClick={() => openEdit(row)} {...lock}>
                    Edit
                  </button>
                )}
                {api.remove && canRemove(row) && (
                  <button role="menuitem" className="menu-danger" onClick={() => doDelete(row)} {...lock}>
                    Delete
                  </button>
                )}
              </RowMenu>
            )
          }
        />
      )}

      {deleting && (
        <ConfirmDialog
          title={`Delete ${rowKey(deleting.row)}`}
          consequence={<>This removes <b className="mono">{rowKey(deleting.row)}</b>. This cannot be undone.</>}
          confirmLabel="Delete"
          busy={deleteBusy}
          error={deleteError || undefined}
          onConfirm={performDelete}
          onClose={() => setDeleting(null)}
        >
          {deleteOption && (
            <label style={{ display: 'flex', alignItems: 'flex-start', gap: 8 }}>
              <input
                type="checkbox"
                checked={deleting.extra}
                onChange={(e) => setDeleting({ row: deleting.row, extra: e.target.checked })}
              />
              <span>{deleteOption.label}</span>
            </label>
          )}
        </ConfirmDialog>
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
                    ) : f.type === 'select' ? (
                      <select
                        id={f.key}
                        value={String(formValues[f.key] ?? '')}
                        onChange={(e) => setFormValues((v) => ({ ...v, [f.key]: e.target.value }))}
                        style={inputStyle}
                      >
                        {f.choices?.map(([v, l]) => (
                          <option key={v} value={v}>
                            {l}
                          </option>
                        ))}
                      </select>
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
                              setFormError(err instanceof Error ? err.message : String(err))
                            } finally {
                              setUploadingKey(null)
                            }
                          }}
                          style={{ fontSize: 12 }}
                        />
                        {uploadingKey === f.key && <span style={{ fontSize: 12, color: 'var(--text-dim)' }}>Uploading…</span>}
                      </div>
                    ) : f.refKind ? (
                      <RefInput
                        id={f.key}
                        kind={f.refKind}
                        scope={f.refScope?.(formValues)}
                        multi={f.refMulti}
                        perm={f.refPerm}
                        local={f.refLocal}
                        create={f.refCreate?.(formValues)}
                        placeholder={f.placeholder}
                        value={String(formValues[f.key] ?? '')}
                        onChange={(v) => setFormValues((s) => ({ ...s, [f.key]: v }))}
                        className="input"
                      />
                    ) : (
                      <input
                        id={f.key}
                        type={f.type === 'password' ? 'password' : f.type === 'number' ? 'number' : f.type === 'date' ? 'date' : 'text'}
                        value={String(formValues[f.key] ?? '')}
                        placeholder={f.placeholder}
                        // admin forms edit OTHER accounts: never let the browser fill in the admin's saved login
                        autoComplete={f.type === 'password' ? 'new-password' : 'off'}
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
