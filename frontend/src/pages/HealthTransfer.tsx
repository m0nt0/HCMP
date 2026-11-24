import { useEffect, useState } from 'react'
import { ConfirmDialog } from '../components/ConfirmDialog'
import { DataTable, type Column } from '../components/DataTable'
import { notify } from '../components/Notice'
import { RowMenu, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch, uploadFile } from '../lib/apiClient'
import { Field } from './pageBits'
import { errText } from './pageUtil'
import { useApi } from './interopBits'
import { FormDialog } from './InteropAdmin'
import { Section } from './interopDefs'
import { enc, type Job } from './healthBits'

/// Bulk export / import and custom search parameters of one FHIR endpoint (%ZHCMP.Portal.Health, doc/health-fhir.md). Everything long runs as a
/// background job; the lists poll while one runs. Changes need HCMP_Config (reindex after a search-parameter change: HCMP_Operate).

const bar = { display: 'flex', gap: 8, flexWrap: 'wrap' } as const

// ------------------------------------------------------------------ bulk export / import

interface Transfer {
  key: number
  kind: 'export' | 'import'
  state: 'running' | 'complete' | 'error' | 'canceled'
  message: string
  started: string
  ended: string
  path: string
  // export
  types?: string
  current?: string
  total?: number
  done?: number
  resources?: number
  files?: { name: string; size: number }[] | number
  // import
  errorCount?: number
  errors?: { file: string; message: string }[]
}

const tone = (s: string) => (s === 'complete' ? 'success' : s === 'error' ? 'danger' : s === 'running' ? 'warning' : 'neutral')

function result(t: Transfer) {
  if (t.kind === 'export') {
    const files = Array.isArray(t.files) ? t.files : []
    if (t.state === 'running') return `${t.done ?? 0} of ${t.total ?? 0} resource types (${t.current || '…'}), ${t.resources ?? 0} resources so far`
    return `${t.message}: ${t.resources ?? 0} resources in ${files.length} file${files.length === 1 ? '' : 's'}${files.length ? ` (${files.map((f) => `${f.name} ${f.size} B`).join(', ')})` : ''}`
  }
  const err = t.errorCount ?? 0
  return `${t.message}: ${t.files ?? 0} file(s), ${t.resources ?? 0} resources${err ? `, ${err} error${err === 1 ? '' : 's'}` : ''}`
}

export function TransferSection({ ns, id }: { ns: string; id: number }) {
  const lock = useLock('HCMP_Config')
  const base = `/fhir/${enc(ns)}/endpoints/${id}`
  const api = useApi<Transfer[]>(`${base}/transfers`)
  const [dlg, setDlg] = useState<'export' | 'import' | null>(null)
  const active = !!api.data?.some((t) => t.state === 'running')
  useEffect(() => {
    if (!active) return
    const t = setInterval(api.reload, 2000)
    return () => clearInterval(t)
  }, [active, api.reload])
  const rows = api.data ?? []
  return (
    <Section
      title="Bulk export and import"
      actions={
        <div style={bar}>
          <button className="btn" onClick={() => setDlg('export')} disabled={active || !!lock.disabled} title={lock.title}>
            Export…
          </button>
          <button className="btn" onClick={() => setDlg('import')} disabled={active || !!lock.disabled} title={lock.title}>
            Import…
          </button>
        </div>
      }
    >
      <p className="dim" style={{ margin: 0 }}>
        Export writes one NDJSON file per resource type into a folder on the server; import loads resources, Bundles, NDJSON or XML files (uploaded, or a file or folder on the server) with the product's data loader. Both run as background jobs, one at a time per endpoint.
      </p>
      {api.error && <p role="alert">{api.error}</p>}
      {rows.length > 0 && (
        <DataTable
          rows={rows}
          rowKey={(t) => String(t.key)}
          columns={[
            { key: 'kind', label: 'Transfer', primary: true, render: (t) => (t.kind === 'export' ? 'Export' : 'Import') },
            { key: 'state', label: 'Status', render: (t) => <StatusPill tone={tone(t.state)}>{t.state}</StatusPill>, text: (t) => t.state },
            { key: 'started', label: 'Started', mono: true },
            { key: 'path', label: 'Server path', mono: true },
            {
              key: 'message',
              label: 'Result',
              text: (t) => result(t),
              render: (t) => (
                <span style={{ overflowWrap: 'anywhere' }}>
                  {t.state === 'error' ? t.message : result(t)}
                  {(t.errors ?? []).slice(0, 3).map((e, i) => (
                    <span key={i} style={{ display: 'block' }} className="dim">
                      {e.file}: {e.message}
                    </span>
                  ))}
                  {(t.errors?.length ?? 0) > 3 && <span className="dim">and {(t.errors?.length ?? 0) - 3} more</span>}
                </span>
              ),
            },
          ]}
          renderActions={(t) =>
            t.state === 'running' ? (
              <RowMenu label={`Actions for transfer ${t.key}`}>
                <button
                  disabled={!!lock.disabled}
                  onClick={async () => {
                    try {
                      await apiFetch(`${base}/transfers/${t.key}`, { method: 'DELETE' })
                      notify('Cancel requested.')
                      api.reload()
                    } catch (e) {
                      notify(errText(e), 'Error', 'error')
                    }
                  }}
                >
                  Cancel
                </button>
              </RowMenu>
            ) : null
          }
        />
      )}
      {api.data && rows.length === 0 && <p className="dim" style={{ margin: 0 }}>No export or import since the last restart.</p>}
      {dlg === 'export' && <ExportDialog base={base} onClose={() => setDlg(null)} onDone={() => { setDlg(null); api.reload() }} />}
      {dlg === 'import' && <ImportDialog base={base} onClose={() => setDlg(null)} onDone={() => { setDlg(null); api.reload() }} />}
    </Section>
  )
}

function ExportDialog({ base, onClose, onDone }: { base: string; onClose: () => void; onDone: () => void }) {
  const [types, setTypes] = useState('')
  const [path, setPath] = useState('')
  return (
    <FormDialog
      title="Export FHIR data"
      label="Start export"
      valid
      onClose={onClose}
      save={async () => {
        const r = await apiFetch<{ path: string }>(`${base}/export`, {
          method: 'POST',
          body: JSON.stringify({ path: path.trim(), types: types.split(/[\s,]+/).filter(Boolean) }),
        })
        notify(`Export started into ${r.path}.`)
        onDone()
      }}
    >
      <Field label="Resource types (optional, comma separated; empty = every type that holds data)" id="fx-types">
        <input id="fx-types" className="input mono" value={types} placeholder="Patient, Observation" onChange={(e) => setTypes(e.target.value)} />
      </Field>
      <Field label="Folder on the server (optional)" id="fx-path">
        <input id="fx-path" className="input mono" value={path} placeholder="default: a new folder under the instance's export directory" onChange={(e) => setPath(e.target.value)} />
      </Field>
    </FormDialog>
  )
}

function ImportDialog({ base, onClose, onDone }: { base: string; onClose: () => void; onDone: () => void }) {
  const [mode, setMode] = useState<'upload' | 'path'>('upload')
  const [file, setFile] = useState<File | null>(null)
  const [path, setPath] = useState('')
  return (
    <FormDialog
      title="Import FHIR data"
      label="Start import"
      valid={mode === 'upload' ? !!file : !!path.trim()}
      onClose={onClose}
      save={async () => {
        if (mode === 'upload') await uploadFile(`${base}/import/upload`, file!)
        else await apiFetch(`${base}/import`, { method: 'POST', body: JSON.stringify({ path: path.trim() }) })
        notify('Import started.')
        onDone()
      }}
    >
      <p className="dim" style={{ margin: 0 }}>
        Resources are written into the endpoint as the product's data loader does (resources with an id are created or replaced). Files can hold one resource, a Bundle, or NDJSON (one resource per line).
      </p>
      <div style={{ display: 'flex', gap: 14, flexWrap: 'wrap' }}>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="radio" name="fi-mode" checked={mode === 'upload'} onChange={() => setMode('upload')} />
          Upload a file from this computer
        </label>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="radio" name="fi-mode" checked={mode === 'path'} onChange={() => setMode('path')} />
          A file or folder on the server
        </label>
      </div>
      {mode === 'upload' ? (
        <Field label="File (.json, .ndjson or .xml)" id="fi-file">
          <input id="fi-file" className="input" type="file" accept=".json,.ndjson,.xml" onChange={(e) => setFile(e.target.files?.[0] ?? null)} />
        </Field>
      ) : (
        <Field label="Path on the server" id="fi-path">
          <input id="fi-path" className="input mono" value={path} placeholder="/data/fhir/export" onChange={(e) => setPath(e.target.value)} />
        </Field>
      )}
    </FormDialog>
  )
}

// ------------------------------------------------------------------ search parameters

interface Sp {
  id: string
  code: string
  type: string
  resourceType: string
  expression: string
  url: string
  custom: boolean
  package?: string
}

interface SpList {
  types: string[]
  params: Sp[]
  custom: Sp[]
}

const SP_TYPES = ['string', 'token', 'date', 'number', 'reference', 'quantity', 'uri']

/// Polls a product job (Utils:Job) until it ends; resolves with its final record.
async function waitJob(ns: string, key: string): Promise<Job> {
  for (;;) {
    await new Promise((r) => setTimeout(r, 2000))
    const j = await apiFetch<Job>(`/fhir/${enc(ns)}/jobs/${enc(key)}`)
    if (j.status !== 'pending' && j.status !== 'running') return j
  }
}

export function SearchParamSection({ ns, id }: { ns: string; id: number }) {
  const lock = useLock('HCMP_Config')
  const base = `/fhir/${enc(ns)}/endpoints/${id}`
  const [type, setType] = useState('Patient')
  const api = useApi<SpList>(`${base}/searchparams?type=${enc(type)}`)
  const [add, setAdd] = useState(false)
  const [del, setDel] = useState<Sp | null>(null)
  const [working, setWorking] = useState('')
  const types = api.data?.types ?? [type]
  /// job -> (then) the follow-up; shows what is going on and reloads the lists at the end
  const follow = async (what: string, job: Job, then?: () => Promise<unknown>) => {
    setWorking(what)
    try {
      const j = await waitJob(ns, job.job_key)
      if (j.status !== 'complete') throw new Error(`${what} failed: ${typeof j.error === 'string' ? j.error : JSON.stringify(j.error ?? j.status)}`)
      if (then) await then()
      notify(`${what}: done.`)
    } catch (e) {
      notify(errText(e), 'Error', 'error')
    } finally {
      setWorking('')
      api.reload()
    }
  }
  const cols = (withType: boolean): Column<Sp>[] => [
    { key: 'code', label: 'Code', mono: true, primary: true },
    ...(withType ? [{ key: 'resourceType' as const, label: 'Resource type', mono: true }] : []),
    { key: 'type', label: 'Type' },
    { key: 'expression', label: 'FHIRPath expression', mono: true },
    { key: 'custom', label: 'Origin', text: (s: Sp) => (s.custom ? 'custom' : 'package'), render: (s: Sp) => (s.custom ? <StatusPill tone="warning">custom</StatusPill> : <span className="dim">package</span>) },
  ]
  return (
    <Section
      title="Search parameters"
      actions={
        <button className="btn" onClick={() => setAdd(true)} disabled={!!working || !!lock.disabled} title={lock.title}>
          Add search parameter…
        </button>
      }
    >
      <p className="dim" style={{ margin: 0 }}>
        The search parameters the endpoint supports come from its metadata packages. A custom one is a SearchParameter resource in a small FHIR package that is added to this endpoint; the resource type is then reindexed so existing resources can be found with it.
      </p>
      {working && (
        <div className="callout" role="status">
          <span>{working}: running in the background…</span>
        </div>
      )}
      {api.error && <p role="alert">{api.error}</p>}
      {api.data && (
        <>
          <h3 style={{ margin: 0, fontSize: 15 }}>Custom search parameters</h3>
          {api.data.custom.length === 0 ? (
            <p className="dim" style={{ margin: 0 }}>None on this endpoint.</p>
          ) : (
            <DataTable
              rows={api.data.custom}
              rowKey={(s) => s.id}
              columns={cols(true).filter((c) => c.key !== 'custom')}
              renderActions={(s) => (
                <RowMenu label={`Actions for ${s.code}`}>
                  <button className="menu-danger" disabled={!!working || !!lock.disabled} onClick={() => setDel(s)}>
                    Remove…
                  </button>
                </RowMenu>
              )}
            />
          )}
          <div style={{ display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap' }}>
            <Field label="All search parameters of resource type" id="sp-type">
              <select id="sp-type" className="input mono" value={type} onChange={(e) => setType(e.target.value)}>
                {types.map((t) => (
                  <option key={t} value={t}>
                    {t}
                  </option>
                ))}
              </select>
            </Field>
          </div>
          <DataTable rows={api.data.params} rowKey={(s) => s.id} columns={cols(false)} />
        </>
      )}
      {add && (
        <AddDialog
          types={types}
          initial={type}
          base={base}
          onClose={() => setAdd(false)}
          onDone={(job, rt, code) => {
            setAdd(false)
            void follow(`Adding ${code} to ${rt}`, job, async () => {
              await apiFetch(`${base}/reindex`, { method: 'POST', body: JSON.stringify({ types: [rt] }) })
              notify(`Reindex of ${rt} started.`)
            })
          }}
        />
      )}
      {del && (
        <RemoveDialog
          base={base}
          sp={del}
          onClose={() => setDel(null)}
          onDone={(job, pkg) => {
            const s = del
            setDel(null)
            void follow(`Removing ${s.code}`, job, async () => {
              await apiFetch(`/fhir/${enc(ns)}/packages/${enc(pkg)}`, { method: 'DELETE' })
            })
          }}
        />
      )}
    </Section>
  )
}

function RemoveDialog({ base, sp, onClose, onDone }: { base: string; sp: Sp; onClose: () => void; onDone: (job: Job, pkg: string) => void }) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  return (
    <ConfirmDialog
      title="Remove search parameter"
      consequence={
        <>
          Removes the custom search parameter <strong className="mono">{sp.code}</strong> of {sp.resourceType} from this endpoint and deletes its package <span className="mono">{sp.package}</span>. Searches that use it will fail afterwards. Resources are not changed.
        </>
      }
      confirmLabel="Remove search parameter"
      busy={busy}
      error={error}
      onClose={onClose}
      onConfirm={async () => {
        setBusy(true)
        setError(null)
        try {
          const r = await apiFetch<{ job: Job; package: string }>(`${base}/searchparams/${enc(sp.id)}`, { method: 'DELETE' })
          onDone(r.job, r.package)
        } catch (e) {
          setError(errText(e))
          setBusy(false)
        }
      }}
    />
  )
}

function AddDialog({ types, initial, base, onClose, onDone }: { types: string[]; initial: string; base: string; onClose: () => void; onDone: (job: Job, resourceType: string, code: string) => void }) {
  const [f, setF] = useState({ resourceType: initial, code: '', type: 'string', expression: '', description: '' })
  const expr = f.expression || `${f.resourceType}.`
  return (
    <FormDialog
      title="Add a search parameter"
      label="Add search parameter"
      valid={/^[a-z][a-z0-9-]{0,39}$/.test(f.code) && expr.length > f.resourceType.length + 1}
      onClose={onClose}
      save={async () => {
        const r = await apiFetch<{ job: Job }>(`${base}/searchparams`, { method: 'POST', body: JSON.stringify({ ...f, expression: expr }) })
        notify(`Adding ${f.code}: a background job (about 10 seconds), then the reindex.`)
        onDone(r.job, f.resourceType, f.code)
      }}
    >
      <Field label="Resource type" id="spa-rt">
        <select id="spa-rt" className="input mono" value={f.resourceType} onChange={(e) => setF({ ...f, resourceType: e.target.value, expression: '' })}>
          {types.map((t) => (
            <option key={t} value={t}>
              {t}
            </option>
          ))}
        </select>
      </Field>
      <Field label="Code (the name used in searches: lower case letters, digits, hyphens)" id="spa-code">
        <input id="spa-code" className="input mono" value={f.code} maxLength={40} autoFocus placeholder="nickname" onChange={(e) => setF({ ...f, code: e.target.value })} />
      </Field>
      <Field label="Type" id="spa-type">
        <select id="spa-type" className="input" value={f.type} onChange={(e) => setF({ ...f, type: e.target.value })}>
          {SP_TYPES.map((t) => (
            <option key={t} value={t}>
              {t}
            </option>
          ))}
        </select>
      </Field>
      <Field label="FHIRPath expression (starts with the resource type)" id="spa-expr">
        <input id="spa-expr" className="input mono" value={expr} placeholder={`${f.resourceType}.name.text`} onChange={(e) => setF({ ...f, expression: e.target.value })} />
      </Field>
      <Field label="Description (optional)" id="spa-desc">
        <input id="spa-desc" className="input" value={f.description} maxLength={500} onChange={(e) => setF({ ...f, description: e.target.value })} />
      </Field>
    </FormDialog>
  )
}
