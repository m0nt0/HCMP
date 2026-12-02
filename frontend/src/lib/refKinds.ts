// Reference kinds: every kind maps to exactly ONE existing list endpoint and the field holding the name, so a field of
// kind X can only ever suggest objects of kind X. Pure module (no React) so scripts/ref-kinds.test.mjs can run it.
export interface RefItem {
  name: string
  hint: string
}
type Row = Record<string, unknown>
interface Def {
  noun: string
  /// scope = [] for instance-wide kinds, [ns] / [ns, production] for interoperability kinds
  path: (scope: string[]) => string
  items: (raw: unknown) => RefItem[]
}

const s = (v: unknown) => String(v ?? '')
const enc = encodeURIComponent
const rows = (raw: unknown) => (Array.isArray(raw) ? (raw as Row[]) : [])
const flat = (noun: string, path: string, name: string, hint: (r: Row) => unknown, keep: (r: Row) => boolean = () => true): Def => ({
  noun,
  path: () => path,
  items: (raw) => rows(raw).filter(keep).map((r) => ({ name: s(r[name]), hint: s(hint(r)) })),
})

export const REF_KINDS = {
  role: flat('role', '/roles', 'name', (r) => r.description),
  resource: flat('resource', '/resources', 'name', (r) => r.description),
  database: flat('database', '/databases', 'name', (r) => (r.server ? `ECP ${s(r.server)}` : r.directory)),
  localDatabase: flat('local database', '/databases', 'name', (r) => r.directory, (r) => !r.server),
  ecpServer: flat('ECP server', '/config-list/ECPServers', 'name', () => ''),
  /// the databases of one ECP data server (scope = [server]); the value is the directory ON that server
  remoteDirectory: {
    noun: 'remote database',
    path: ([server]) => `/ecp/servers/${enc(server)}/databases`,
    items: (raw) => rows(raw).map((r) => ({ name: s(r.directory), hint: s(r.name) })),
  },
  namespace: flat('namespace', '/namespaces', 'name', (r) => r.globalsDatabase),
  user: flat('user', '/users', 'name', (r) => r.roles),
  sslConfig: flat('SSL/TLS configuration', '/ssl-configs', 'name', (r) => r.description || r.type),
  phoneProvider: flat('phone provider', '/phone-providers', 'name', (r) => r.smsGateway),
  credential: {
    noun: 'credential',
    path: ([ns]) => `/interop/${enc(ns)}/credentials`,
    items: (raw) => rows(raw).map((r) => ({ name: s(r.name), hint: s(r.username) })),
  },
  lookupTable: {
    noun: 'lookup table',
    path: ([ns]) => `/interop/${enc(ns)}/lookup`,
    items: (raw) => rows(raw).map((r) => ({ name: s(r.name), hint: `${s(r.entries)} entries` })),
  },
  item: {
    noun: 'production item',
    path: ([ns, prod]) => `/interop/${enc(ns)}/productions/${enc(prod)}`,
    items: (raw) => rows((raw as { items?: unknown })?.items).map((r) => ({ name: s(r.name), hint: s(r.type) })),
  },
} satisfies Record<string, Def>

export type RefKind = keyof typeof REF_KINDS

/// Scoped kinds need this many scope values (namespace, production); without them the field is plain text.
export const scopeSize = (kind: RefKind) => (kind === 'item' ? 2 : kind === 'credential' || kind === 'lookupTable' || kind === 'remoteDirectory' ? 1 : 0)

export const refPath = (kind: RefKind, scope: string[] = []) => (REF_KINDS[kind] as Def).path(scope)

/// Case-insensitive: prefix matches first, then substring; each group keeps the list order.
export function rank(items: RefItem[], query: string): RefItem[] {
  const q = query.trim().toLowerCase()
  if (!q) return items
  const pre: RefItem[] = []
  const sub: RefItem[] = []
  for (const it of items) {
    const i = it.name.toLowerCase().indexOf(q)
    if (i === 0) pre.push(it)
    else if (i > 0) sub.push(it)
  }
  return [...pre, ...sub]
}

export const parseList = (v: unknown) => s(v).split(',').map((x) => x.trim()).filter(Boolean)
