import { useEffect, useState, type FormEvent, type ReactNode } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { ConfirmDialog } from '../components/ConfirmDialog'
import { RefInput } from '../components/RefInput'
import { DataTable } from '../components/DataTable'
import { notify } from '../components/Notice'
import { ChipList, PageHeader, RowMenu, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { ErrorBox, Field, Loading, Tabs } from './pageBits'
import { errText } from './pageUtil'
import { useApi } from './interopBits'
import { FormDialog } from './InteropAdmin'
import { Section } from './interopDefs'
import { enc, JobTable, NsSelect, running, shortStrategy, useFhirNs, type Endpoint, type FhirNs, type Job, type Metrics } from './healthBits'

/// Health -> FHIR Servers (M18 phase 6): the FHIR endpoints of a foundation namespace (list, create, detail with configuration edit, enable/disable,
/// delete) and the foundation namespaces themselves. Backed by %ZHCMP.Portal.Health (the product's HS.FHIRServer.Management.REST.v1.Utils).
/// Reads need HCMP_View, every change HCMP_Config. Long actions are background jobs: the pages poll every 3 s while one runs.

const bar = { display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 } as const
const col = { display: 'flex', flexDirection: 'column', gap: 14 } as const

/// Poll `reload` every 3 s while `busy`.
function usePoll(busy: boolean, reload: () => void) {
  useEffect(() => {
    if (!busy) return
    const t = setInterval(reload, 3000)
    return () => clearInterval(t)
  }, [busy, reload])
}

type Row = { id: number; name: string; url: string; version: string; packages: string[]; strategy: string; state: string; endpoint: Endpoint }

const stateOf = (e: Endpoint, jobs: Job[]) =>
  jobs.some((j) => running(j) && j.serviceId === e.serviceId) ? 'Working' : e.decommissioned ? 'Decommissioned' : e.enabled ? 'Enabled' : 'Disabled'

const stateTone = (s: string) => (s === 'Enabled' ? 'success' : s === 'Working' ? 'warning' : 'neutral')

export function HealthEndpointsPage() {
  const s = useFhirNs()
  const [tab, setTab] = useState<'endpoints' | 'namespaces'>('endpoints')
  return (
    <>
      <PageHeader
        breadcrumb="Health / FHIR Servers"
        title="FHIR Servers"
        description="FHIR endpoints of the foundation namespaces: create, configure, enable or disable and delete them. A FHIR server lives in a foundation namespace; create one first when the list below is empty."
      />
      {s.error && <ErrorBox text={s.error} />}
      {!s.list && !s.error && <Loading />}
      {s.list && (
        <div style={col}>
          <Tabs value={tab} onChange={setTab} items={[['endpoints', 'Endpoints'], ['namespaces', 'Foundation namespaces']]} />
          {tab === 'namespaces' ? (
            <Namespaces list={s.list} reload={s.reload} open={(n) => { s.setNs(n); setTab('endpoints') }} />
          ) : s.list.length === 0 ? (
            <p className="dim">No foundation namespace on this instance. Create one on the Foundation namespaces tab.</p>
          ) : (
            <Endpoints ns={s.ns} picker={<NsSelect list={s.list} ns={s.ns} setNs={s.setNs} />} />
          )}
        </div>
      )}
    </>
  )
}

// ------------------------------------------------------------------ foundation namespaces

function Namespaces({ list, reload, open }: { list: FhirNs[]; reload: () => void; open: (ns: string) => void }) {
  const lock = useLock('HCMP_Config')
  const [create, setCreate] = useState(false)
  const [name, setName] = useState('')
  return (
    <Section
      title="Foundation namespaces"
      actions={
        <button className="btn btn-primary" onClick={() => setCreate(true)} {...lock}>
          New foundation namespace…
        </button>
      }
    >
      <DataTable
        rows={list}
        rowKey={(n) => n.name}
        columns={[
          { key: 'name', label: 'Namespace', mono: true, primary: true },
          { key: 'endpoints', label: 'FHIR endpoints' },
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
        renderActions={(n) => (
          <RowMenu label={`Actions for ${n.name}`}>
            <button onClick={() => open(n.name)}>Show endpoints</button>
          </RowMenu>
        )}
      />
      {create && (
        <FormDialog
          title="New foundation namespace"
          label="Create namespace"
          valid={/^[A-Za-z][A-Za-z0-9]{0,29}$/.test(name)}
          onClose={() => setCreate(false)}
          save={async () => {
            await apiFetch('/fhir/namespaces', { method: 'POST', body: JSON.stringify({ name }) })
            notify(`Creating foundation namespace ${name}: it takes about a minute.`)
            setCreate(false)
            setName('')
            reload()
          }}
        >
          <p className="dim" style={{ margin: 0 }}>
            Creates a database and a namespace with the HealthShare foundation (mappings, web application, FHIR metadata packages). It runs in the background and takes about a minute; the list shows its progress.
          </p>
          <Field label="Namespace name (letters and digits)" id="fh-nsname">
            <input id="fh-nsname" className="input mono" value={name} maxLength={30} autoFocus onChange={(e) => setName(e.target.value)} />
          </Field>
        </FormDialog>
      )}
    </Section>
  )
}

// ------------------------------------------------------------------ endpoint list

function Endpoints({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Config')
  const nav = useNavigate()
  const api = useApi<{ endpoints: Endpoint[]; jobs: Job[] }>(`/fhir/${enc(ns)}/endpoints`)
  usePoll(!!api.data?.jobs.some(running), api.reload)
  const [create, setCreate] = useState(false)
  const [del, setDel] = useState<Endpoint | null>(null)
  const jobs = api.data?.jobs ?? []
  const rows: Row[] = (api.data?.endpoints ?? []).map((e) => ({
    id: e.serviceId,
    name: e.name || `Endpoint ${e.serviceId}`,
    url: e.url,
    version: e.service_config_data.fhir_version ?? '',
    packages: String(e.service_config_data.fhir_metadata_set ?? '').split(',').filter(Boolean),
    strategy: shortStrategy(e.service_config_data.interactions_strategy_class),
    state: stateOf(e, jobs),
    endpoint: e,
  }))
  const toggle = async (e: Endpoint) => {
    try {
      await apiFetch(`/fhir/${enc(ns)}/endpoints/${e.serviceId}`, { method: 'PUT', body: JSON.stringify({ enabled: !e.enabled }) })
      notify(`${e.url} ${e.enabled ? 'disabled' : 'enabled'}.`)
      api.reload()
    } catch (err) {
      notify(errText(err), 'Error', 'error')
    }
  }
  const pending = jobs.filter(running)
  return (
    <>
      <div style={bar}>
        {picker}
        <button className="btn btn-primary" onClick={() => setCreate(true)} {...lock}>
          New endpoint…
        </button>
      </div>
      <ErrorBox text={api.error} />
      {!api.data && !api.error && <Loading />}
      {pending.length > 0 && (
        <div className="callout" role="status">
          <span>
            {pending.length} background job{pending.length > 1 ? 's' : ''} running ({pending.map((j) => j.method).join(', ')}): this list refreshes by itself.
          </span>
        </div>
      )}
      {api.data && (
        <DataTable
          rows={rows}
          rowKey={(r) => String(r.id)}
          columns={[
            { key: 'name', label: 'Name', primary: true, render: (r) => <Link to={`/health/endpoints/detail?ns=${enc(ns)}&id=${r.id}`}>{r.name}</Link> },
            { key: 'url', label: 'URL path', mono: true },
            { key: 'version', label: 'FHIR version', mono: true },
            { key: 'packages', label: 'Metadata packages', render: (r) => <ChipList items={r.packages} />, text: (r) => r.packages.join(' ') },
            { key: 'strategy', label: 'Strategy' },
            { key: 'state', label: 'Status', render: (r) => <StatusPill tone={stateTone(r.state)}>{r.state}</StatusPill> },
          ]}
          renderActions={(r) => (
            <RowMenu label={`Actions for ${r.url}`}>
              <button onClick={() => nav(`/health/endpoints/detail?ns=${enc(ns)}&id=${r.id}`)}>Details</button>
              <button onClick={() => toggle(r.endpoint)} disabled={!!lock.disabled || r.endpoint.decommissioned}>
                {r.endpoint.enabled ? 'Disable' : 'Enable'}
              </button>
              <button className="menu-danger" onClick={() => setDel(r.endpoint)} disabled={!!lock.disabled}>
                Delete…
              </button>
            </RowMenu>
          )}
        />
      )}
      {api.data && rows.length === 0 && <p className="dim">No FHIR endpoint in {ns} yet.</p>}
      {jobs.length > 0 && (
        <Section title="Jobs">
          <JobTable jobs={jobs} />
        </Section>
      )}
      {create && <CreateDialog ns={ns} onClose={() => setCreate(false)} onDone={() => { setCreate(false); api.reload() }} />}
      {del && <DeleteEndpoint ns={ns} e={del} onClose={() => setDel(null)} onDone={() => { setDel(null); api.reload() }} />}
    </>
  )
}

// ------------------------------------------------------------------ create

interface Setup {
  defaults: { urls: Record<string, string>; custom_packages: Record<string, string[]> }
  settings: { service_config_data: Record<string, { display: boolean; modify: boolean; valueset?: string[] }>; strategy_config_data: Record<string, unknown> }
  oauthClients: string[]
}

function CreateDialog({ ns, onClose, onDone }: { ns: string; onClose: () => void; onDone: () => void }) {
  const setup = useApi<Setup>(`/fhir/${enc(ns)}/setup`)
  const [f, setF] = useState({ name: '', core: '', url: '', strategy: '', oauth: '', rsrcDb: '', verDb: '' })
  const [extra, setExtra] = useState<string[]>([])
  const d = setup.data
  const cores = Object.keys(d?.defaults.urls ?? {})
  const core = f.core || cores.find((c) => c.includes('r4')) || cores[0] || ''
  const url = f.url || d?.defaults.urls[core] || ''
  const strategies = d?.settings.service_config_data.interactions_strategy_class?.valueset ?? []
  const strategy = f.strategy || strategies.find((s) => s.includes('JsonAdvSQL')) || strategies[0] || ''
  const customs = d?.defaults.custom_packages[core] ?? []
  const name = f.name || `FHIR ${core.split('@')[0].replace('hl7.fhir.', '').replace('.core', '').toUpperCase()} server`
  return (
    <FormDialog
      title="New FHIR endpoint"
      label="Create endpoint"
      valid={!!d && !!url && !!strategy && !!core}
      onClose={onClose}
      save={async () => {
        const r = await apiFetch<{ url: string }>(`/fhir/${enc(ns)}/endpoints`, {
          method: 'POST',
          body: JSON.stringify({ name, url, strategy, metadataSet: [core, ...extra.filter((x) => customs.includes(x))], oauthClientName: f.oauth, rsrcDb: f.rsrcDb.trim(), verDb: f.verDb.trim() }),
        })
        notify(`Creating ${r.url}: it runs as a background job (about 20 seconds).`)
        onDone()
      }}
    >
      {setup.error && <ErrorBox text={setup.error} />}
      {!d && !setup.error && <Loading />}
      {d && (
        <>
          <Field label="Name" id="fe-name">
            <input id="fe-name" className="input" value={f.name} placeholder={name} onChange={(e) => setF({ ...f, name: e.target.value })} />
          </Field>
          <Field label="FHIR version (core package)" id="fe-core">
            <select id="fe-core" className="input mono" value={core} onChange={(e) => { setF({ ...f, core: e.target.value, url: '' }); setExtra([]) }}>
              {cores.map((c) => (
                <option key={c} value={c}>
                  {c}
                </option>
              ))}
            </select>
          </Field>
          {customs.length > 0 && (
            <fieldset style={{ border: 0, padding: 0, margin: 0 }}>
              <legend style={{ fontSize: 13, fontWeight: 500, color: 'var(--text-dim)' }}>Implementation guides / profiles</legend>
              {customs.map((c) => (
                <label key={c} style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
                  <input type="checkbox" checked={extra.includes(c)} onChange={(e) => setExtra(e.target.checked ? [...extra, c] : extra.filter((x) => x !== c))} />
                  <span className="mono">{c}</span>
                </label>
              ))}
            </fieldset>
          )}
          <Field label="URL path of the endpoint" id="fe-url">
            <input id="fe-url" className="input mono" value={url} onChange={(e) => setF({ ...f, url: e.target.value })} />
          </Field>
          <Field label="Interactions strategy (storage)" id="fe-strat">
            <select id="fe-strat" className="input mono" value={strategy} onChange={(e) => setF({ ...f, strategy: e.target.value })}>
              {strategies.map((s) => (
                <option key={s} value={s}>
                  {s}
                </option>
              ))}
            </select>
          </Field>
          <Field label="OAuth client name (optional)" id="fe-oauth">
            <input id="fe-oauth" className="input mono" list="fe-oauth-list" value={f.oauth} onChange={(e) => setF({ ...f, oauth: e.target.value })} />
            <datalist id="fe-oauth-list">
              {d.oauthClients.map((c) => (
                <option key={c} value={c} />
              ))}
            </datalist>
          </Field>
          <Field label="Resource database (optional)" id="fe-rdb">
            <RefInput id="fe-rdb" kind="localDatabase" create="location" className="input mono" value={f.rsrcDb} placeholder="default: namespace database" onChange={(v) => setF({ ...f, rsrcDb: v })} />
          </Field>
          <Field label="Version database (optional)" id="fe-vdb">
            <RefInput id="fe-vdb" kind="localDatabase" create="location" className="input mono" value={f.verDb} placeholder="default: namespace database" onChange={(v) => setF({ ...f, verDb: v })} />
          </Field>
          <p className="dim" style={{ margin: 0, fontSize: 13 }}>
            The endpoint is created in the foundation namespace {ns} by a background job. With a resource and/or version database chosen the product creates new databases for them next to the chosen database (or in the directory you type, a full path); empty = the data go to the namespace's default database.
          </p>
        </>
      )}
    </FormDialog>
  )
}

// ------------------------------------------------------------------ delete

function DeleteEndpoint({ ns, e, onClose, onDone, count }: { ns: string; e: Endpoint; onClose: () => void; onDone: () => void; count?: number }) {
  const [action, setAction] = useState<'delete' | 'reset' | 'decommission'>('delete')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const consequence = {
    delete: (
      <>
        Deletes the endpoint <strong className="mono">{e.url}</strong>, its web application and <strong>all FHIR resources stored in it</strong>
        {count != null ? ` (${count} resources)` : ''}: patients, observations and every other resource, with their history. The installed FHIR packages stay. This cannot be undone.
      </>
    ),
    reset: (
      <>
        Deletes <strong>all FHIR resources</strong> stored in <strong className="mono">{e.url}</strong>{count != null ? ` (${count} resources)` : ''} but keeps the endpoint and its configuration: it is empty afterwards. This cannot be undone.
      </>
    ),
    decommission: (
      <>
        Takes <strong className="mono">{e.url}</strong> out of service: requests get 503 and the endpoint cannot be enabled again, but <strong>its data stay</strong> in the database (use Delete later to remove them).
      </>
    ),
  }[action]
  return (
    <ConfirmDialog
      title="Delete FHIR endpoint"
      consequence={consequence}
      confirmLabel={action === 'delete' ? 'Delete endpoint and data' : action === 'reset' ? 'Delete all data' : 'Decommission'}
      typeToConfirm={action === 'decommission' ? undefined : e.url}
      busy={busy}
      error={error}
      onClose={onClose}
      onConfirm={async () => {
        setBusy(true)
        setError(null)
        try {
          await apiFetch(`/fhir/${enc(ns)}/endpoints/${e.serviceId}?action=${action}`, { method: 'DELETE' })
          notify(`${action} of ${e.url} started (background job).`)
          onDone()
        } catch (err) {
          setError(errText(err))
        } finally {
          setBusy(false)
        }
      }}
    >
      <fieldset style={{ border: 0, padding: 0, margin: 0, display: 'flex', flexDirection: 'column', gap: 6 }}>
        <legend style={{ fontSize: 13, fontWeight: 500, color: 'var(--text-dim)' }}>What to do</legend>
        {([['delete', 'Delete the endpoint and its data'], ['reset', 'Keep the endpoint, delete its data'], ['decommission', 'Decommission: keep the data, stop serving']] as const).map(([v, label]) => (
          <label key={v} style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
            <input type="radio" name="fe-del" checked={action === v} onChange={() => setAction(v)} />
            {label}
          </label>
        ))}
      </fieldset>
    </ConfirmDialog>
  )
}

// ------------------------------------------------------------------ detail

interface Detail {
  endpoint: Endpoint
  metrics: Metrics
  metricsError?: string
  jobs: Job[]
  reindexTables: string[]
  databases?: { resource: string; version: string; resourcePath: string; versionPath: string }
}

const NUMERIC = /^-?\d+$/

export function HealthEndpointDetailPage() {
  const [q] = useSearchParams()
  const ns = q.get('ns') ?? ''
  const id = q.get('id') ?? ''
  const nav = useNavigate()
  const lock = useLock('HCMP_Config')
  const api = useApi<Detail>(ns && id ? `/fhir/${enc(ns)}/endpoints/${enc(id)}` : null)
  usePoll(!!api.data?.jobs.some(running), api.reload)
  const setup = useApi<Setup>(ns ? `/fhir/${enc(ns)}/setup` : null)
  const [del, setDel] = useState(false)
  const [add, setAdd] = useState('')
  const [addBusy, setAddBusy] = useState(false)
  const e = api.data?.endpoint
  const toggle = async () => {
    if (!e) return
    try {
      await apiFetch(`/fhir/${enc(ns)}/endpoints/${id}`, { method: 'PUT', body: JSON.stringify({ enabled: !e.enabled }) })
      api.reload()
    } catch (err) {
      notify(errText(err), 'Error', 'error')
    }
  }
  const set = e ? String(e.service_config_data.fhir_metadata_set ?? '').split(',').filter(Boolean) : []
  const addable = (setup.data?.settings.service_config_data.fhir_metadata_set?.valueset ?? []).filter((p) => !set.includes(p))
  const state = e ? stateOf(e, api.data?.jobs ?? []) : ''
  return (
    <>
      <PageHeader
        breadcrumb={`Health / FHIR Servers / ${ns}`}
        title={e?.name || e?.url || 'FHIR endpoint'}
        description={e ? <span className="mono">{e.url}</span> : undefined}
        actions={
          e && (
            <div style={{ display: 'flex', gap: 8 }}>
              <button className="btn" onClick={toggle} disabled={!!lock.disabled || e.decommissioned} title={lock.title}>
                {e.enabled ? 'Disable' : 'Enable'}
              </button>
              <button className="btn btn-danger" onClick={() => setDel(true)} {...lock}>
                Delete…
              </button>
            </div>
          )
        }
      />
      <p style={{ margin: '0 0 12px' }}>
        <Link to="/health/endpoints">← All FHIR endpoints</Link>
      </p>
      <ErrorBox text={api.error} />
      {!api.data && !api.error && <Loading />}
      {e && api.data && (
        <div style={col}>
          <Section title="Summary" actions={<StatusPill tone={stateTone(state)}>{state}</StatusPill>}>
            <dl style={{ display: 'grid', gridTemplateColumns: 'minmax(140px, max-content) 1fr', gap: '6px 16px', margin: 0 }}>
              <dt className="dim">Full URL</dt>
              <dd className="mono" style={{ margin: 0, overflowWrap: 'anywhere' }}>
                {window.location.origin}
                {e.url}
              </dd>
              <dt className="dim">FHIR version</dt>
              <dd className="mono" style={{ margin: 0 }}>{e.service_config_data.fhir_version}</dd>
              <dt className="dim">Strategy</dt>
              <dd className="mono" style={{ margin: 0, overflowWrap: 'anywhere' }}>{e.service_config_data.interactions_strategy_class}</dd>
              <dt className="dim">Metadata packages</dt>
              <dd style={{ margin: 0 }}><ChipList items={set} max={6} /></dd>
              <dt className="dim">Databases</dt>
              <dd className="mono" style={{ margin: 0, overflowWrap: 'anywhere' }}>
                {api.data.databases?.resource || api.data.databases?.version
                  ? `${api.data.databases.resource || 'namespace default'} (resources) / ${api.data.databases.version || 'namespace default'} (versions)`
                  : 'namespace default database'}
              </dd>
              <dt className="dim">Resources</dt>
              <dd style={{ margin: 0 }}>
                {api.data.metrics.rsrc_count ?? '?'}
                {api.data.metricsError && <span className="dim"> ({api.data.metricsError})</span>}
                {' '}
                <Link to="/health/data">per type…</Link>
              </dd>
            </dl>
          </Section>

          {setup.data && <ConfigForm key={`${e.serviceId}-${JSON.stringify(e.service_config_data)}-${JSON.stringify(e.strategy_config_data)}-${e.name}`} ns={ns} e={e} setup={setup.data} locked={lock} onSaved={api.reload} />}

          <Section title="Metadata packages">
            <p className="dim" style={{ margin: 0 }}>
              Packages the endpoint validates and searches against (the core specification plus implementation guides). Adding one runs a background job. Import more packages on FHIR Packages.
            </p>
            <div style={bar}>
              <Field label="Add an installed package" id="fe-addpkg">
                <select id="fe-addpkg" className="input mono" value={add} onChange={(ev) => setAdd(ev.target.value)}>
                  <option value="">Choose…</option>
                  {addable.map((p) => (
                    <option key={p} value={p}>
                      {p}
                    </option>
                  ))}
                </select>
              </Field>
              <button
                className="btn"
                disabled={!add || addBusy || !!lock.disabled}
                title={lock.title}
                onClick={async () => {
                  setAddBusy(true)
                  try {
                    await apiFetch(`/fhir/${enc(ns)}/endpoints/${id}/packages`, { method: 'POST', body: JSON.stringify({ add: [add] }) })
                    notify(`Adding ${add} (background job).`)
                    setAdd('')
                    api.reload()
                  } catch (err) {
                    notify(errText(err), 'Error', 'error')
                  } finally {
                    setAddBusy(false)
                  }
                }}
              >
                Add package
              </button>
            </div>
          </Section>

          <Section title="Jobs">
            <JobTable jobs={api.data.jobs} />
          </Section>
        </div>
      )}
      {del && e && (
        <DeleteEndpoint
          ns={ns}
          e={e}
          count={api.data?.metrics.rsrc_count}
          onClose={() => setDel(false)}
          onDone={() => {
            setDel(false)
            nav('/health/endpoints')
          }}
        />
      )}
    </>
  )
}

// ------------------------------------------------------------------ configuration form

type Draft = Record<string, string | boolean>

/// Settings the product allows to edit (setup.settings, modify=true), typed from their current value / value set.
function ConfigForm({ ns, e, setup, locked, onSaved }: { ns: string; e: Endpoint; setup: Setup; locked: { disabled?: true; title?: string }; onSaved: () => void }) {
  const svc = e.service_config_data
  const spec = setup.settings.service_config_data
  const keys = Object.keys(spec).filter((k) => spec[k].display && spec[k].modify && k !== 'fhir_metadata_set' && k !== 'interactions_strategy_class')
  const str = Object.keys(e.strategy_config_data)
  const init = (): Draft => {
    const d: Draft = { name: e.name ?? '', oauth: e.csp_config.oauth_client_name ?? '' }
    for (const k of keys) d['s.' + k] = typeof svc[k] === 'boolean' ? svc[k] : String(svc[k] ?? '')
    for (const k of str) d['t.' + k] = typeof e.strategy_config_data[k] === 'boolean' ? e.strategy_config_data[k] : String(e.strategy_config_data[k] ?? '')
    return d
  }
  const [d, setD] = useState<Draft>(init)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const orig = init()
  const dirty = Object.keys(d).some((k) => d[k] !== orig[k])
  const typed = (src: Record<string, unknown>, k: string, v: string | boolean) => (typeof src[k] === 'number' && typeof v === 'string' && NUMERIC.test(v.trim()) ? Number(v) : v)
  const save = async (ev: FormEvent) => {
    ev.preventDefault()
    setBusy(true)
    setError(null)
    const serviceConfig: Record<string, unknown> = {}
    const strategyConfig: Record<string, unknown> = {}
    for (const k of keys) if (d['s.' + k] !== orig['s.' + k]) serviceConfig[k] = typed(svc, k, d['s.' + k])
    for (const k of str) if (d['t.' + k] !== orig['t.' + k]) strategyConfig[k] = typed(e.strategy_config_data, k, d['t.' + k])
    const body: Record<string, unknown> = { serviceConfig, strategyConfig }
    if (d.name !== orig.name) body.name = d.name
    if (d.oauth !== orig.oauth) body.oauthClientName = d.oauth
    try {
      await apiFetch(`/fhir/${enc(ns)}/endpoints/${e.serviceId}`, { method: 'PUT', body: JSON.stringify(body) })
      notify('Configuration saved.')
      onSaved()
    } catch (err) {
      setError(errText(err))
    } finally {
      setBusy(false)
    }
  }
  // design system: readable label + the product's raw key in mono (the keys are what the FHIR docs use)
  const human = (k: string) => k.charAt(0).toUpperCase() + k.slice(1).replace(/_/g, ' ')
  const labelFor = (k: string) => (
    <>
      {human(k)} <span className="mono" style={{ fontSize: 12, fontWeight: 400, color: 'var(--text-faint)' }}>{k}</span>
    </>
  )
  const input = (prefix: 's.' | 't.', k: string, current: unknown, values?: string[]) => {
    const id = `fe-${prefix}${k}`
    const v = d[prefix + k]
    const set = (x: string | boolean) => setD({ ...d, [prefix + k]: x })
    if (typeof current === 'boolean') {
      return (
        <label key={k} style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14, alignSelf: 'end', minHeight: 36 }}>
          <input type="checkbox" checked={v === true} onChange={(ev) => set(ev.target.checked)} disabled={!!locked.disabled} />
          <span>{labelFor(k)}</span>
        </label>
      )
    }
    return (
      <Field key={k} label={labelFor(k)} id={id}>
        {values ? (
          <select id={id} className="input mono" value={String(v)} onChange={(ev) => set(ev.target.value)} disabled={!!locked.disabled}>
            {!values.includes(String(v)) && <option value={String(v)}>{String(v)}</option>}
            {values.map((x) => (
              <option key={x} value={x}>
                {x}
              </option>
            ))}
          </select>
        ) : (
          <input id={id} className="input mono" value={String(v)} onChange={(ev) => set(ev.target.value)} disabled={!!locked.disabled} />
        )}
      </Field>
    )
  }
  const grid = { display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(230px, 1fr))', gap: 12 } as const
  return (
    <Section title="Configuration">
      <form onSubmit={save} style={col}>
        <ErrorBox text={error} />
        <div style={grid}>
          <Field label="Name" id="fe-cname">
            <input id="fe-cname" className="input" value={String(d.name)} onChange={(ev) => setD({ ...d, name: ev.target.value })} disabled={!!locked.disabled} />
          </Field>
          <Field label="OAuth client name" id="fe-coauth">
            <input id="fe-coauth" className="input mono" list="fe-coauth-list" value={String(d.oauth)} onChange={(ev) => setD({ ...d, oauth: ev.target.value })} disabled={!!locked.disabled} />
            <datalist id="fe-coauth-list">
              {setup.oauthClients.map((c) => (
                <option key={c} value={c} />
              ))}
            </datalist>
          </Field>
        </div>
        <h3 style={{ margin: 0, fontSize: 15 }}>Service settings</h3>
        <div style={grid}>{keys.map((k) => input('s.', k, svc[k], spec[k].valueset))}</div>
        {str.length > 0 && (
          <>
            <h3 style={{ margin: 0, fontSize: 15 }}>Interactions strategy settings</h3>
            <div style={grid}>{str.map((k) => input('t.', k, e.strategy_config_data[k]))}</div>
          </>
        )}
        <p className="dim" style={{ margin: 0, fontSize: 13 }}>
          Debug mode 0 = off (higher levels log more and slow the server down). Settings the product does not allow to change are not listed. The FHIR version and the strategy are fixed once the endpoint exists.
        </p>
        <div style={{ display: 'flex', gap: 8 }}>
          <button type="submit" className="btn btn-primary" disabled={!dirty || busy || !!locked.disabled} title={locked.title}>
            {busy ? 'Saving…' : 'Save configuration'}
          </button>
          <button type="button" className="btn" disabled={!dirty || busy} onClick={() => setD(init())}>
            Reset
          </button>
        </div>
      </form>
    </Section>
  )
}
