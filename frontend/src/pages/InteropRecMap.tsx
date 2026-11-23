import { useEffect, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { notify } from '../components/Notice'
import { PageHeader, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { FormDialog } from './InteropAdmin'
import { ErrorBox, Field, Loading } from './pageBits'
import { WithNs } from './interopBits'
import { type Ops, type Path, ClassInput, CompileErrors, DefListPage, Section, enc, errText, makeOps, pre, useDoc } from './interopDefs'
import type { BNode } from './bplDiagram'

/// Interoperability -> Record Maps (M18 phase 4; the record mapper): list, new map, editor for the record structure (type, separators,
/// terminator, fields with datatype and width, composites), save + compile, regenerate the object class, and a test parse of pasted sample
/// data. Complex record maps (EnsLib.RecordMap.ComplexMap) are listed and shown read-only. The model is the generic node tree of the XData;
/// the product's own model validates it on save.

interface Rec {
  name: string
  kind: 'simple' | 'complex'
  doc: BNode
  target: string
  editable: boolean
  generated: boolean
}
interface Parsed {
  records: { format: string; text: string }[]
  count: number
  error: string
  target: string
}

const col = { display: 'flex', flexDirection: 'column', gap: 14 } as const
const row = { display: 'flex', gap: 10, flexWrap: 'wrap', alignItems: 'flex-end' } as const
const TYPES = ['%String', '%Integer', '%Numeric', '%Float', '%Boolean', '%Date', '%Time', '%TimeStamp', '%Library.DateTime', '%Library.Currency']

export function InteropRecMapsPage() {
  return (
    <DefListPage
      kind="recmaps"
      title="Record Maps"
      description="Record maps describe the structure of delimited and fixed width records. Open one to edit its fields, regenerate its object class and test it on sample data. Complex record maps are listed and shown read-only."
      create={(ns, close, created) => <NewMapDialog ns={ns} onClose={close} onCreated={created} />}
    />
  )
}

function NewMapDialog({ ns, onClose, onCreated }: { ns: string; onClose: () => void; onCreated: (name: string) => void }) {
  const [f, setF] = useState({ name: '', target: '', type: 'delimited' })
  const ok = (s: string) => /^[A-Za-z][A-Za-z0-9]*(\.[A-Za-z][A-Za-z0-9]*)+$/.test(s)
  return (
    <FormDialog
      title="New record map"
      onClose={onClose}
      valid={ok(f.name) && ok(f.target)}
      label="Create record map"
      save={async () => {
        const r = await apiFetch<{ saved: boolean; errors: string[] }>(`/interop/${enc(ns)}/recmaps`, { method: 'POST', body: JSON.stringify(f) })
        if (!r.saved) throw new Error(r.errors.join('\n'))
        onCreated(f.name)
      }}
    >
      <Field label="Record map class (package.Name)" id="nm-name">
        <input id="nm-name" className="input mono" value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} autoFocus spellCheck={false} />
      </Field>
      <Field label="Object class to generate (package.Name)" id="nm-target">
        <input id="nm-target" className="input mono" value={f.target} onChange={(e) => setF({ ...f, target: e.target.value })} spellCheck={false} />
      </Field>
      <Field label="Record type" id="nm-type">
        <select id="nm-type" className="input" value={f.type} onChange={(e) => setF({ ...f, type: e.target.value })}>
          <option value="delimited">Delimited (separators between fields)</option>
          <option value="fixedwidth">Fixed width</option>
        </select>
      </Field>
    </FormDialog>
  )
}

export function InteropRecMapEditorPage() {
  const [params] = useSearchParams()
  const cls = params.get('class') ?? ''
  return (
    <>
      <PageHeader breadcrumb="Interoperability / Record Maps / Edit" title={cls || 'Record map'} description="Record structure, save (writes and compiles the map), regenerate the object class, and parse sample data to check it." />
      <WithNs>{(ns) => <MapEditor ns={ns} cls={cls} />}</WithNs>
    </>
  )
}

const flag = (n: BNode, k: string) => n.a[k] === '1' || n.a[k] === 'true'

function MapEditor({ ns, cls }: { ns: string; cls: string }) {
  const lock = useLock('HCMP_Config')
  const op = useLock('HCMP_Operate')
  const d = useDoc<Rec>()
  const [error, setError] = useState<string | null>(null)
  const [errors, setErrors] = useState<string[] | null>(null)
  const [savedAt, setSavedAt] = useState('')
  const [busy, setBusy] = useState(false)
  const [gen, setGen] = useState<{ structure: number; result: { generated: string[]; errors: string[] } | null; busy: boolean }>({ structure: 1, result: null, busy: false })
  const path = `/interop/${enc(ns)}/recmaps/${enc(cls)}`
  const reload = () => {
    setError(null)
    apiFetch<Rec>(path).then(d.load, (e) => setError(errText(e)))
  }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(reload, [path])
  const ops = makeOps<Rec>(d.mutate)
  const r = d.doc
  if (!cls) return <p className="dim">Choose a record map in the <Link to="/interop/recmaps">list</Link>.</p>
  if (error) return <><ErrorBox text={error} /><Link to="/interop/recmaps">Back to the list</Link></>
  if (!r) return <Loading />
  const ro = !r.editable || !!lock.disabled
  const root = r.doc
  const complex = r.kind === 'complex'
  const save = async () => {
    setBusy(true)
    setErrors(null)
    try {
      const x = await apiFetch<{ saved: boolean; errors: string[] }>(path, { method: 'PUT', body: JSON.stringify({ doc: r.doc }) })
      if (x.saved) {
        setSavedAt(new Date().toLocaleTimeString())
        d.load(await apiFetch<Rec>(path))
      } else setErrors(x.errors)
    } catch (e) {
      notify(errText(e), 'Save failed', 'error')
    } finally {
      setBusy(false)
    }
  }
  const regenerate = async () => {
    setGen({ ...gen, busy: true, result: null })
    try {
      const x = await apiFetch<{ generated: string[]; errors: string[] }>(`${path}/generate`, { method: 'POST', body: JSON.stringify({ structure: gen.structure }) })
      setGen((g) => ({ ...g, busy: false, result: x }))
      d.load(await apiFetch<Rec>(path))
    } catch (e) {
      setGen((g) => ({ ...g, busy: false }))
      notify(errText(e), 'Regenerate failed', 'error')
    }
  }
  const setA = (k: string, v: string) => (v === '' ? d.mutate((x) => void delete x.doc.a[k]) : ops.set(['doc', 'a'], k, v))
  const delimited = (root.a.type ?? 'delimited') === 'delimited'
  const attr = (k: string, label: string, opts?: { wide?: boolean; mono?: boolean }) => (
    <Field key={k} label={label} id={`rm-${k}`} grow={opts?.wide}>
      <input id={`rm-${k}`} className="input mono" value={root.a[k] ?? ''} disabled={ro} onChange={(e) => setA(k, e.target.value)} spellCheck={false} style={{ width: opts?.wide ? undefined : 150 }} />
    </Field>
  )
  const bool = (k: string, label: string) => (
    <label key={k} style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14, paddingBottom: 10 }}>
      <input type="checkbox" checked={flag(root, k)} disabled={ro} onChange={(e) => setA(k, e.target.checked ? '1' : '')} />
      {label}
    </label>
  )
  const sepIdx = root.c.findIndex((k) => k.t === 'Separators')
  const seps = sepIdx >= 0 ? root.c[sepIdx].c : []
  const setSeps = (fn: (l: BNode[]) => void) =>
    d.mutate((x) => {
      let i = x.doc.c.findIndex((k) => k.t === 'Separators')
      if (i < 0) {
        x.doc.c.unshift({ t: 'Separators', a: {}, c: [] })
        i = 0
      }
      fn(x.doc.c[i].c)
    })
  return (
    <div style={col}>
      <div style={row}>
        <Link to="/interop/recmaps">← Record Maps</Link>
        <span style={{ flex: 1 }} />
        <StatusPill tone={r.generated ? 'success' : 'warning'}>{r.generated ? `Object class ${r.target} generated` : `Object class ${r.target || '(none)'} not generated`}</StatusPill>
        {d.dirty && <StatusPill tone="warning">Unsaved changes</StatusPill>}
        {!d.dirty && savedAt && <StatusPill tone="success">Saved and compiled {savedAt}</StatusPill>}
        {!complex && (
          <>
            <button className="btn" onClick={reload} disabled={!d.dirty}>
              Discard changes
            </button>
            <button className="btn btn-primary" onClick={save} disabled={busy || ro || !d.dirty} title={lock.title}>
              {busy ? 'Saving and compiling…' : 'Save and compile'}
            </button>
          </>
        )}
      </div>
      {complex && <div className="callout" role="status">This is a complex record map (several record maps in a batch structure). It is shown read-only here; edit it in the portal's Complex Record Mapper.</div>}
      {!complex && !r.editable && <div className="callout" role="status">This class belongs to the product or is deployed: it is shown read-only.</div>}
      <CompileErrors errors={errors} />
      {complex ? (
        <Section title="Structure (read-only)">
          <pre className="mono" style={pre}>{outline(root, 0)}</pre>
        </Section>
      ) : (
        <>
          <Section title="Record">
            <div style={row}>
              <Field label="Record type" id="rm-type">
                <select id="rm-type" className="input" value={root.a.type ?? 'delimited'} disabled={ro} onChange={(e) => setA('type', e.target.value)}>
                  <option value="delimited">Delimited</option>
                  <option value="fixedwidth">Fixed width</option>
                </select>
              </Field>
              <ClassInput ns={ns} label="Object class (target)" value={root.a.targetClassname ?? ''} disabled={ro} onChange={(v) => setA('targetClassname', v)} />
              {attr('char_encoding', 'Character encoding')}
              {attr('recordTerminator', 'Record terminator (e.g. \\x0d\\x0a)')}
              {attr('label', 'Label (leading text)')}
            </div>
            <div style={row}>
              {delimited ? (
                <>
                  {attr('repeatSeparator', 'Repeat separator')}
                  <Field label="Escaping" id="rm-esc">
                    <select id="rm-esc" className="input" value={root.a.escaping ?? ''} disabled={ro} onChange={(e) => setA('escaping', e.target.value)}>
                      <option value="">none</option>
                      <option value="quote">quote</option>
                      <option value="all">all</option>
                    </select>
                  </Field>
                  {attr('escapeSequence', 'Escape sequence')}
                  {bool('allowEmbeddedRecordTerminator', 'Allow embedded record terminator')}
                </>
              ) : (
                <>
                  {attr('paddingChars', 'Padding characters')}
                  {attr('fieldSeparator', 'Field separator (between fields)')}
                  {bool('padFromLeft', 'Pad from the left (right justify)')}
                  {bool('allowEarlyTerminator', 'Allow early terminator')}
                </>
              )}
            </div>
            {delimited && (
              <fieldset style={{ border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)', padding: 8, margin: 0 }}>
                <legend style={{ fontSize: 13, padding: '0 4px' }}>Separators, outermost first (the first one separates the fields)</legend>
                <div style={row}>
                  {seps.map((s, i) => (
                    <div key={i} style={{ display: 'flex', gap: 4, alignItems: 'center' }}>
                      <input className="input mono" aria-label={`Separator ${i + 1}`} value={s.x ?? ''} disabled={ro} onChange={(e) => setSeps((l) => void (l[i].x = e.target.value))} style={{ width: 70 }} spellCheck={false} />
                      <button className="btn" aria-label={`Remove separator ${i + 1}`} disabled={ro} onClick={() => setSeps((l) => void l.splice(i, 1))}>
                        ✕
                      </button>
                    </div>
                  ))}
                  <button className="btn" disabled={ro} onClick={() => setSeps((l) => void l.push({ t: 'Separator', a: {}, c: [], x: '' }))}>
                    Add separator
                  </button>
                </div>
              </fieldset>
            )}
          </Section>
          <Section
            title="Fields"
            actions={
              <div style={row}>
                <button className="btn" disabled={ro} onClick={() => ops.add(['doc', 'c'], { t: 'Field', a: { name: '', datatype: '%String' }, c: [] })}>
                  Add field
                </button>
                <button className="btn" disabled={ro} onClick={() => ops.add(['doc', 'c'], { t: 'Composite', a: { name: '' }, c: [{ t: 'Field', a: { name: '', datatype: '%String' }, c: [] }] })}>
                  Add composite
                </button>
              </div>
            }
          >
            <datalist id="rm-types">
              {TYPES.map((t) => (
                <option key={t} value={t} />
              ))}
            </datalist>
            <Fields list={root.c} base={['doc', 'c']} ro={ro} ops={ops} fixed={!delimited} depth={0} />
            <p className="dim" style={{ margin: 0, fontSize: 13 }}>Fields are read in this order. Width applies to fixed width records. A composite groups fields that share the next separator level.</p>
          </Section>
          <Section
            title="Object class"
            actions={
              <div style={row}>
                <Field label="Structure" id="rm-struct">
                  <select id="rm-struct" className="input" value={gen.structure} onChange={(e) => setGen({ ...gen, structure: +e.target.value })} disabled={ro}>
                    <option value={1}>Persistent, serial sub-objects</option>
                    <option value={2}>Registered, persistent sub-objects</option>
                    <option value={3}>Serial for all objects</option>
                    <option value={4}>Persistent, own storage nodes</option>
                    <option value={5}>Persistent, persistent properties</option>
                  </select>
                </Field>
                <button className="btn" onClick={regenerate} disabled={ro || gen.busy || d.dirty} title={d.dirty ? 'Save the record map first' : lock.title}>
                  {gen.busy ? 'Regenerating…' : 'Regenerate object class'}
                </button>
              </div>
            }
          >
            <p className="dim" style={{ margin: 0, fontSize: 13 }}>
              Regenerates {r.target || 'the object class'} (and the map's GetObject / PutObject) from the saved structure and compiles them. Existing data keeps its storage definition.
            </p>
            {gen.result && gen.result.errors.length > 0 && <CompileErrors errors={gen.result.errors} />}
            {gen.result && gen.result.errors.length === 0 && <div className="callout" role="status">Generated and compiled: {gen.result.generated.join(', ')}</div>}
          </Section>
          <TestParse path={path} locked={op} generated={r.generated} dirty={d.dirty} />
        </>
      )}
    </div>
  )
}

/// Read-only text of any XML tree (complex record maps).
function outline(n: BNode, depth: number): string {
  const attrs = Object.entries(n.a).map(([k, v]) => `${k}="${v}"`).join(' ')
  return `${'  '.repeat(depth)}${n.t}${attrs ? ' ' + attrs : ''}${n.x?.trim() ? ' = ' + n.x.trim() : ''}\n${n.c.map((c) => outline(c, depth + 1)).join('')}`
}

/// Fields and composites (recursive).
function Fields({ list, base, ro, ops, fixed, depth }: { list: BNode[]; base: Path; ro: boolean; ops: Ops; fixed: boolean; depth: number }) {
  const idx = list.map((n, i) => [n, i] as [BNode, number]).filter(([n]) => n.t === 'Field' || n.t === 'Composite' || n.t === 'RecordReference')
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 6, marginLeft: depth * 18 }}>
      {idx.map(([n, i], pos) => {
        const p = [...base, i]
        const set = (k: string, v: string) => (v === '' && k !== 'name' ? ops.set(p, 'a', Object.fromEntries(Object.entries(n.a).filter(([x]) => x !== k))) : ops.set([...p, 'a'], k, v))
        return (
          <div key={i} style={{ border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)', padding: 8, display: 'flex', flexDirection: 'column', gap: 8 }}>
            <div style={row}>
              <Field label={n.t === 'Composite' ? 'Composite name' : n.t === 'Field' ? 'Field name' : 'Record reference'} id={`f-${p.join('-')}-n`}>
                <input id={`f-${p.join('-')}-n`} className="input mono" value={n.a.name ?? n.a.recordMap ?? ''} disabled={ro} onChange={(e) => set(n.a.recordMap !== undefined ? 'recordMap' : 'name', e.target.value)} style={{ width: 170 }} spellCheck={false} />
              </Field>
              {n.t === 'Field' && (
                <>
                  <Field label="Datatype" id={`f-${p.join('-')}-t`}>
                    <input id={`f-${p.join('-')}-t`} className="input mono" list="rm-types" value={n.a.datatype ?? ''} disabled={ro} onChange={(e) => set('datatype', e.target.value)} style={{ width: 150 }} spellCheck={false} />
                  </Field>
                  {fixed && (
                    <Field label="Width" id={`f-${p.join('-')}-w`}>
                      <input id={`f-${p.join('-')}-w`} className="input mono" inputMode="numeric" value={n.a.width ?? ''} disabled={ro} onChange={(e) => set('width', e.target.value.replace(/\D/g, ''))} style={{ width: 80 }} />
                    </Field>
                  )}
                </>
              )}
              {n.t !== 'RecordReference' && (
                <>
                  <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14, paddingBottom: 10 }}>
                    <input type="checkbox" checked={flag(n, 'required')} disabled={ro} onChange={(e) => set('required', e.target.checked ? '1' : '')} />
                    Required
                  </label>
                  <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14, paddingBottom: 10 }}>
                    <input type="checkbox" checked={flag(n, 'ignored')} disabled={ro} onChange={(e) => set('ignored', e.target.checked ? '1' : '')} />
                    Ignored
                  </label>
                </>
              )}
              {n.t === 'Field' && (
                <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14, paddingBottom: 10 }}>
                  <input type="checkbox" checked={flag(n, 'repeating')} disabled={ro} onChange={(e) => set('repeating', e.target.checked ? '1' : '')} />
                  Repeating
                </label>
              )}
              <span style={{ display: 'inline-flex', gap: 2, paddingBottom: 6, marginLeft: 'auto' }}>
                <button type="button" className="iconbtn" aria-label={`Move ${n.a.name || n.t} up`} disabled={ro || pos === 0} onClick={() => ops.move(base, i, idx[pos - 1][1] - i)}>
                  ↑
                </button>
                <button type="button" className="iconbtn" aria-label={`Move ${n.a.name || n.t} down`} disabled={ro || pos === idx.length - 1} onClick={() => ops.move(base, i, idx[pos + 1][1] - i)}>
                  ↓
                </button>
                <button type="button" className="iconbtn" aria-label={`Remove ${n.a.name || n.t}`} disabled={ro} onClick={() => ops.del(base, i)}>
                  ✕
                </button>
              </span>
            </div>
            {n.t === 'Composite' && (
              <>
                <Fields list={n.c} base={[...p, 'c']} ro={ro} ops={ops} fixed={fixed} depth={depth + 1} />
                <div style={row}>
                  <button className="btn" disabled={ro} onClick={() => ops.add([...p, 'c'], { t: 'Field', a: { name: '', datatype: '%String' }, c: [] })}>
                    Add field to {n.a.name || 'composite'}
                  </button>
                </div>
              </>
            )}
          </div>
        )
      })}
      {idx.length === 0 && <p className="dim" style={{ margin: 0 }}>No fields.</p>}
    </div>
  )
}

/// Parse sample records with the compiled map and show the objects it makes. Nothing is stored.
function TestParse({ path, locked, generated, dirty }: { path: string; locked: { disabled?: boolean; title?: string }; generated: boolean; dirty: boolean }) {
  const [data, setData] = useState('')
  const [res, setRes] = useState<Parsed | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const run = async () => {
    setBusy(true)
    setError(null)
    setRes(null)
    try {
      setRes(await apiFetch<Parsed>(`${path}/test`, { method: 'POST', body: JSON.stringify({ data: data.replace(/\r?\n/g, '\r\n') }) }))
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }
  return (
    <Section title="Test parse">
      <p className="dim" style={{ margin: 0, fontSize: 13 }}>
        Paste sample records (one per line for the usual CR LF terminator; line breaks are sent as CR LF). They are parsed with the saved, compiled map; nothing is stored.
        {!generated && ' The object class is not generated yet: regenerate it first.'}
        {dirty && ' Unsaved edits are not used.'}
      </p>
      <Field label="Sample data" id="rm-sample">
        <textarea id="rm-sample" className="input mono" rows={6} value={data} onChange={(e) => setData(e.target.value)} spellCheck={false} style={{ fontSize: 12.5, height: 'auto', minHeight: 110, padding: 10 }} />
      </Field>
      <div style={row}>
        <button className="btn btn-primary" onClick={run} disabled={busy || !data.trim() || !!locked.disabled} title={locked.title}>
          {busy ? 'Parsing…' : 'Parse'}
        </button>
      </div>
      <ErrorBox text={error} />
      {res && (
        <>
          {res.error && <div className="callout" role="alert" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>{res.error}</div>}
          <p style={{ margin: 0, fontSize: 14 }}>
            <strong>{res.count}</strong> record(s) parsed into <span className="mono">{res.target}</span>
          </p>
          {res.records.map((x, i) => (
            <pre key={i} className="mono" style={pre} aria-label={`Parsed record ${i + 1}`}>
              {x.text}
            </pre>
          ))}
        </>
      )}
    </Section>
  )
}
