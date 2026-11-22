import { useEffect, useState } from 'react'
import { apiFetch } from './apiClient'

export interface MirrorMember {
  name: string
  role: string
  status: string
  journalLatency: string
  databaseLatency: string
}

export type MirrorStatus =
  | { isMember: false }
  | { isMember: true; mirrorName: string; role: string; useSSL: number; members: MirrorMember[] }

type State =
  | { status: 'loading' }
  | { status: 'error'; error: string }
  | { status: 'ready'; data: MirrorStatus }

/// Backed by GET /mirror/status → IMPHC.Portal.Mirror.Status(), which is read-only detection
/// only (doc/plan.md §7) — never writes mirror configuration.
export function useMirrorStatus(): State {
  const [state, setState] = useState<State>({ status: 'loading' })

  useEffect(() => {
    let cancelled = false
    setState({ status: 'loading' })
    apiFetch<MirrorStatus>('/mirror/status')
      .then((data) => {
        if (!cancelled) setState({ status: 'ready', data })
      })
      .catch((err: Error) => {
        if (!cancelled) setState({ status: 'error', error: err.message })
      })
    return () => {
      cancelled = true
    }
  }, [])

  return state
}
