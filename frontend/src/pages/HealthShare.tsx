import { useEffect, useMemo, useState, type ReactNode } from 'react'
import { DataTable } from '../components/DataTable'
import { notify } from '../components/Notice'
import { PageHeader, RowMenu, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch, uploadFile } from '../lib/apiClient'
import { ErrorBox, Field, Loading } from './pageBits'
import { errText } from './pageUtil'
import { useApi } from './interopBits'
import { DeleteDialog, FormDialog } from './InteropAdmin'
import { Section } from './interopDefs'
import { enc } from './healthBits'
import { hsSpecs, type FieldDef, type Form, type Opt, type Spec } from './healthShareSpecs'

/// Health -> HealthShare registries (M18 phase 7): the registries of the product's HS.UI.Hub.*, HS.UI.Registry.* and HS.UI.OIDRegistry* pages,
/// kept in a foundation namespace. One generic page (list, create/edit dialog, delete) driven by the per-registry definitions in
/// healthShareSpecs.ts; backed by %ZHCMP.Portal.HS (doc/health-fhir.md). Reads need HCMP_View, every change HCMP_Config.

const bar = { display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 } as const
const col = { display: 'flex', flexDirection: 'column', gap: 14 } as const

interface HsNs {
  name: string
  job: { state?: string; message?: string; time?: string }
}

const NS_KEY = 'hcmp.health.hsns'
const readNs = () => {
  try {
    return localStorage.getItem(NS_KEY) ?? ''
  } catch {
    return ''
  }
}

/// Foundation namespaces (remembered selection); polls while one is being created.
function useHsNs() {
  const [ns, setNsState] = useState(readNs())
  const api = useApi<HsNs[]>('/hs/namespaces', undefined)
  const creating = !!api.data?.some((n) => n.job.state === 'running')
  useEffect(() => {
    if (!creating) return
    const t = setInterval(api.reload, 3000)
    return () => clearInterval(t)
  }, [creating, api.reload])
  const list = api.data
  const current = list?.find((n) => n.name === ns)?.name ?? list?.[0]?.name ?? ''
  return {
    list,
    error: api.error,
    reload: api.reload,
    ns: current,
    setNs: (v: string) => {
      setNsState(v)
      try {
        localStorage.setItem(NS_KEY, v)
      } catch {
        /* storage blocked: the choice is just not remembered */
      }
    },
  }
}

function NsPicker({ list, ns, setNs }: { list: HsNs[]; ns: string; setNs: (v: string) => void }) {
  return (
    <Field label="Foundation namespace" id="hs-ns">
      <select id="hs-ns" className="input mono" value={ns} onChange={(e) => setNs(e.target.value)}>
        {list.map((n) => (
          <option key={n.name} value={n.name}>
            {n.name}
          </option>
        ))}
      </select>
    </Field>
  )
}

// ------------------------------------------------------------------ option lists (what the product pages' combo boxes offer)

type Item = string | Record<string, unknown>

function normalize(items: Item[], o: Opt): { value: string; label: string }[] {
  return items.map((it) => {
    if (typeof it === 'string') return { value: it, label: it }
    const value = String(it[o.value ?? 'id'] ?? '')
    return { value, label: String(it[o.label ?? 'name'] ?? it.description ?? value) }
  })
}

function useOptions(ns: string, o: Opt | undefined, form: Form) {
  const path = o ? (typeof o.path === 'function' ? o.path(form) : o.path) : null
  const api = useApi<{ items: Item[] }>(path ? `/hs/${enc(ns)}/${path}` : null)
  return useMemo(() => (o && api.data ? normalize(api.data.items, o) : []), [o, api.data])
}

// ------------------------------------------------------------------ generic form

const getPath = (rec: Record<string, unknown>, key: string): unknown => key.split('.').reduce<unknown>((o, k) => (o && typeof o === 'object' ? (o as Record<string, unknown>)[k] : undefined), rec)

function setPath(target: Record<string, unknown>, key: string, value: unknown) {
  const parts = key.split('.')
  let o = target
  for (const k of parts.slice(0, -1)) o = (o[k] ??= {}) as Record<string, unknown>
  o[parts[parts.length - 1]] = value
}

const visible = (f: FieldDef, form: Form) => !f.show || f.show(form)

function initial(spec: Spec, rec: Record<string, unknown> | null, preset: Form): Form {
  const form: Form = { ...preset }
  for (const f of spec.fields) {
    const raw = rec ? getPath(rec, f.key) : undefined
    if (f.kind === 'bool') form[f.key] = rec ? raw === true : f.default === true
    else if (f.kind === 'lines' || f.kind === 'multi') form[f.key] = Array.isArray(raw) ? (raw as string[]) : []
    else form[f.key] = raw == null ? (rec ? '' : f.default ?? '') : String(raw)
  }
  if (rec && spec.kind === 'facilities') form.timezoneRegion = String(rec.timezone ?? '').split('/')[0]
  if (rec && rec.identifierType) form._type = String(rec.identifierType)
  return form
}

function toBody(spec: Spec, form: Form, editing: boolean): Record<string, unknown> {
  const body: Record<string, unknown> = {}
  for (const f of spec.fields) {
    if (f.virtual || !visible(f, form) || (editing && (f.fixedOnEdit || f.createOnly))) continue
    const v = form[f.key]
    setPath(body, f.key, f.kind === 'lines' ? (v as string[]) : v)
  }
  return body
}

function FieldInput({ f, ns, form, set, idPrefix }: { f: FieldDef; ns: string; form: Form; set: (k: string, v: string | boolean | string[]) => void; idPrefix: string }) {
  const opts = useOptions(ns, f.options, form)
  const id = `${idPrefix}-${f.key.replace(/\W/g, '_')}`
  const v = form[f.key]
  const readOnly = !!f.readOnly
  if (f.kind === 'bool')
    return (
      <label style={{ display: 'flex', gap: 8, alignItems: 'center', fontSize: 14 }}>
        <input type="checkbox" checked={v === true} disabled={readOnly} onChange={(e) => set(f.key, e.target.checked)} />
        {f.label}
      </label>
    )
  const label = (
    <>
      {f.label}
      {f.required ? ' *' : ''}
    </>
  )
  let input: ReactNode
  if (f.kind === 'select')
    input = (
      <select id={id} className="input" value={String(v ?? '')} disabled={readOnly} onChange={(e) => set(f.key, e.target.value)}>
        <option value="">{f.required ? 'Choose…' : '(none)'}</option>
        {(f.choices ?? opts).map((o) => (
          <option key={o.value} value={o.value}>
            {o.label}
          </option>
        ))}
      </select>
    )
  else if (f.kind === 'combo')
    input = (
      <>
        <input id={id} className="input mono" list={`${id}-dl`} value={String(v ?? '')} readOnly={readOnly} onChange={(e) => set(f.key, e.target.value)} />
        <datalist id={`${id}-dl`}>
          {opts.map((o) => (
            <option key={o.value} value={o.value} />
          ))}
        </datalist>
      </>
    )
  else if (f.kind === 'multi')
    input = (
      <div id={id} role="group" aria-label={f.label} style={{ display: 'flex', gap: 14, flexWrap: 'wrap' }}>
        {opts.map((o) => {
          const sel = (v as string[]) ?? []
          return (
            <label key={o.value} style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
              <input type="checkbox" checked={sel.includes(o.value)} onChange={(e) => set(f.key, e.target.checked ? [...sel, o.value] : sel.filter((x) => x !== o.value))} />
              {o.label}
            </label>
          )
        })}
      </div>
    )
  else if (f.kind === 'lines')
    input = <textarea id={id} className="input mono" rows={3} value={((v as string[]) ?? []).join('\n')} onChange={(e) => set(f.key, e.target.value.split('\n').map((s) => s.trim()).filter(Boolean))} />
  else if (f.kind === 'area')
    input = <textarea id={id} className="input mono" rows={3} value={String(v ?? '')} onChange={(e) => set(f.key, e.target.value)} />
  else
    input = <input id={id} className={f.mono === false ? 'input' : 'input mono'} type={f.kind === 'number' ? 'number' : 'text'} value={String(v ?? '')} readOnly={readOnly} onChange={(e) => set(f.key, e.target.value)} />
  return (
    <Field label={label} id={id}>
      {input}
      {f.hint && <span className="dim" style={{ fontSize: 12 }}>{f.hint}</span>}
    </Field>
  )
}

// ------------------------------------------------------------------ one registry page

type Row = Record<string, unknown>
const rowId = (spec: Spec, r: Row) => String(r[spec.idKey ?? 'id'] ?? '')

function RegistryList({ spec, ns, picker, extra }: { spec: Spec; ns: string; picker: ReactNode; extra?: (rows: Row[]) => ReactNode }) {
  const lock = useLock('HCMP_Config')
  const [type, setType] = useState(spec.typeFilter?.default ?? '')
  const [q, setQ] = useState('')
  const fetched = useOptions(ns, spec.typeFilter?.options, {})
  const typeOpts = spec.typeFilter?.choices ?? fetched
  const first = typeOpts[0]?.value ?? ''
  const effType = spec.typeFilter?.required ? type || first : type
  const query = new URLSearchParams()
  if (effType) query.set('type', effType)
  if (q && spec.search) query.set('q', q)
  const api = useApi<{ items: Row[] }>(`/hs/${enc(ns)}/${spec.kind}${query.toString() ? '?' + query.toString() : ''}`)
  const [edit, setEdit] = useState<{ rec: Row | null; preset: Form } | null>(null)
  const [del, setDel] = useState<Row | null>(null)
  const rows = api.data?.items ?? []
  const open = async (r: Row, copy = false) => {
    try {
      const rec = await apiFetch<Row>(`/hs/${enc(ns)}/${spec.kind}/${enc(rowId(spec, r))}`)
      if (copy) {
        // the page's Copy: the same settings as a NEW service
        setEdit({ rec: { ...rec, name: `Copy.${rec.name}`, id: undefined }, preset: { _copy: true } })
      } else setEdit({ rec, preset: {} })
    } catch (e) {
      notify(errText(e), 'Error', 'error')
    }
  }
  return (
    <>
      <div style={bar}>
        {picker}
        {spec.typeFilter && (
          <Field label={spec.typeFilter.label} id="hs-type">
            <select id="hs-type" className="input" value={effType} onChange={(e) => setType(e.target.value)}>
              {!spec.typeFilter.required && <option value="">All</option>}
              {typeOpts.map((o) => (
                <option key={o.value} value={o.value}>
                  {o.label}
                </option>
              ))}
            </select>
          </Field>
        )}
        {spec.search && (
          <Field label="Search" id="hs-q">
            <input id="hs-q" className="input" value={q} onChange={(e) => setQ(e.target.value)} />
          </Field>
        )}
        {!spec.readOnly && (
          <button className="btn btn-primary" disabled={!!lock.disabled || (!!spec.typeFilter?.required && !effType)} title={lock.title} onClick={() => setEdit({ rec: null, preset: spec.typeFilter?.bodyKey ? { _type: effType } : {} })}>
            {spec.addLabel ?? 'New…'}
          </button>
        )}
      </div>
      <ErrorBox text={api.error} />
      {!api.data && !api.error && <Loading />}
      {api.data && (
        <DataTable
          rows={rows}
          rowKey={(r) => rowId(spec, r)}
          columns={spec.columns.map((c, i) => ({
            key: c.key,
            label: c.label,
            mono: c.mono,
            primary: i === 0,
            render: c.bool ? (r: Row) => <StatusPill tone={r[c.key] === 1 || r[c.key] === true || r[c.key] === '1' ? 'success' : 'neutral'}>{r[c.key] === 1 || r[c.key] === true || r[c.key] === '1' ? 'Yes' : 'No'}</StatusPill> : undefined,
            text: c.bool ? (r: Row) => (r[c.key] === 1 || r[c.key] === true || r[c.key] === '1' ? 'Yes' : 'No') : undefined,
          }))}
          renderActions={(r) => (
            <RowMenu label={`Actions for ${rowId(spec, r)}`}>
              {!spec.noEdit && (
                <button onClick={() => open(r)} disabled={!!lock.disabled}>
                  Edit
                </button>
              )}
              {spec.copy && (
                <button onClick={() => open(r, true)} disabled={!!lock.disabled}>
                  Copy
                </button>
              )}
              <button onClick={() => setDel(r)} disabled={!!lock.disabled}>
                Delete
              </button>
            </RowMenu>
          )}
        />
      )}
      {api.data && extra?.(rows)}
      {edit && <RecordDialog spec={spec} ns={ns} rec={edit.rec} preset={edit.preset} onClose={() => setEdit(null)} onDone={() => { setEdit(null); api.reload() }} />}
      {del && (
        <DeleteDialog
          title={`Delete ${spec.single} ${rowId(spec, del)}`}
          consequence={spec.deleteNote ?? `The ${spec.single} is removed from the registry of ${ns}.`}
          path={`/hs/${enc(ns)}/${spec.kind}/${enc(rowId(spec, del))}`}
          label="Delete"
          onClose={() => setDel(null)}
          onDone={() => {
            setDel(null)
            api.reload()
          }}
        />
      )}
    </>
  )
}

function RecordDialog({ spec, ns, rec, preset, onClose, onDone }: { spec: Spec; ns: string; rec: Row | null; preset: Form; onClose: () => void; onDone: () => void }) {
  const editing = !!rec && rec.id != null
  const [form, setForm] = useState<Form>(() => initial(spec, rec, preset))
  const set = (k: string, v: string | boolean | string[]) => setForm((f) => ({ ...f, [k]: v, ...(spec.onChange?.(k, v) ?? {}) }))
  const fields = spec.fields.filter((f) => visible(f, form) && !(editing && f.createOnly))
  const missing = fields.some((f) => f.required && (f.kind === 'multi' || f.kind === 'lines' ? false : String(form[f.key] ?? '').trim() === ''))
  const valid = !missing && (!spec.valid || spec.valid(form))
  return (
    <FormDialog
      title={editing ? `Edit ${spec.single}` : `New ${spec.single}`}
      label="Save"
      valid={valid}
      onClose={onClose}
      save={async () => {
        const body = toBody(spec, form, editing)
        if (spec.typeFilter?.bodyKey && !editing) body[spec.typeFilter.bodyKey] = form._type
        if (editing) await apiFetch(`/hs/${enc(ns)}/${spec.kind}/${enc(String(rec!.id))}`, { method: 'PUT', body: JSON.stringify(body) })
        else await apiFetch(`/hs/${enc(ns)}/${spec.kind}`, { method: 'POST', body: JSON.stringify(body) })
        notify(`${spec.single[0].toUpperCase() + spec.single.slice(1)} saved.`)
        onDone()
      }}
    >
      {spec.intro && <p className="dim" style={{ margin: 0 }}>{spec.intro}</p>}
      {fields.map((f) => (
        <FieldInput key={f.key} f={{ ...f, readOnly: f.readOnly || (editing && f.fixedOnEdit) }} ns={ns} form={form} set={set} idPrefix="hs-f" />
      ))}
      {spec.kind === 'services' && form.type === 'SOAP' && <ParseUrl ns={ns} set={set} />}
    </FormDialog>
  )
}

/// "Parse WebService URL" of the service registry page: host, port and path from a full URL.
function ParseUrl({ ns, set }: { ns: string; set: (k: string, v: string) => void }) {
  const [url, setUrl] = useState('')
  const [err, setErr] = useState<string | null>(null)
  return (
    <div style={{ display: 'flex', gap: 8, alignItems: 'flex-end', flexWrap: 'wrap' }}>
      <Field label="Parse a web service URL" id="hs-parse" grow>
        <input id="hs-parse" className="input mono" placeholder="https://host:port/path" value={url} onChange={(e) => setUrl(e.target.value)} />
      </Field>
      <button
        type="button"
        className="btn"
        disabled={!url.trim()}
        onClick={async () => {
          try {
            const r = await apiFetch<{ URL: string; Host: string; Port: string }>(`/hs/${enc(ns)}/services/parse-url`, { method: 'POST', body: JSON.stringify({ url: url.trim() }) })
            set('settings.URL', r.URL)
            set('settings.Host', r.Host)
            set('settings.Port', r.Port)
            setErr(null)
          } catch (e) {
            setErr(errText(e))
          }
        }}
      >
        Fill in
      </button>
      <ErrorBox text={err} />
    </div>
  )
}

// ------------------------------------------------------------------ OID registry export / import

interface ImportState {
  state: string
  message?: string
  total?: number
  errors?: number
  path?: string
}

function OidTools({ ns, rows }: { ns: string; rows: Row[] }) {
  const lock = useLock('HCMP_Config')
  const [open, setOpen] = useState<'' | 'export' | 'import'>('')
  const st = useApi<ImportState>(`/hs/${enc(ns)}/oids/import`, undefined)
  useEffect(() => {
    if (st.data?.state !== 'running') return
    const t = setInterval(st.reload, 2000)
    return () => clearInterval(t)
  }, [st.data?.state, st.reload])
  return (
    <Section
      title="Export and import"
      actions={
        <div style={{ display: 'flex', gap: 8 }}>
          <button className="btn" onClick={() => setOpen('export')} {...lock}>
            Export…
          </button>
          <button className="btn" onClick={() => setOpen('import')} {...lock}>
            Import…
          </button>
        </div>
      }
    >
      <p className="dim" style={{ margin: 0 }}>
        Exports the OID registry as XML into a server file and imports such a file again (the product&apos;s OID Registry Export and Import pages).
      </p>
      {st.data && st.data.state !== 'none' && (
        <div className="callout" role="status">
          <span>
            Last import ({st.data.path}): {st.data.state === 'running' ? 'running…' : st.data.state === 'done' ? `${st.data.total} items processed, ${st.data.errors} with errors` : `failed: ${st.data.message}`}
            {st.data.state === 'done' && !!st.data.errors && <span style={{ display: 'block', whiteSpace: 'pre-wrap' }}>{st.data.message}</span>}
          </span>
        </div>
      )}
      {open === 'export' && <ExportDialog ns={ns} rows={rows} onClose={() => setOpen('')} />}
      {open === 'import' && <ImportDialog ns={ns} onClose={() => setOpen('')} onDone={() => { setOpen(''); st.reload() }} />}
    </Section>
  )
}

function ExportDialog({ ns, rows, onClose }: { ns: string; rows: Row[]; onClose: () => void }) {
  const [what, setWhat] = useState<'all' | 'listed'>('all')
  const [path, setPath] = useState('')
  return (
    <FormDialog
      title="Export the OID registry"
      label="Export"
      valid
      onClose={onClose}
      save={async () => {
        const r = await apiFetch<{ path: string; count: number }>(`/hs/${enc(ns)}/oids/export`, {
          method: 'POST',
          body: JSON.stringify({ path: path.trim(), ids: what === 'all' ? [] : rows.map((x) => String(x.id)) }),
        })
        notify(`${r.count} items exported to ${r.path}`)
        onClose()
      }}
    >
      <div style={{ display: 'flex', gap: 14, flexWrap: 'wrap' }}>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="radio" name="hs-ex" checked={what === 'all'} onChange={() => setWhat('all')} />
          All items
        </label>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="radio" name="hs-ex" checked={what === 'listed'} onChange={() => setWhat('listed')} />
          The {rows.length} items listed now (current filter)
        </label>
      </div>
      <Field label="File on the server (empty: OIDRegistryExport_<date>.xml in the export folder; an existing file is never overwritten)" id="hs-ex-path">
        <input id="hs-ex-path" className="input mono" value={path} placeholder="/data/export/oids.xml" onChange={(e) => setPath(e.target.value)} />
      </Field>
    </FormDialog>
  )
}

function ImportDialog({ ns, onClose, onDone }: { ns: string; onClose: () => void; onDone: () => void }) {
  const [mode, setMode] = useState<'upload' | 'path'>('upload')
  const [file, setFile] = useState<File | null>(null)
  const [path, setPath] = useState('')
  return (
    <FormDialog
      title="Import OID registry items"
      label="Import"
      valid={mode === 'upload' ? !!file : !!path.trim()}
      onClose={onClose}
      save={async () => {
        if (mode === 'upload') await uploadFile(`/hs/${enc(ns)}/oids/import/upload`, file!)
        else await apiFetch(`/hs/${enc(ns)}/oids/import`, { method: 'POST', body: JSON.stringify({ path: path.trim() }) })
        notify('The import runs in the background: the result appears on this page.')
        onDone()
      }}
    >
      <div style={{ display: 'flex', gap: 14, flexWrap: 'wrap' }}>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="radio" name="hs-im" checked={mode === 'upload'} onChange={() => setMode('upload')} />
          Upload an export file from this computer
        </label>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="radio" name="hs-im" checked={mode === 'path'} onChange={() => setMode('path')} />
          A file on the server
        </label>
      </div>
      {mode === 'upload' ? (
        <Field label="Export file (.xml)" id="hs-im-file">
          <input id="hs-im-file" className="input" type="file" accept=".xml,text/xml" onChange={(e) => setFile(e.target.files?.[0] ?? null)} />
        </Field>
      ) : (
        <Field label="Path on the server" id="hs-im-path">
          <input id="hs-im-path" className="input mono" value={path} placeholder="/data/export/oids.xml" onChange={(e) => setPath(e.target.value)} />
        </Field>
      )}
    </FormDialog>
  )
}

// ------------------------------------------------------------------ pages

export function HealthShareRegistryPage({ kind }: { kind: string }) {
  const spec = hsSpecs[kind]
  const s = useHsNs()
  return (
    <>
      <PageHeader breadcrumb={`Health / HealthShare / ${spec.title}`} title={spec.title} description={spec.description} />
      {s.error && <ErrorBox text={s.error} />}
      {!s.list && !s.error && <Loading />}
      {s.list && s.list.length === 0 && <p className="dim">No foundation namespace on this instance. Create one under Health / HealthShare / Foundation Namespaces.</p>}
      {s.list && s.list.length > 0 && (
        <div style={col}>
          <RegistryList spec={spec} ns={s.ns} picker={<NsPicker list={s.list} ns={s.ns} setNs={s.setNs} />} extra={kind === 'oids' ? (rows) => <OidTools ns={s.ns} rows={rows} /> : undefined} />
        </div>
      )}
    </>
  )
}

export function HealthShareNamespacesPage() {
  const s = useHsNs()
  const lock = useLock('HCMP_Config')
  const [create, setCreate] = useState(false)
  const [name, setName] = useState('')
  return (
    <>
      <PageHeader
        breadcrumb="Health / HealthShare / Foundation Namespaces"
        title="Foundation Namespaces"
        description="The registries live in a HealthShare foundation namespace (a database and a namespace with the HealthShare mappings). The same namespaces hold FHIR servers."
        actions={
          <button className="btn btn-primary" onClick={() => setCreate(true)} {...lock}>
            New foundation namespace…
          </button>
        }
      />
      {s.error && <ErrorBox text={s.error} />}
      {!s.list && !s.error && <Loading />}
      {s.list && (
        <DataTable
          rows={s.list}
          rowKey={(n) => n.name}
          columns={[
            { key: 'name', label: 'Namespace', mono: true, primary: true },
            {
              key: 'job',
              label: 'Creation',
              text: (n) => n.job.state ?? '',
              render: (n) =>
                n.job.state ? (
                  <StatusPill tone={n.job.state === 'done' ? 'success' : n.job.state === 'error' ? 'danger' : 'warning'}>
                    {n.job.state === 'running' ? 'Creating…' : n.job.state === 'done' ? 'Created' : 'Failed'}
                    {n.job.state === 'error' && <span style={{ marginLeft: 6 }}>{n.job.message}</span>}
                  </StatusPill>
                ) : (
                  <span className="dim">existing</span>
                ),
            },
          ]}
        />
      )}
      {create && (
        <FormDialog
          title="New foundation namespace"
          label="Create namespace"
          valid={/^[A-Za-z][A-Za-z0-9]{0,29}$/.test(name)}
          onClose={() => setCreate(false)}
          save={async () => {
            await apiFetch('/hs/namespaces', { method: 'POST', body: JSON.stringify({ name }) })
            notify(`Creating foundation namespace ${name}: it takes about a minute.`)
            setCreate(false)
            setName('')
            s.reload()
          }}
        >
          <p className="dim" style={{ margin: 0 }}>
            Runs the product&apos;s foundation installer (HS.Util.Installer.Foundation) in the background; the list shows its progress.
          </p>
          <Field label="Namespace name (letters and digits)" id="hs-nsname">
            <input id="hs-nsname" className="input mono" value={name} maxLength={30} autoFocus onChange={(e) => setName(e.target.value)} />
          </Field>
        </FormDialog>
      )}
    </>
  )
}
