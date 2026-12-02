// Run: node scripts/ref-inventory.test.mjs
// Static check: every RefInput usage passes an explicit `kind` (no default), and the inventory table in doc/architecture.md
// ("Reference pickers") lists exactly the reference fields found in the code, per file and kind.
import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'

const root = new URL('../src/', import.meta.url)
const files = []
const walk = (dir) => {
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    if (e.isDirectory()) walk(new URL(e.name + '/', dir))
    else if (/\.tsx?$/.test(e.name)) files.push(new URL(e.name, dir))
  }
}
walk(root)

const kinds = new Set([...readFileSync(new URL('lib/refKinds.ts', root), 'utf8').matchAll(/^  (\w+): (?:flat|\{)/gm)].map((m) => m[1]))
const code = {}
const add = (file, kind) => kinds.has(kind) && (code[`${file}|${kind}`] = (code[`${file}|${kind}`] ?? 0) + 1)
for (const f of files) {
  const name = f.pathname.split('/').pop()
  const t = readFileSync(f, 'utf8')
  if (name !== 'RefInput.tsx') {
    for (const m of t.matchAll(/<RefInput\s[\s\S]*?\/>/g)) {
      assert.match(m[0], /\bkind=/, `${name}: RefInput without an explicit kind: ${m[0].slice(0, 60)}`)
      const lit = m[0].match(/\bkind="(\w+)"/)
      if (lit) add(name, lit[1])
    }
  }
  for (const m of t.matchAll(/refKind: '(\w+)'/g)) add(name, m[1])
  if (name === 'configMaps.ts' || name === 'InteropEdit.tsx') for (const m of t.matchAll(/\bkind: '(\w+)'/g)) add(name, m[1])
}
const comp = readFileSync(new URL('components/RefInput.tsx', root), 'utf8')
assert.ok(/^\s*kind: RefKind$/m.test(comp), 'RefProps.kind is required (no `?`)')
assert.ok(!/kind = /.test(comp), 'RefInput has no default kind')

const plan = readFileSync(new URL('../../doc/architecture.md', import.meta.url), 'utf8')
const section = plan.split(/^## Reference pickers/m)[1]?.split(/^## /m)[0]
assert.ok(section, 'doc/architecture.md has a "Reference pickers" section')
const doc = {}
for (const m of section.matchAll(/^\| (\S+\.tsx?) \| [^|]+ \| (\w+) \|$/gm)) doc[`${m[1]}|${m[2]}`] = (doc[`${m[1]}|${m[2]}`] ?? 0) + 1
assert.deepEqual(doc, code, 'inventory in doc/architecture.md matches the code')
console.log(`ref-inventory: ${Object.values(code).reduce((a, b) => a + b, 0)} reference fields, inventory matches`)
