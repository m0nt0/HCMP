import type { KeyboardEvent, ReactNode } from 'react'

/// BPL flow diagram (M18 phase 4): plain SVG drawn from the generic BPL node tree ({t, a, c, x}). Layout is a vertical flow: a sequence is a
/// column, if / switch / flow / fault handlers are side-by-side lanes under a header and join again below, while / until / foreach / scope are
/// dashed frames around their body. Every activity is a focusable group (Tab moves through them in flow order, Enter or Space selects it and
/// opens the side panel). The SVG has a fixed size and scrolls inside its box, so it works at phone width.

export interface BNode {
  t: string
  a: Record<string, string>
  c: BNode[]
  x?: string
}

export const STACK = new Set(['sequence', 'true', 'false', 'case', 'default', 'catch', 'catchall', 'compensationhandler'])
export const FRAME = new Set(['while', 'until', 'foreach', 'scope'])
export const COLS = new Set(['if', 'switch', 'flow', 'faulthandlers', 'compensationhandlers'])
const DECISION = new Set(['if', 'switch', 'while', 'until', 'foreach'])
const NOT_ACTIVITY = new Set(['annotation', 'request', 'response', 'parameters', 'context'])

/// Children that are activities (or lanes), with their index in node.c.
export const acts = (n: BNode): [BNode, number][] => n.c.map((k, i) => [k, i] as [BNode, number]).filter(([k]) => !NOT_ACTIVITY.has(k.t))

const W = 176
const H = 42
const GAP = 28
const CG = 22
const PAD = 14
const LANE_H = 26

const clip = (s: string, n = 26) => (s.length > n ? s.slice(0, n - 1) + '…' : s)

/// One line saying what the activity does.
export function summary(n: BNode): string {
  const a = n.a
  switch (n.t) {
    case 'assign':
      return `${a.property ?? ''} = ${a.value ?? ''}`
    case 'call':
      return `${a.async === '0' ? 'sync' : 'async'} → ${a.target ?? ''}`
    case 'if':
    case 'while':
    case 'until':
    case 'case':
      return a.condition ?? ''
    case 'foreach':
      return a.property ?? ''
    case 'delay':
      return a.duration ? `wait ${a.duration}` : `until ${a.until ?? ''}`
    case 'transform':
      return a.class ?? ''
    case 'rule':
      return a.rule ?? ''
    case 'trace':
    case 'alert':
      return a.value ?? ''
    case 'sync':
      return a.calls ?? ''
    case 'branch':
      return a.label ?? ''
    case 'throw':
    case 'catch':
      return a.fault ?? ''
    case 'code':
      return `${(n.x ?? '').split('\n').filter((l) => l.trim()).length} line(s), read-only`
    default:
      return ''
  }
}

export const title = (n: BNode) => (n.a.name ? n.a.name : n.t)

interface Box {
  w: number
  h: number
  draw: (x: number, y: number) => void
}
interface Ctx {
  sel: string
  pick: (path: number[], open: boolean) => void
  els: ReactNode[]
  n: number
}

const key = (p: number[]) => p.join('.')

function Shape({ n, path, x, y, w, h, ctx, lane, label }: { n: BNode; path: number[]; x: number; y: number; w: number; h: number; ctx: Ctx; lane?: boolean; label?: string }) {
  const selected = ctx.sel === key(path)
  const sum = label ?? summary(n)
  const aria = `${n.t}${n.a.name ? ' ' + n.a.name : ''}${sum ? ': ' + sum : ''}`
  const stroke = selected ? 'var(--accent)' : n.t === 'call' ? 'var(--accent-text)' : DECISION.has(n.t) ? 'var(--warning)' : 'var(--border-strong)'
  const fill = selected ? 'var(--accent-soft)' : 'var(--surface)'
  const onKey = (e: KeyboardEvent) => {
    if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault()
      ctx.pick(path, true)
    }
  }
  const mid = x + w / 2
  return (
    <g role="button" tabIndex={0} aria-label={aria} aria-pressed={selected} onClick={() => ctx.pick(path, false)} onKeyDown={onKey} style={{ cursor: 'pointer', outline: 'none' }} className="bpl-act">
      {lane ? (
        <rect x={x} y={y} width={w} height={h} rx={h / 2} style={{ fill, stroke, strokeWidth: selected ? 2 : 1 }} />
      ) : DECISION.has(n.t) ? (
        <polygon points={`${x + 14},${y} ${x + w - 14},${y} ${x + w},${y + h / 2} ${x + w - 14},${y + h} ${x + 14},${y + h} ${x},${y + h / 2}`} style={{ fill, stroke, strokeWidth: selected ? 2 : 1 }} />
      ) : (
        <rect x={x} y={y} width={w} height={h} rx={n.t === 'start' || n.t === 'end' ? h / 2 : 7} style={{ fill, stroke, strokeWidth: selected ? 2 : 1, strokeDasharray: n.t === 'code' ? '4 3' : undefined }} />
      )}
      {lane || n.t === 'start' || n.t === 'end' || n.t === 'empty-list' ? (
        <text x={mid} y={y + h / 2 + 4} textAnchor="middle" fontSize={12} fontWeight={600} style={{ fill: 'var(--text)', fontFamily: 'var(--mono)' }}>
          {clip(sum, 26)}
        </text>
      ) : (
        <>
          <text x={mid} y={y + (sum ? 17 : 26)} textAnchor="middle" fontSize={12.5} fontWeight={600} style={{ fill: 'var(--text)', fontFamily: 'var(--sans)' }}>
            {clip(n.a.name ? `${n.t}: ${n.a.name}` : n.t, 27)}
          </text>
          {sum && (
            <text x={mid} y={y + 33} textAnchor="middle" fontSize={11} style={{ fill: 'var(--text-dim)', fontFamily: 'var(--mono)' }}>
              {clip(sum, 28)}
            </text>
          )}
        </>
      )}
    </g>
  )
}

function Edge({ pts, arrow = true }: { pts: [number, number][]; arrow?: boolean }) {
  return <path d={'M' + pts.map((p) => p.join(',')).join(' L')} fill="none" strokeWidth={1.4} markerEnd={arrow ? 'url(#bpl-arrow)' : undefined} style={{ stroke: 'var(--text-dim)' }} />
}

const leaf = (n: BNode, path: number[], ctx: Ctx, opts: { lane?: boolean; label?: string; w?: number; h?: number } = {}): Box => {
  const w = opts.w ?? (opts.lane ? 120 : W)
  const h = opts.h ?? (opts.lane ? LANE_H : H)
  return { w, h, draw: (x, y) => ctx.els.push(<Shape key={ctx.n++} n={n} path={path} x={x} y={y} w={w} h={h} ctx={ctx} lane={opts.lane} label={opts.label} />) }
}

function laneLabel(n: BNode): string {
  if (n.t === 'case') return `case ${n.a.condition ?? ''}`
  if (n.t === 'catch') return `catch ${n.a.fault ?? ''}`
  return n.t
}

/// A list of activities top to bottom with arrows between them. head = a lane label (true / false / case ...) or Start.
function stack(n: BNode, path: number[], ctx: Ctx, head: 'lane' | 'start' | null, end = false): Box {
  const parts: Box[] = []
  if (head === 'start') parts.push(leaf({ t: 'start', a: {}, c: [] }, path, ctx, { label: 'Start', h: 30, w: 100 }))
  else if (head === 'lane') parts.push(leaf(n, path, ctx, { lane: true, label: laneLabel(n), w: Math.min(190, Math.max(80, laneLabel(n).length * 8 + 24)) }))
  for (const [k, i] of acts(n)) parts.push(box(k, [...path, i], ctx))
  if (end) parts.push(leaf({ t: 'end', a: {}, c: [] }, [-1], ctx, { label: 'End', h: 30, w: 100 }))
  if (parts.length === 0) parts.push(leaf({ t: 'empty-list', a: {}, c: [] }, path, ctx, { label: '(empty: add an activity)', w: 150, h: 28 }))
  const w = Math.max(...parts.map((p) => p.w))
  const h = parts.reduce((s, p) => s + p.h, 0) + GAP * (parts.length - 1)
  return {
    w,
    h,
    draw: (x, y) => {
      let yy = y
      let prev: number | null = null
      const cx = x + w / 2
      for (const p of parts) {
        if (prev !== null) ctx.els.push(<Edge key={ctx.n++} pts={[[cx, prev], [cx, yy]]} />)
        p.draw(cx - p.w / 2, yy)
        yy += p.h
        prev = yy
        yy += GAP
      }
    },
  }
}

/// if / switch / flow / fault handlers: a header and one lane per child side by side, joining again below.
function cols(n: BNode, path: number[], ctx: Ctx): Box {
  const lanes = acts(n).map(([k, i]) => (STACK.has(k.t) ? stack(k, [...path, i], ctx, 'lane') : box(k, [...path, i], ctx)))
  const bar = n.t === 'flow' || n.t === 'faulthandlers' || n.t === 'compensationhandlers'
  const w = Math.max(W, lanes.reduce((s, l) => s + l.w, 0) + CG * Math.max(0, lanes.length - 1))
  const laneH = Math.max(0, ...lanes.map((l) => l.h))
  const head = leaf(n, path, ctx, bar ? { w: 120, h: 30, label: n.t === 'flow' ? 'flow (parallel)' : n.t } : {})
  const h = head.h + GAP + laneH + GAP
  return {
    w,
    h,
    draw: (x, y) => {
      const cx = x + w / 2
      head.draw(cx - head.w / 2, y)
      const y2 = y + head.h + GAP
      const total = lanes.reduce((s, l) => s + l.w, 0) + CG * Math.max(0, lanes.length - 1)
      let lx = cx - total / 2
      const joinY = y2 + laneH + GAP / 2
      const centres: number[] = []
      for (const l of lanes) {
        const lc = lx + l.w / 2
        centres.push(lc)
        ctx.els.push(<Edge key={ctx.n++} pts={[[cx, y + head.h], [cx, y + head.h + GAP / 2], [lc, y + head.h + GAP / 2], [lc, y2]]} />)
        l.draw(lx, y2)
        ctx.els.push(<Edge key={ctx.n++} arrow={false} pts={[[lc, y2 + l.h], [lc, joinY]]} />)
        lx += l.w + CG
      }
      if (centres.length) {
        ctx.els.push(<Edge key={ctx.n++} arrow={false} pts={[[Math.min(...centres), joinY], [Math.max(...centres), joinY]]} />)
        ctx.els.push(<Edge key={ctx.n++} pts={[[cx, joinY], [cx, y + h]]} />)
      }
    },
  }
}

/// while / until / foreach / scope: the activity, then a dashed frame with its body.
function frame(n: BNode, path: number[], ctx: Ctx): Box {
  const head = leaf(n, path, ctx)
  const body = stack({ ...n, c: n.c }, path, ctx, null)
  const loop = n.t !== 'scope'
  const w = Math.max(W, body.w) + 2 * PAD
  const h = head.h + GAP + body.h + PAD + (loop ? 16 : 0)
  return {
    w,
    h,
    draw: (x, y) => {
      ctx.els.push(<rect key={ctx.n++} x={x} y={y - 6} width={w} height={h + 6} rx={9} fill="none" strokeDasharray="5 4" style={{ stroke: 'var(--border-strong)' }} />)
      const cx = x + w / 2
      head.draw(cx - head.w / 2, y)
      ctx.els.push(<Edge key={ctx.n++} pts={[[cx, y + head.h], [cx, y + head.h + GAP]]} />)
      body.draw(cx - body.w / 2, y + head.h + GAP)
      if (loop) {
        const by = y + head.h + GAP + body.h
        ctx.els.push(<Edge key={ctx.n++} pts={[[cx, by], [cx, by + 14], [x + 6, by + 14], [x + 6, y + head.h / 2], [cx - head.w / 2, y + head.h / 2]]} />)
      }
    },
  }
}

function box(n: BNode, path: number[], ctx: Ctx): Box {
  if (STACK.has(n.t)) return stack(n, path, ctx, 'lane')
  if (COLS.has(n.t)) return cols(n, path, ctx)
  if (FRAME.has(n.t)) return frame(n, path, ctx)
  return leaf(n, path, ctx)
}

/// The diagram of a process (<process> node); sel = key of the selected node (path indices joined by dots, "" = none).
export function BplDiagram({ root, sel, onPick }: { root: BNode; sel: string; onPick: (path: number[], open: boolean) => void }) {
  const si = root.c.findIndex((k) => k.t === 'sequence')
  const ctx: Ctx = { sel, pick: onPick, els: [], n: 0 }
  if (si < 0) return <p className="dim">This process has no sequence.</p>
  const b = stack(root.c[si], [si], ctx, 'start', true)
  b.draw(PAD, PAD)
  const width = b.w + 2 * PAD
  const height = b.h + 2 * PAD
  return (
    <svg width={width} height={height} role="group" aria-label="Business process flow diagram" style={{ display: 'block', minWidth: width }}>
      <defs>
        <marker id="bpl-arrow" markerWidth="10" markerHeight="10" refX="9" refY="5" orient="auto">
          <path d="M0,0 L10,5 L0,10 z" style={{ fill: 'var(--text-dim)' }} />
        </marker>
      </defs>
      {ctx.els}
    </svg>
  )
}

/// Same tree as nested lists of buttons: the text alternative of the diagram (also the way to reach a node without the pointer).
export function BplOutline({ root, sel, onPick }: { root: BNode; sel: string; onPick: (path: number[], open: boolean) => void }) {
  const walk = (n: BNode, path: number[]): ReactNode => {
    const kids = STACK.has(n.t) || COLS.has(n.t) || FRAME.has(n.t) ? acts(n) : []
    const label = `${STACK.has(n.t) ? laneLabel(n) : n.t}${n.a.name ? ' ' + n.a.name : ''}${summary(n) && !STACK.has(n.t) ? ' - ' + clip(summary(n), 60) : ''}`
    return (
      <li key={key(path)}>
        <button type="button" className="btn btn-ghost" aria-pressed={sel === key(path)} onClick={() => onPick(path, true)} style={{ minHeight: 30, fontWeight: sel === key(path) ? 700 : 400, textAlign: 'left' }}>
          {label}
        </button>
        {kids.length > 0 && <ul style={{ listStyle: 'none', margin: 0, paddingLeft: 16 }}>{kids.map(([k, i]) => walk(k, [...path, i]))}</ul>}
      </li>
    )
  }
  const si = root.c.findIndex((k) => k.t === 'sequence')
  if (si < 0) return null
  return <ul style={{ listStyle: 'none', margin: 0, padding: 0 }}>{walk(root.c[si], [si])}</ul>
}
