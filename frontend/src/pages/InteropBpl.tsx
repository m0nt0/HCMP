import { useEffect, useRef, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { notify } from '../components/Notice'
import { PageHeader, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { FormDialog } from './InteropAdmin'
import { ErrorBox, Field, Loading } from './pageBits'
import { useApi, useInteropNs, WithNs } from './interopBits'
import { BplDiagram, BplOutline, COLS, FRAME, STACK, acts, summary, type BNode } from './bplDiagram'
import { type Ops, type Path, ClassInput, CompileErrors, DefListPage, Section, at, enc, errText, makeOps, useDoc } from './interopDefs'

/// Interoperability -> Business Processes (BPL) (M18 phase 4): list, new process, editor. The process is drawn as a flow diagram
/// (bplDiagram.tsx); selecting an activity opens its properties in a side panel. Edits: add / remove / move activities, their properties,
/// the context properties and the request / response classes. Save writes the BPL XData and COMPILES the class; errors are shown and the
/// class on the server is unchanged. Code activities are shown read-only and written back unchanged. The model is the generic node tree.

interface Bpl {
  name: string
  doc: BNode
  description: string
  editable: boolean
  superClass: string
}

const col = { display: 'flex', flexDirection: 'column', gap: 14 } as const
const row = { display: 'flex', gap: 10, flexWrap: 'wrap', alignItems: 'flex-end' } as const

export function InteropBplsPage() {
  return (
    <DefListPage
      kind="bpls"
      title="Business Processes (BPL)"
      description="Business processes written in BPL. Open one to see its flow diagram, edit activities, context properties and message classes, save (the class is compiled)."
      create={(ns, close, created) => <NewBplDialog ns={ns} onClose={close} onCreated={created} />}
    />
  )
}

function NewBplDialog({ ns, onClose, onCreated }: { ns: string; onClose: () => void; onCreated: (name: string) => void }) {
  const [f, setF] = useState({ name: '', request: 'Ens.Request', response: '' })
  return (
    <FormDialog
      title="New business process"
      onClose={onClose}
      valid={/^[A-Za-z][A-Za-z0-9]*(\.[A-Za-z][A-Za-z0-9]*)+$/.test(f.name) && !!f.request}
      label="Create process"
      save={async () => {
        const r = await apiFetch<{ saved: boolean; errors: string[] }>(`/interop/${enc(ns)}/bpls`, { method: 'POST', body: JSON.stringify(f) })
        if (!r.saved) throw new Error(r.errors.join('\n'))
        onCreated(f.name)
      }}
    >
      <Field label="Class name (package.Name)" id="nb-name">
        <input id="nb-name" className="input mono" value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} autoFocus spellCheck={false} />
      </Field>
      <ClassInput ns={ns} label="Request class" value={f.request} onChange={(v) => setF({ ...f, request: v })} />
      <ClassInput ns={ns} label="Response class (optional)" value={f.response} onChange={(v) => setF({ ...f, response: v })} />
    </FormDialog>
  )
}

// ------------------------------------------------------------------------------------------------ editor

type Kind = 'text' | 'expr' | 'class' | 'select' | 'bool'
interface F {
  k: string
  label: string
  kind?: Kind
  options?: string[]
  keep?: boolean // an empty value is written as an empty attribute (the BPL needs it); other empty values drop the attribute
}
const FIELDS: Record<string, F[]> = {
  assign: [
    { k: 'property', label: 'Property', kind: 'expr', keep: true },
    { k: 'value', label: 'Value (expression)', kind: 'expr', keep: true },
    { k: 'action', label: 'Action', kind: 'select', options: ['set', 'append', 'clear', 'insert', 'remove'] },
    { k: 'key', label: 'Key (insert / remove)', kind: 'expr' },
  ],
  call: [
    { k: 'target', label: 'Target (production item)', keep: true },
    { k: 'async', label: 'Asynchronous', kind: 'bool' },
    { k: 'timeout', label: 'Timeout (seconds, synchronous calls)' },
  ],
  if: [{ k: 'condition', label: 'Condition (expression)', kind: 'expr', keep: true }],
  while: [{ k: 'condition', label: 'Condition (expression)', kind: 'expr', keep: true }],
  until: [{ k: 'condition', label: 'Condition (expression)', kind: 'expr', keep: true }],
  case: [{ k: 'condition', label: 'Condition (expression)', kind: 'expr', keep: true }],
  foreach: [
    { k: 'property', label: 'Collection property', kind: 'expr', keep: true },
    { k: 'key', label: 'Key variable', keep: true },
  ],
  sync: [
    { k: 'calls', label: 'Calls to wait for (names, comma separated)', keep: true },
    { k: 'timeout', label: 'Timeout (seconds)' },
    { k: 'type', label: 'Wait for', kind: 'select', options: ['all', 'any'] },
  ],
  delay: [
    { k: 'duration', label: 'Duration (seconds or expression)' },
    { k: 'until', label: 'Until (date/time expression)' },
  ],
  transform: [
    { k: 'class', label: 'Transformation class', kind: 'class', keep: true },
    { k: 'source', label: 'Source (expression)', kind: 'expr', keep: true },
    { k: 'target', label: 'Target (property)', kind: 'expr', keep: true },
  ],
  rule: [
    { k: 'rule', label: 'Business rule class', kind: 'class', keep: true },
    { k: 'rulecontext', label: 'Rule context' },
  ],
  trace: [{ k: 'value', label: 'Text (expression)', kind: 'expr', keep: true }],
  alert: [{ k: 'value', label: 'Alert text (expression)', kind: 'expr', keep: true }],
  branch: [
    { k: 'label', label: 'Jump to label', keep: true },
    { k: 'condition', label: 'Condition (expression)', kind: 'expr' },
  ],
  throw: [{ k: 'fault', label: 'Fault (expression)', kind: 'expr', keep: true }],
  catch: [{ k: 'fault', label: 'Fault to catch', keep: true }],
}
const HIDDEN = new Set(['xpos', 'ypos', 'xend', 'yend', 'name'])
const NO_NAME = new Set(['sequence', 'true', 'false', 'case', 'default', 'catch', 'catchall', 'compensationhandler', 'faulthandlers', 'compensationhandlers'])
const ADD_TYPES: [string, string][] = [
  ['assign', 'Assign'],
  ['call', 'Call (async / sync)'],
  ['if', 'If (true / false)'],
  ['switch', 'Switch / case'],
  ['while', 'While'],
  ['until', 'Until'],
  ['foreach', 'For each'],
  ['sync', 'Sync'],
  ['delay', 'Delay'],
  ['transform', 'Transform'],
  ['rule', 'Rule'],
  ['alert', 'Alert'],
  ['trace', 'Trace'],
  ['empty', 'Empty'],
  ['scope', 'Scope (with fault handlers)'],
  ['flow', 'Flow (parallel)'],
  ['label', 'Label'],
  ['branch', 'Branch (jump)'],
]
const N = (t: string, a: Record<string, string> = {}, c: BNode[] = []): BNode => ({ t, a, c })
const template = (t: string): BNode =>
  (({
    assign: () => N('assign', { property: '', value: '', action: 'set' }),
    call: () => N('call', { name: '', target: '', async: '1' }, [N('request', { type: '' }), N('response', { type: '' })]),
    if: () => N('if', { condition: '' }, [N('true'), N('false')]),
    switch: () => N('switch', {}, [N('case', { condition: '' }), N('default')]),
    scope: () => N('scope', {}, [N('sequence'), N('faulthandlers', {}, [N('catchall')])]),
    flow: () => N('flow', {}, [N('sequence'), N('sequence')]),
    delay: () => N('delay', { duration: '1' }),
    transform: () => N('transform', { class: '', source: '', target: '' }),
    rule: () => N('rule', { rule: '' }),
    trace: () => N('trace', { value: '' }),
    alert: () => N('alert', { value: '' }),
    sync: () => N('sync', { calls: '' }),
    label: () => N('label', { name: '' }),
    branch: () => N('branch', { label: '' }),
  }) as Record<string, (() => BNode) | undefined>)[t]?.() ?? N(t)

const idxPath = (p: number[]): Path => ['doc', ...p.flatMap((i) => ['c', i])]

export function InteropBplEditorPage() {
  const [params] = useSearchParams()
  const cls = params.get('class') ?? ''
  return (
    <>
      <PageHeader breadcrumb="Interoperability / Business Processes / Edit" title={cls || 'Business process'} description="Flow diagram of the process. Select an activity (Tab and Enter work too) to edit it in the side panel, then save: the class is written and compiled." />
      <WithNs>{(ns) => <BplEditor ns={ns} cls={cls} />}</WithNs>
    </>
  )
}

function BplEditor({ ns, cls }: { ns: string; cls: string }) {
  const lock = useLock('HCMP_Config')
  const d = useDoc<Bpl>()
  const [error, setError] = useState<string | null>(null)
  const [errors, setErrors] = useState<string[] | null>(null)
  const [savedAt, setSavedAt] = useState('')
  const [busy, setBusy] = useState(false)
  const [sel, setSel] = useState<number[] | null>(null)
  const [addType, setAddType] = useState('assign')
  const panel = useRef<HTMLDivElement>(null)
  const path = `/interop/${enc(ns)}/bpls/${enc(cls)}`
  const reload = () => {
    setError(null)
    setSel(null)
    apiFetch<Bpl>(path).then(d.load, (e) => setError(errText(e)))
  }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(reload, [path])
  const ops = makeOps<Bpl>(d.mutate)
  const prod = useInteropNs().list?.find((n) => n.name === ns)?.production
  const items = useApi<{ items: { name: string }[] }>(prod ? `/interop/${enc(ns)}/productions/${enc(prod)}` : null)
  const b = d.doc
  if (!cls) return <p className="dim">Choose a process in the <Link to="/interop/bpls">list</Link>.</p>
  if (error) return <><ErrorBox text={error} /><Link to="/interop/bpls">Back to the list</Link></>
  if (!b) return <Loading />
  const ro = !b.editable || !!lock.disabled
  const root = b.doc
  const node = (p: number[]): BNode => at(b, idxPath(p))
  const selNode = sel && sel.every((i) => i >= 0) ? node(sel) : null
  const pick = (p: number[], open: boolean) => {
    if (p.some((i) => i < 0)) return
    setSel(p)
    if (open) setTimeout(() => panel.current?.focus(), 0)
  }
  const seqIdx = root.c.findIndex((k) => k.t === 'sequence')
  const save = async () => {
    setBusy(true)
    setErrors(null)
    try {
      const r = await apiFetch<{ saved: boolean; errors: string[] }>(path, { method: 'PUT', body: JSON.stringify({ doc: b.doc }) })
      if (r.saved) {
        setSavedAt(new Date().toLocaleTimeString())
        d.load(await apiFetch<Bpl>(path))
      } else setErrors(r.errors)
    } catch (e) {
      notify(errText(e), 'Save failed', 'error')
    } finally {
      setBusy(false)
    }
  }
  // ---- structure edits
  const target = (): { container: number[]; index: number } | string => {
    if (!selNode || !sel) return { container: [seqIdx], index: root.c[seqIdx].c.length }
    if (STACK.has(selNode.t) || (FRAME.has(selNode.t) && selNode.t !== 'scope')) return { container: sel, index: selNode.c.length }
    if (selNode.t === 'scope') {
      const si = selNode.c.findIndex((k) => k.t === 'sequence')
      return si < 0 ? 'This scope has no sequence.' : { container: [...sel, si], index: selNode.c[si].c.length }
    }
    if (COLS.has(selNode.t)) return 'Select a branch (true, false, a case ...) or an activity to add after.'
    return { container: sel.slice(0, -1), index: sel[sel.length - 1] + 1 }
  }
  const add = () => {
    const t = target()
    if (typeof t === 'string') return notify(t, 'Cannot add here', 'error')
    d.mutate((x) => void (at(x, idxPath(t.container)).c as BNode[]).splice(t.index, 0, template(addType)))
    setSel([...t.container, t.index])
  }
  const parentList = (p: number[]) => (p.length > 1 ? idxPath(p.slice(0, -1)).concat('c') : null)
  const siblingsOf = (p: number[]) => {
    const l = (parentList(p) ? at(b, parentList(p) as Path) : []) as BNode[]
    return l
  }
  const remove = () => {
    if (!sel || !selNode) return
    const pl = parentList(sel)
    if (!pl) return
    ops.del(pl, sel[sel.length - 1])
    setSel(sel.slice(0, -1))
  }
  const move = (dir: number) => {
    if (!sel) return
    const pl = parentList(sel)
    if (!pl) return
    const l = siblingsOf(sel)
    let j = sel[sel.length - 1] + dir
    while (j >= 0 && j < l.length && ['annotation', 'request', 'response', 'parameters'].includes(l[j].t)) j += dir
    if (j < 0 || j >= l.length) return
    const i = sel[sel.length - 1]
    d.mutate((x) => {
      const a = at(x, pl) as BNode[]
      ;[a[i], a[j]] = [a[j], a[i]]
    })
    setSel([...sel.slice(0, -1), j])
  }
  const canMove = (dir: number) => {
    if (!sel || !selNode || !parentList(sel) || selNode.t === 'sequence' && sel.length === 1) return false
    const l = siblingsOf(sel)
    let j = sel[sel.length - 1] + dir
    while (j >= 0 && j < l.length && ['annotation', 'request', 'response', 'parameters'].includes(l[j].t)) j += dir
    return j >= 0 && j < l.length
  }
  const removable = !!sel && !!selNode && sel.length > 1 && !(selNode.t === 'sequence' && sel.length === 1)
  const selKey = sel ? sel.join('.') : ''
  const ctxIdx = root.c.findIndex((k) => k.t === 'context')
  const ctxProps = ctxIdx >= 0 ? root.c[ctxIdx].c : []
  const setCtx = (fn: (list: BNode[]) => void) =>
    d.mutate((x) => {
      let i = x.doc.c.findIndex((k) => k.t === 'context')
      if (i < 0) {
        x.doc.c.unshift(N('context'))
        i = 0
      }
      fn(x.doc.c[i].c)
    })
  return (
    <div style={col}>
      <div style={row}>
        <Link to="/interop/bpls">← Business Processes</Link>
        <span style={{ flex: 1 }} />
        {d.dirty && <StatusPill tone="warning">Unsaved changes</StatusPill>}
        {!d.dirty && savedAt && <StatusPill tone="success">Saved and compiled {savedAt}</StatusPill>}
        <button className="btn" onClick={reload} disabled={!d.dirty}>
          Discard changes
        </button>
        <button className="btn btn-primary" onClick={save} disabled={busy || ro || !d.dirty} title={lock.title}>
          {busy ? 'Saving and compiling…' : 'Save and compile'}
        </button>
      </div>
      {!b.editable && <div className="callout" role="status">This class belongs to the product or is deployed: it is shown read-only.</div>}
      <CompileErrors errors={errors} />
      <Section title="Process">
        <div style={row}>
          <ClassInput ns={ns} label="Request class" value={root.a.request ?? ''} disabled={ro} onChange={(v) => ops.set(['doc', 'a'], 'request', v)} />
          <ClassInput ns={ns} label="Response class" value={root.a.response ?? ''} disabled={ro} onChange={(v) => (v ? ops.set(['doc', 'a'], 'response', v) : d.mutate((x) => void delete x.doc.a.response))} />
          <Field label="Language" id="bp-lang">
            <select id="bp-lang" className="input" value={root.a.language ?? 'objectscript'} disabled={ro} onChange={(e) => ops.set(['doc', 'a'], 'language', e.target.value)}>
              <option value="objectscript">ObjectScript</option>
              <option value="basic">Basic</option>
              <option value="python">Python</option>
            </select>
          </Field>
        </div>
      </Section>
      <Section
        title="Context properties"
        actions={
          <button className="btn" disabled={ro} onClick={() => setCtx((l) => void l.push(N('property', { name: '', type: '%String', instantiate: '0' })))}>
            Add property
          </button>
        }
      >
        {ctxProps.filter((p) => p.t === 'property').length === 0 ? (
          <p className="dim" style={{ margin: 0 }}>No context properties. Activities reach them as context.Name.</p>
        ) : (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
            {ctxProps.map((p, i) =>
              p.t !== 'property' ? null : (
                <div key={i} style={{ ...row, borderBottom: '1px solid var(--border)', paddingBottom: 8 }}>
                  <Field label="Name" id={`cp-n${i}`}>
                    <input id={`cp-n${i}`} className="input mono" value={p.a.name ?? ''} disabled={ro} onChange={(e) => setCtx((l) => void (l[i].a.name = e.target.value))} style={{ width: 150 }} />
                  </Field>
                  <ClassInput ns={ns} label="Type" value={p.a.type ?? ''} disabled={ro} onChange={(v) => setCtx((l) => void (l[i].a.type = v))} />
                  <Field label="Collection" id={`cp-c${i}`}>
                    <select id={`cp-c${i}`} className="input" value={p.a.collection ?? ''} disabled={ro} onChange={(e) => setCtx((l) => (e.target.value ? void (l[i].a.collection = e.target.value) : void delete l[i].a.collection))}>
                      <option value="">none</option>
                      <option value="list">list</option>
                      <option value="array">array</option>
                    </select>
                  </Field>
                  <Field label="Initial expression" id={`cp-i${i}`} grow>
                    <input id={`cp-i${i}`} className="input mono" value={p.a.initialexpression ?? ''} disabled={ro} onChange={(e) => setCtx((l) => (e.target.value ? void (l[i].a.initialexpression = e.target.value) : void delete l[i].a.initialexpression))} />
                  </Field>
                  <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14, paddingBottom: 10 }}>
                    <input type="checkbox" checked={p.a.instantiate === '1'} disabled={ro} onChange={(e) => setCtx((l) => void (l[i].a.instantiate = e.target.checked ? '1' : '0'))} />
                    Instantiate
                  </label>
                  <button className="btn" aria-label={`Remove property ${p.a.name}`} disabled={ro} onClick={() => setCtx((l) => void l.splice(i, 1))}>
                    Remove
                  </button>
                </div>
              ),
            )}
          </div>
        )}
      </Section>
      <Section
        title="Flow"
        actions={
          <div style={{ ...row, alignItems: 'center' }}>
            <select className="input" aria-label="Activity type to add" value={addType} onChange={(e) => setAddType(e.target.value)} disabled={ro}>
              {ADD_TYPES.map(([v, l]) => (
                <option key={v} value={v}>
                  {l}
                </option>
              ))}
            </select>
            <button className="btn btn-primary" onClick={add} disabled={ro || seqIdx < 0} title="Added inside the selected branch, or after the selected activity">
              Add activity
            </button>
          </div>
        }
      >
        <div style={{ display: 'flex', gap: 14, flexWrap: 'wrap', alignItems: 'flex-start' }}>
          <div style={{ flex: '2 1 420px', minWidth: 0 }}>
            <div tabIndex={0} role="region" aria-label="Flow diagram (scrolls)" style={{ overflow: 'auto', maxHeight: '72vh', border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)', background: 'var(--bg)' }}>
              <BplDiagram root={root} sel={selKey} onPick={pick} />
            </div>
            <details style={{ marginTop: 10 }}>
              <summary style={{ cursor: 'pointer', fontSize: 14 }}>Outline (text alternative of the diagram)</summary>
              <BplOutline root={root} sel={selKey} onPick={pick} />
            </details>
          </div>
          <div ref={panel} tabIndex={-1} aria-label="Activity properties" style={{ flex: '1 1 300px', minWidth: 0, border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)', padding: 12, display: 'flex', flexDirection: 'column', gap: 10, outline: 'none' }}>
            {!selNode ? (
              <p className="dim" style={{ margin: 0 }}>Select an activity in the diagram. Nothing selected: new activities are added at the end of the main sequence.</p>
            ) : (
              <>
                <h3 style={{ margin: 0, fontSize: 15, fontFamily: 'var(--serif)' }}>
                  {selNode.t}
                  {selNode.a.name ? `: ${selNode.a.name}` : ''}
                </h3>
                <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
                  <button className="btn" onClick={() => move(-1)} disabled={ro || !canMove(-1)}>
                    Move up
                  </button>
                  <button className="btn" onClick={() => move(1)} disabled={ro || !canMove(1)}>
                    Move down
                  </button>
                  <button className="btn" onClick={remove} disabled={ro || !removable}>
                    Remove
                  </button>
                </div>
                <Props key={selKey} ns={ns} node={selNode} path={sel as number[]} ro={ro} ops={ops} mutate={d.mutate} items={items.data?.items.map((i) => i.name) ?? []} />
              </>
            )}
          </div>
        </div>
      </Section>
    </div>
  )
}

/// Properties of the selected activity: the known fields of its type, a name and a comment, other attributes as plain text,
/// and for a call the request and response assignments.
function Props({ ns, node, path, ro, ops, mutate, items }: { ns: string; node: BNode; path: number[]; ro: boolean; ops: Ops; mutate: (fn: (d: Bpl) => void) => void; items: string[] }) {
  const base = idxPath(path)
  const known = FIELDS[node.t] ?? []
  const setAttr = (k: string, v: string, keep?: boolean) =>
    mutate((x) => {
      const n = at(x, base) as BNode
      if (v === '' && !keep) delete n.a[k]
      else n.a[k] = v
    })
  const ann = node.c.findIndex((k) => k.t === 'annotation')
  const setAnn = (text: string) =>
    mutate((x) => {
      const n = at(x, base) as BNode
      const i = n.c.findIndex((k) => k.t === 'annotation')
      if (text === '' && i >= 0) n.c.splice(i, 1)
      else if (i >= 0) n.c[i].x = text
      else n.c.unshift({ t: 'annotation', a: {}, c: [], x: text })
    })
  const other = Object.keys(node.a).filter((k) => !HIDDEN.has(k) && !known.some((f) => f.k === k))
  const field = (f: F) => {
    const v = node.a[f.k] ?? ''
    const id = `bp-${f.k}`
    if (f.kind === 'bool') {
      return (
        <label key={f.k} style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="checkbox" checked={v !== '0'} disabled={ro} onChange={(e) => setAttr(f.k, e.target.checked ? '1' : '0')} />
          {f.label}
        </label>
      )
    }
    if (f.kind === 'select') {
      return (
        <Field key={f.k} label={f.label} id={id}>
          <select id={id} className="input" value={v || f.options?.[0]} disabled={ro} onChange={(e) => setAttr(f.k, e.target.value)}>
            {f.options?.map((o) => (
              <option key={o} value={o}>
                {o}
              </option>
            ))}
          </select>
        </Field>
      )
    }
    if (f.kind === 'class') return <ClassInput key={f.k} ns={ns} label={f.label} value={v} disabled={ro} onChange={(x) => setAttr(f.k, x, f.keep)} />
    return (
      <Field key={f.k} label={f.label} id={id}>
        <input id={id} className="input mono" list={f.k === 'target' && node.t === 'call' ? 'bp-items' : undefined} value={v} disabled={ro} onChange={(e) => setAttr(f.k, e.target.value, f.keep)} spellCheck={false} autoComplete="off" />
      </Field>
    )
  }
  const sub = (kind: 'request' | 'response') => {
    const i = node.c.findIndex((k) => k.t === kind)
    const s = i >= 0 ? node.c[i] : null
    const sp = [...base, 'c', i]
    const ensure = (x: Bpl) => {
      const n = at(x, base) as BNode
      if (!n.c.some((k) => k.t === kind)) n.c.push(N(kind, { type: '' }))
      return n.c.find((k) => k.t === kind) as BNode
    }
    return (
      <fieldset key={kind} style={{ border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)', padding: 8, display: 'flex', flexDirection: 'column', gap: 8, margin: 0 }}>
        <legend style={{ fontSize: 13, padding: '0 4px' }}>{kind === 'request' ? 'Request sent (callrequest)' : 'Response received (callresponse)'}</legend>
        <ClassInput ns={ns} label="Message class" value={s?.a.type ?? ''} disabled={ro} onChange={(v) => mutate((x) => void (ensure(x).a.type = v))} />
        {(s?.c ?? []).map((a, j) =>
          a.t !== 'assign' ? null : (
            <div key={j} style={{ display: 'flex', flexDirection: 'column', gap: 6, borderTop: '1px solid var(--border)', paddingTop: 6 }}>
              <Field label="Property" id={`${kind}-p${j}`}>
                <input id={`${kind}-p${j}`} className="input mono" value={a.a.property ?? ''} disabled={ro} onChange={(e) => mutate((x) => void (ensure(x).c[j].a.property = e.target.value))} spellCheck={false} />
              </Field>
              <Field label="Value (expression)" id={`${kind}-v${j}`}>
                <input id={`${kind}-v${j}`} className="input mono" value={a.a.value ?? ''} disabled={ro} onChange={(e) => mutate((x) => void (ensure(x).c[j].a.value = e.target.value))} spellCheck={false} />
              </Field>
              <button className="btn" disabled={ro} aria-label={`Remove ${kind} assignment ${j + 1}`} onClick={() => ops.del(sp.concat('c'), j)}>
                Remove assignment
              </button>
            </div>
          ),
        )}
        <button className="btn" disabled={ro} onClick={() => mutate((x) => void ensure(x).c.push(N('assign', { property: '', value: '', action: 'set' })))}>
          Add assignment
        </button>
      </fieldset>
    )
  }
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
      {!NO_NAME.has(node.t) && (
        <Field label="Name (shown in the diagram)" id="bp-name">
          <input id="bp-name" className="input" value={node.a.name ?? ''} disabled={ro} onChange={(e) => setAttr('name', e.target.value)} />
        </Field>
      )}
      {node.t === 'code' ? (
        <>
          <p className="dim" style={{ margin: 0, fontSize: 13 }}>Code activities are shown read-only and saved unchanged.</p>
          <textarea className="input mono" readOnly aria-label="Code" rows={8} value={node.x ?? ''} style={{ fontSize: 12.5, height: 'auto', minHeight: 120, padding: 8 }} />
        </>
      ) : (
        known.map(field)
      )}
      {node.t === 'call' && (
        <>
          <datalist id="bp-items">
            {items.map((i) => (
              <option key={i} value={i} />
            ))}
          </datalist>
          {sub('request')}
          {sub('response')}
        </>
      )}
      {node.t === 'switch' && (
        <button className="btn" disabled={ro} onClick={() => mutate((x) => void (at(x, base) as BNode).c.splice(Math.max(0, (at(x, base) as BNode).c.findIndex((k) => k.t === 'default')), 0, N('case', { condition: '' })))}>
          Add case
        </button>
      )}
      {node.t === 'if' && !node.c.some((k) => k.t === 'false') && (
        <button className="btn" disabled={ro} onClick={() => mutate((x) => void (at(x, base) as BNode).c.push(N('false')))}>
          Add false branch
        </button>
      )}
      {node.t === 'if' && !node.c.some((k) => k.t === 'true') && (
        <button className="btn" disabled={ro} onClick={() => mutate((x) => void (at(x, base) as BNode).c.unshift(N('true')))}>
          Add true branch
        </button>
      )}
      {other.map((k) => (
        <Field key={k} label={`Attribute ${k}`} id={`bp-o-${k}`}>
          <input id={`bp-o-${k}`} className="input mono" value={node.a[k]} disabled={ro} onChange={(e) => setAttr(k, e.target.value)} spellCheck={false} />
        </Field>
      ))}
      {!STACK.has(node.t) && !COLS.has(node.t) && node.t !== 'code' && (
        <Field label="Comment (annotation)" id="bp-ann">
          <textarea id="bp-ann" className="input" rows={2} value={ann >= 0 ? node.c[ann].x ?? '' : ''} disabled={ro} onChange={(e) => setAnn(e.target.value)} style={{ height: 'auto', padding: 8 }} />
        </Field>
      )}
      {summary(node) && <p className="dim mono" style={{ margin: 0, fontSize: 12 }}>{summary(node)}</p>}
      {acts(node).length > 0 && (STACK.has(node.t) || COLS.has(node.t) || FRAME.has(node.t)) && <p className="dim" style={{ margin: 0, fontSize: 12.5 }}>{acts(node).length} item(s) inside. Add activities here with "Add activity".</p>}
    </div>
  )
}
