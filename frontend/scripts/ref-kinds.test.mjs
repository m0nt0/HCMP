// Run: node scripts/ref-kinds.test.mjs
// Type safety of the reference pickers: every kind has exactly one source endpoint that exists as a GET route in the backend,
// and its suggestions come only from that endpoint's rows.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import ts from 'typescript'

const src = readFileSync(new URL('../src/lib/refKinds.ts', import.meta.url), 'utf8')
const js = ts.transpileModule(src, { compilerOptions: { module: ts.ModuleKind.ESNext } }).outputText
const { REF_KINDS, refPath, rank, parseList, scopeSize } = await import('data:text/javascript,' + encodeURIComponent(js))

const routes = [...readFileSync(new URL('../../src/%25ZHCMP/REST/Dispatch.cls', import.meta.url), 'utf8').matchAll(/<Route Url="([^"]+)" Method="GET"/g)].map(
  (m) => new RegExp('^' + m[1].replace(/:\w+/g, '[^/]+') + '$'),
)

// expected endpoint and a fixture response per kind: [path, raw response, expected names]
const dbs = [{ name: 'DB1', directory: '/d/' }, { name: 'ECPDB', server: 'S' }]
const expected = {
  role: ['/roles', [{ name: 'R1', description: 'd' }], ['R1']],
  resource: ['/resources', [{ name: 'Res1', description: 'd' }], ['Res1']],
  database: ['/databases', dbs, ['DB1', 'ECPDB']],
  localDatabase: ['/databases', dbs, ['DB1']],
  ecpServer: ['/config-list/ECPServers', [{ name: 'ECP1' }], ['ECP1']],
  remoteDirectory: ['/ecp/servers/NS/databases', [{ name: 'ZECPDATA', directory: '/d/zecpdata' }], ['/d/zecpdata']],
  namespace: ['/namespaces', [{ name: 'USER', globalsDatabase: 'USER' }], ['USER']],
  user: ['/users', [{ name: 'u1', roles: 'a' }], ['u1']],
  sslConfig: ['/ssl-configs', [{ name: 'S1', description: '' }], ['S1']],
  phoneProvider: ['/phone-providers', [{ name: 'P1', smsGateway: 'g' }], ['P1']],
  credential: ['/interop/NS/credentials', [{ name: 'C1', username: 'u' }], ['C1']],
  lookupTable: ['/interop/NS/lookup', [{ name: 'T1', entries: 3 }], ['T1']],
  item: ['/interop/NS/productions/PROD', { items: [{ name: 'I1', type: 'service' }] }, ['I1']],
}
assert.deepEqual(Object.keys(REF_KINDS).sort(), Object.keys(expected).sort(), 'every kind is covered here')

for (const [kind, [path, raw, names]] of Object.entries(expected)) {
  assert.equal(refPath(kind, ['NS', 'PROD']), path, `${kind}: endpoint`)
  assert.ok(routes.some((r) => r.test(path.replace('NS', 'x').replace('PROD', 'y'))), `${kind}: ${path} is a GET route of the backend`)
  assert.deepEqual(REF_KINDS[kind].items(raw).map((i) => i.name), names, `${kind}: suggestions come only from its list`)
  assert.deepEqual(REF_KINDS[kind].items(null), [], `${kind}: no list, no suggestions`)
}
assert.equal(scopeSize('item'), 2)
assert.equal(scopeSize('role'), 0)

// ranking: case-insensitive, prefix first, then substring, nothing else
const names = ['IRISSYS', 'USER', 'MYUSER', 'user2', 'HSLIB'].map((name) => ({ name, hint: '' }))
assert.deepEqual(rank(names, 'user').map((i) => i.name), ['USER', 'user2', 'MYUSER'])
assert.deepEqual(rank(names, 'zzz'), [])
assert.equal(rank(names, '').length, 5)
assert.deepEqual(parseList(' a, b ,,c'), ['a', 'b', 'c'])
console.log('ref-kinds: all assertions passed')
