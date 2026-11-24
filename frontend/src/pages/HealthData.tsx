import { useEffect, useState, type ReactNode } from 'react'
import { ConfirmDialog } from '../components/ConfirmDialog'
import { DataTable } from '../components/DataTable'
import { Modal } from '../components/Modal'
import { notify } from '../components/Notice'
import { InfoIcon } from '../components/icons'
import { ChipList, PageHeader, RowMenu, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch, uploadFile } from '../lib/apiClient'
import { ErrorBox, Field, Loading, YesNo } from './pageBits'
import { errText } from './pageUtil'
import { useApi } from './interopBits'
import { FormDialog } from './InteropAdmin'
import { pre, Section } from './interopDefs'
import { SearchParamSection, TransferSection } from './HealthTransfer'
import { enc, JobTable, NsSelect, useFhirNs, WithEndpoint, running, type Job, type Metrics } from './healthBits'

/// Health -> FHIR Packages, Repository Data and Maintenance (M18 phase 6; %ZHCMP.Portal.Health).
/// Packages: reads HCMP_View, import/delete HCMP_Config. Repository Data: counts HCMP_View, the search tester returns patient data and
/// needs HCMP_Messages (the same resource that guards Interoperability message bodies). Maintenance (reindex): HCMP_Operate.

const bar = { display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 } as const
const col = { display: 'flex', flexDirection: 'column', gap: 14 } as const

// ------------------------------------------------------------------ packages

interface Pkg {
  id: string
  name: string
  version: string
  type: string
  core_version?: string
  title?: string
  description?: string
  canonical?: string
  dependencies?: string[]
  loaded_from?: string
  hasDependency: boolean
  inUse: boolean
}

export function HealthPackagesPage() {
  const s = useFhirNs()
  return (
    <>
      <PageHeader
        breadcrumb="Health / FHIR Packages"
        title="FHIR Packages"
        description="NPM FHIR packages installed in a foundation namespace: base specifications, profiles and implementation guides. Endpoints validate and search against the packages in their metadata set."
      />
      {s.error && <ErrorBox text={s.error} />}
      {!s.list && !s.error && <Loading />}
      {s.list && s.list.length === 0 && <p className="dim">No foundation namespace yet: create one under Health / FHIR Servers.</p>}
      {s.list && s.ns && <Packages ns={s.ns} picker={<NsSelect list={s.list} ns={s.ns} setNs={s.setNs} />} />}
    </>
  )
}

function Packages({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Config')
  const api = useApi<Pkg[]>(`/fhir/${enc(ns)}/packages`)
  const [imp, setImp] = useState(false)
  const [show, setShow] = useState<Pkg | null>(null)
  const [del, setDel] = useState<Pkg | null>(null)
  return (
    <>
      <div style={bar}>
        {picker}
        <button className="btn btn-primary" onClick={() => setImp(true)} {...lock}>
          Import package…
        </button>
      </div>
      <ErrorBox text={api.error} />
      {!api.data && !api.error && <Loading />}
      {api.data && (
        <DataTable
          rows={api.data}
          rowKey={(p) => p.id}
          columns={[
            { key: 'id', label: 'Package', mono: true, primary: true },
            { key: 'type', label: 'Type' },
            { key: 'core_version', label: 'FHIR version', mono: true, text: (p) => p.core_version ?? '' },
            { key: 'title', label: 'Title', text: (p) => p.title ?? '' },
            { key: 'dependencies', label: 'Depends on', render: (p) => <ChipList items={p.dependencies ?? []} />, text: (p) => (p.dependencies ?? []).join(' ') },
            { key: 'inUse', label: 'In use by an endpoint', render: (p) => <YesNo value={p.inUse} />, text: (p) => (p.inUse ? 'Yes' : 'No') },
          ]}
          renderActions={(p) => (
            <RowMenu label={`Actions for ${p.id}`}>
              <button onClick={() => setShow(p)}>Details</button>
              <button
                className="menu-danger"
                onClick={() => setDel(p)}
                disabled={!!lock.disabled || p.inUse || p.hasDependency}
                title={p.inUse ? 'In use by an endpoint' : p.hasDependency ? 'Another package depends on it' : lock.title}
              >
                Delete…
              </button>
            </RowMenu>
          )}
        />
      )}
      {show && (
        <Modal title={show.id} onClose={() => setShow(null)}>
          <pre className="mono" style={pre}>{JSON.stringify(show, null, 2)}</pre>
        </Modal>
      )}
      {del && (
        <ConfirmDialog
          title="Delete FHIR package"
          consequence={<>Removes package <strong className="mono">{del.id}</strong> from {ns}: its definitions are no longer available to endpoints. It can be imported again from the .tgz.</>}
          confirmLabel="Delete package"
          onClose={() => setDel(null)}
          onConfirm={async () => {
            try {
              await apiFetch(`/fhir/${enc(ns)}/packages/${enc(del.id)}`, { method: 'DELETE' })
              notify(`${del.id} deleted.`)
              setDel(null)
              api.reload()
            } catch (e) {
              notify(errText(e), 'Error', 'error')
              setDel(null)
            }
          }}
        />
      )}
      {imp && <ImportDialog ns={ns} onClose={() => setImp(false)} onDone={() => { setImp(false); api.reload() }} />}
    </>
  )
}

function ImportDialog({ ns, onClose, onDone }: { ns: string; onClose: () => void; onDone: () => void }) {
  const [mode, setMode] = useState<'upload' | 'path'>('upload')
  const [file, setFile] = useState<File | null>(null)
  const [path, setPath] = useState('')
  return (
    <FormDialog
      title="Import a FHIR package"
      label="Import"
      valid={mode === 'upload' ? !!file : !!path.trim()}
      onClose={onClose}
      save={async () => {
        const r = mode === 'upload' ? await uploadFile<{ id: string }>(`/fhir/${enc(ns)}/packages/upload`, file!) : await apiFetch<{ id: string }>(`/fhir/${enc(ns)}/packages/import`, { method: 'POST', body: JSON.stringify({ path: path.trim() }) })
        notify(`Package ${r.id} imported.`)
        onDone()
      }}
    >
      <p className="dim" style={{ margin: 0 }}>
        Imports an NPM FHIR package (the .tgz that <span className="mono">npm pack</span> or a package registry produces). Downloading from a registry is not offered here: this portal does not reach out to the internet.
      </p>
      <div style={{ display: 'flex', gap: 14, flexWrap: 'wrap' }}>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="radio" name="fp-mode" checked={mode === 'upload'} onChange={() => setMode('upload')} />
          Upload a .tgz from this computer
        </label>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="radio" name="fp-mode" checked={mode === 'path'} onChange={() => setMode('path')} />
          A file or folder on the server
        </label>
      </div>
      {mode === 'upload' ? (
        <Field label="Package file (.tgz)" id="fp-file">
          <input id="fp-file" className="input" type="file" accept=".tgz,.tar.gz,application/gzip" onChange={(e) => setFile(e.target.files?.[0] ?? null)} />
        </Field>
      ) : (
        <Field label="Path on the server (a .tgz, or a folder holding package.json)" id="fp-path">
          <input id="fp-path" className="input mono" value={path} placeholder="/data/packages/my.ig-1.0.0.tgz" onChange={(e) => setPath(e.target.value)} />
        </Field>
      )}
    </FormDialog>
  )
}

// ------------------------------------------------------------------ repository data

export function HealthDataPage() {
  return (
    <>
      <PageHeader
        breadcrumb="Health / Repository Data"
        title="Repository Data"
        description="What a FHIR endpoint stores: resource counts per type, and a read-only search tester that runs a GET through the server's own API."
      />
      <WithEndpoint>{(ns, ep, picker) => <DataBody ns={ns} id={ep.serviceId} picker={picker} />}</WithEndpoint>
    </>
  )
}

interface SearchResult {
  status: string
  resource?: { resourceType?: string; total?: number; entry?: unknown[] } & Record<string, unknown>
}

function DataBody({ ns, id, picker }: { ns: string; id: number; picker: ReactNode }) {
  const counts = useApi<Metrics>(`/fhir/${enc(ns)}/endpoints/${id}/counts`)
  const lock = useLock('HCMP_Messages')
  const [type, setType] = useState('Patient')
  const [query, setQuery] = useState('_count=10')
  const [res, setRes] = useState<SearchResult | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const run = async () => {
    setBusy(true)
    setError(null)
    setRes(null)
    try {
      setRes(await apiFetch<SearchResult>(`/fhir/${enc(ns)}/endpoints/${id}/search?type=${enc(type.trim())}&query=${enc(query.trim())}`))
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }
  const stats = counts.data?.table_stats ?? []
  const total = res?.resource?.total
  return (
    <div style={col}>
      <div style={bar}>
        {picker}
        <button className="btn" onClick={counts.reload}>
          Refresh counts
        </button>
      </div>
      <Section title="Resources per type" actions={counts.data && <span className="dim">{counts.data.rsrc_count ?? 0} in total</span>}>
        <ErrorBox text={counts.error} />
        {!counts.data && !counts.error && <Loading />}
        {counts.data && stats.length === 0 && <p className="dim" style={{ margin: 0 }}>This endpoint holds no resources yet.</p>}
        {stats.length > 0 && (
          <DataTable
            rows={stats}
            rowKey={(r) => r.resourceType}
            columns={[
              { key: 'resourceType', label: 'Resource type', mono: true, primary: true },
              { key: 'count', label: 'Resources' },
            ]}
            renderActions={(r) => (
              <RowMenu label={`Actions for ${r.resourceType}`}>
                <button onClick={() => { setType(r.resourceType); setQuery('_count=10') }}>Use in search tester</button>
              </RowMenu>
            )}
          />
        )}
      </Section>
      <Section title="Search tester">
        <div className="callout" role="note">
          <InfoIcon />
          <span>Results contain patient data, so this needs the HCMP_Messages resource (the same one that guards Interoperability message bodies). Only GET is possible; nothing is changed.</span>
        </div>
        <form
          style={bar}
          onSubmit={(e) => {
            e.preventDefault()
            run()
          }}
        >
          <Field label="Resource type (or Type/id, or metadata)" id="fs-type">
            <input id="fs-type" className="input mono" list="fs-types" value={type} onChange={(e) => setType(e.target.value)} />
            <datalist id="fs-types">
              {[...stats.map((r) => r.resourceType), 'metadata'].map((t) => (
                <option key={t} value={t} />
              ))}
            </datalist>
          </Field>
          <Field label="Search parameters" id="fs-query" grow>
            <input id="fs-query" className="input mono" value={query} placeholder="family=Smith&_count=10" onChange={(e) => setQuery(e.target.value)} />
          </Field>
          <button className="btn btn-primary" type="submit" disabled={busy || !type.trim() || !!lock.disabled} title={lock.title}>
            {busy ? 'Searching…' : 'Search'}
          </button>
        </form>
        <ErrorBox text={error} />
        {res && (
          <>
            <div style={{ display: 'flex', gap: 10, alignItems: 'center', flexWrap: 'wrap' }}>
              <StatusPill tone={res.status.startsWith('2') ? 'success' : 'danger'}>{res.status}</StatusPill>
              {res.resource?.resourceType && <span className="mono">{res.resource.resourceType}</span>}
              {total != null && <span>{total} match{total === 1 ? '' : 'es'}</span>}
            </div>
            <pre className="mono" style={{ ...pre, maxHeight: 460 }} aria-label="Response">{JSON.stringify(res.resource ?? {}, null, 2)}</pre>
          </>
        )}
      </Section>
      <TransferSection ns={ns} id={id} />
    </div>
  )
}

// ------------------------------------------------------------------ maintenance

interface Detail {
  endpoint: { reindexing: boolean; url: string }
  metrics: Metrics
  jobs: Job[]
  reindexTables: string[]
}

export function HealthMaintenancePage() {
  return (
    <>
      <PageHeader
        breadcrumb="Health / Maintenance"
        title="Maintenance"
        description="Search-index maintenance of a FHIR endpoint: after a search parameter or package change, the search tables are rebuilt (reindexed) by a background job. Needs HCMP_Operate."
      />
      <WithEndpoint>{(ns, ep, picker) => <Maintenance ns={ns} id={ep.serviceId} picker={picker} />}</WithEndpoint>
    </>
  )
}

function Maintenance({ ns, id, picker }: { ns: string; id: number; picker: ReactNode }) {
  const lock = useLock('HCMP_Operate')
  const api = useApi<Detail>(`/fhir/${enc(ns)}/endpoints/${id}`)
  const [sel, setSel] = useState<string[]>([])
  const [busy, setBusy] = useState(false)
  const active = !!api.data && (api.data.reindexTables.length > 0 || api.data.endpoint.reindexing || api.data.jobs.some(running))
  useEffect(() => {
    if (!active) return
    const t = setInterval(api.reload, 3000)
    return () => clearInterval(t)
  }, [active, api.reload])
  const act = async (label: string, run: () => Promise<unknown>) => {
    setBusy(true)
    try {
      await run()
      notify(label)
      api.reload()
    } catch (e) {
      notify(errText(e), 'Error', 'error')
    } finally {
      setBusy(false)
    }
  }
  const stats = api.data?.metrics.table_stats ?? []
  const base = `/fhir/${enc(ns)}/endpoints/${id}/reindex`
  return (
    <div style={col}>
      <div style={bar}>{picker}</div>
      <ErrorBox text={api.error} />
      {!api.data && !api.error && <Loading />}
      {api.data && (
        <>
          <Section title="Reindex" actions={<StatusPill tone={active ? 'warning' : 'neutral'}>{active ? 'Reindexing…' : 'Idle'}</StatusPill>}>
            <p className="dim" style={{ margin: 0 }}>
              Reindex runs as a background job on {api.data.endpoint.url}. Without a selection it rebuilds the search tables whose definition changed; with a selection it rebuilds the search tables of those resource types. Searches stay available but may miss resources until it finishes.
            </p>
            {api.data.reindexTables.length > 0 && (
              <p style={{ margin: 0 }}>
                Still to do: <span className="mono">{api.data.reindexTables.join(', ')}</span>
              </p>
            )}
            {stats.length > 0 && (
              <DataTable
                rows={stats}
                rowKey={(r) => r.resourceType}
                columns={[
                  {
                    key: 'resourceType',
                    label: 'Resource type',
                    mono: true,
                    primary: true,
                    render: (r) => (
                      <label style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
                        <input type="checkbox" checked={sel.includes(r.resourceType)} onChange={(e) => setSel(e.target.checked ? [...sel, r.resourceType] : sel.filter((x) => x !== r.resourceType))} aria-label={`Select ${r.resourceType}`} />
                        {r.resourceType}
                      </label>
                    ),
                    text: (r) => r.resourceType,
                  },
                  { key: 'count', label: 'Resources' },
                  { key: 'reindex_count', label: 'Waiting for reindex', text: (r) => String(r.reindex_count ?? 0) },
                ]}
              />
            )}
            <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
              <button
                className="btn btn-primary"
                disabled={busy || active || !!lock.disabled}
                title={lock.title}
                onClick={() => act(sel.length ? `Reindex of ${sel.join(', ')} started.` : 'Reindex started.', () => apiFetch(base, { method: 'POST', body: JSON.stringify({ types: sel }) }))}
              >
                {sel.length ? `Reindex ${sel.length} selected` : 'Reindex changed tables'}
              </button>
              <button className="btn" disabled={busy || !active || !!lock.disabled} title={lock.title} onClick={() => act('Reindex stopped.', () => apiFetch(base, { method: 'DELETE' }))}>
                Stop reindex
              </button>
            </div>
          </Section>
          <SearchParamSection ns={ns} id={id} />
          <Section title="Endpoint jobs">
            <JobTable jobs={api.data.jobs} />
          </Section>
        </>
      )}
    </div>
  )
}
