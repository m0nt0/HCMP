import { useCallback, useEffect, useState, type ReactNode } from 'react'
import { apiFetch } from '../lib/apiClient'
import { Field, Loading } from './pageBits'
import { errText } from './pageUtil'
import type { Tone } from '../components/ui'

/// Shared by the Interoperability pages (M18 phase 1): namespace selector, paging, polling, status colours.

export interface InteropNs {
  name: string
  production: string
  state: string
}

const KEY = 'hcmp.interop.ns'
const remembered = () => {
  try {
    return localStorage.getItem(KEY) ?? ''
  } catch {
    return ''
  }
}

/// Interoperability-enabled namespaces + the selected one (remembered across pages and reloads).
export function useInteropNs() {
  const [list, setList] = useState<InteropNs[] | null>(null)
  const [ns, setNsState] = useState('')
  const [error, setError] = useState<string | null>(null)
  useEffect(() => {
    apiFetch<InteropNs[]>('/interop/namespaces')
      .then((l) => {
        setList(l)
        const want = remembered()
        setNsState(l.find((n) => n.name === want)?.name ?? l.find((n) => n.state === 'Running')?.name ?? l[0]?.name ?? '')
      })
      .catch((e) => setError(errText(e)))
  }, [])
  const setNs = (v: string) => {
    setNsState(v)
    try {
      localStorage.setItem(KEY, v)
    } catch {
      /* storage blocked: the choice just is not remembered */
    }
  }
  return { list, ns, setNs, error }
}

export function NsPicker({ list, ns, setNs }: { list: InteropNs[] | null; ns: string; setNs: (v: string) => void }) {
  if (!list) return null
  return (
    <Field label="Namespace" id="ix-ns">
      <select id="ix-ns" className="input mono" value={ns} onChange={(e) => setNs(e.target.value)}>
        {list.map((n) => (
          <option key={n.name} value={n.name}>
            {n.name}
            {n.production ? ` (${n.state.toLowerCase()})` : ''}
          </option>
        ))}
      </select>
    </Field>
  )
}

/// Wraps a page that needs a namespace: shows the loading/error/empty states and hands the namespace picker to the page.
export function WithNs({ children }: { children: (ns: string, picker: ReactNode) => ReactNode }) {
  const s = useInteropNs()
  if (s.error) return <div className="callout" role="alert" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>{s.error}</div>
  if (!s.list) return <Loading />
  if (s.list.length === 0) return <p className="dim">No interoperability-enabled namespace on this instance.</p>
  return <>{children(s.ns, <NsPicker list={s.list} ns={s.ns} setNs={s.setNs} />)}</>
}

/// GET path on mount and whenever it changes; polls every `every` ms when given. error is the last failure.
export function useApi<T>(path: string | null, every?: number) {
  const [data, setData] = useState<T | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [tick, setTick] = useState(0)
  const reload = useCallback(() => setTick((t) => t + 1), [])
  useEffect(() => {
    if (!path) return
    let live = true
    apiFetch<T>(path)
      .then((d) => {
        if (live) {
          setData(d)
          setError(null)
        }
      })
      .catch((e) => live && setError(errText(e)))
    return () => {
      live = false
    }
  }, [path, tick])
  useEffect(() => {
    if (!every) return
    const t = setInterval(reload, every)
    return () => clearInterval(t)
  }, [every, reload])
  return { data, error, reload }
}

export interface Paged<T> {
  total: number
  page: number
  pageSize: number
  rows: T[]
}

export function Pager({ p, onPage }: { p: Paged<unknown>; onPage: (n: number) => void }) {
  const from = p.total === 0 ? 0 : (p.page - 1) * p.pageSize + 1
  const to = Math.min(p.total, p.page * p.pageSize)
  return (
    <div style={{ display: 'flex', gap: 8, alignItems: 'center', flexWrap: 'wrap', margin: '8px 0' }}>
      <button className="btn" disabled={p.page <= 1} onClick={() => onPage(p.page - 1)}>
        Previous
      </button>
      <span className="dim mono" style={{ fontSize: 13 }}>
        {from}-{to} of {p.total}
      </span>
      <button className="btn" disabled={to >= p.total} onClick={() => onPage(p.page + 1)}>
        Next
      </button>
    </div>
  )
}

export const query = (o: Record<string, string | number | undefined>) => {
  const q = Object.entries(o)
    .filter(([, v]) => v !== undefined && v !== '')
    .map(([k, v]) => `${k}=${encodeURIComponent(String(v))}`)
    .join('&')
  return q ? `?${q}` : ''
}

/// datetime-local (browser local time) -> UTC ISO, which is what Ensemble stores.
export const toUtc = (local: string) => (local ? new Date(local).toISOString() : '')

/// Exact time in the viewer's locale (the API sends UTC ISO); the UTC value is in the tooltip.
export function Local({ value }: { value: string }) {
  const d = value ? new Date(value) : null
  return (
    <span className="mono" style={{ whiteSpace: 'nowrap', fontSize: 13 }} title={value}>
      {d && !Number.isNaN(d.getTime()) ? d.toLocaleString(undefined, { dateStyle: 'short', timeStyle: 'medium' }) : '—'}
    </span>
  )
}

export const prodTone = (s: string): Tone => (s === 'Running' ? 'success' : s === 'Stopped' ? 'neutral' : s === 'Troubled' ? 'danger' : 'warning')
export const msgTone = (s: string): Tone =>
  s === 'Completed' || s === 'Delivered' ? 'success' : s === 'Error' || s === 'Aborted' ? 'danger' : s === 'Created' || s === 'Queued' ? 'neutral' : 'warning'
export const logTone = (s: string): Tone => (s === 'Error' || s === 'Alert' || s === 'Assert' ? 'danger' : s === 'Warning' ? 'warning' : 'neutral')
export const itemTone = (s: string): Tone => (s === 'running' ? 'success' : s === 'inactive' ? 'warning' : 'neutral')
