// postbuild: HCMP must work offline and be served entirely by IRIS (installer XML / Atelier install).
// Fails the build when dist/ loads anything from another host or points at an unresolved node_modules path
// (vite leaves a url() untouched when the file is missing, e.g. fonts after a merge without `npm ci`).
import { readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const dist = fileURLToPath(new URL('../dist/', import.meta.url))
const bad = []
const walk = (d) => readdirSync(d, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? walk(join(d, e.name)) : [join(d, e.name)]))
for (const f of walk(dist)) {
  if (!/\.(css|html)$/.test(f)) continue
  const text = readFileSync(f, 'utf8')
  for (const m of text.matchAll(/url\(\s*['"]?([^'")]+)/g)) {
    const u = m[1]
    if (u.startsWith('data:') || u.startsWith('#')) continue
    if (/^(https?:)?\/\//.test(u) || u.includes('node_modules')) bad.push(`${f}: url(${u})`)
  }
  for (const m of text.matchAll(/\b(?:src|href)\s*=\s*["']((?:https?:)?\/\/[^"']+)/g)) bad.push(`${f}: ${m[1]}`)
  if (/@import\s+(url\()?['"]?(https?:)?\/\//.test(text)) bad.push(`${f}: external @import`)
}
if (bad.length) {
  console.error('check-offline: dist/ references external or unresolved resources:\n  ' + bad.join('\n  '))
  process.exit(1)
}
console.log('check-offline: dist/ is self-contained')
