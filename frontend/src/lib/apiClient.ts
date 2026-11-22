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

/// Multipart file upload (certificates → <mgr>/certs, see IMPHC.Portal.Certificates). Deliberately
/// not routed through apiFetch: that helper always forces `Content-Type: application/json`, which
/// would stomp the multipart boundary the browser needs to set itself for FormData bodies.
export function uploadFile<T>(path: string, file: File): Promise<T> {
  const run = async (): Promise<T> => {
    const body = new FormData()
    body.append('file', file)
    const res = await fetch(`/api/imphc${path}`, {
      method: 'POST',
      headers: authHeader ? { Authorization: authHeader } : {},
      body,
    })
    if (res.status === 401) {
      onUnauthorized?.()
    }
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

export function apiFetch<T>(path: string, init?: RequestInit): Promise<T> {
  const run = async (): Promise<T> => {
    const res = await fetch(`/api/imphc${path}`, {
      ...init,
      headers: {
        'Content-Type': 'application/json',
        ...(authHeader ? { Authorization: authHeader } : {}),
        ...init?.headers,
      },
    })
    if (res.status === 401) {
      onUnauthorized?.()
    }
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
