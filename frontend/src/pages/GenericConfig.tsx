import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { ConfigForm, HIDDEN, FieldList, changedFields, useConfigMeta, visibleKeys, type Values } from '../components/ConfigForm'
import { Modal } from '../components/Modal'
import { PageHeader } from '../components/ui'
import { CONFIG_MAPS } from './configMaps'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

/// Editor for the CPF-file-backed `Config.*` singleton areas (IMPHC.Portal.ConfigSingleton). Field kinds, ranges and
/// help come from the IRIS classes (IMPHC.Portal.ConfigMeta); groups/labels/units from pages/configMaps.ts.
export function ConfigSingletonPage({ area, title, breadcrumb, description }: { area: string; title: string; breadcrumb: string; description?: string }) {
  const lockConfig = useLock('IMPHC_Config')
  const [values, setValues] = useState<Record<string, unknown> | null>(null)
  const [error, setError] = useState<string | null>(null)
  const meta = useConfigMeta(area)

  useEffect(() => {
    setValues(null)
    apiFetch<Record<string, unknown>>(`/config-singleton/${area}`)
      .then(setValues)
      .catch((err: Error) => setError(err.message))
  }, [area])

  return (
    <>
      <PageHeader breadcrumb={breadcrumb} title={title} description={description} />
      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>{error}</span>
        </div>
      )}
      {!values && !error && (
        <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 14 }}>
          Loading…
        </div>
      )}
      {values && meta && (
        <ConfigForm
          key={area}
          values={values}
          meta={meta}
          map={CONFIG_MAPS[area]}
          lock={lockConfig}
          save={async (changed) => {
            await apiFetch(`/config-singleton/${area}`, { method: 'PUT', body: JSON.stringify(changed) })
          }}
        />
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
  const [formValues, setFormValues] = useState<Values>({}) // draft
  const [formBase, setFormBase] = useState<Values>({})
  const meta = useConfigMeta(area)
  const [formError, setFormError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)

  const load = () => {
    apiFetch<ConfigListRow[]>(`/config-list/${area}`)
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [area]) // eslint-disable-line react-hooks/exhaustive-deps

  const openCreate = () => {
    // every settable property, blank/off: only what the user changes is sent (the backend fills defaults)
    const init: Values = { Name: '' }
    for (const k of Object.keys(meta ?? {})) if (!HIDDEN.test(k)) init[k] = meta?.[k].type === 'boolean' ? 0 : ''
    setFormValues(init)
    setFormBase(init)
    setFormError(null)
    setModal({ mode: 'create' })
  }

  const openEdit = async (row: ConfigListRow) => {
    setFormError(null)
    try {
      const detail = await apiFetch<Record<string, unknown>>(`/config-list/${area}/detail?name=${encodeURIComponent(row.name)}`)
      const full = { Name: row.name, ...detail }
      setFormValues(full)
      setFormBase(full)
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
        await apiFetch(`/config-list/${area}`, { method: 'POST', body: JSON.stringify({ Name: formValues.Name, ...changedFields(formValues, formBase, meta ?? {}, {}) }) })
      } else if (modal) {
        await apiFetch(`/config-list/${area}/detail?name=${encodeURIComponent(modal.name)}`, {
          method: 'PUT',
          body: JSON.stringify(changedFields(formValues, formBase, meta ?? {}, {})),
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
      <PageHeader
        breadcrumb={breadcrumb}
        title={title}
        description={description}
        actions={
          <button className="btn btn-primary" onClick={openCreate} disabled={!meta || lockConfig.disabled} title={lockConfig.title}>
            + New
          </button>
        }
      />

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
            <FieldList
              keys={['Name', ...visibleKeys(formValues, {}).filter((k) => k !== 'Name')]}
              meta={meta ?? {}}
              draft={formValues}
              base={formBase}
              setDraft={(fn) => setFormValues(fn)}
              idPrefix="cl"
              disabledKeys={modal.mode === 'edit' ? ['Name'] : []}
            />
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
