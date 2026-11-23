import { useState, type ReactNode } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader, RowMenu } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { ErrorBox, Field, H2, Loading, Tabs } from './pageBits'
import { errText } from './pageUtil'
import { useApi, WithNs } from './interopBits'
import { DeleteDialog, FormDialog } from './InteropAdmin'
import { Section, pre } from './interopDefs'

/// M18 phase 5: EDI schema browser (HL7 v2, X12, ASTM), HL7 / DICOM message views (also used by the Message Viewer) and the DICOM
/// association contexts. Reads need HCMP_View, import / delete / DICOM edits HCMP_Config.

const enc = encodeURIComponent
const bar = { display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 } as const
const area = { fontSize: 12.5, height: 'auto', minHeight: 150, padding: 10 } as const

// ------------------------------------------------------------------ HL7 message view

export interface Hl7Field {
  n: number
  name: string
  description: string
  type: string
  required: string
  value: string
}
export interface Hl7Seg {
  name: string
  inStructure: boolean
  fields: Hl7Field[]
}
export interface Hl7Doc {
  docType: string
  segmentCount: number
  truncated: boolean
  segments: Hl7Seg[]
}

const REQ: Record<string, string> = { R: 'required', O: 'optional', B: 'backward compatibility', C: 'conditional', X: 'not used', W: 'withdrawn' }

/// An HL7 v2 message segment by segment. Every field has a tooltip (name, description, data type, usage) and the same text for
/// assistive technology; segments that the DocType structure does not contain are flagged.
export function Hl7View({ doc }: { doc: Hl7Doc }) {
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
      <p className="dim" style={{ margin: 0, fontSize: 13 }}>
        DocType <span className="mono">{doc.docType || '(unknown)'}</span>, {doc.segmentCount} segments{doc.truncated ? ' (first 400 shown)' : ''}. Hover or focus a field for its description.
      </p>
      {doc.segments.map((s, i) => (
        <div key={i} className="card" style={{ padding: 10 }}>
          <div style={{ display: 'flex', gap: 8, alignItems: 'baseline' }}>
            <strong className="mono">{s.name}</strong>
            {!s.inStructure && <span style={{ color: 'var(--danger)', fontSize: 12.5 }}>not in {doc.docType || 'the'} structure</span>}
          </div>
          <dl style={{ display: 'grid', gridTemplateColumns: 'minmax(120px, auto) 1fr', gap: '3px 14px', margin: '6px 0 0', fontSize: 13 }}>
            {s.fields.map((f) => {
              const tip = `${s.name}-${f.n} ${f.name || 'field'}${f.description ? ': ' + f.description : ''}${f.type ? ' (' + f.type + (f.required ? ', ' + (REQ[f.required] ?? f.required) : '') + ')' : ''}`
              return (
                <div key={f.n} style={{ display: 'contents' }}>
                  <dt className="dim mono" title={tip} tabIndex={0} aria-label={tip} style={{ cursor: 'help' }}>
                    {s.name}-{f.n}
                    {f.name ? ` ${f.name}` : ''}
                  </dt>
                  <dd className="mono" style={{ margin: 0, minWidth: 0, overflowWrap: 'anywhere' }} title={tip}>
                    {f.value}
                  </dd>
                </div>
              )
            })}
          </dl>
        </div>
      ))}
    </div>
  )
}

// ------------------------------------------------------------------ DICOM dataset view

export interface DicomEl {
  tag: string
  vr: string
  name: string
  value: string
  items?: DicomEl[]
}
export interface DicomDoc {
  sourceAET: string
  destinationAET: string
  commandSet: DicomEl[]
  dataSet: DicomEl[]
  error?: string
}

function Els({ rows, depth = 0 }: { rows: DicomEl[]; depth?: number }) {
  return (
    <>
      {rows.map((e, i) => (
        <div key={`${e.tag}${i}`} style={{ display: 'contents' }}>
          <dt className="dim mono" style={{ paddingLeft: depth * 16 }}>
            {e.tag} {e.vr}
          </dt>
          <dd style={{ margin: 0, minWidth: 0, overflowWrap: 'anywhere' }}>
            <span className="mono">{e.name || '—'}</span> <span className="mono">{e.value}</span>
          </dd>
          {e.items && <Els rows={e.items} depth={depth + 1} />}
        </div>
      ))}
    </>
  )
}

/// The command set and dataset of a DICOM document as an element list (read-only).
export function DicomView({ doc }: { doc: DicomDoc }) {
  const grid = { display: 'grid', gridTemplateColumns: 'minmax(150px, auto) 1fr', gap: '3px 14px', margin: 0, fontSize: 13 } as const
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
      <ErrorBox text={doc.error} />
      <p className="dim" style={{ margin: 0, fontSize: 13 }}>
        Source AET <span className="mono">{doc.sourceAET || '—'}</span>, destination AET <span className="mono">{doc.destinationAET || '—'}</span>
      </p>
      {doc.commandSet.length > 0 && (
        <>
          <H2>Command set</H2>
          <dl style={grid}>
            <Els rows={doc.commandSet} />
          </dl>
        </>
      )}
      <H2>Dataset ({doc.dataSet.length} elements)</H2>
      {doc.dataSet.length === 0 ? (
        <p className="dim">No dataset elements (the document carries no data, or only pixel data).</p>
      ) : (
        <dl style={grid}>
          <Els rows={doc.dataSet} />
        </dl>
      )}
    </div>
  )
}

// ------------------------------------------------------------------ schema browser

interface Std {
  standard: string
  categories: { name: string; description: string; standard: boolean; base: string }[]
}
interface Cat {
  standard: string
  category: string
  isStandard: boolean
  base: string
  description: string
  messageTypes: { name: string; description: string }[]
  structures: { name: string; description: string }[]
  segments: { name: string; description: string }[]
  dataStructures: { name: string; description: string }[]
}
interface Node {
  name: string
  repeating: boolean
  optional: boolean
  type: string
  children?: Node[]
}
interface El {
  n: number
  name: string
  repeating: boolean
  description: string
  required: string
  type: string
  typeIsStructure: boolean
  values: string
}

export function InteropSchemasPage() {
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / EDI Schemas"
        title="EDI Schemas"
        description="HL7 v2, X12 and ASTM schema categories installed in a namespace: message types, structures, segments and fields. EDIFACT documents use the X12 schema store. Standard categories are read-only; custom ones can be imported and deleted."
      />
      <WithNs>{(ns, picker) => <Schemas ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function Schemas({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Config')
  const all = useApi<Std[]>(`/interop/${enc(ns)}/schemas`)
  const [std, setStd] = useState('HL7')
  const [cat, setCat] = useState('')
  const [importing, setImporting] = useState(false)
  const [del, setDel] = useState(false)
  const cats = all.data?.find((s) => s.standard === std)?.categories ?? []
  const cur = cats.find((c) => c.name === cat) ?? null
  return (
    <>
      <div style={bar}>
        {picker}
        <Field label="Standard" id="sc-std">
          <select id="sc-std" className="input" value={std} onChange={(e) => { setStd(e.target.value); setCat('') }}>
            <option value="HL7">HL7 v2</option>
            <option value="X12">X12 / EDIFACT</option>
            <option value="ASTM">ASTM</option>
          </select>
        </Field>
        <Field label="Category" id="sc-cat">
          <select id="sc-cat" className="input mono" value={cat} onChange={(e) => setCat(e.target.value)}>
            <option value="">Choose…</option>
            {cats.map((c) => (
              <option key={c.name} value={c.name}>
                {c.name}
                {c.standard ? '' : ' (custom)'}
              </option>
            ))}
          </select>
        </Field>
        <button className="btn btn-primary" onClick={() => setImporting(true)} {...lock}>
          Import schema…
        </button>
        {cur && !cur.standard && (
          <button className="btn" onClick={() => setDel(true)} disabled={!!lock.disabled} title={lock.title}>
            Delete category…
          </button>
        )}
      </div>
      <ErrorBox text={all.error} />
      {!all.data && !all.error && <Loading />}
      {cur && <CategoryView key={`${std}/${cat}`} ns={ns} std={std} cat={cat} />}
      {!cur && all.data && <p className="dim">{cats.length} categories. Choose one to browse it.</p>}
      {std === 'HL7' && <CheckMessage ns={ns} />}
      {importing && <ImportDialog ns={ns} std={std} onClose={() => setImporting(false)} onDone={(c) => { setImporting(false); all.reload(); setCat(c) }} />}
      {del && cur && (
        <DeleteDialog
          title={`Delete schema category ${cur.name}?`}
          consequence="The custom category is removed from this namespace. Messages with that DocType can no longer be parsed against it."
          path={`/interop/${enc(ns)}/schemas/${std}/${enc(cur.name)}`}
          label="Delete category"
          onClose={() => setDel(false)}
          onDone={() => { setDel(false); setCat(''); all.reload() }}
        />
      )}
    </>
  )
}

type Kind = 'types' | 'structures' | 'segments' | 'datastructures'

function CategoryView({ ns, std, cat }: { ns: string; std: string; cat: string }) {
  const d = useApi<Cat>(`/interop/${enc(ns)}/schemas/${std}/${enc(cat)}`)
  const [kind, setKind] = useState<Kind>(std === 'HL7' ? 'types' : 'structures')
  const [pick, setPick] = useState<{ kind: Kind; name: string } | null>(null)
  if (d.error) return <ErrorBox text={d.error} />
  if (!d.data) return <Loading />
  const c = d.data
  const lists: Record<Kind, { name: string; description: string }[]> = { types: c.messageTypes, structures: c.structures, segments: c.segments, datastructures: c.dataStructures }
  const items: [Kind, string][] = [
    ...(std === 'HL7' ? ([['types', `Message types (${c.messageTypes.length})`]] as [Kind, string][]) : []),
    ['structures', `${std === 'HL7' ? 'Message structures' : 'Document structures'} (${c.structures.length})`],
    ['segments', `Segments (${c.segments.length})`],
    ...(std === 'ASTM' ? [] : ([['datastructures', `${std === 'X12' ? 'Composites' : 'Data structures'} (${c.dataStructures.length})`]] as [Kind, string][])),
  ]
  return (
    <Section title={`${c.category}${c.isStandard ? '' : ' (custom)'}`}>
      <p className="dim" style={{ margin: 0, fontSize: 13 }}>
        {c.description || '—'}
        {c.base ? ` · based on ${c.base}` : ''}
      </p>
      <Tabs value={kind} onChange={(k) => { setKind(k); setPick(null) }} items={items} />
      {pick && <ElementPanel key={`${pick.kind}/${pick.name}`} ns={ns} std={std} cat={cat} kind={pick.kind} name={pick.name} onPick={(k, n) => { setKind(k); setPick({ kind: k, name: n }) }} />}
      <DataTable
        columns={[
          { key: 'name', label: 'Name', mono: true, render: (r) => <button className="btn btn-ghost mono" style={{ padding: '0 6px', minHeight: 28, height: 28 }} onClick={() => setPick({ kind, name: r.name })}>{r.name}</button>, text: (r) => r.name },
          { key: 'description', label: 'Description' },
        ]}
        rows={lists[kind]}
        rowKey={(r) => r.name}
      />
    </Section>
  )
}

function Tree({ nodes, cat, onSeg }: { nodes: Node[]; cat: string; onSeg: (name: string) => void }) {
  return (
    <ul style={{ margin: 0, paddingLeft: 18, listStyle: 'none', display: 'flex', flexDirection: 'column', gap: 3 }}>
      {nodes.map((n, i) => (
        <li key={i}>
          {n.children ? (
            <span className="mono">
              {n.name}
              {n.repeating ? ' (repeating)' : ''}
              {n.optional ? ' (optional)' : ''}
              {' group'}
            </span>
          ) : (
            <button className="btn btn-ghost mono" style={{ padding: '0 6px', minHeight: 26, height: 26 }} onClick={() => onSeg(n.name.replace(/[!=].*$/, ''))} title={`Fields of ${n.name} in ${cat}`}>
              {n.name}
            </button>
          )}
          {!n.children && <span className="dim" style={{ fontSize: 12.5 }}>{n.repeating ? ' repeating' : ''}{n.optional ? ' optional' : ' required'}</span>}
          {n.children && <Tree nodes={n.children} cat={cat} onSeg={onSeg} />}
        </li>
      ))}
    </ul>
  )
}

function ElementPanel({ ns, std, cat, kind, name, onPick }: { ns: string; std: string; cat: string; kind: Kind; name: string; onPick: (k: Kind, n: string) => void }) {
  const path = `/interop/${enc(ns)}/schemas/${std}/${enc(cat)}/${kind === 'types' ? 'structures' : kind}/${enc(name)}`
  const d = useApi<{ items?: Node[]; fields?: El[] }>(path)
  // a message type name is not always a structure name: HL7 types resolve through the structure of the same name here
  const seg = (n: string) => onPick('segments', n)
  return (
    <div className="card" style={{ padding: 12, display: 'flex', flexDirection: 'column', gap: 8 }}>
      <H2>{name}</H2>
      <ErrorBox text={d.error} />
      {!d.data && !d.error && <Loading />}
      {d.data?.items && <Tree nodes={d.data.items} cat={cat} onSeg={seg} />}
      {d.data?.fields && (
        <DataTable
          columns={[
            { key: 'n', label: '#', mono: true },
            { key: 'name', label: 'Name', render: (f: El) => <span className="mono">{f.name || '—'}{f.repeating ? ' ()' : ''}</span>, text: (f) => f.name },
            { key: 'description', label: 'Description' },
            { key: 'type', label: 'Type', mono: true, render: (f: El) => (f.typeIsStructure && std !== 'ASTM' ? <button className="btn btn-ghost mono" style={{ padding: '0 6px', minHeight: 26, height: 26 }} onClick={() => onPick('datastructures', f.type)}>{f.type}</button> : <span className="mono">{f.type}</span>), text: (f) => f.type },
            { key: 'required', label: 'Usage', render: (f: El) => <span title={REQ[f.required] ?? ''}>{f.required || '—'}</span>, text: (f) => f.required },
            { key: 'values', label: 'Allowed values', mono: true },
          ]}
          rows={d.data.fields}
          rowKey={(f) => String(f.n)}
        />
      )}
    </div>
  )
}

function ImportDialog({ ns, std, onClose, onDone }: { ns: string; std: string; onClose: () => void; onDone: (cat: string) => void }) {
  const [xml, setXml] = useState('')
  return (
    <FormDialog
      title={`Import a custom ${std} schema`}
      onClose={onClose}
      valid={!!xml.trim()}
      label="Import schema"
      save={async () => {
        const r = await apiFetch<{ imported: string }>(`/interop/${enc(ns)}/schemas/${std}/import`, { method: 'POST', body: JSON.stringify({ xml }) })
        onDone(r.imported)
      }}
    >
      <p className="dim" style={{ margin: 0, fontSize: 13 }}>
        The schema XML (<span className="mono">&lt;Category name=&quot;...&quot;&gt;</span>, as exported by the product). A category of the same name is replaced; standard categories cannot be overwritten.
      </p>
      <input type="file" accept=".xml,text/xml,application/xml" aria-label="Schema XML file" onChange={(e) => e.target.files?.[0]?.text().then(setXml)} />
      <Field label="Schema XML" id="sc-xml">
        <textarea id="sc-xml" className="input mono" rows={10} value={xml} onChange={(e) => setXml(e.target.value)} spellCheck={false} style={area} />
      </Field>
    </FormDialog>
  )
}

/// Paste an HL7 message and see it segment by segment against a DocType (nothing is stored).
function CheckMessage({ ns }: { ns: string }) {
  const [text, setText] = useState('')
  const [docType, setDocType] = useState('')
  const [res, setRes] = useState<Hl7Doc | null>(null)
  const [err, setErr] = useState<string | null>(null)
  return (
    <Section title="Check a message against its DocType">
      <Field label="HL7 message (segments on separate lines)" id="ck-text">
        <textarea id="ck-text" className="input mono" rows={6} value={text} onChange={(e) => setText(e.target.value)} spellCheck={false} style={area} />
      </Field>
      <div style={bar}>
        <Field label="DocType (optional, e.g. 2.5:ADT_A01; otherwise from MSH-9 and MSH-12)" id="ck-dt" grow>
          <input id="ck-dt" className="input mono" value={docType} onChange={(e) => setDocType(e.target.value)} />
        </Field>
        <button
          className="btn btn-primary"
          disabled={!text.trim()}
          onClick={async () => {
            setErr(null)
            try {
              setRes(await apiFetch<Hl7Doc>(`/interop/${enc(ns)}/schemas/render`, { method: 'POST', body: JSON.stringify({ text, docType }) }))
            } catch (e) {
              setRes(null)
              setErr(errText(e))
            }
          }}
        >
          Check
        </button>
      </div>
      <ErrorBox text={err} />
      {res && <Hl7View doc={res} />}
    </Section>
  )
}

// ------------------------------------------------------------------ DICOM association contexts

interface Assoc {
  id: string
  name: string
  callingAET: string
  calledAET: string
  description: string
  contexts: { abstractSyntax: string; transferSyntaxes: string[] }[]
}

export function InteropDicomPage() {
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / DICOM"
        title="DICOM Settings"
        description="Association contexts: the AE title pair of a DICOM peer and the presentation contexts (abstract syntax plus transfer syntaxes) it may negotiate. The DICOM dictionary and live associations are not part of this page."
      />
      <WithNs>{(ns, picker) => <Assocs ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function Assocs({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Config')
  const list = useApi<Assoc[]>(`/interop/${enc(ns)}/dicom/associations`)
  const [edit, setEdit] = useState<Assoc | 'new' | null>(null)
  const [del, setDel] = useState<Assoc | null>(null)
  return (
    <>
      <div style={bar}>
        {picker}
        <button className="btn btn-primary" onClick={() => setEdit('new')} {...lock}>
          New association context…
        </button>
      </div>
      <ErrorBox text={list.error} />
      {!list.data && !list.error && <Loading />}
      {list.data && (
        <DataTable
          columns={[
            { key: 'callingAET', label: 'Calling AET', mono: true },
            { key: 'calledAET', label: 'Called AET', mono: true },
            { key: 'name', label: 'Name' },
            { key: 'contexts', label: 'Presentation contexts', render: (a: Assoc) => <span>{a.contexts.length}</span>, text: (a) => String(a.contexts.length) },
            { key: 'description', label: 'Description' },
          ]}
          rows={list.data}
          rowKey={(a) => a.id}
          renderActions={(a) => (
            <RowMenu label={`Actions for ${a.callingAET} to ${a.calledAET}`}>
              <button role="menuitem" onClick={() => setEdit(a)} disabled={!!lock.disabled} title={lock.title}>
                Edit…
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => setDel(a)} disabled={!!lock.disabled} title={lock.title}>
                Delete…
              </button>
            </RowMenu>
          )}
        />
      )}
      {edit && <AssocDialog ns={ns} a={edit === 'new' ? null : edit} onClose={() => setEdit(null)} onSaved={() => { setEdit(null); list.reload() }} />}
      {del && (
        <DeleteDialog
          title={`Delete the association context ${del.callingAET} to ${del.calledAET}?`}
          consequence="DICOM services and operations that negotiate with this AE title pair fall back to their defaults."
          path={`/interop/${enc(ns)}/dicom/associations/${enc(del.id)}`}
          label="Delete context"
          onClose={() => setDel(null)}
          onDone={() => { setDel(null); list.reload() }}
        />
      )}
    </>
  )
}

function AssocDialog({ ns, a, onClose, onSaved }: { ns: string; a: Assoc | null; onClose: () => void; onSaved: () => void }) {
  const [f, setF] = useState({ callingAET: a?.callingAET ?? '', calledAET: a?.calledAET ?? '', name: a?.name ?? '', description: a?.description ?? '' })
  // one line per presentation context: abstract syntax UID, then its transfer syntax UIDs separated by commas
  const [lines, setLines] = useState((a?.contexts ?? []).map((c) => [c.abstractSyntax, ...c.transferSyntaxes].join(', ')).join('\n'))
  const set = (k: keyof typeof f) => (e: { target: { value: string } }) => setF({ ...f, [k]: e.target.value })
  return (
    <FormDialog
      title={a ? `Edit ${a.callingAET} to ${a.calledAET}` : 'New association context'}
      onClose={onClose}
      valid={!!f.callingAET.trim() && !!f.calledAET.trim()}
      label="Save context"
      save={async () => {
        const contexts = lines
          .split('\n')
          .map((l) => l.split(',').map((x) => x.trim()).filter(Boolean))
          .filter((p) => p.length)
          .map((p) => ({ abstractSyntax: p[0], transferSyntaxes: p.slice(1) }))
        await apiFetch(`/interop/${enc(ns)}/dicom/associations${a ? `/${enc(a.id)}` : ''}`, { method: a ? 'PUT' : 'POST', body: JSON.stringify({ ...f, contexts }) })
        onSaved()
      }}
    >
      <Field label="Calling AE title (max 16)" id="da-cg">
        <input id="da-cg" className="input mono" value={f.callingAET} onChange={set('callingAET')} disabled={!!a} maxLength={16} />
      </Field>
      <Field label="Called AE title (max 16)" id="da-cd">
        <input id="da-cd" className="input mono" value={f.calledAET} onChange={set('calledAET')} disabled={!!a} maxLength={16} />
      </Field>
      <Field label="Name" id="da-n">
        <input id="da-n" className="input" value={f.name} onChange={set('name')} />
      </Field>
      <Field label="Description" id="da-d">
        <input id="da-d" className="input" value={f.description} onChange={set('description')} />
      </Field>
      <Field label="Presentation contexts: one per line, abstract syntax UID then transfer syntax UIDs, comma separated" id="da-pc">
        <textarea id="da-pc" className="input mono" rows={5} value={lines} onChange={(e) => setLines(e.target.value)} spellCheck={false} style={area} />
      </Field>
      <pre className="mono" style={{ ...pre, maxHeight: 80 }} aria-hidden="true">{'1.2.840.10008.5.1.4.1.1.2, 1.2.840.10008.1.2, 1.2.840.10008.1.2.1'}</pre>
    </FormDialog>
  )
}
