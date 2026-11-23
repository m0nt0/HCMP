// Single global request queue: at most one HTTP request to the IRIS backend in flight at a
// time (FIFO). See doc/plan.md §11.3/§13.3 — this is a defensive default regardless of whether
// the "one request at a time" concern from doc/idea turned out to be literally true (Phase 0
// found it wasn't, for the web server itself), since it's cheap and also conserves the
// Community Edition license's limited concurrent-connection pool.
let queue: Promise<unknown> = Promise.resolve()

// Set by AuthProvider (lib/auth.tsx) — see that file for why the SPA sends this explicitly
// instead of relying on the browser's native Basic-Auth prompt.
let authHeader: string | null = null
let onUnauthorized: (() => void) | null = null

export function setAuthHeader(header: string | null) {
  authHeader = header
}

// Selected instance (lib/target.tsx): null = this instance, otherwise a registered node id. Every apiFetch/uploadFile goes
// through /remote/:id/... on the local server, which forwards it with the SAME credentials (the user's own identity).
let target: string | null = null

export function setTarget(id: string | null) {
  target = id
}

export const getTarget = () => target

const prefix = (local?: boolean) => (target && !local ? `/remote/${target}` : '')

/// Remote 401 = this account does not exist (or has another password) there; only a local 401 ends the session.
async function unauthorized(local?: boolean) {
  if (!target || local) return onUnauthorized?.()
  const res = await fetch('/api/hcmp/me', { headers: authHeader ? { Authorization: authHeader } : {} }).catch(() => null)
  if (res?.status === 401) onUnauthorized?.()
}

/// Health probe of one instance for the rail dot (not queued: an unreachable node must not stall the portal).
export async function probeInstance(id: string | null): Promise<{ state: 'ok' | 'auth' | 'missing' | 'down'; instanceName?: string }> {
  try {
    const res = await fetch(`/api/hcmp${id ? `/remote/${id}` : ''}/health`, {
      headers: authHeader ? { Authorization: authHeader } : {},
      signal: AbortSignal.timeout(8000),
    })
    if (res.ok) return { state: 'ok', instanceName: (await res.json()).instanceName }
    return { state: res.status === 401 ? 'auth' : res.status === 404 ? 'missing' : 'down' }
  } catch {
    return { state: 'down' }
  }
}

export function setUnauthorizedHandler(handler: (() => void) | null) {
  onUnauthorized = handler
}

export class ApiError extends Error {
  status: number
  constructor(status: number, message: string) {
    super(message)
    this.status = status
  }
}

/// Backend error bodies carry `error` (Dispatch.Reply) or %CSP.REST's `summary`; fall back to raw text.
function errorText(text: string): string {
  try {
    const body = JSON.parse(text)
    return body.error || body.summary || text
  } catch {
    return text
  }
}

/// Multipart file upload (certificates → <mgr>/certs, see HCMP.Portal.Certificates). Deliberately
/// not routed through apiFetch: that helper always forces `Content-Type: application/json`, which
/// would stomp the multipart boundary the browser needs to set itself for FormData bodies.
export function uploadFile<T>(path: string, file: File): Promise<T> {
  const run = async (): Promise<T> => {
    // shortcut: the proxy forwards JSON bodies only; multipart uploads work on this instance only
    if (target) throw new ApiError(400, 'File upload is not supported on a remote instance: select this instance first')
    const body = new FormData()
    body.append('file', file)
    const res = await fetch(`/api/hcmp${path}`, {
      method: 'POST',
      headers: authHeader ? { Authorization: authHeader } : {},
      body,
    })
    if (res.status === 401) await unauthorized()
    if (!res.ok) {
      const text = await res.text().catch(() => '')
      throw new ApiError(res.status, errorText(text) || res.statusText)
    }
    return (await res.json()) as T
  }

  const result = queue.then(run, run)
  queue = result.then(
    () => undefined,
    () => undefined,
  )
  return result
}

/// local = talk to THIS instance even while a remote one is selected (the instance registry itself).
export function apiFetch<T>(path: string, init?: RequestInit, local?: boolean): Promise<T> {
  const run = async (): Promise<T> => {
    const res = await fetch(`/api/hcmp${prefix(local)}${path}`, {
      ...init,
      headers: {
        'Content-Type': 'application/json',
        ...(authHeader ? { Authorization: authHeader } : {}),
        ...init?.headers,
      },
    })
    if (res.status === 401) await unauthorized(local)
    if (!res.ok) {
      const text = await res.text().catch(() => '')
      throw new ApiError(res.status, errorText(text) || res.statusText)
    }
    if (res.status === 204) return undefined as T
    return (await res.json()) as T
  }

  const result = queue.then(run, run)
  // Keep the queue moving even if this request failed; the caller still sees the rejection
  // via `result`, which is returned untouched below.
  queue = result.then(
    () => undefined,
    () => undefined,
  )
  return result
}
