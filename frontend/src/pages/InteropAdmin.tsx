import { useState, type FormEvent, type ReactNode } from 'react'
import { ConfirmDialog } from '../components/ConfirmDialog'
import { RefInput } from '../components/RefInput'
import { DataTable } from '../components/DataTable'
import { Modal } from '../components/Modal'
import { notify } from '../components/Notice'
import { PageHeader, RowMenu, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { ErrorBox, Field, H2, Loading } from './pageBits'
import { errText } from './pageUtil'
import { useApi, WithNs } from './interopBits'

/// M18 phase 2: credentials (HCMP_Security), system default settings and lookup tables (HCMP_Config).

const col = { display: 'flex', flexDirection: 'column', gap: 14 } as const
const bar = { display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 } as const
const enc = encodeURIComponent

/// Create/edit dialog: runs `save`, closes on success.
export function FormDialog({ title, onClose, save, valid, label, children }: { title: string; onClose: () => void; save: () => Promise<unknown>; valid: boolean; label: string; children: ReactNode }) {
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const submit = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    setError(null)
    try {
      await save()
    } catch (err) {
      setError(errText(err))
    } finally {
      setBusy(false)
    }
  }
  return (
    <Modal title={title} onClose={onClose}>
      <form onSubmit={submit} style={col}>
        <ErrorBox text={error} />
        {children}
        <div style={{ display: 'flex', gap: 8, justifyContent: 'flex-end' }}>
          <button type="button" className="btn" onClick={onClose}>
            Cancel
          </button>
          <button type="submit" className="btn btn-primary" disabled={!valid || busy}>
            {busy ? 'Saving…' : label}
          </button>
        </div>
      </form>
    </Modal>
  )
}

/// DELETE with a consequence dialog.
export function DeleteDialog({ title, consequence, path, label, onClose, onDone }: { title: string; consequence: ReactNode; path: string; label: string; onClose: () => void; onDone: () => void }) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  return (
    <ConfirmDialog
      title={title}
      consequence={consequence}
      confirmLabel={label}
      busy={busy}
      error={error}
      onClose={onClose}
      onConfirm={async () => {
        setBusy(true)
        setError(null)
        try {
          await apiFetch(path, { method: 'DELETE' })
          onDone()
        } catch (e) {
          setError(errText(e))
        } finally {
          setBusy(false)
        }
      }}
    />
  )
}

// ------------------------------------------------------------------ credentials

interface Cred {
  name: string
  username: string
  hasPassword: boolean
  businessPartner: string
}

export function InteropCredentialsPage() {
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / Credentials"
        title="Credentials"
        description="Named user name and password pairs that production items refer to (setting Credentials). Passwords are write-only: they are stored but never shown again."
      />
      <WithNs>{(ns, picker) => <Credentials ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function Credentials({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Security')
  const list = useApi<Cred[]>(`/interop/${enc(ns)}/credentials`)
  const [edit, setEdit] = useState<Cred | 'new' | null>(null)
  const [del, setDel] = useState<Cred | null>(null)
  return (
    <>
      <div style={bar}>
        {picker}
        <button className="btn btn-primary" onClick={() => setEdit('new')} {...lock}>
          New credential…
        </button>
      </div>
      <ErrorBox text={list.error} />
      {!list.data && !list.error && <Loading />}
      {list.data && (
        <DataTable
          columns={[
            { key: 'name', label: 'ID', mono: true },
            { key: 'username', label: 'User name', mono: true },
            { key: 'hasPassword', label: 'Password', render: (c) => <StatusPill tone={c.hasPassword ? 'success' : 'neutral'}>{c.hasPassword ? 'Set' : 'Not set'}</StatusPill>, text: (c) => (c.hasPassword ? 'Set' : 'Not set') },
            { key: 'businessPartner', label: 'Business partner' },
          ]}
          rows={list.data}
          rowKey={(c) => c.name}
          renderActions={(c) => (
            <RowMenu label={`Actions for ${c.name}`}>
              <button role="menuitem" onClick={() => setEdit(c)} disabled={!!lock.disabled} title={lock.title}>
                Edit…
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => setDel(c)} disabled={!!lock.disabled} title={lock.title}>
                Delete…
              </button>
            </RowMenu>
          )}
        />
      )}
      {edit && <CredentialDialog ns={ns} cred={edit === 'new' ? null : edit} onClose={() => setEdit(null)} onSaved={() => { setEdit(null); list.reload() }} />}
      {del && (
        <DeleteDialog
          title={`Delete credential ${del.name}?`}
          consequence="Production items that use this credential can no longer sign in until another one is chosen."
          path={`/interop/${enc(ns)}/credentials/${enc(del.name)}`}
          label="Delete credential"
          onClose={() => setDel(null)}
          onDone={() => { setDel(null); list.reload() }}
        />
      )}
    </>
  )
}

function CredentialDialog({ ns, cred, onClose, onSaved }: { ns: string; cred: Cred | null; onClose: () => void; onSaved: () => void }) {
  const [f, setF] = useState({ name: cred?.name ?? '', username: cred?.username ?? '', password: '', businessPartner: cred?.businessPartner ?? '' })
  const set = (k: keyof typeof f) => (e: { target: { value: string } }) => setF({ ...f, [k]: e.target.value })
  return (
    <FormDialog
      title={cred ? `Edit credential ${cred.name}` : 'New credential'}
      onClose={onClose}
      valid={!!f.name.trim()}
      label="Save credential"
      save={async () => {
        // the password goes out only when typed: an empty field keeps the stored one
        const body = { ...f, ...(f.password ? {} : { password: undefined }) }
        await apiFetch(`/interop/${enc(ns)}/credentials${cred ? `/${enc(cred.name)}` : ''}`, { method: cred ? 'PUT' : 'POST', body: JSON.stringify(body) })
        onSaved()
      }}
    >
      <Field label="ID (name used by the items)" id="cr-name">
        <input id="cr-name" className="input mono" value={f.name} onChange={set('name')} disabled={!!cred} autoComplete="off" />
      </Field>
      <Field label="User name" id="cr-user">
        <input id="cr-user" className="input mono" value={f.username} onChange={set('username')} autoComplete="off" />
      </Field>
      <Field label={cred ? (cred.hasPassword ? 'New password (leave empty to keep the current one)' : 'Password') : 'Password'} id="cr-pw">
        <input id="cr-pw" className="input mono" type="password" value={f.password} onChange={set('password')} autoComplete="new-password" />
      </Field>
      <Field label="Business partner (optional)" id="cr-bp">
        <input id="cr-bp" className="input" value={f.businessPartner} onChange={set('businessPartner')} />
      </Field>
    </FormDialog>
  )
}

// ------------------------------------------------------------------ default settings

interface Def {
  id: string | number
  production: string
  item: string
  hostClass: string
  setting: string
  value: string
  description: string
  deployable: boolean
}

export function InteropDefaultSettingsPage() {
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / System Default Settings"
        title="System Default Settings"
        description="Values that apply to production items by production, item name and host class (* = any), without being stored in the production definition. They are not applied to a running production until it is updated."
      />
      <WithNs>{(ns, picker) => <Defaults ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function Defaults({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Config')
  const list = useApi<Def[]>(`/interop/${enc(ns)}/default-settings`)
  const [edit, setEdit] = useState<Def | 'new' | null>(null)
  const [del, setDel] = useState<Def | null>(null)
  return (
    <>
      <div style={bar}>
        {picker}
        <button className="btn btn-primary" onClick={() => setEdit('new')} {...lock}>
          New default setting…
        </button>
      </div>
      <ErrorBox text={list.error} />
      {!list.data && !list.error && <Loading />}
      {list.data && (
        <DataTable
          columns={[
            { key: 'setting', label: 'Setting', mono: true },
            { key: 'value', label: 'Value', mono: true },
            { key: 'production', label: 'Production', mono: true },
            { key: 'item', label: 'Item', mono: true },
            { key: 'hostClass', label: 'Host class', mono: true },
            { key: 'deployable', label: 'Deployable', render: (d) => (d.deployable ? 'Yes' : 'No'), text: (d) => (d.deployable ? 'Yes' : 'No') },
            { key: 'description', label: 'Description' },
          ]}
          rows={list.data}
          rowKey={(d) => String(d.id)}
          renderActions={(d) => (
            <RowMenu label={`Actions for ${d.setting}`}>
              <button role="menuitem" onClick={() => setEdit(d)} disabled={!!lock.disabled} title={lock.title}>
                Edit…
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => setDel(d)} disabled={!!lock.disabled} title={lock.title}>
                Delete…
              </button>
            </RowMenu>
          )}
        />
      )}
      {edit && <DefaultDialog ns={ns} def={edit === 'new' ? null : edit} onClose={() => setEdit(null)} onSaved={() => { setEdit(null); list.reload() }} />}
      {del && (
        <DeleteDialog
          title={`Delete default ${del.setting}?`}
          consequence={`Items matching ${del.production} / ${del.item} / ${del.hostClass} fall back to the value in the production definition or the class default the next time the production is updated.`}
          path={`/interop/${enc(ns)}/default-settings/${enc(String(del.id))}`}
          label="Delete default setting"
          onClose={() => setDel(null)}
          onDone={() => { setDel(null); list.reload() }}
        />
      )}
    </>
  )
}

function DefaultDialog({ ns, def, onClose, onSaved }: { ns: string; def: Def | null; onClose: () => void; onSaved: () => void }) {
  const [f, setF] = useState({ production: def?.production ?? '*', item: def?.item ?? '*', hostClass: def?.hostClass ?? '*', setting: def?.setting ?? '', value: def?.value ?? '', description: def?.description ?? '', deployable: !!def?.deployable })
  const set = (k: keyof typeof f) => (e: { target: { value: string } }) => setF({ ...f, [k]: e.target.value })
  return (
    <FormDialog
      title={def ? `Edit default ${def.setting}` : 'New default setting'}
      onClose={onClose}
      valid={!!f.setting.trim()}
      label="Save default setting"
      save={async () => {
        await apiFetch(`/interop/${enc(ns)}/default-settings${def ? `/${enc(String(def.id))}` : ''}`, { method: def ? 'PUT' : 'POST', body: JSON.stringify({ ...f, deployable: f.deployable ? 1 : 0 }) })
        onSaved()
      }}
    >
      <Field label="Setting name" id="ds-setting">
        <input id="ds-setting" className="input mono" value={f.setting} onChange={set('setting')} />
      </Field>
      <Field label="Value" id="ds-value">
        <input id="ds-value" className="input mono" value={f.value} onChange={set('value')} />
      </Field>
      <Field label="Production (* = any)" id="ds-prod">
        <input id="ds-prod" className="input mono" value={f.production} onChange={set('production')} />
      </Field>
      <Field label="Item name (* = any)" id="ds-item">
        <input id="ds-item" className="input mono" value={f.item} onChange={set('item')} />
      </Field>
      <Field label="Host class (* = any)" id="ds-class">
        <input id="ds-class" className="input mono" value={f.hostClass} onChange={set('hostClass')} />
      </Field>
      <Field label="Description" id="ds-desc">
        <input id="ds-desc" className="input" value={f.description} onChange={set('description')} />
      </Field>
      <label style={{ display: 'flex', gap: 8, alignItems: 'center', fontSize: 14 }}>
        <input type="checkbox" checked={f.deployable} onChange={(e) => setF({ ...f, deployable: e.target.checked })} />
        Deployable (included when productions are deployed)
      </label>
    </FormDialog>
  )
}

// ------------------------------------------------------------------ lookup tables

interface Table {
  name: string
  entries: number
  system: boolean
}
interface Entries {
  table: string
  entries: { key: string; value: string }[]
  truncated: boolean
}

export function InteropLookupPage() {
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / Lookup Tables"
        title="Lookup Tables"
        description="Key/value tables that rules and transformations read with Lookup(). Edit entries, export a table as XML text or paste XML to import it."
      />
      <WithNs>{(ns, picker) => <Lookup ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function Lookup({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Config')
  const tables = useApi<Table[]>(`/interop/${enc(ns)}/lookup`)
  const [sel, setSel] = useState('')
  const [importing, setImporting] = useState(false)
  const [newEntry, setNewEntry] = useState<{ table: string; key: string; value: string; isNew: boolean } | null>(null)
  const [delTable, setDelTable] = useState<Table | null>(null)
  const [delEntry, setDelEntry] = useState<{ table: string; key: string } | null>(null)
  const [exported, setExported] = useState<string | null>(null)
  const shown = sel && tables.data?.some((t) => t.name === sel) ? sel : ''
  const entries = useApi<Entries>(shown ? `/interop/${enc(ns)}/lookup/entries?table=${enc(shown)}` : null)
  const refresh = () => { tables.reload(); entries.reload() }

  const exportXml = async (t: string) => {
    try {
      const r = await apiFetch<{ xml: string }>(`/interop/${enc(ns)}/lookup/export?table=${enc(t)}`)
      setExported(r.xml)
    } catch (e) {
      notify(errText(e), 'Export failed', 'error')
    }
  }
  const download = () => {
    const a = document.createElement('a')
    a.href = URL.createObjectURL(new Blob([exported ?? ''], { type: 'application/xml' }))
    a.download = `${shown || 'lookup'}.xml`
    a.click()
    URL.revokeObjectURL(a.href)
  }

  return (
    <>
      <div style={bar}>
        {picker}
        <button className="btn btn-primary" onClick={() => setNewEntry({ table: shown, key: '', value: '', isNew: true })} {...lock}>
          New entry…
        </button>
        <button className="btn" onClick={() => setImporting(true)} {...lock}>
          Import XML…
        </button>
      </div>
      <ErrorBox text={tables.error} />
      {!tables.data && !tables.error && <Loading />}
      {tables.data && (
        <div>
        <DataTable
          columns={[
            {
              key: 'name',
              label: 'Table',
              mono: true,
              render: (t) => (
                <button className="btn btn-ghost mono" style={{ padding: '0 8px', minHeight: 32, height: 32 }} onClick={() => setSel(t.name)} aria-label={`Entries of ${t.name}`}>
                  {t.name}
                </button>
              ),
              text: (t) => t.name,
            },
            { key: 'entries', label: 'Entries', mono: true },
            { key: 'system', label: 'Kind', render: (t) => (t.system ? <StatusPill tone="neutral">system</StatusPill> : 'user'), text: (t) => (t.system ? 'system' : 'user') },
          ]}
          rows={tables.data}
          rowKey={(t) => t.name}
          renderActions={(t) => (
            <RowMenu label={`Actions for ${t.name}`}>
              <button role="menuitem" onClick={() => setSel(t.name)}>
                Entries
              </button>
              <button role="menuitem" onClick={() => exportXml(t.name)}>
                Export as XML
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => setDelTable(t)} disabled={!!lock.disabled} title={lock.title}>
                Delete table…
              </button>
            </RowMenu>
          )}
        />
        </div>
      )}
      {shown && (
        <section style={{ marginTop: 20, display: 'flex', flexDirection: 'column', gap: 10 }} aria-label={`Entries of ${shown}`}>
          <div style={{ display: 'flex', gap: 10, alignItems: 'center', flexWrap: 'wrap', justifyContent: 'space-between' }}>
            <H2>
              Table <span className="mono">{shown}</span>
            </H2>
            <button className="btn" onClick={() => exportXml(shown)}>
              Export as XML
            </button>
          </div>
          <ErrorBox text={entries.error} />
          {entries.data && (
            <>
              {entries.data.truncated && <p className="dim">Only the first 5000 entries are shown.</p>}
              <div>
              <DataTable
                columns={[
                  { key: 'key', label: 'Key', mono: true },
                  { key: 'value', label: 'Value', mono: true },
                ]}
                rows={entries.data.entries}
                rowKey={(e) => e.key}
                renderActions={(e) => (
                  <RowMenu label={`Actions for entry ${e.key}`}>
                    <button role="menuitem" onClick={() => setNewEntry({ table: shown, key: e.key, value: e.value, isNew: false })} disabled={!!lock.disabled} title={lock.title}>
                      Edit…
                    </button>
                    <button role="menuitem" className="menu-danger" onClick={() => setDelEntry({ table: shown, key: e.key })} disabled={!!lock.disabled} title={lock.title}>
                      Delete…
                    </button>
                  </RowMenu>
                )}
              />
              </div>
            </>
          )}
        </section>
      )}
      {newEntry && <EntryDialog ns={ns} e={newEntry} onClose={() => setNewEntry(null)} onSaved={(t) => { setNewEntry(null); setSel(t); refresh() }} />}
      {importing && <ImportDialog ns={ns} onClose={() => setImporting(false)} onDone={(n) => { setImporting(false); notify(`${n} entries imported.`, 'Import'); refresh() }} />}
      {delTable && (
        <DeleteDialog
          title={`Delete table ${delTable.name}?`}
          consequence={`All ${delTable.entries} entries of the table are deleted. Rules and transformations that look them up get no value any more. Export the table first if you may need it again.`}
          path={`/interop/${enc(ns)}/lookup?table=${enc(delTable.name)}`}
          label="Delete table"
          onClose={() => setDelTable(null)}
          onDone={() => { if (sel === delTable.name) setSel(''); setDelTable(null); refresh() }}
        />
      )}
      {delEntry && (
        <DeleteDialog
          title={`Delete entry ${delEntry.key}?`}
          consequence={`The entry ${delEntry.key} is removed from ${delEntry.table}.`}
          path={`/interop/${enc(ns)}/lookup/entries?table=${enc(delEntry.table)}&key=${enc(delEntry.key)}`}
          label="Delete entry"
          onClose={() => setDelEntry(null)}
          onDone={() => { setDelEntry(null); refresh() }}
        />
      )}
      {exported !== null && (
        <Modal title="Lookup table XML" onClose={() => setExported(null)}>
          <div style={col}>
            <textarea className="input mono" readOnly rows={14} value={exported} aria-label="Exported XML" style={{ fontSize: 12.5, width: '100%', height: 'auto', minHeight: 260 }} onFocus={(e) => e.currentTarget.select()} />
            <div style={{ display: 'flex', gap: 8, justifyContent: 'flex-end' }}>
              <button className="btn" onClick={() => navigator.clipboard?.writeText(exported).then(() => notify('Copied.', 'Lookup table XML'))}>
                Copy
              </button>
              <button className="btn btn-primary" onClick={download}>
                Download .xml
              </button>
            </div>
          </div>
        </Modal>
      )}
    </>
  )
}

function EntryDialog({ ns, e, onClose, onSaved }: { ns: string; e: { table: string; key: string; value: string; isNew: boolean }; onClose: () => void; onSaved: (table: string) => void }) {
  const [f, setF] = useState(e)
  return (
    <FormDialog
      title={e.isNew ? 'New lookup entry' : `Edit entry ${e.key}`}
      onClose={onClose}
      valid={!!f.table.trim() && !!f.key}
      label="Save entry"
      save={async () => {
        await apiFetch(`/interop/${enc(ns)}/lookup/entries`, { method: 'PUT', body: JSON.stringify({ table: f.table.trim(), key: f.key, value: f.value }) })
        onSaved(f.table.trim())
      }}
    >
      <Field label="Table (a new name creates the table)" id="lk-table">
        <RefInput id="lk-table" kind="lookupTable" scope={[ns]} create="lookup table" className="input mono" value={f.table} onChange={(v) => setF({ ...f, table: v })} disabled={!e.isNew} />
      </Field>
      <Field label="Key" id="lk-key">
        <input id="lk-key" className="input mono" value={f.key} onChange={(ev) => setF({ ...f, key: ev.target.value })} disabled={!e.isNew} />
      </Field>
      <Field label="Value" id="lk-value">
        <input id="lk-value" className="input mono" value={f.value} onChange={(ev) => setF({ ...f, value: ev.target.value })} />
      </Field>
    </FormDialog>
  )
}

function ImportDialog({ ns, onClose, onDone }: { ns: string; onClose: () => void; onDone: (n: number) => void }) {
  const [xml, setXml] = useState('')
  return (
    <FormDialog
      title="Import lookup table XML"
      onClose={onClose}
      valid={xml.trim().length > 0}
      label="Import entries"
      save={async () => {
        const r = await apiFetch<{ imported: number }>(`/interop/${enc(ns)}/lookup/import`, { method: 'POST', body: JSON.stringify({ xml }) })
        onDone(r.imported)
      }}
    >
      <p style={{ margin: 0, fontSize: 14 }}>
        Paste the XML (<span className="mono">&lt;lookupTable&gt;&lt;entry table="…" key="…"&gt;value&lt;/entry&gt;…</span>), or choose a file. Entries are added to their tables; an entry with the same key is overwritten.
      </p>
      <input type="file" accept=".xml,text/xml,application/xml" aria-label="XML file" onChange={(e) => e.target.files?.[0]?.text().then(setXml)} />
      <Field label="XML" id="li-xml">
        <textarea id="li-xml" className="input mono" rows={12} value={xml} onChange={(e) => setXml(e.target.value)} spellCheck={false} style={{ fontSize: 12.5, height: 'auto', minHeight: 240 }} />
      </Field>
    </FormDialog>
  )
}
