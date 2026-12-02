import { createContext, Fragment, useCallback, useContext, useEffect, useState, type ReactNode } from 'react'
import { apiFetch, probeInstance, setTarget } from './apiClient'
import type { MeInfo } from './authzGate'

// The instance the WHOLE portal talks to. null = this instance; otherwise a registered node id and every apiFetch goes
// through /remote/:id on this server with the user's own credentials (doc/authorization.md "Remote instances").
const STORAGE_KEY = 'hcmp-target'

export interface Instance {
  id: string
  hostname: string
  displayName: string
  webServerPort: number
  useHttps: boolean
}
export type Health = 'checking' | 'ok' | 'auth' | 'missing' | 'down'

interface TargetState {
  instances: Instance[]
  health: Record<string, Health>
  localName: string
  localMe: MeInfo | null
  selected: Instance | null // null = this instance
  select: (id: string | null) => void
  reload: () => void
}

const TargetContext = createContext<TargetState | null>(null)

export const instanceLabel = (i: Instance) => i.displayName || i.hostname
export function tileText(label: string): string {
  const words = label.split(/[\s._-]+/).filter(Boolean)
  return (words.length > 1 ? words[0][0] + words[1][0] : label.slice(0, 2)).toUpperCase()
}

function stored(): string | null {
  try {
    return sessionStorage.getItem(STORAGE_KEY)
  } catch {
    return null
  }
}

export function TargetProvider({ children }: { children: ReactNode }) {
  const [instances, setInstances] = useState<Instance[] | null>(null)
  const [health, setHealth] = useState<Record<string, Health>>({})
  const [localName, setLocalName] = useState('')
  const [localMe, setLocalMe] = useState<MeInfo | null>(null)
  const [id, setId] = useState<string | null>(() => {
    const s = stored()
    setTarget(s) // before the first render of anything that fetches
    return s
  })
  const [tick, setTick] = useState(0)

  const select = useCallback((next: string | null) => {
    setTarget(next)
    try {
      next ? sessionStorage.setItem(STORAGE_KEY, next) : sessionStorage.removeItem(STORAGE_KEY)
    } catch {
      /* private mode: the selection just does not survive a reload */
    }
    setId(next)
  }, [])

  useEffect(() => {
    // mirror members join the rail by themselves (registered only: installing HCMP there is always confirmed by the user)
    apiFetch('/instances/discover', { method: 'POST' }, true).catch(() => undefined)
    apiFetch<Instance[]>('/instances', undefined, true).then(setInstances).catch(() => setInstances([]))
    apiFetch<MeInfo>('/me', undefined, true).then(setLocalMe).catch(() => setLocalMe(null))
  }, [tick])

  // a stored selection that is no longer registered falls back to this instance
  useEffect(() => {
    if (instances && id && !instances.some((i) => i.id === id)) select(null)
  }, [instances, id, select])

  useEffect(() => {
    if (!instances) return
    let stop = false
    const run = () => {
      for (const target of [null, ...instances.map((i) => i.id)]) {
        void probeInstance(target).then((r) => {
          if (stop) return
          if (target === null) setLocalName(r.instanceName ?? '')
          else setHealth((h) => ({ ...h, [target]: r.state }))
        })
      }
    }
    run()
    const t = setInterval(run, 30000)
    return () => {
      stop = true
      clearInterval(t)
    }
  }, [instances])

  if (!instances) return null // the target is validated against the registry before anything fetches
  const selected = instances.find((i) => i.id === id) ?? null
  if (id && !selected) return null // stale selection: the effect above resets it
  const value: TargetState = { instances, health, localName, localMe, selected, select, reload: () => setTick((t) => t + 1) }
  // keyed by target: switching remounts license, /me and every page, so each one refetches from the new instance
  return (
    <TargetContext.Provider value={value}>
      <Fragment key={selected?.id ?? 'local'}>{children}</Fragment>
    </TargetContext.Provider>
  )
}

export function useTarget() {
  const ctx = useContext(TargetContext)
  if (!ctx) throw new Error('useTarget must be used within TargetProvider')
  return ctx
}
