// Run: node scripts/relative-time.test.mjs
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import ts from 'typescript'

const src = readFileSync(new URL('../src/lib/relativeTime.ts', import.meta.url), 'utf8')
const js = ts.transpileModule(src, { compilerOptions: { module: ts.ModuleKind.ESNext } }).outputText
const { relativeTime } = await import('data:text/javascript,' + encodeURIComponent(js))

const now = new Date('2026-11-22T21:00:00')
assert.equal(relativeTime('', now), 'never')
assert.equal(relativeTime(null, now), 'never')
assert.equal(relativeTime('2026-11-22 20:59:50.100', now), 'just now')
assert.equal(relativeTime('2026-11-22 20:57:00', now), '3 min ago')
assert.equal(relativeTime('2026-11-22 18:00:00', now), '3 h ago')
assert.equal(relativeTime('2026-11-21 21:00:00', now), '1 day ago')
assert.equal(relativeTime('2026-09-01 10:00:00', now), '2026-09-01')
assert.equal(relativeTime('garbage', now), 'garbage')
console.log('relative-time: all assertions passed')
