import { useEffect, useId, useState, type ReactNode } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { notify } from '../components/Notice'
import { PageHeader, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { FormDialog } from './InteropAdmin'
import { ErrorBox, Field, Loading } from './pageBits'
import { useApi, WithNs } from './interopBits'
import { type Ops, type Path, type TestIn, ClassInput, CompileErrors, DefListPage, RowTools, Section, TestInput, PropPicker, emptyTest, enc, errText, makeOps, pre, testBody, useDoc } from './interopDefs'

/// Interoperability -> Business Rules (M18 phase 3): list, new rule, and the editor (rule sets > rules > when / otherwise > actions),
/// save + compile with inline errors, and a test that evaluates the rule on a message without sending anything.

type Json = Record<string, any> // biome-ignore lint: the rule tree is plain JSON, edited by path
interface RuleDef {
  name: string
  alias: string
  context: string
  production: string
  description: string
  assistClass: string
  routing: boolean
  validActions: string[]
  editable: boolean
  ruleSets: { name: string; effectiveBegin: string; effectiveEnd: string; rules: Json[] }[]
  variables: { name: string }[]
}

const col = { display: 'flex', flexDirection: 'column', gap: 14 } as const
const row = { display: 'flex', gap: 10, flexWrap: 'wrap', alignItems: 'flex-end' } as const
const box = { border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)', padding: 10, display: 'flex', flexDirection: 'column', gap: 8 } as const

export function InteropRulesPage() {
  return (
    <DefListPage
      kind="rules"
      title="Business Rules"
      description="Business rule definitions of the namespace. Open one to edit its rules and actions, save (the class is compiled) and test it on a message."
      create={(ns, close, created) => <NewRuleDialog ns={ns} onClose={close} onCreated={created} />}
    />
  )
}

function NewRuleDialog({ ns, onClose, onCreated }: { ns: string; onClose: () => void; onCreated: (name: string) => void }) {
  const [f, setF] = useState({ name: '', kind: 'routing', context: '', production: '', description: '' })
  const prods = useApi<{ name: string }[]>(`/interop/${enc(ns)}/productions`)
  const set = (k: keyof typeof f, v: string) => setF({ ...f, [k]: v })
  return (
    <FormDialog
      title="New business rule"
      onClose={onClose}
      valid={/^[A-Za-z][A-Za-z0-9]*(\.[A-Za-z][A-Za-z0-9]*)+$/.test(f.name) && (f.kind !== 'general' || !!f.context)}
      label="Create rule"
      save={async () => {
        const r = await apiFetch<{ saved: boolean; errors: string[] }>(`/interop/${enc(ns)}/rules`, { method: 'POST', body: JSON.stringify(f) })
        if (!r.saved) throw new Error(r.errors.join('\n'))
        onCreated(f.name)
      }}
    >
      <Field label="Class name (package.Name)" id="nr-name">
        <input id="nr-name" className="input mono" value={f.name} onChange={(e) => set('name', e.target.value)} autoComplete="off" spellCheck={false} />
      </Field>
      <Field label="Kind" id="nr-kind">
        <select id="nr-kind" className="input" value={f.kind} onChange={(e) => set('kind', e.target.value)}>
          <option value="routing">Routing rule (message router)</option>
          <option value="hl7">HL7 routing rule</option>
          <option value="general">General business rule (own context class)</option>
        </select>
      </Field>
      {f.kind === 'general' && <ClassInput ns={ns} label="Context class" value={f.context} onChange={(v) => set('context', v)} />}
      <Field label="Production (optional)" id="nr-prod">
        <select id="nr-prod" className="input mono" value={f.production} onChange={(e) => set('production', e.target.value)}>
          <option value="">(none)</option>
          {(prods.data ?? []).map((p) => (
            <option key={p.name} value={p.name}>
              {p.name}
            </option>
          ))}
        </select>
      </Field>
      <Field label="Description" id="nr-desc">
        <input id="nr-desc" className="input" value={f.description} onChange={(e) => set('description', e.target.value)} />
      </Field>
    </FormDialog>
  )
}

// ------------------------------------------------------------------ editor

interface Ctx {
  ops: Ops
  ro: boolean
  valid: string[]
  targets: string[]
  dtls: string[]
  rules: string[]
  pick: (apply: (text: string) => void) => void
}

export function InteropRuleEditorPage() {
  const [params] = useSearchParams()
  const cls = params.get('class') ?? ''
  return (
    <>
      <PageHeader breadcrumb="Interoperability / Business Rules / Edit" title={cls || 'Rule'} description="Edit the rules, save (writes and compiles the class) and test." />
      <WithNs>{(ns) => <RuleEditor ns={ns} cls={cls} />}</WithNs>
    </>
  )
}

function RuleEditor({ ns, cls }: { ns: string; cls: string }) {
  const lock = useLock('HCMP_Config')
  const d = useDoc<RuleDef>()
  const [error, setError] = useState<string | null>(null)
  const [errors, setErrors] = useState<string[] | null>(null)
  const [savedAt, setSavedAt] = useState('')
  const [busy, setBusy] = useState(false)
  const [docClass, setDocClass] = useState('')
  const [picker, setPicker] = useState<((text: string) => void) | null>(null)
  const path = `/interop/${enc(ns)}/rules/${enc(cls)}`
  const reload = () => {
    setError(null)
    apiFetch<RuleDef>(path).then(d.load, (e) => setError(errText(e)))
  }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(reload, [path])
  const def = d.doc
  const items = useApi<{ items: { name: string }[] }>(def?.production ? `/interop/${enc(ns)}/productions/${enc(def.production)}` : null)
  const dtls = useApi<{ name: string }[]>(`/interop/${enc(ns)}/dtls`)
  const rules = useApi<{ name: string }[]>(`/interop/${enc(ns)}/rules`)
  const ops = makeOps<RuleDef>(d.mutate)
  if (!cls) return <p className="dim">Choose a rule in the <Link to="/interop/rules">list</Link>.</p>
  if (error) return <><ErrorBox text={error} /><Link to="/interop/rules">Back to the list</Link></>
  if (!def) return <Loading />
  const ro = !def.editable || !!lock.disabled
  const ctx: Ctx = {
    ops, ro, valid: def.validActions, targets: (items.data?.items ?? []).map((i) => i.name), dtls: (dtls.data ?? []).map((x) => x.name),
    rules: (rules.data ?? []).map((x) => x.name), pick: (apply) => setPicker(() => apply),
  }
  const save = async () => {
    setBusy(true)
    setErrors(null)
    try {
      const r = await apiFetch<{ saved: boolean; errors: string[] }>(path, { method: 'PUT', body: JSON.stringify(def) })
      if (r.saved) {
        setSavedAt(new Date().toLocaleTimeString())
        const fresh = await apiFetch<RuleDef>(path)
        d.load(fresh)
      } else setErrors(r.errors)
    } catch (e) {
      notify(errText(e), 'Save failed', 'error')
    } finally {
      setBusy(false)
    }
  }
  return (
    <div style={col}>
      <div style={row}>
        <Link to="/interop/rules">← Business Rules</Link>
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
      {!def.editable && <div className="callout" role="status">This class belongs to the product or is deployed: it is shown read-only.</div>}
      <CompileErrors errors={errors} />
      <Section title="Definition">
        <div style={row}>
          <Field label="Context class" id="re-ctx" grow>
            <input id="re-ctx" className="input mono" value={def.context} readOnly />
          </Field>
          <Field label="Production" id="re-prod" grow>
            <input id="re-prod" className="input mono" value={def.production} disabled={ro} onChange={(e) => ops.set([], 'production', e.target.value)} />
          </Field>
          <Field label="Rule assist class" id="re-assist" grow>
            <input id="re-assist" className="input mono" value={def.assistClass} readOnly title="Decides which actions and properties the rule may use" />
          </Field>
        </div>
        <Field label="Description" id="re-desc">
          <input id="re-desc" className="input" value={def.description} disabled={ro} onChange={(e) => ops.set([], 'description', e.target.value)} />
        </Field>
        {def.routing && <ClassInput ns={ns} label="Message class used by the property picker (Document)" value={docClass} onChange={setDocClass} />}
      </Section>
      {def.ruleSets.map((rs, si) => (
        <Section key={si} title={rs.name ? `Rule set ${rs.name}` : def.ruleSets.length > 1 ? `Rule set ${si + 1}` : 'Rules'}>
          <div style={row}>
            <Field label="Rule set name" id={`rs-n${si}`} grow>
              <input id={`rs-n${si}`} className="input" value={rs.name} disabled={ro} onChange={(e) => ops.set(['ruleSets', si], 'name', e.target.value)} />
            </Field>
            <Field label="Effective from (optional)" id={`rs-b${si}`}>
              <input id={`rs-b${si}`} className="input mono" value={rs.effectiveBegin} disabled={ro} placeholder="2026-01-01T00:00:00" onChange={(e) => ops.set(['ruleSets', si], 'effectiveBegin', e.target.value)} />
            </Field>
            <Field label="Effective until (optional)" id={`rs-e${si}`}>
              <input id={`rs-e${si}`} className="input mono" value={rs.effectiveEnd} disabled={ro} placeholder="2026-12-31T00:00:00" onChange={(e) => ops.set(['ruleSets', si], 'effectiveEnd', e.target.value)} />
            </Field>
          </div>
          {rs.rules.map((r, ri) => (
            <RuleCard key={ri} path={['ruleSets', si, 'rules', ri]} rule={r} index={ri} count={rs.rules.length} listPath={['ruleSets', si, 'rules']} ctx={{ ...ctx, pick: (apply) => ctx.pick(apply) }} />
          ))}
          {rs.rules.length === 0 && <p className="dim" style={{ margin: 0 }}>No rules yet. A rule set without rules returns nothing.</p>}
          <div>
            <button className="btn" disabled={ro} onClick={() => ops.add(['ruleSets', si, 'rules'], { type: 'rule', name: `rule ${rs.rules.length + 1}`, disabled: false, constraints: [], comments: [], whens: [{ condition: '1', comment: '', actions: [] }], otherwise: '' })}>
              Add rule
            </button>
          </div>
        </Section>
      ))}
      <TestPanel ns={ns} def={def} docClass={docClass} />
      {picker && (
        <PropPicker
          ns={ns}
          cls={def.routing ? docClass : def.context}
          prefix={def.routing ? 'Document.' : ''}
          onClose={() => setPicker(null)}
          onPick={(t) => {
            picker(t)
            setPicker(null)
          }}
        />
      )}
    </div>
  )
}

function RuleCard({ path, rule, index, count, listPath, ctx }: { path: Path; rule: Json; index: number; count: number; listPath: Path; ctx: Ctx }) {
  const id = useId()
  return (
    <div style={{ ...box, borderLeft: `4px solid ${rule.disabled ? 'var(--border-strong)' : 'var(--accent)'}` }}>
      <div style={row}>
        <Field label={`Rule ${index + 1}`} id={id} grow>
          <input id={id} className="input" value={rule.name} disabled={ctx.ro} onChange={(e) => ctx.ops.set(path, 'name', e.target.value)} />
        </Field>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14, paddingBottom: 10 }}>
          <input type="checkbox" checked={!!rule.disabled} disabled={ctx.ro} onChange={(e) => ctx.ops.set(path, 'disabled', e.target.checked)} />
          Disabled
        </label>
        {!ctx.ro && <RowTools i={index} n={count} label={`rule ${rule.name}`} ops={ctx.ops} path={listPath} />}
      </div>
      <Branches path={path} node={rule} ctx={ctx} />
    </div>
  )
}

/// when / otherwise parts of a rule or a foreach.
function Branches({ path, node, ctx }: { path: Path; node: Json; ctx: Ctx }) {
  const whens: Json[] = node.whens ?? []
  return (
    <>
      {whens.map((w, wi) => (
        <When key={wi} path={[...path, 'whens', wi]} when={w} index={wi} count={whens.length} listPath={[...path, 'whens']} ctx={ctx} />
      ))}
      {node.otherwise && (
        <div style={{ ...box, background: 'var(--surface-tint)' }}>
          <div style={row}>
            <strong style={{ flex: 1 }}>Otherwise</strong>
            {!ctx.ro && (
              <button className="btn btn-ghost" onClick={() => ctx.ops.set(path, 'otherwise', '')}>
                Remove otherwise
              </button>
            )}
          </div>
          <Actions path={[...path, 'otherwise', 'actions']} list={node.otherwise.actions} ctx={ctx} />
        </div>
      )}
      {!ctx.ro && (
        <div style={row}>
          <button className="btn" onClick={() => ctx.ops.add([...path, 'whens'], { condition: '', comment: '', actions: [] })}>
            Add when
          </button>
          {!node.otherwise && (
            <button className="btn" onClick={() => ctx.ops.set(path, 'otherwise', { actions: [] })}>
              Add otherwise
            </button>
          )}
        </div>
      )}
    </>
  )
}

function When({ path, when, index, count, listPath, ctx }: { path: Path; when: Json; index: number; count: number; listPath: Path; ctx: Ctx }) {
  const id = useId()
  return (
    <div style={{ ...box, background: 'var(--surface-tint)' }}>
      <div style={row}>
        <Field label={index === 0 ? 'When (condition)' : 'Or when'} id={id} grow>
          <input id={id} className="input mono" value={when.condition} disabled={ctx.ro} spellCheck={false} placeholder='e.g. Document.Priority = "High"  (1 = always)' onChange={(e) => ctx.ops.set(path, 'condition', e.target.value)} />
        </Field>
        <button className="btn" disabled={ctx.ro} onClick={() => ctx.pick((t) => ctx.ops.set(path, 'condition', (when.condition ? when.condition + ' ' : '') + t))}>
          Property…
        </button>
        {!ctx.ro && <RowTools i={index} n={count} label="condition" ops={ctx.ops} path={listPath} />}
      </div>
      <Actions path={[...path, 'actions']} list={when.actions} ctx={ctx} />
    </div>
  )
}

const label: Record<string, string> = { send: 'Send', return: 'Return', assign: 'Assign', delete: 'Delete', trace: 'Trace', debug: 'Debug', delegate: 'Delegate', comment: 'Comment', foreach: 'For each' }

function Actions({ path, list, ctx }: { path: Path; list: Json[]; ctx: Ctx }) {
  const [add, setAdd] = useState('')
  const kinds = ctx.valid.filter((t) => t !== 'rule')
  const fresh = (t: string): Json => ({ type: t, ...(t === 'foreach' ? { propertypath: '', whens: [{ condition: '', comment: '', actions: [] }], otherwise: '' } : {}) })
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 6, paddingLeft: 10, borderLeft: '2px solid var(--border)' }}>
      {list.length === 0 && <span className="dim" style={{ fontSize: 13 }}>No actions.</span>}
      {list.map((a, i) => (
        <ActionRow key={i} path={[...path, i]} a={a} i={i} n={list.length} listPath={path} ctx={ctx} />
      ))}
      {!ctx.ro && (
        <div style={row}>
          <select className="input" aria-label="Action type" value={add} onChange={(e) => setAdd(e.target.value)}>
            <option value="">Add action…</option>
            {kinds.map((t) => (
              <option key={t} value={t}>
                {label[t] ?? t}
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

function ActionRow({ path, a, i, n, listPath, ctx }: { path: Path; a: Json; i: number; n: number; listPath: Path; ctx: Ctx }) {
  const id = useId()
  const f = (key: string, text: string, opts?: { list?: string[]; grow?: boolean }) => (
    <Field label={text} id={`${id}-${key}`} grow>
      <input id={`${id}-${key}`} className="input mono" list={opts?.list ? `${id}-${key}-l` : undefined} value={a[key] ?? ''} disabled={ctx.ro} spellCheck={false} onChange={(e) => ctx.ops.set(path, key, e.target.value)} />
      {opts?.list && (
        <datalist id={`${id}-${key}-l`}>
          {opts.list.map((o) => (
            <option key={o} value={o} />
          ))}
        </datalist>
      )}
    </Field>
  )
  const prop = (key: string, text: string) => (
    <>
      {f(key, text)}
      <button className="btn" disabled={ctx.ro} onClick={() => ctx.pick((t) => ctx.ops.set(path, key, (a[key] ? a[key] + ' ' : '') + t))}>
        Property…
      </button>
    </>
  )
  return (
    <div style={{ ...box, padding: 8 }}>
      <div style={row}>
        <span style={{ fontWeight: 600, minWidth: 64, paddingBottom: 10 }}>{label[a.type] ?? a.type}</span>
        {a.type === 'send' && (
          <>
            {f('target', 'Target (business host)', { list: ctx.targets })}
            {f('transform', 'Transform (optional)', { list: ctx.dtls })}
          </>
        )}
        {a.type === 'return' && f('value', 'Value (optional)')}
        {a.type === 'assign' && (
          <>
            {prop('property', 'Property')}
            {f('value', 'Value (expression)')}
          </>
        )}
        {(a.type === 'trace' || a.type === 'debug') && f('value', a.type === 'trace' ? 'Trace text (expression)' : 'Debug text')}
        {a.type === 'delegate' && f('ruleName', 'Rule to delegate to', { list: ctx.rules })}
        {a.type === 'comment' && f('text', 'Comment')}
        {a.type === 'foreach' && prop('propertypath', 'Repeating property path')}
        {a.type === 'delete' && <span className="dim" style={{ paddingBottom: 10 }}>Deletes the message from the process.</span>}
        <span style={{ flex: 1 }} />
        {!ctx.ro && <RowTools i={i} n={n} label={`action ${i + 1}`} ops={ctx.ops} path={listPath} />}
      </div>
      {a.type === 'foreach' && <Branches path={path} node={a} ctx={ctx} />}
    </div>
  )
}

// ------------------------------------------------------------------ test

interface TestResult {
  returnValue: string
  reason: string
  fired: { rule: number; name: string; branch: string }[]
  actions: string[]
  error: string
  context: string
  routing: boolean
}

function TestPanel({ ns, def, docClass }: { ns: string; def: RuleDef; docClass: string }) {
  const [t0, setT] = useState<TestIn>(emptyTest)
  const t = { ...t0, docClass: t0.docClass || docClass } // the picker's message class is the default
  const [props, setProps] = useState<{ k: string; v: string }[]>([])
  const [res, setRes] = useState<TestResult | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const lock = useLock('HCMP_Operate')
  const run = async () => {
    setBusy(true)
    setError(null)
    setRes(null)
    try {
      const context = Object.fromEntries(props.filter((p) => p.k).map((p) => [p.k, p.v]))
      setRes(await apiFetch<TestResult>(`/interop/${enc(ns)}/rules/${enc(def.name)}/test`, { method: 'POST', body: def.routing ? testBody(t) : JSON.stringify({ context }) }))
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }
  const ready = def.routing ? (t.mode === 'message' ? !!t.messageId : !!t.xml && !!t.docClass) : true
  return (
    <Section title="Test the rule" actions={<span className="dim" style={{ fontSize: 13 }}>Evaluates the saved rule; nothing is sent. Save first to test your changes.</span>}>
      {def.routing ? (
        <TestInput ns={ns} value={t} onChange={setT} docClassLabel="Message class" showSource />
      ) : (
        <div style={col}>
          <p className="dim" style={{ margin: 0, fontSize: 13 }}>
            A new <span className="mono">{def.context}</span> object is created and these property values are set before the rule runs.
          </p>
          {props.map((p, i) => (
            <div key={i} style={row}>
              <Field label="Property" id={`tp-k${i}`}>
                <input id={`tp-k${i}`} className="input mono" value={p.k} onChange={(e) => setProps(props.map((x, j) => (j === i ? { ...x, k: e.target.value } : x)))} />
              </Field>
              <Field label="Value" id={`tp-v${i}`} grow>
                <input id={`tp-v${i}`} className="input mono" value={p.v} onChange={(e) => setProps(props.map((x, j) => (j === i ? { ...x, v: e.target.value } : x)))} />
              </Field>
              <button className="btn btn-ghost" onClick={() => setProps(props.filter((_, j) => j !== i))}>
                Remove
              </button>
            </div>
          ))}
          <div>
            <button className="btn" onClick={() => setProps([...props, { k: '', v: '' }])}>
              Add property value
            </button>
          </div>
        </div>
      )}
      <div>
        <button className="btn btn-primary" onClick={run} disabled={busy || !ready || !!lock.disabled} title={lock.title}>
          {busy ? 'Evaluating…' : 'Evaluate rule'}
        </button>
      </div>
      <ErrorBox text={error} />
      {res && (
        <div style={col} role="status">
          {res.error && <pre className="mono" style={{ ...pre, color: 'var(--danger)', borderColor: 'var(--danger)' }}>{res.error}</pre>}
          {!res.error && res.fired.length === 0 && <p style={{ margin: 0 }}>No rule matched: the result is empty.</p>}
          {res.fired.map((f, i) => (
            <p key={i} style={{ margin: 0 }}>
              Rule {f.rule} <strong>{f.name}</strong> fired ({f.branch === 'otherwise' ? 'otherwise branch' : f.branch.replace('#', ' ')}).
            </p>
          ))}
          {res.actions.length > 0 && (
            <ReactTable
              head={['Resulting action']}
              rows={res.actions.map((a) => [a.replace(/^send:([^:]*):(.*)$/, (_m, tg: string, tr: string) => `Send to ${tg}${tr ? ` with transform ${tr}` : ''}`)])}
            />
          )}
          <p className="dim" style={{ margin: 0, fontSize: 13 }}>
            Raw return value <span className="mono">{res.returnValue || '(empty)'}</span>, reason <span className="mono">{res.reason || '(empty)'}</span>
          </p>
        </div>
      )}
    </Section>
  )
}

function ReactTable({ head, rows }: { head: string[]; rows: ReactNode[][] }) {
  return (
    <table style={{ borderCollapse: 'collapse', fontSize: 14 }}>
      <thead>
        <tr>
          {head.map((h) => (
            <th key={h} style={{ textAlign: 'left', padding: '4px 12px 4px 0', color: 'var(--text-dim)', fontWeight: 500 }}>
              {h}
            </th>
          ))}
        </tr>
      </thead>
      <tbody>
        {rows.map((r, i) => (
          <tr key={i}>
            {r.map((c, j) => (
              <td key={j} className="mono" style={{ padding: '4px 12px 4px 0' }}>
                {c}
              </td>
            ))}
          </tr>
        ))}
      </tbody>
    </table>
  )
}
