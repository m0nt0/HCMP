import { useEffect, useId, useMemo, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { notify } from '../components/Notice'
import { PageHeader, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { FormDialog } from './InteropAdmin'
import { ErrorBox, Field, Loading, Tabs } from './pageBits'
import { useApi, WithNs } from './interopBits'
import { type Ops, type Path, type TestIn, ClassInput, CompileErrors, DefListPage, PropPicker, RowTools, Section, TestInput, emptyTest, enc, errText, makeOps, pre, testBody, useDoc } from './interopDefs'

/// Interoperability -> Data Transformations (M18 phase 3): list, new transformation, editor (actions as a tree, graphical
/// source -> target mapping drawn with SVG), save + compile with inline errors, and a test on a message (nothing is stored).
/// Code and SQL actions are shown read-only and kept as they are. Virtual document (HL7) property trees are not offered.

type Json = Record<string, any> // biome-ignore lint: the DTL tree is plain JSON, edited by path
interface Dtl {
  name: string
  sourceClass: string
  targetClass: string
  sourceDocType: string
  targetDocType: string
  create: string
  language: string
  ignoreMissingSource: string | number
  reportErrors: string | number
  generateEmptySegments: string | number
  treatEmptyAsNull: boolean
  annotation: string
  actions: Json[]
  editable: boolean
}

const col = { display: 'flex', flexDirection: 'column', gap: 14 } as const
const row = { display: 'flex', gap: 10, flexWrap: 'wrap', alignItems: 'flex-end' } as const
const box = { border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)', padding: 8, display: 'flex', flexDirection: 'column', gap: 8 } as const

export function InteropDTLsPage() {
  return (
    <DefListPage
      kind="dtls"
      title="Data Transformations"
      description="Data transformations (DTL) of the namespace. Open one to edit its actions or see the source to target mapping, save (the class is compiled) and test it on a message."
      create={(ns, close, created) => <NewDtlDialog ns={ns} onClose={close} onCreated={created} />}
    />
  )
}

function NewDtlDialog({ ns, onClose, onCreated }: { ns: string; onClose: () => void; onCreated: (name: string) => void }) {
  const [f, setF] = useState({ name: '', sourceClass: '', targetClass: '' })
  return (
    <FormDialog
      title="New data transformation"
      onClose={onClose}
      valid={/^[A-Za-z][A-Za-z0-9]*(\.[A-Za-z][A-Za-z0-9]*)+$/.test(f.name) && !!f.sourceClass && !!f.targetClass}
      label="Create transformation"
      save={async () => {
        const r = await apiFetch<{ saved: boolean; errors: string[] }>(`/interop/${enc(ns)}/dtls`, { method: 'POST', body: JSON.stringify(f) })
        if (!r.saved) throw new Error(r.errors.join('\n'))
        onCreated(f.name)
      }}
    >
      <Field label="Class name (package.Name)" id="nd-name">
        <input id="nd-name" className="input mono" value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} autoComplete="off" spellCheck={false} />
      </Field>
      <ClassInput ns={ns} label="Source class" value={f.sourceClass} onChange={(v) => setF({ ...f, sourceClass: v })} />
      <ClassInput ns={ns} label="Target class" value={f.targetClass} onChange={(v) => setF({ ...f, targetClass: v })} />
    </FormDialog>
  )
}

// ------------------------------------------------------------------ editor

interface Ctx {
  ops: Ops
  ro: boolean
  pick: (side: 'source' | 'target', apply: (text: string) => void) => void
}

export function InteropDtlEditorPage() {
  const [params] = useSearchParams()
  const cls = params.get('class') ?? ''
  return (
    <>
      <PageHeader breadcrumb="Interoperability / Data Transformations / Edit" title={cls || 'Data transformation'} description="Edit the actions or look at the mapping, save (writes and compiles the class) and test." />
      <WithNs>{(ns) => <DtlEditor ns={ns} cls={cls} />}</WithNs>
    </>
  )
}

function DtlEditor({ ns, cls }: { ns: string; cls: string }) {
  const lock = useLock('HCMP_Config')
  const d = useDoc<Dtl>()
  const [error, setError] = useState<string | null>(null)
  const [errors, setErrors] = useState<string[] | null>(null)
  const [savedAt, setSavedAt] = useState('')
  const [busy, setBusy] = useState(false)
  const [tab, setTab] = useState<'actions' | 'mapping'>('actions')
  const [picker, setPicker] = useState<{ cls: string; prefix: string; apply: (t: string) => void } | null>(null)
  const path = `/interop/${enc(ns)}/dtls/${enc(cls)}`
  const reload = () => {
    setError(null)
    apiFetch<Dtl>(path).then(d.load, (e) => setError(errText(e)))
  }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(reload, [path])
  const ops = makeOps<Dtl>(d.mutate)
  const t = d.doc
  if (!cls) return <p className="dim">Choose a transformation in the <Link to="/interop/dtls">list</Link>.</p>
  if (error) return <><ErrorBox text={error} /><Link to="/interop/dtls">Back to the list</Link></>
  if (!t) return <Loading />
  const ro = !t.editable || !!lock.disabled
  const ctx: Ctx = { ops, ro, pick: (side, apply) => setPicker({ cls: side === 'source' ? t.sourceClass : t.targetClass, prefix: side + '.', apply }) }
  const save = async () => {
    setBusy(true)
    setErrors(null)
    try {
      const r = await apiFetch<{ saved: boolean; errors: string[] }>(path, { method: 'PUT', body: JSON.stringify(t) })
      if (r.saved) {
        setSavedAt(new Date().toLocaleTimeString())
        d.load(await apiFetch<Dtl>(path))
      } else setErrors(r.errors)
    } catch (e) {
      notify(errText(e), 'Save failed', 'error')
    } finally {
      setBusy(false)
    }
  }
  const flag = (k: 'ignoreMissingSource' | 'reportErrors', text: string) => (
    <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14, paddingBottom: 10 }}>
      <input type="checkbox" checked={String(t[k]) === '1'} disabled={ro} onChange={(e) => ops.set([], k, e.target.checked ? 1 : 0)} />
      {text}
    </label>
  )
  const virtual = !!t.sourceDocType || !!t.targetDocType
  return (
    <div style={col}>
      <div style={row}>
        <Link to="/interop/dtls">← Data Transformations</Link>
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
      {!t.editable && <div className="callout" role="status">This class belongs to the product or is deployed: it is shown read-only.</div>}
      <CompileErrors errors={errors} />
      <Section title="Transformation">
        <div style={row}>
          <ClassInput ns={ns} label="Source class" value={t.sourceClass} disabled={ro} onChange={(v) => ops.set([], 'sourceClass', v)} />
          <ClassInput ns={ns} label="Target class" value={t.targetClass} disabled={ro} onChange={(v) => ops.set([], 'targetClass', v)} />
        </div>
        <div style={row}>
          <Field label="Create target" id="dt-create">
            <select id="dt-create" className="input" value={t.create} disabled={ro} onChange={(e) => ops.set([], 'create', e.target.value)}>
              <option value="new">new</option>
              <option value="copy">copy of the source</option>
              <option value="existing">existing</option>
            </select>
          </Field>
          <Field label="Language" id="dt-lang">
            <select id="dt-lang" className="input" value={t.language} disabled={ro} onChange={(e) => ops.set([], 'language', e.target.value)}>
              <option value="objectscript">ObjectScript</option>
              <option value="basic">Basic</option>
              <option value="python">Python</option>
            </select>
          </Field>
          {flag('ignoreMissingSource', 'Ignore missing source properties')}
          {flag('reportErrors', 'Report errors')}
        </div>
        {virtual && <div className="callout" role="status">This transformation uses a virtual document type ({t.sourceDocType || t.targetDocType}). Its actions are editable as text, the property trees and the mapping view are not available for virtual documents.</div>}
      </Section>
      <Tabs value={tab} onChange={setTab} items={[['actions', 'Actions'], ['mapping', 'Mapping']]} />
      {tab === 'actions' ? (
        <Section title="Actions">
          <Actions path={['actions']} list={t.actions} ctx={ctx} />
        </Section>
      ) : (
        <Section title="Mapping: source to target">
          {virtual ? <p className="dim">Not available for virtual documents.</p> : <Mapping ns={ns} t={t} />}
        </Section>
      )}
      <TestPanel ns={ns} t={t} />
      {picker && (
        <PropPicker
          ns={ns}
          cls={picker.cls}
          prefix={picker.prefix}
          onClose={() => setPicker(null)}
          onPick={(x) => {
            picker.apply(x)
            setPicker(null)
          }}
        />
      )}
    </div>
  )
}

const label: Record<string, string> = { assign: 'Assign', if: 'If', foreach: 'For each', subtransform: 'Sub-transform', trace: 'Trace', comment: 'Comment', group: 'Group', switch: 'Switch', case: 'Case', default: 'Default', code: 'Code', sql: 'SQL', break: 'Break' }
const addable = ['assign', 'if', 'foreach', 'subtransform', 'trace', 'comment', 'group']

function Actions({ path, list, ctx }: { path: Path; list: Json[]; ctx: Ctx }) {
  const [add, setAdd] = useState('')
  const fresh = (t: string): Json => {
    const base: Json = { type: t, annotation: '', languageOverride: '', disabled: false }
    if (t === 'assign') return { ...base, property: '', value: '', action: 'set' }
    if (t === 'if') return { ...base, condition: '', true: [], false: [] }
    if (t === 'foreach') return { ...base, property: '', unload: false, actions: [] }
    if (t === 'subtransform') return { ...base, class: '', targetObj: '', sourceObj: '', aux: '' }
    if (t === 'trace') return { ...base, value: '' }
    if (t === 'group') return { ...base, actions: [] }
    return base
  }
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 6, paddingLeft: path.length > 1 ? 10 : 0, borderLeft: path.length > 1 ? '2px solid var(--border)' : undefined }}>
      {list.length === 0 && <span className="dim" style={{ fontSize: 13 }}>No actions.</span>}
      {list.map((a, i) => (
        <Node key={i} path={[...path, i]} a={a} i={i} n={list.length} listPath={path} ctx={ctx} />
      ))}
      {!ctx.ro && (
        <div style={row}>
          <select className="input" aria-label="Action type" value={add} onChange={(e) => setAdd(e.target.value)}>
            <option value="">Add action…</option>
            {addable.map((t) => (
              <option key={t} value={t}>
                {label[t]}
              </option>
            ))}
          </select>
          <button
            className="btn"
            disabled={!add}
            onClick={() => {
              ctx.ops.add(path, fresh(add))
              setAdd('')
            }}
          >
            Add
          </button>
        </div>
      )}
    </div>
  )
}

function Node({ path, a, i, n, listPath, ctx }: { path: Path; a: Json; i: number; n: number; listPath: Path; ctx: Ctx }) {
  const id = useId()
  const f = (key: string, text: string, mono = true) => (
    <Field label={text} id={`${id}-${key}`} grow>
      <input id={`${id}-${key}`} className={mono ? 'input mono' : 'input'} value={a[key] ?? ''} disabled={ctx.ro} spellCheck={false} onChange={(e) => ctx.ops.set(path, key, e.target.value)} />
    </Field>
  )
  const picked = (key: string, text: string, side: 'source' | 'target') => (
    <>
      {f(key, text)}
      <button className="btn" disabled={ctx.ro} onClick={() => ctx.pick(side, (x) => ctx.ops.set(path, key, side === 'source' && a[key] ? a[key] + ' ' + x : x))}>
        {side === 'source' ? 'Source…' : 'Target…'}
      </button>
    </>
  )
  const readOnly = a.type === 'code' || a.type === 'sql'
  return (
    <div style={{ ...box, opacity: a.disabled ? 0.6 : 1 }}>
      <div style={row}>
        <span style={{ fontWeight: 600, minWidth: 74, paddingBottom: 10 }}>{label[a.type] ?? a.type}</span>
        {a.type === 'assign' && (
          <>
            {picked('property', 'Property (target)', 'target')}
            {picked('value', 'Value (expression)', 'source')}
            <Field label="Action" id={`${id}-act`}>
              <select id={`${id}-act`} className="input" value={a.action} disabled={ctx.ro} onChange={(e) => ctx.ops.set(path, 'action', e.target.value)}>
                {['set', 'append', 'clear', 'insert', 'remove'].map((x) => (
                  <option key={x}>{x}</option>
                ))}
              </select>
            </Field>
            {(a.action === 'insert' || a.action === 'remove') && f('key', 'Key')}
          </>
        )}
        {a.type === 'if' && f('condition', 'Condition')}
        {a.type === 'foreach' && (
          <>
            {picked('property', 'Repeating property', 'source')}
            {f('key', 'Key variable')}
          </>
        )}
        {a.type === 'subtransform' && (
          <>
            {f('class', 'Transformation class')}
            {f('targetObj', 'Target object')}
            {f('sourceObj', 'Source object')}
            {f('aux', 'Aux (optional)')}
          </>
        )}
        {(a.type === 'trace' || a.type === 'break') && f('value', 'Value')}
        {a.type === 'case' && f('condition', 'Condition')}
        {a.type === 'comment' && f('annotation', 'Comment', false)}
        <span style={{ flex: 1 }} />
        {!ctx.ro && a.type !== 'case' && a.type !== 'default' && (
          <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14, paddingBottom: 10 }}>
            <input type="checkbox" checked={!!a.disabled} onChange={(e) => ctx.ops.set(path, 'disabled', e.target.checked)} />
            Disabled
          </label>
        )}
        {!ctx.ro && <RowTools i={i} n={n} label={`action ${i + 1}`} ops={ctx.ops} path={listPath} />}
      </div>
      {readOnly && (
        <>
          <textarea className="input mono" readOnly rows={Math.min(10, String(a[a.type]).split('\n').length + 1)} value={a[a.type]} aria-label={`${label[a.type]} action (read-only)`} style={{ fontSize: 12.5, height: 'auto', padding: 8 }} />
          <span className="dim" style={{ fontSize: 13 }}>{label[a.type]} actions are kept as they are and cannot be edited here. Edit the class in an IDE.</span>
        </>
      )}
      {a.type === 'if' && (
        <>
          <strong style={{ fontSize: 13 }}>True</strong>
          <Actions path={[...path, 'true']} list={a.true} ctx={ctx} />
          <strong style={{ fontSize: 13 }}>False</strong>
          <Actions path={[...path, 'false']} list={a.false} ctx={ctx} />
        </>
      )}
      {(a.type === 'foreach' || a.type === 'group' || a.type === 'case' || a.type === 'default') && <Actions path={[...path, 'actions']} list={a.actions} ctx={ctx} />}
      {a.type === 'switch' &&
        a.cases.map((c: Json, ci: number) => <Node key={ci} path={[...path, 'cases', ci]} a={c} i={ci} n={a.cases.length} listPath={[...path, 'cases']} ctx={ctx} />)}
    </div>
  )
}

// ------------------------------------------------------------------ mapping view (SVG)

interface Prop {
  path: string
  type: string
  collection: string
  object: number
  depth: number
}
interface Link2 {
  from: string
  to: string
  expr: boolean
  action: string
}

const ROW = 28
const GAP = 160

/// Every assign below the actions, with the source properties its value mentions and the target property it writes.
function links(actions: Json[], src: Set<string>, tgt: Set<string>, out: Link2[] = []): Link2[] {
  const known = (set: Set<string>, p: string) => {
    let c = p.replace(/\([^)]*\)/g, '')
    while (c && !set.has(c)) c = c.includes('.') ? c.slice(0, c.lastIndexOf('.')) : ''
    return c
  }
  for (const a of actions) {
    if (a.type === 'assign' && String(a.property).startsWith('target.')) {
      const to = known(tgt, String(a.property).slice(7))
      const refs = [...String(a.value).matchAll(/source\.([A-Za-z][A-Za-z0-9]*(?:(?:\([^)]*\))?\.[A-Za-z][A-Za-z0-9]*)*)/g)].map((m) => known(src, m[1])).filter(Boolean)
      const direct = /^\s*source\.[\w.()]+\s*$/.test(String(a.value))
      if (to) for (const from of new Set(refs.length ? refs : [''])) out.push({ from, to, expr: !direct, action: a.action })
    }
    for (const k of ['actions', 'true', 'false', 'cases']) if (Array.isArray(a[k])) links(a[k], src, tgt, out)
  }
  return out
}

function Mapping({ ns, t }: { ns: string; t: Dtl }) {
  const s = useApi<Prop[]>(t.sourceClass ? `/interop/${enc(ns)}/props?class=${enc(t.sourceClass)}&depth=4` : null)
  const g = useApi<Prop[]>(t.targetClass ? `/interop/${enc(ns)}/props?class=${enc(t.targetClass)}&depth=4` : null)
  const ls = useMemo(() => (s.data && g.data ? links(t.actions, new Set(s.data.map((p) => p.path)), new Set(g.data.map((p) => p.path))) : []), [s.data, g.data, t.actions])
  if (s.error || g.error) return <ErrorBox text={s.error || g.error} />
  if (!s.data || !g.data) return <Loading />
  const sy = new Map(s.data.map((p, i) => [p.path, i * ROW + ROW / 2]))
  const ty = new Map(g.data.map((p, i) => [p.path, i * ROW + ROW / 2]))
  const height = Math.max(s.data.length, g.data.length, 1) * ROW
  const fromSet = new Set(ls.map((l) => l.from))
  const toSet = new Set(ls.map((l) => l.to))
  const column = (props: Prop[], used: Set<string>, right: boolean) => (
    <ul style={{ listStyle: 'none', margin: 0, padding: 0, minWidth: 260, flex: '1 1 260px' }} aria-label={right ? 'Target properties' : 'Source properties'}>
      {props.map((p) => (
        <li key={p.path} title={p.path} style={{ height: ROW, display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6, paddingLeft: 6 + p.depth * 14, paddingRight: 6, fontSize: 13, background: used.has(p.path) ? 'var(--accent-soft)' : undefined, borderBottom: '1px solid var(--border)', boxSizing: 'border-box' }}>
          <span className="mono" style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
            {p.path.split('.').pop()}
            {p.collection ? '()' : ''}
          </span>
          <span className="dim mono" style={{ fontSize: 11.5 }}>{p.type.replace('%Library.', '')}</span>
        </li>
      ))}
    </ul>
  )
  return (
    <div style={col}>
      <p className="dim" style={{ margin: 0, fontSize: 13 }}>
        Solid line: the value is the source property itself. Dashed line: an expression that uses it. Highlighted rows take part in an assign action (also inside if, for each and switch). Change the mapping in the Actions tab.
      </p>
      <div style={{ overflow: 'auto', border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)' }}>
        <div style={{ display: 'flex', minWidth: 260 * 2 + GAP, maxHeight: '60vh', overflowY: 'auto' }}>
          {column(s.data, fromSet, false)}
          <svg width={GAP} height={height} role="img" aria-label={`${ls.length} mappings from ${t.sourceClass} to ${t.targetClass}`} style={{ flex: 'none' }}>
            {ls.map((l, i) => {
              const y1 = sy.get(l.from)
              const y2 = ty.get(l.to)
              if (y2 === undefined) return null
              if (y1 === undefined) {
                // constant or expression without a source property: a short stub into the target row
                return <line key={i} x1={GAP - 30} y1={y2} x2={GAP} y2={y2} stroke="var(--text-dim)" strokeWidth={1.5} strokeDasharray="2 3"><title>{`value assigned to target.${l.to}`}</title></line>
              }
              return (
                <path key={i} d={`M0 ${y1} C ${GAP / 2} ${y1}, ${GAP / 2} ${y2}, ${GAP} ${y2}`} fill="none" stroke="var(--accent)" strokeWidth={1.8} strokeDasharray={l.expr ? '5 4' : undefined}>
                  <title>{`source.${l.from} -> target.${l.to} (${l.action})`}</title>
                </path>
              )
            })}
          </svg>
          {column(g.data, toSet, true)}
        </div>
      </div>
      <table style={{ borderCollapse: 'collapse', fontSize: 14 }} aria-label="Mappings as a list">
        <thead>
          <tr>
            {['Source', 'Target', 'Kind'].map((h) => (
              <th key={h} style={{ textAlign: 'left', padding: '4px 16px 4px 0', color: 'var(--text-dim)', fontWeight: 500 }}>{h}</th>
            ))}
          </tr>
        </thead>
        <tbody>
          {ls.map((l, i) => (
            <tr key={i}>
              <td className="mono" style={{ padding: '4px 16px 4px 0' }}>{l.from ? `source.${l.from}` : '(no source property)'}</td>
              <td className="mono" style={{ padding: '4px 16px 4px 0' }}>target.{l.to}</td>
              <td style={{ padding: '4px 16px 4px 0' }}>{l.action}{l.expr ? ', expression' : ', direct'}</td>
            </tr>
          ))}
          {ls.length === 0 && (
            <tr>
              <td colSpan={3} className="dim">No assign action maps a known property yet.</td>
            </tr>
          )}
        </tbody>
      </table>
    </div>
  )
}

// ------------------------------------------------------------------ test

interface TestResult {
  format: string
  text: string
  error: string
  sourceClass: string
  targetClass: string
}

function TestPanel({ ns, t }: { ns: string; t: Dtl }) {
  const [inp, setInp] = useState<TestIn>({ ...emptyTest, docClass: t.sourceClass })
  const [res, setRes] = useState<TestResult | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const lock = useLock('HCMP_Operate')
  const run = async () => {
    setBusy(true)
    setError(null)
    setRes(null)
    try {
      setRes(await apiFetch<TestResult>(`/interop/${enc(ns)}/dtls/${enc(t.name)}/test`, { method: 'POST', body: testBody(inp) }))
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }
  const ready = inp.mode === 'message' ? !!inp.messageId : !!inp.xml
  return (
    <Section title="Test the transformation" actions={<span className="dim" style={{ fontSize: 13 }}>Runs the saved transformation on the input; the result is shown, nothing is stored or sent. Save first to test your changes.</span>}>
      <TestInput ns={ns} value={inp} onChange={setInp} docClassLabel="Source class" showSource={false} />
      <div>
        <button className="btn btn-primary" onClick={run} disabled={busy || !ready || !!lock.disabled} title={lock.title}>
          {busy ? 'Transforming…' : 'Run transformation'}
        </button>
      </div>
      <ErrorBox text={error} />
      {res && (
        <div style={col} role="status">
          {res.error && <pre className="mono" style={{ ...pre, color: 'var(--danger)', borderColor: 'var(--danger)' }}>{res.error}</pre>}
          {res.text && (
            <>
              <p className="dim" style={{ margin: 0, fontSize: 13 }}>Output ({res.format.toUpperCase()}) of class <span className="mono">{res.targetClass}</span></p>
              <pre className="mono" style={pre}>{res.text}</pre>
            </>
          )}
          {!res.error && !res.text && <p className="dim" style={{ margin: 0 }}>The transformation produced no output.</p>}
        </div>
      )}
    </Section>
  )
}
