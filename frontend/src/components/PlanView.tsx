import { IndexIcon } from './icons'

const MODULE_RE = /^Module-\S+:$/
const MAP_RE = /^(Read (?:the )?(?:master|data) map) ([\w.]+)(.*)$/
const NOISE_LINES = new Set(['<plans>', '</plans>', '<plan>', '</plan>'])

interface ParsedPlan {
  sql: string
  cost: string | null
  steps: { text: string; indent: number; kind: 'module' | 'map' | 'text'; mapName?: string; before?: string; after?: string }[]
}

function parsePlan(raw: string): ParsedPlan {
  const rawLines = raw.replace(/\r/g, '').split('\n')
  const lines = rawLines.filter((l) => !NOISE_LINES.has(l.trim()))

  let sql = ''
  let cost: string | null = null
  const steps: ParsedPlan['steps'] = []

  let i = 0
  // SQL: label, then the query text on the following non-blank line(s) until a blank line.
  while (i < lines.length && lines[i].trim() !== 'SQL:') i++
  i++
  const sqlParts: string[] = []
  while (i < lines.length && lines[i].trim() !== '') {
    sqlParts.push(lines[i].trim())
    i++
  }
  sql = sqlParts.join(' ')

  for (; i < lines.length; i++) {
    const line = lines[i]
    const trimmed = line.trim()
    if (trimmed === '') continue
    const costMatch = trimmed.match(/^Cost:\s*([\d.]+)/)
    if (costMatch) {
      cost = costMatch[1]
      continue
    }
    const indent = line.length - line.trimStart().length
    if (MODULE_RE.test(trimmed)) {
      steps.push({ text: trimmed, indent, kind: 'module' })
      continue
    }
    const mapMatch = trimmed.match(MAP_RE)
    if (mapMatch) {
      steps.push({ text: trimmed, indent, kind: 'map', before: mapMatch[1], mapName: mapMatch[2], after: mapMatch[3] })
      continue
    }
    steps.push({ text: trimmed, indent, kind: 'text' })
  }

  return { sql, cost, steps }
}

function costTone(cost: string | null): { bg: string; fg: string } {
  const n = Number(cost)
  if (!cost || Number.isNaN(n)) return { bg: 'var(--surface-tint)', fg: 'var(--text-dim)' }
  if (n < 1000) return { bg: 'var(--accent-soft)', fg: 'var(--accent-text)' }
  if (n < 20000) return { bg: 'rgba(232, 180, 60, 0.16)', fg: '#9a6a12' }
  return { bg: 'var(--danger-soft)', fg: 'var(--danger)' }
}

/// Renders the text $SYSTEM.SQL.Explain() returns (doc/plan.md — same engine the stock
/// Management Portal's Show Plan button uses) as colored, structured sections instead of a flat
/// <pre> block: the SQL itself, a cost badge, and each plan step — with the index/map name it
/// reads called out — rather than a wall of plain text.
export function PlanView({ plan }: { plan: string }) {
  const parsed = parsePlan(plan)
  const tone = costTone(parsed.cost)

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
      <div style={{ display: 'flex', gap: 12, alignItems: 'flex-start', flexWrap: 'wrap' }}>
        {parsed.cost && (
          <div
            style={{
              flex: 'none',
              display: 'flex',
              flexDirection: 'column',
              gap: 2,
              padding: '8px 14px',
              borderRadius: 8,
              background: tone.bg,
              color: tone.fg,
            }}
          >
            <span style={{ fontSize: 10, textTransform: 'uppercase', letterSpacing: '.05em', opacity: 0.8 }}>Cost</span>
            <span style={{ fontSize: 18, fontWeight: 600, fontFamily: 'var(--mono)' }}>{parsed.cost}</span>
          </div>
        )}
        {parsed.sql && (
          <div
            className="mono"
            style={{
              flex: 1,
              minWidth: 240,
              fontSize: 12.5,
              padding: '10px 14px',
              borderRadius: 8,
              background: 'var(--bg)',
              border: '1px solid var(--border)',
              color: 'var(--text)',
            }}
          >
            {parsed.sql}
          </div>
        )}
      </div>

      <div style={{ display: 'flex', flexDirection: 'column', gap: 2 }}>
        {parsed.steps.map((step, i) => {
          if (step.kind === 'module') {
            return (
              <div
                key={i}
                style={{
                  marginLeft: step.indent * 5,
                  marginTop: i === 0 ? 0 : 10,
                  fontSize: 11,
                  fontWeight: 700,
                  textTransform: 'uppercase',
                  letterSpacing: '.05em',
                  color: 'var(--accent-text)',
                }}
              >
                {step.text.replace(/:$/, '')}
              </div>
            )
          }
          if (step.kind === 'map') {
            return (
              <div
                key={i}
                style={{
                  marginLeft: step.indent * 5,
                  display: 'flex',
                  alignItems: 'center',
                  gap: 6,
                  fontSize: 13,
                  color: 'var(--text)',
                  padding: '3px 0',
                }}
              >
                <IndexIcon style={{ color: 'var(--accent-text)', flex: 'none' }} />
                <span>
                  {step.before}{' '}
                  <span className="mono badge badge-accent" style={{ padding: '1px 8px' }}>
                    {step.mapName}
                  </span>
                  {step.after}
                </span>
              </div>
            )
          }
          return (
            <div
              key={i}
              style={{
                marginLeft: step.indent * 5,
                fontSize: 13,
                color: 'var(--text-dim)',
                padding: '2px 0',
              }}
            >
              {step.text}
            </div>
          )
        })}
      </div>

      {parsed.steps.length === 0 && (
        <pre className="mono" style={{ margin: 0, fontSize: 12.5, color: 'var(--text-dim)', whiteSpace: 'pre-wrap' }}>
          {plan}
        </pre>
      )}
    </div>
  )
}
