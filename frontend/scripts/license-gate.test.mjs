// Run: node scripts/license-gate.test.mjs  (transpiles the TS module with the repo's typescript)
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import ts from 'typescript'

const src = readFileSync(new URL('../src/lib/licenseGate.ts', import.meta.url), 'utf8')
const js = ts.transpileModule(src, { compilerOptions: { module: ts.ModuleKind.ESNext } }).outputText
const { isEnabled, daysToExpiry } = await import('data:text/javascript,' + encodeURIComponent(js))

const comm = { expirationDate: '', features: { mirror: false, ecp: false, fhir: false } }
const ent = { expirationDate: '2026-11-30', features: { mirror: true, ecp: true, fhir: true } }
assert.equal(isEnabled(comm, 'mirror'), false)
assert.equal(isEnabled(comm, undefined), true)
assert.equal(isEnabled(ent, 'ecp'), true)
assert.equal(isEnabled({ ...ent, hslib: true }, 'fhir'), true)
assert.equal(isEnabled({ ...ent, hslib: false }, 'fhir'), false) // fhir feature but no HSLIB namespace: no Health menu
assert.equal(isEnabled({ ...comm, hslib: true }, 'fhir'), false)
assert.equal(isEnabled({ ...ent, features: { ...ent.features, healthShare: false } }, 'fhir'), true) // healthShare never gates
// the HealthShare registry pages: feature healthShare (Community) AND the HSLIB namespace, never fhir
assert.equal(isEnabled({ ...comm, features: { ...comm.features, healthShare: true }, hslib: true }, 'healthShare'), true)
assert.equal(isEnabled({ ...comm, features: { ...comm.features, healthShare: true }, hslib: false }, 'healthShare'), false)
assert.equal(isEnabled({ ...ent, features: { ...ent.features, healthShare: false }, hslib: true }, 'healthShare'), false) // fhir on, healthShare off
assert.equal(isEnabled(null, 'mirror'), true) // not loaded yet -> fail open
assert.equal(daysToExpiry(comm), null)
assert.equal(daysToExpiry(ent, new Date('2026-11-22T10:00:00')), 9)
console.log('license-gate: all assertions passed')
