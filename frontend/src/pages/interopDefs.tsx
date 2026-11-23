import { useEffect, useId, useState, type ReactNode } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { DataTable } from '../components/DataTable'
import { Modal } from '../components/Modal'
import { PageHeader, RelTime, RowMenu } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { ErrorBox, Field, Loading } from './pageBits'
import { errText } from './pageUtil'
import { useApi, WithNs } from './interopBits'
import { DeleteDialog } from './InteropAdmin'

/// Shared by the rule editor and the DTL editor (M18 phase 3): a JSON document edited by path, class pickers, the property picker,
/// the save/compile result and the test input form.

export const enc = encodeURIComponent
export type Path = (string | number)[]

// biome-ignore lint: the documents are plain JSON trees addressed by path
export const at = (root: any, path: Path) => path.reduce((o, k) => o[k], root)

/// The document being edited. mutate() works on a copy (structuredClone), so React sees every change; dirty = changed since load.
export function useDoc<T>() {
  const [doc, setDoc] = useState<T | null>(null)
  const [dirty, setDirty] = useState(false)
  const load = (d: T | null) => {
    setDoc(d)
    setDirty(false)
  }
  const mutate = (fn: (d: T) => void) => {
    setDoc((p) => {
      if (!p) return p
      const n = structuredClone(p)
      fn(n)
      return n
    })
    setDirty(true)
  }
  return { doc, dirty, load, mutate }
}

/// Edits on lists/objects inside the document, by path.
export function makeOps<T>(mutate: (fn: (d: T) => void) => void) {
  return {
    set: (path: Path, key: string, v: unknown) => mutate((d) => void (at(d, path)[key] = v)),
    add: (path: Path, item: unknown) => mutate((d) => void at(d, path).push(item)),
    del: (path: Path, i: number) => mutate((d) => void at(d, path).splice(i, 1)),
    move: (path: Path, i: number, dir: number) =>
      mutate((d) => {
        const l = at(d, path)
        const j = i + dir
        if (j < 0 || j >= l.length) return
        ;[l[i], l[j]] = [l[j], l[i]]
      }),
  }
}
export type Ops = ReturnType<typeof makeOps>

/// Up / down / delete for one element of a list.
export function RowTools({ i, n, label, ops, path }: { i: number; n: number; label: string; ops: Ops; path: Path }) {
  return (
    <span style={{ display: 'inline-flex', gap: 2, flex: 'none' }}>
      <button type="button" className="iconbtn" aria-label={`Move ${label} up`} title="Move up" disabled={i === 0} onClick={() => ops.move(path, i, -1)}>
        ↑
      </button>
      <button type="button" className="iconbtn" aria-label={`Move ${label} down`} title="Move down" disabled={i === n - 1} onClick={() => ops.move(path, i, 1)}>
        ↓
      </button>
      <button type="button" className="iconbtn" aria-label={`Remove ${label}`} title="Remove" onClick={() => ops.del(path, i)}>
        ✕
      </button>
    </span>
  )
}

/// Text input with a datalist of namespace classes matching what was typed (debounced; needs 2+ characters).
export function ClassInput({ ns, label, value, onChange, disabled, placeholder }: { ns: string; label: string; value: string; onChange: (v: string) => void; disabled?: boolean; placeholder?: string }) {
  const id = useId()
  const [options, setOptions] = useState<string[]>([])
  useEffect(() => {
    if (disabled || value.length < 2 || !/^[A-Za-z0-9.]+$/.test(value)) return
    let live = true
    const t = setTimeout(() => {
      apiFetch<string[]>(`/interop/${enc(ns)}/classes?q=${enc(value)}`)
        .then((l) => live && setOptions(l))
        .catch(() => live && setOptions([]))
    }, 250)
    return () => {
      live = false
      clearTimeout(t)
    }
  }, [ns, value, disabled])
  return (
    <div style={{ flexGrow: 1, minWidth: 200 }}>
      <Field label={label} id={id}>
        <input id={id} className="input mono" list={id + '-l'} value={value} disabled={disabled} placeholder={placeholder} onChange={(e) => onChange(e.target.value)} spellCheck={false} autoComplete="off" />
        <datalist id={id + '-l'}>
          {options.map((o) => (
            <option key={o} value={o} />
          ))}
        </datalist>
      </Field>
    </div>
  )
}

/// Result of Save: the compile errors (the class on the server is unchanged) or nothing.
export function CompileErrors({ errors }: { errors: string[] | null }) {
  if (!errors || errors.length === 0) return null
  return (
    <div className="callout" role="alert" style={{ background: 'var(--danger-soft)', color: 'var(--danger)', flexDirection: 'column', alignItems: 'stretch', gap: 6 }}>
      <strong>Not saved: the class did not compile. The class on the server is unchanged.</strong>
      <pre className="mono" style={{ margin: 0, fontSize: 12.5, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>
        {errors.join('\n')}
      </pre>
    </div>
  )
}

interface Prop {
  path: string
  type: string
  collection: string
  object: number
  depth: number
}

/// Properties of a class (down to 4 levels); choosing one inserts prefix + path. Class metadata only (no data).
export function PropPicker({ ns, cls, prefix, onPick, onClose }: { ns: string; cls: string; prefix: string; onPick: (text: string) => void; onClose: () => void }) {
  const props = useApi<Prop[]>(cls ? `/interop/${enc(ns)}/props?class=${enc(cls)}&depth=4` : null)
  const [filter, setFilter] = useState('')
  const rows = (props.data ?? []).filter((p) => p.path.toLowerCase().includes(filter.toLowerCase()))
  return (
    <Modal title={`Properties of ${cls || '(no class)'}`} onClose={onClose}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
        {!cls && <p className="dim">Give the class first (the field above the expression).</p>}
        <ErrorBox text={props.error} />
        {cls && !props.data && !props.error && <Loading />}
        {props.data && (
          <>
            <input className="input" placeholder="Filter" aria-label="Filter properties" value={filter} onChange={(e) => setFilter(e.target.value)} />
            <div role="list" style={{ maxHeight: '50vh', overflow: 'auto', border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)' }}>
              {rows.map((p) => (
                <button
                  key={p.path}
                  type="button"
                  role="listitem"
                  className="btn btn-ghost"
                  style={{ display: 'flex', width: '100%', justifyContent: 'space-between', borderRadius: 0, fontWeight: 400, minHeight: 34, paddingLeft: 10 + p.depth * 14 }}
                  onClick={() => onPick(prefix + p.path)}
                >
                  <span className="mono">
                    {p.path.split('.').pop()}
                    {p.collection ? '()' : ''}
                  </span>
                  <span className="dim mono" style={{ fontSize: 12 }}>
                    {p.type.replace('%Library.', '')}
                  </span>
                </button>
              ))}
              {rows.length === 0 && <p className="dim" style={{ margin: 10 }}>No property matches.</p>}
            </div>
          </>
        )}
        <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
          <button className="btn" onClick={onClose}>
            Close
          </button>
        </div>
      </div>
    </Modal>
  )
}

export interface TestIn {
  mode: 'message' | 'xml'
  messageId: string
  xml: string
  docClass: string
  source: string
}
export const emptyTest: TestIn = { mode: 'xml', messageId: '', xml: '', docClass: '', source: '' }

/// The request body of a test call from the form.
export const testBody = (t: TestIn, extra: Record<string, unknown> = {}) =>
  JSON.stringify(t.mode === 'message' ? { messageId: t.messageId, ...extra } : { xml: t.xml, docClass: t.docClass, source: t.source, ...extra })

interface MsgRow {
  id: string
  bodyClass: string
  sourceConfigName?: string
  source?: string
  target?: string
}

/// Test input: an existing message of the namespace (its body is read: HCMP_Messages) or pasted XML / HL7 text.
export function TestInput({ ns, value, onChange, docClassLabel, showSource }: { ns: string; value: TestIn; onChange: (v: TestIn) => void; docClassLabel: string; showSource: boolean }) {
  const id = useId()
  const recent = useApi<{ rows: MsgRow[] }>(value.mode === 'message' ? `/interop/${enc(ns)}/messages?pageSize=25&type=Request` : null)
  const set = (p: Partial<TestIn>) => onChange({ ...value, ...p })
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
      <div role="group" aria-label="Test input" style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
        <button type="button" className={value.mode === 'xml' ? 'btn btn-primary' : 'btn'} aria-pressed={value.mode === 'xml'} onClick={() => set({ mode: 'xml' })}>
          Paste message
        </button>
        <button type="button" className={value.mode === 'message' ? 'btn btn-primary' : 'btn'} aria-pressed={value.mode === 'message'} onClick={() => set({ mode: 'message' })}>
          Existing message
        </button>
      </div>
      {value.mode === 'message' ? (
        <>
          <p className="dim" style={{ margin: 0, fontSize: 13 }}>
            Reads the body of a message of this namespace; needs the HCMP_Messages permission. Nothing is sent.
          </p>
          <div style={{ display: 'flex', gap: 12, flexWrap: 'wrap' }}>
            <Field label="Message id" id={id + 'm'}>
              <input id={id + 'm'} className="input mono" inputMode="numeric" value={value.messageId} onChange={(e) => set({ messageId: e.target.value.replace(/\D/g, '') })} style={{ width: 140 }} />
            </Field>
            <Field label="Or pick a recent request" id={id + 'p'} grow>
              <select id={id + 'p'} className="input mono" value="" onChange={(e) => e.target.value && set({ messageId: e.target.value })}>
                <option value="">{recent.data ? `${recent.data.rows.length} recent` : 'Loading…'}</option>
                {(recent.data?.rows ?? []).map((m) => (
                  <option key={m.id} value={m.id}>
                    {m.id} · {m.bodyClass || '(no body)'} · {m.source ?? m.sourceConfigName ?? ''}
                  </option>
                ))}
              </select>
            </Field>
          </div>
        </>
      ) : (
        <>
          <div style={{ display: 'flex', gap: 12, flexWrap: 'wrap' }}>
            <ClassInput ns={ns} label={docClassLabel} value={value.docClass} onChange={(v) => set({ docClass: v })} />
            {showSource && (
              <Field label="Source item (optional)" id={id + 's'} grow>
                <input id={id + 's'} className="input mono" value={value.source} onChange={(e) => set({ source: e.target.value })} />
              </Field>
            )}
          </div>
          <Field label="Message text (XML, or HL7 for EDI classes)" id={id + 'x'}>
            <textarea id={id + 'x'} className="input mono" rows={8} value={value.xml} onChange={(e) => set({ xml: e.target.value })} spellCheck={false} style={{ fontSize: 12.5, height: 'auto', minHeight: 150, padding: 10 }} />
          </Field>
        </>
      )}
    </div>
  )
}

export const pre = { margin: 0, padding: 12, border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)', fontSize: 12.5, overflow: 'auto', maxHeight: 360, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' } as const

/// Section with a heading, used around the editor parts.
export function Section({ title, children, actions }: { title: string; children: ReactNode; actions?: ReactNode }) {
  return (
    <section className="card" style={{ padding: 16, display: 'flex', flexDirection: 'column', gap: 12 }}>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8, flexWrap: 'wrap' }}>
        <h2 style={{ margin: 0, fontSize: 17, fontFamily: 'var(--serif)' }}>{title}</h2>
        {actions}
      </div>
      {children}
    </section>
  )
}

export { errText }

interface Def {
  name: string
  lastModified: string
  description: string
  kind?: string
  target?: string
}

type Kind = 'rules' | 'dtls' | 'bpls' | 'recmaps'
const NEW_LABEL: Record<Kind, string> = { rules: 'New rule…', dtls: 'New transformation…', bpls: 'New process…', recmaps: 'New record map…' }

/// List of rule, DTL, BPL or record map classes with open / new / delete (the editors live at /interop/<kind>/edit?class=...).
export function DefListPage({ kind, title, description, create }: { kind: Kind; title: string; description: string; create: (ns: string, close: () => void, created: (name: string) => void) => ReactNode }) {
  return (
    <>
      <PageHeader breadcrumb={`Interoperability / ${title}`} title={title} description={description} />
      <WithNs>{(ns, picker) => <DefList kind={kind} ns={ns} picker={picker} title={title} create={create} />}</WithNs>
    </>
  )
}

function DefList({ kind, ns, picker, title, create }: { kind: Kind; ns: string; picker: ReactNode; title: string; create: (ns: string, close: () => void, created: (name: string) => void) => ReactNode }) {
  const [system, setSystem] = useState(false)
  const list = useApi<Def[]>(ns ? `/interop/${enc(ns)}/${kind}${system ? '?system=1' : ''}` : null)
  const lock = useLock('HCMP_Config')
  const nav = useNavigate()
  const [adding, setAdding] = useState(false)
  const [del, setDel] = useState<Def | null>(null)
  const open = (name: string) => `/interop/${kind}/edit?class=${enc(name)}`
  return (
    <>
      <div style={{ display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 }}>
        {picker}
        <button className="btn btn-primary" onClick={() => setAdding(true)} {...lock}>
          {NEW_LABEL[kind]}
        </button>
        <button className="btn" onClick={list.reload}>
          Refresh
        </button>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="checkbox" checked={system} onChange={(e) => setSystem(e.target.checked)} />
          Include product classes (read-only)
        </label>
      </div>
      <ErrorBox text={list.error} />
      {!list.data && !list.error && <Loading />}
      {list.data && (
        <DataTable
          columns={[
            { key: 'name', label: 'Name', mono: true, render: (d: Def) => <Link to={open(d.name)} className="mono">{d.name}</Link>, text: (d: Def) => d.name },
            { key: 'lastModified', label: 'Last modified', render: (d: Def) => <RelTime value={d.lastModified} />, text: (d: Def) => d.lastModified },
            ...(kind === 'recmaps' ? [{ key: 'kind' as const, label: 'Kind' }, { key: 'target' as const, label: 'Object class', mono: true }] : []),
            { key: 'description', label: 'Description' },
          ]}
          rows={list.data}
          rowKey={(d) => d.name}
          renderActions={(d) => (
            <RowMenu label={`Actions for ${d.name}`}>
              <button role="menuitem" onClick={() => nav(open(d.name))}>
                Open
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => setDel(d)} disabled={!!lock.disabled} title={lock.title}>
                Delete…
              </button>
            </RowMenu>
          )}
        />
      )}
      {adding && create(ns, () => setAdding(false), (name) => nav(open(name)))}
      {del && (
        <DeleteDialog
          title={`Delete ${del.name}?`}
          consequence={`The class is deleted from ${ns} together with its compiled code. Production items that use it by name (${title}) will fail until another one is chosen. Product classes cannot be deleted.`}
          path={`/interop/${enc(ns)}/${kind}/${enc(del.name)}`}
          label="Delete class"
          onClose={() => setDel(null)}
          onDone={() => {
            setDel(null)
            list.reload()
          }}
        />
      )}
    </>
  )
}
