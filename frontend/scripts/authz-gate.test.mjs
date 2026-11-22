// Run: node scripts/authz-gate.test.mjs  (transpiles the TS module with the repo's typescript)
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import ts from 'typescript'

const src = readFileSync(new URL('../src/lib/authzGate.ts', import.meta.url), 'utf8')
const js = ts.transpileModule(src, { compilerOptions: { module: ts.ModuleKind.ESNext } }).outputText
const { can, lockProps } = await import('data:text/javascript,' + encodeURIComponent(js))

const viewer = { username: 'v', roles: ['IMPHC_Viewer'], permissions: ['IMPHC_View'] }
const admin = { username: 'a', roles: ['%All'], permissions: ['IMPHC_View', 'IMPHC_Operate', 'IMPHC_Security', 'IMPHC_Config', 'IMPHC_Mirror'] }
assert.equal(can(viewer, 'IMPHC_View'), true)
assert.equal(can(viewer, 'IMPHC_Mirror'), false)
assert.equal(can(admin, 'IMPHC_Mirror'), true)
assert.equal(can(viewer, undefined), true)
assert.equal(can(null, 'IMPHC_Mirror'), true) // not loaded yet -> fail open, the API still answers 403
assert.deepEqual(lockProps(viewer, 'IMPHC_Operate'), { disabled: true, title: 'Requires IMPHC_Operate' })
assert.deepEqual(lockProps(admin, 'IMPHC_Operate'), {})
assert.deepEqual(lockProps(null, 'IMPHC_Operate'), {})
console.log('authz-gate: all assertions passed')
