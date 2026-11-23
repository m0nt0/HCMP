import type { CrudApi } from '../components/CrudListPage'
import { apiFetch } from './apiClient'

/// Standard `/area`, `/area/:key` REST convention (GET list, POST create, GET/PUT/DELETE by key)
/// — every M2 backend area except Applications follows this (doc/plan.md, %ZHCMP.REST.Dispatch).
export function restCrud<T>(base: string): CrudApi<T> {
  return {
    list: () => apiFetch<T[]>(base),
    create: (payload) => apiFetch(base, { method: 'POST', body: JSON.stringify(payload) }),
    get: (key) => apiFetch(`${base}/${encodeURIComponent(key)}`),
    update: (key, payload) =>
      apiFetch(`${base}/${encodeURIComponent(key)}`, { method: 'PUT', body: JSON.stringify(payload) }),
    remove: (key) => apiFetch(`${base}/${encodeURIComponent(key)}`, { method: 'DELETE' }),
  }
}

/// For a fixed-set area (Services: enable/configure the built-ins, but no create/delete).
export function editOnlyCrud<T>(base: string): CrudApi<T> {
  return {
    list: () => apiFetch<T[]>(base),
    get: (key) => apiFetch(`${base}/${encodeURIComponent(key)}`),
    update: (key, payload) =>
      apiFetch(`${base}/${encodeURIComponent(key)}`, { method: 'PUT', body: JSON.stringify(payload) }),
  }
}

/// For a view/edit/delete-only area (X.509 Credentials, OAuth2 Clients): the real portal creates
/// these through a separate multi-step wizard (CSR/cert import, or a paired Server Definition),
/// not a flat form save, so HCMP only manages existing rows here.
export function noCreateCrud<T>(base: string): CrudApi<T> {
  return {
    list: () => apiFetch<T[]>(base),
    get: (key) => apiFetch(`${base}/${encodeURIComponent(key)}`),
    update: (key, payload) =>
      apiFetch(`${base}/${encodeURIComponent(key)}`, { method: 'PUT', body: JSON.stringify(payload) }),
    remove: (key) => apiFetch(`${base}/${encodeURIComponent(key)}`, { method: 'DELETE' }),
  }
}

/// Servers (SuperServer listener configs) are keyed by (Port, BindAddress) together — same
/// query-param detail pattern as Applications, since neither half alone is unique.
export function serversCrud<T>(): CrudApi<T> {
  const detail = (key: string) => {
    const [port, bindAddress] = key.split('|')
    return `/servers/detail?port=${encodeURIComponent(port)}&bindAddress=${encodeURIComponent(bindAddress ?? '')}`
  }
  return {
    list: () => apiFetch<T[]>('/servers'),
    create: (payload) => apiFetch('/servers', { method: 'POST', body: JSON.stringify(payload) }),
    get: (key) => apiFetch(detail(key)),
    update: (key, payload) => apiFetch(detail(key), { method: 'PUT', body: JSON.stringify(payload) }),
    remove: (key) => apiFetch(detail(key), { method: 'DELETE' }),
  }
}

/// Applications' identifier is itself a path (e.g. "/csp/foo"), which breaks a :name path
/// segment even URL-encoded — the backend takes it as a query param instead (see
/// %ZHCMP.REST.Dispatch's comment on /applications/detail).
export function applicationsCrud<T>(): CrudApi<T> {
  const detail = (key: string) => `/applications/detail?name=${encodeURIComponent(key)}`
  return {
    list: () => apiFetch<T[]>('/applications'),
    create: (payload) => apiFetch('/applications', { method: 'POST', body: JSON.stringify(payload) }),
    get: (key) => apiFetch(detail(key)),
    update: (key, payload) => apiFetch(detail(key), { method: 'PUT', body: JSON.stringify(payload) }),
    remove: (key) => apiFetch(detail(key), { method: 'DELETE' }),
  }
}
