import { useEffect, useState, type ReactNode } from 'react'
import { StatusPill, type Tone } from '../components/ui'
import { DataTable } from '../components/DataTable'
import { ErrorBox, Field, Loading } from './pageBits'
import { useApi } from './interopBits'

/// Shared by the Health / FHIR pages (M18 phase 6): namespace + endpoint selection, job display. API: %ZHCMP.Portal.Health.

export interface FhirNs {
  name: string
  endpoints: number
  job: { state?: string; message?: string; time?: string }
}

export interface Endpoint {
  serviceId: number
  name: string
  url: string
  enabled: boolean
  decommissioned: boolean
  reindexing: boolean
  rsrc_db_location: string
  ver_db_location: string
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  service_config_data: Record<string, any>
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  strategy_config_data: Record<string, any>
  csp_config: { oauth_client_name: string; service_config_name: string }
}

export interface Job {
  job_key: string
  status: string
  serviceId: number | ''
  method: string
  start_time: string
  end_time?: string
  warning?: string
  error?: unknown
}

export interface Metrics {
  rsrc_count?: number
  table_stats?: { resourceType: string; count: number; reindex_count?: number }[]
}

export const enc = encodeURIComponent
export const running = (j: Job) => j.status === 'pending' || j.status === 'running'
export const shortStrategy = (c: string) => (c || '').replace('HS.FHIRServer.Storage.', '').replace('.InteractionsStrategy', '')

const NS_KEY = 'hcmp.health.ns'
const read = (k: string) => {
  try {
    return localStorage.getItem(k) ?? ''
  } catch {
    return ''
  }
}
const write = (k: string, v: string) => {
  try {
    localStorage.setItem(k, v)
  } catch {
    /* storage blocked: the choice is just not remembered */
  }
}

/// Foundation namespaces (remembered selection); polls while one is being created.
export function useFhirNs() {
  const [ns, setNsState] = useState(read(NS_KEY))
  const api = useApi<FhirNs[]>('/fhir/namespaces', undefined)
  const creating = !!api.data?.some((n) => n.job.state === 'running')
  useEffect(() => {
    if (!creating) return
    const t = setInterval(api.reload, 3000)
    return () => clearInterval(t)
  }, [creating, api.reload])
  const list = api.data
  const current = list?.find((n) => n.name === ns)?.name ?? list?.find((n) => n.endpoints > 0)?.name ?? list?.[0]?.name ?? ''
  return {
    list,
    error: api.error,
    reload: api.reload,
    ns: current,
    setNs: (v: string) => {
      setNsState(v)
      write(NS_KEY, v)
    },
  }
}

export function NsSelect({ list, ns, setNs }: { list: FhirNs[]; ns: string; setNs: (v: string) => void }) {
  return (
    <Field label="Foundation namespace" id="fh-ns">
      <select id="fh-ns" className="input mono" value={ns} onChange={(e) => setNs(e.target.value)}>
        {list.map((n) => (
          <option key={n.name} value={n.name}>
            {n.name} ({n.endpoints} endpoint{n.endpoints === 1 ? '' : 's'})
          </option>
        ))}
      </select>
    </Field>
  )
}

/// Page body that needs a namespace AND one endpoint of it: selectors + the chosen endpoint (polled while `watch(endpoints)` says so).
export function WithEndpoint({ children }: { children: (ns: string, ep: Endpoint, picker: ReactNode, reload: () => void) => ReactNode }) {
  const s = useFhirNs()
  const [id, setId] = useState('')
  const eps = useApi<{ endpoints: Endpoint[]; jobs: Job[] }>(s.ns ? `/fhir/${enc(s.ns)}/endpoints` : null)
  if (s.error) return <ErrorBox text={s.error} />
  if (!s.list) return <Loading />
  if (s.list.length === 0) return <p className="dim">No foundation namespace yet: create one under Health / FHIR Servers.</p>
  const list = eps.data?.endpoints ?? []
  const ep = list.find((e) => String(e.serviceId) === id) ?? list[0]
  const picker = (
    <>
      <NsSelect list={s.list} ns={s.ns} setNs={s.setNs} />
      <Field label="FHIR endpoint" id="fh-ep">
        <select id="fh-ep" className="input mono" value={ep ? String(ep.serviceId) : ''} onChange={(e) => setId(e.target.value)}>
          {list.map((e) => (
            <option key={e.serviceId} value={e.serviceId}>
              {e.url}
            </option>
          ))}
        </select>
      </Field>
    </>
  )
  if (eps.error) return <ErrorBox text={eps.error} />
  if (!eps.data) return <Loading />
  if (!ep) return (
    <>
      <div style={{ display: 'flex', gap: 12, flexWrap: 'wrap', marginBottom: 12 }}>{picker}</div>
      <p className="dim">This namespace has no FHIR endpoint yet.</p>
    </>
  )
  return <>{children(s.ns, ep, picker, eps.reload)}</>
}

export function jobTone(status: string): Tone {
  return status === 'complete' ? 'success' : status === 'error' || status === 'internal_error' ? 'danger' : 'warning'
}

const errorText = (e: unknown) => (e == null ? '' : typeof e === 'string' ? e : JSON.stringify(e))

/// Background jobs (create / update / delete / reset / reindex ... as the product records them).
export function JobTable({ jobs }: { jobs: Job[] }) {
  if (jobs.length === 0) return <p className="dim" style={{ margin: 0 }}>No jobs recorded.</p>
  return (
    <DataTable
      rows={[...jobs].reverse()}
      rowKey={(j) => j.job_key}
      columns={[
        { key: 'method', label: 'Job', primary: true },
        { key: 'status', label: 'Status', render: (j) => <StatusPill tone={jobTone(j.status)}>{j.status}</StatusPill>, text: (j) => j.status },
        { key: 'start_time', label: 'Started', mono: true },
        { key: 'end_time', label: 'Ended', mono: true, text: (j) => j.end_time ?? '' },
        { key: 'error', label: 'Result', text: (j) => errorText(j.error) || j.warning || '', render: (j) => <span style={{ overflowWrap: 'anywhere' }}>{errorText(j.error) || j.warning || ''}</span> },
      ]}
    />
  )
}
