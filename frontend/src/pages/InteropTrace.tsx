import { useState, type ReactNode } from 'react'
import { useSearchParams } from 'react-router-dom'
import { DataTable } from '../components/DataTable'
import { PageHeader, StatusPill } from '../components/ui'
import { ErrorBox, Field, H2, Loading } from './pageBits'
import { Local, msgTone, useApi, WithNs } from './interopBits'
import { MessageModal } from './InteropMessages'

/// Interoperability -> Visual Trace: the messages of one session as a sequence diagram. Columns = hosts (in order of first
/// appearance), one row per message in creation order, arrow from source to target, requests solid and responses dashed, errors red.
/// Plain SVG + CSS, no library; the SVG has a fixed width and scrolls horizontally inside its box on narrow screens.

export interface TraceMsg {
  id: string
  type: string
  status: string
  isError: boolean
  source: string
  target: string
  bodyClass: string
  timeCreated: string
  timeProcessed: string
  description: string
}
interface Trace {
  sessionId: number
  hosts: string[]
  messages: TraceMsg[]
  errors: { time: string; source: string; text: string }[]
}

const COL = 170
const GUTTER = 84
const ROW = 46
const HEAD = 44
const bad = (m: TraceMsg) => m.status === 'Error' || m.status === 'Aborted' || !!m.isError

export function InteropTracePage() {
  return (
    <>
      <PageHeader breadcrumb="Interoperability / Visual Trace" title="Visual Trace" description="The messages of one session between the hosts of the production, in the order they were created. Select an arrow for its details." />
      <WithNs>{(ns, picker) => <TraceView ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function TraceView({ ns, picker }: { ns: string; picker: ReactNode }) {
  const [params, setParams] = useSearchParams()
  const session = params.get('session') ?? ''
  const [input, setInput] = useState(session)
  return (
    <>
      <form
        style={{ display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 }}
        onSubmit={(e) => {
          e.preventDefault()
          setParams(input.trim() ? { session: input.trim() } : {})
        }}
      >
        {picker}
        <Field label="Session id" id="vt-session">
          <input id="vt-session" className="input mono" style={{ width: 130 }} inputMode="numeric" value={input} onChange={(e) => setInput(e.target.value)} />
        </Field>
        <button className="btn btn-primary" type="submit" disabled={!/^\d+$/.test(input.trim())}>
          Show trace
        </button>
      </form>
      {session ? <TraceBox ns={ns} session={session} /> : <p className="dim">Enter a session id, or open a trace from the Message Viewer.</p>}
    </>
  )
}

export function TraceBox({ ns, session }: { ns: string; session: string }) {
  const t = useApi<Trace>(`/interop/${encodeURIComponent(ns)}/trace/${encodeURIComponent(session)}`)
  const [sel, setSel] = useState<string | null>(null)
  const [open, setOpen] = useState<string | null>(null)
  if (t.error) return <ErrorBox text={t.error} />
  if (!t.data) return <Loading />
  const d = { ...t.data, messages: t.data.messages.map((m) => ({ ...m, id: String(m.id) })) }
  const chosen = d.messages.find((m) => m.id === sel) ?? null
  const hostX = (h: string) => GUTTER + d.hosts.indexOf(h) * COL + COL / 2
  const width = GUTTER + d.hosts.length * COL
  const height = HEAD + d.messages.length * ROW + 16
  const t0 = new Date(d.messages[0]?.timeCreated).getTime()
  const rel = (m: TraceMsg) => {
    const ms = new Date(m.timeCreated).getTime() - t0
    return Number.isFinite(ms) ? (ms < 1000 ? `+${ms} ms` : `+${(ms / 1000).toFixed(2)} s`) : ''
  }
  const errCount = d.messages.filter(bad).length

  return (
    <section style={{ display: 'flex', flexDirection: 'column', gap: 12 }} aria-label={`Trace of session ${session}`}>
      <H2>
        Session <span className="mono">{d.sessionId}</span>
      </H2>
      <p className="dim" style={{ margin: 0, fontSize: 14 }}>
        {d.messages.length} messages between {d.hosts.length} hosts{errCount ? `, ${errCount} with an error` : ''}. Solid arrow = request, dashed = response.
      </p>
      <div className="card" style={{ padding: 0, overflow: 'auto' }} tabIndex={0} aria-label="Sequence diagram, scrolls sideways">
        <svg width={width} height={height} viewBox={`0 0 ${width} ${height}`} role="img" aria-label={`Sequence diagram of session ${session}`} style={{ display: 'block', minWidth: width }}>
          <defs>
            <marker id="vt-ar" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" orient="auto-start-reverse">
              <path d="M0,0 L10,5 L0,10 z" style={{ fill: 'var(--text-dim)' }} />
            </marker>
            <marker id="vt-ar-bad" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" orient="auto-start-reverse">
              <path d="M0,0 L10,5 L0,10 z" style={{ fill: 'var(--danger)' }} />
            </marker>
          </defs>
          {d.hosts.map((h) => (
            <g key={h}>
              <rect x={hostX(h) - COL / 2 + 8} y={6} width={COL - 16} height={30} rx={6} style={{ fill: 'var(--surface)', stroke: 'var(--border-strong)' }} />
              <text x={hostX(h)} y={25} textAnchor="middle" fontSize={13} fontWeight={600} style={{ fill: 'var(--text)', fontFamily: 'var(--mono)' }}>
                {h.length > 20 ? h.slice(0, 19) + '…' : h}
                <title>{h}</title>
              </text>
              <line x1={hostX(h)} x2={hostX(h)} y1={38} y2={height - 6} strokeDasharray="4 4" style={{ stroke: 'var(--border-strong)' }} />
            </g>
          ))}
          {d.messages.map((m, i) => {
            const y = HEAD + i * ROW + ROW / 2 + 6
            const x1 = hostX(m.source)
            const x2 = hostX(m.target)
            const err = bad(m)
            const colour = err ? 'var(--danger)' : 'var(--text-dim)'
            const on = m.id === sel
            const self = x1 === x2
            const label = `#${m.id} ${m.bodyClass ? m.bodyClass.split('.').pop() : m.type}${m.type === 'Response' ? ' (response)' : ''}`
            const pick = () => setSel(on ? null : m.id)
            return (
              <g
                key={m.id}
                role="button"
                tabIndex={0}
                aria-pressed={on}
                aria-label={`Message ${m.id}, ${m.source} to ${m.target}, ${m.type}, ${m.status}`}
                onClick={pick}
                onKeyDown={(e) => (e.key === 'Enter' || e.key === ' ') && (e.preventDefault(), pick())}
                style={{ cursor: 'pointer', outline: 'none' }}
              >
                <rect x={0} y={y - ROW / 2} width={width} height={ROW} style={{ fill: on ? 'var(--accent-soft, rgba(120,120,120,0.14))' : 'transparent' }} />
                <text x={8} y={y + 4} fontSize={11.5} style={{ fill: 'var(--text-faint)', fontFamily: 'var(--mono)' }}>
                  {rel(m)}
                </text>
                {self ? (
                  <path d={`M${x1},${y - 8} h34 v16 h-34`} fill="none" strokeWidth={err ? 2.2 : 1.6} strokeDasharray={m.type === 'Response' ? '6 4' : undefined} markerEnd={err ? 'url(#vt-ar-bad)' : 'url(#vt-ar)'} style={{ stroke: colour }} />
                ) : (
                  <line x1={x1} x2={x2 + (x2 > x1 ? -1 : 1)} y1={y + 6} y2={y + 6} strokeWidth={err ? 2.2 : 1.6} strokeDasharray={m.type === 'Response' ? '6 4' : undefined} markerEnd={err ? 'url(#vt-ar-bad)' : 'url(#vt-ar)'} style={{ stroke: colour }} />
                )}
                <text x={self ? x1 + 40 : (x1 + x2) / 2} y={y - 4} textAnchor={self ? 'start' : 'middle'} fontSize={12} fontWeight={on || err ? 600 : 400} style={{ fill: err ? 'var(--danger)' : 'var(--text)', fontFamily: 'var(--mono)' }}>
                  {label}
                  {err ? ' ✕ ' + m.status : ''}
                </text>
                <title>{`${m.source} → ${m.target}\n${m.status}\n${m.description}`}</title>
              </g>
            )
          })}
        </svg>
      </div>
      {chosen && (
        <div className="card" style={{ padding: 16, display: 'flex', flexDirection: 'column', gap: 8 }}>
          <div style={{ display: 'flex', gap: 10, alignItems: 'center', flexWrap: 'wrap' }}>
            <b className="mono">#{chosen.id}</b>
            <span className="mono">
              {chosen.source} → {chosen.target}
            </span>
            <StatusPill tone={msgTone(chosen.status)}>{chosen.status}</StatusPill>
            <span className="dim">{chosen.type}</span>
            <button className="btn" style={{ marginLeft: 'auto' }} onClick={() => setOpen(chosen.id)}>
              Open message…
            </button>
          </div>
          <dl style={{ display: 'grid', gridTemplateColumns: 'auto 1fr', gap: '4px 16px', margin: 0, fontSize: 13.5 }}>
            <dt className="dim">Body class</dt>
            <dd className="mono" style={{ margin: 0, overflowWrap: 'anywhere' }}>{chosen.bodyClass || '—'}</dd>
            <dt className="dim">Created</dt>
            <dd style={{ margin: 0 }}><Local value={chosen.timeCreated} /></dd>
            <dt className="dim">Processed</dt>
            <dd style={{ margin: 0 }}><Local value={chosen.timeProcessed} /></dd>
            {chosen.description ? (
              <>
                <dt className="dim">Description</dt>
                <dd style={{ margin: 0 }}>{chosen.description}</dd>
              </>
            ) : null}
          </dl>
        </div>
      )}
      {d.errors.length > 0 && (
        <>
          <H2>Errors logged for this session</H2>
          <ul style={{ margin: 0, paddingLeft: 20, display: 'flex', flexDirection: 'column', gap: 6 }}>
            {d.errors.map((e, i) => (
              <li key={i} style={{ overflowWrap: 'anywhere' }}>
                <span className="mono" style={{ fontWeight: 600 }}>{e.source}</span> <Local value={e.time} /> <span style={{ color: 'var(--danger)' }}>{e.text}</span>
              </li>
            ))}
          </ul>
        </>
      )}
      <H2>As a list</H2>
      <div>
      <DataTable
        columns={[
          { key: 'id', label: 'Id', mono: true },
          { key: 'source', label: 'Source', mono: true },
          { key: 'target', label: 'Target', mono: true },
          { key: 'type', label: 'Type' },
          { key: 'status', label: 'Status', render: (m) => <StatusPill tone={msgTone(m.status)}>{m.status}</StatusPill>, text: (m) => m.status },
          { key: 'timeCreated', label: 'Created', render: (m) => <Local value={m.timeCreated} />, text: (m) => m.timeCreated },
        ]}
        rows={d.messages}
        rowKey={(m) => m.id}
      />
      </div>
      {open && <MessageModal ns={ns} id={open} onOpen={setOpen} onClose={() => setOpen(null)} onResent={() => t.reload()} />}
    </section>
  )
}
