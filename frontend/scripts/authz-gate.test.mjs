// Run: node scripts/authz-gate.test.mjs  (transpiles the TS module with the repo's typescript)
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import ts from 'typescript'

const src = readFileSync(new URL('../src/lib/authzGate.ts', import.meta.url), 'utf8')
const js = ts.transpileModule(src, { compilerOptions: { module: ts.ModuleKind.ESNext } }).outputText
const { can, lockProps } = await import('data:text/javascript,' + encodeURIComponent(js))

const viewer = { username: 'v', roles: ['HCMP_Viewer'], permissions: ['HCMP_View'] }
const admin = { username: 'a', roles: ['%All'], permissions: ['HCMP_View', 'HCMP_Operate', 'HCMP_Security', 'HCMP_Config', 'HCMP_Mirror'] }
assert.equal(can(viewer, 'HCMP_View'), true)
assert.equal(can(viewer, 'HCMP_Mirror'), false)
assert.equal(can(admin, 'HCMP_Mirror'), true)
assert.equal(can(viewer, undefined), true)
assert.equal(can(null, 'HCMP_Mirror'), true) // not loaded yet -> fail open, the API still answers 403
assert.deepEqual(lockProps(viewer, 'HCMP_Operate'), { disabled: true, title: 'Requires HCMP_Operate' })
assert.deepEqual(lockProps(admin, 'HCMP_Operate'), {})
assert.deepEqual(lockProps(null, 'HCMP_Operate'), {})
console.log('authz-gate: all assertions passed')
