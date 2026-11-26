// Request queue(s): at most one HTTP request per destination in flight at a
// time (FIFO). See doc/plan.md §11.3/§13.3 — this is a defensive default regardless of whether
// the "one request at a time" concern from doc/idea turned out to be literally true (Phase 0
// found it wasn't, for the web server itself), since it's cheap and also conserves the
// Community Edition license's limited concurrent-connection pool.
// One queue PER DESTINATION: calls to this instance never wait behind calls proxied to another instance, so an unreachable
// node (each proxied call can take up to its 30 s timeout) cannot stall the registry, login or local pages.
const queues = new Map<string, Promise<unknown>>()
function enqueue<T>(dest: string, run: () => Promise<T>): Promise<T> {
  const result = (queues.get(dest) ?? Promise.resolve()).then(run, run)
  // keep the queue moving even if this request failed; the caller still sees the rejection via `result`
  queues.set(dest, result.then(() => undefined, () => undefined))
  return result
}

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

// Per-instance login (an account that exists only on / differs on that instance): sent as X-HCMP-Remote-Authorization,
// which the /remote proxy forwards instead of the local login. Kept in sessionStorage like the main login (lib/auth.tsx).
const REMOTE_AUTH_KEY = 'hcmp-remote-auth'
let remoteAuth: Record<string, string> = (() => {
  try {
    return JSON.parse(sessionStorage.getItem(REMOTE_AUTH_KEY) || '{}')
  } catch {
    return {}
  }
})()

export function setRemoteAuth(id: string, header: string | null) {
  remoteAuth = { ...remoteAuth }
  if (header) remoteAuth[id] = header
  else delete remoteAuth[id]
  try {
    sessionStorage.setItem(REMOTE_AUTH_KEY, JSON.stringify(remoteAuth))
  } catch {
    /* private mode: the instance login lasts until reload */
  }
}
export const clearRemoteAuth = () => {
  remoteAuth = {}
  try {
    sessionStorage.removeItem(REMOTE_AUTH_KEY)
  } catch {
    /* nothing stored */
  }
}
export const hasRemoteAuth = (id: string) => id in remoteAuth
/// The username of the per-instance login, if one is set (for the "Managing ... as <user>" banner).
export function remoteUser(id: string): string | undefined {
  try {
    return remoteAuth[id] ? atob(remoteAuth[id].slice(6)).split(':')[0] : undefined
  } catch {
    return undefined
  }
}

/// Headers for a call to instance id (null = this one): the local login, plus that instance's own login if one is set.
export function headersFor(id: string | null): Record<string, string> {
  const h: Record<string, string> = authHeader ? { Authorization: authHeader } : {}
  if (id && remoteAuth[id]) h['X-HCMP-Remote-Authorization'] = remoteAuth[id]
  return h
}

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
      headers: headersFor(id),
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

/// Multipart file upload (certificates → <mgr>/certs, see %ZHCMP.Portal.Certificates). Deliberately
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
      // multipart cannot be application/json: the custom header is the CSRF proof (Dispatch OnPreDispatch)
      headers: { 'X-HCMP-Request': '1', ...(authHeader ? { Authorization: authHeader } : {}) },
      body,
    })
    if (res.status === 401) await unauthorized()
    if (!res.ok) {
      const text = await res.text().catch(() => '')
      throw new ApiError(res.status, errorText(text) || res.statusText)
    }
    return (await res.json()) as T
  }

  return enqueue('local', run)
}

/// local = talk to THIS instance even while a remote one is selected (the instance registry itself).
export function apiFetch<T>(path: string, init?: RequestInit, local?: boolean): Promise<T> {
  const run = async (): Promise<T> => {
    const res = await fetch(`/api/hcmp${prefix(local)}${path}`, {
      ...init,
      headers: {
        'Content-Type': 'application/json',
        ...headersFor(local ? null : target),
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

  return enqueue(local || !target ? 'local' : `remote:${target}`, run)
}
