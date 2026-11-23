import { useState, type ReactNode } from 'react'
import { ConfirmDialog } from '../components/ConfirmDialog'
import { DataTable } from '../components/DataTable'
import { notify } from '../components/Notice'
import { PageHeader, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { ErrorBox, Field, Tabs } from './pageBits'
import { useApi, WithNs } from './interopBits'
import { ClassInput, Section, enc, errText, pre } from './interopDefs'

/// Interoperability -> Deployment (M18 phase 4; Ens.Deployment.*): export a production deployment package (production classes you choose,
/// optionally the production class and its settings) as XML text, and deploy a package (pasted or read from a file): preview what it
/// would add / replace, then apply with a confirmation. The apply result carries the log and the ROLLBACK package (deploy it to undo).
/// Needs HCMP_Config. Everything is text in the browser: nothing is stored on the server.

interface Export {
  xml: string
  project: string
  production: string
  items: string[]
  size: number
}
interface Item {
  name: string
  type: string
  exists: number
  action: string
  settings: number
  productionClass: number
}
interface Preview {
  production: string
  running: number
  sameNamespace: number
  source: Record<string, string>
  target: Record<string, string>
  items: Item[]
}
interface Applied {
  ok: number
  error: string
  log: string
  rollbackXml: string
}

const row = { display: 'flex', gap: 10, flexWrap: 'wrap', alignItems: 'flex-end' } as const

function download(name: string, text: string) {
  const a = document.createElement('a')
  a.href = URL.createObjectURL(new Blob([text], { type: 'application/xml' }))
  a.download = name
  a.click()
  URL.revokeObjectURL(a.href)
}

export function InteropDeployPage() {
  const [tab, setTab] = useState<'export' | 'deploy'>('export')
  const [pack, setPack] = useState('')
  return (
    <>
      <PageHeader breadcrumb="Interoperability / Deployment" title="Deployment" description="Export a production's classes and settings as a deployment package, or deploy a package into a namespace: preview first, then apply. Applying makes a rollback package." />
      <WithNs>
        {(ns, picker) => (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <div style={row}>{picker}</div>
            <Tabs value={tab} onChange={setTab} items={[['export', 'Export package'], ['deploy', 'Deploy package']]} />
            {tab === 'export' ? (
              <ExportPanel ns={ns} onDeploy={(x) => { setPack(x); setTab('deploy') }} />
            ) : (
              <DeployPanel ns={ns} pack={pack} setPack={setPack} />
            )}
          </div>
        )}
      </WithNs>
    </>
  )
}

function ExportPanel({ ns, onDeploy }: { ns: string; onDeploy: (xml: string) => void }) {
  const lock = useLock('HCMP_Config')
  const prods = useApi<{ name: string }[]>(`/interop/${enc(ns)}/productions`)
  const [f, setF] = useState({ production: '', project: '', comments: '', productionClass: false, settings: true })
  const [classes, setClasses] = useState<string[]>([])
  const [cls, setCls] = useState('')
  const [res, setRes] = useState<Export | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const production = f.production || prods.data?.[0]?.name || ''
  const run = async () => {
    setBusy(true)
    setError(null)
    setRes(null)
    try {
      setRes(await apiFetch<Export>(`/interop/${enc(ns)}/deploy/export`, { method: 'POST', body: JSON.stringify({ ...f, production, classes }) }))
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }
  return (
    <Section title="Export a deployment package">
      <div style={row}>
        <Field label="Production" id="dp-prod">
          <select id="dp-prod" className="input mono" value={production} onChange={(e) => setF({ ...f, production: e.target.value })}>
            {(prods.data ?? []).map((p) => (
              <option key={p.name} value={p.name}>
                {p.name}
              </option>
            ))}
          </select>
        </Field>
        <Field label="Package name (30 characters at most)" id="dp-proj">
          <input id="dp-proj" className="input mono" value={f.project} placeholder="HCMPDeploy" maxLength={30} onChange={(e) => setF({ ...f, project: e.target.value })} />
        </Field>
      </div>
      <div style={{ display: 'flex', gap: 18, flexWrap: 'wrap' }}>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="checkbox" checked={f.settings} onChange={(e) => setF({ ...f, settings: e.target.checked })} />
          Include the production settings (items and their settings)
        </label>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="checkbox" checked={f.productionClass} onChange={(e) => setF({ ...f, productionClass: e.target.checked })} />
          Include the production class
        </label>
      </div>
      <form
        style={row}
        onSubmit={(e) => {
          e.preventDefault()
          if (cls && !classes.includes(cls)) setClasses([...classes, cls])
          setCls('')
        }}
      >
        <ClassInput ns={ns} label="Extra classes to include (message classes, processes, rules, DTLs ...)" value={cls} onChange={setCls} />
        <button className="btn" type="submit" disabled={!cls}>
          Add class
        </button>
      </form>
      {classes.length > 0 && (
        <ul style={{ margin: 0, padding: 0, listStyle: 'none', display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          {classes.map((c) => (
            <li key={c} className="mono" style={{ display: 'inline-flex', gap: 6, alignItems: 'center', border: '1px solid var(--border)', borderRadius: 999, padding: '2px 4px 2px 10px', fontSize: 13 }}>
              {c}
              <button type="button" className="iconbtn" aria-label={`Remove ${c}`} onClick={() => setClasses(classes.filter((x) => x !== c))}>
                ✕
              </button>
            </li>
          ))}
        </ul>
      )}
      <Field label="Comments (kept in the package notes)" id="dp-com">
        <input id="dp-com" className="input" value={f.comments} onChange={(e) => setF({ ...f, comments: e.target.value })} />
      </Field>
      <div style={row}>
        <button className="btn btn-primary" onClick={run} disabled={busy || !production || (!f.settings && !f.productionClass && classes.length === 0) || !!lock.disabled} title={lock.title}>
          {busy ? 'Exporting…' : 'Export package'}
        </button>
      </div>
      <ErrorBox text={error} />
      {res && (
        <>
          <div style={row}>
            <StatusPill tone="success">{res.items.length} item(s), {Math.round(res.size / 1024) || 1} KB</StatusPill>
            <button className="btn btn-primary" onClick={() => download(`${res.project}.xml`, res.xml)}>
              Download XML
            </button>
            <button className="btn" onClick={() => onDeploy(res.xml)}>
              Use in Deploy
            </button>
          </div>
          <p className="mono dim" style={{ margin: 0, fontSize: 12.5 }}>{res.items.join(', ')}</p>
          <label htmlFor="dp-xml" className="dim" style={{ fontSize: 13 }}>
            Package text
          </label>
          <textarea id="dp-xml" className="input mono" readOnly rows={8} value={res.xml} style={{ ...pre, height: 'auto', minHeight: 140 }} />
        </>
      )}
    </Section>
  )
}

function DeployPanel({ ns, pack, setPack }: { ns: string; pack: string; setPack: (x: string) => void }) {
  const lock = useLock('HCMP_Config')
  const [pv, setPv] = useState<Preview | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [confirm, setConfirm] = useState(false)
  const [allowSame, setAllowSame] = useState(false)
  const [applying, setApplying] = useState(false)
  const [applyError, setApplyError] = useState<string | null>(null)
  const [done, setDone] = useState<Applied | null>(null)
  const preview = async () => {
    setBusy(true)
    setError(null)
    setPv(null)
    setDone(null)
    try {
      setPv(await apiFetch<Preview>(`/interop/${enc(ns)}/deploy/preview`, { method: 'POST', body: JSON.stringify({ xml: pack }) }))
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }
  const apply = async () => {
    setApplying(true)
    setApplyError(null)
    try {
      const r = await apiFetch<Applied>(`/interop/${enc(ns)}/deploy/apply`, { method: 'POST', body: JSON.stringify({ xml: pack, allowSame }) })
      setDone(r)
      setConfirm(false)
      if (!r.ok) notify(r.error || 'The deployment failed', 'Deployment failed', 'error')
    } catch (e) {
      setApplyError(errText(e))
    } finally {
      setApplying(false)
    }
  }
  const adds = pv?.items.filter((i) => i.action === 'add').length ?? 0
  const repl = pv?.items.filter((i) => i.action === 'replace').length ?? 0
  const sett = pv?.items.some((i) => i.action === 'settings')
  const info = (rec: Record<string, string>): ReactNode => (
    <span className="mono" style={{ fontSize: 12.5 }}>
      {rec.Machine}/{rec.Instance} {rec.Namespace}
      {rec.Production ? ` (${rec.Production})` : ''} {rec.Username ? `by ${rec.Username}` : ''}
    </span>
  )
  return (
    <>
      <Section title="Deploy a package">
        <p className="dim" style={{ margin: 0, fontSize: 13 }}>
          Paste the package XML or choose its file. Preview shows what it would do; nothing changes until you apply.
        </p>
        <Field label="Package file" id="dp-file">
          <input
            id="dp-file"
            type="file"
            accept=".xml,text/xml,application/xml"
            onChange={async (e) => {
              const file = e.target.files?.[0]
              if (file) {
                setPack(await file.text())
                setPv(null)
                setDone(null)
              }
            }}
          />
        </Field>
        <Field label="Package text (XML)" id="dp-paste">
          <textarea id="dp-paste" className="input mono" rows={8} value={pack} onChange={(e) => { setPack(e.target.value); setPv(null) }} spellCheck={false} style={{ fontSize: 12.5, height: 'auto', minHeight: 140, padding: 10 }} />
        </Field>
        <div style={row}>
          <button className="btn btn-primary" onClick={preview} disabled={busy || !pack.trim() || !!lock.disabled} title={lock.title}>
            {busy ? 'Reading…' : 'Preview'}
          </button>
        </div>
        <ErrorBox text={error} />
      </Section>
      {pv && (
        <Section
          title="Deployment preview"
          actions={
            <button className="btn btn-primary" onClick={() => { setApplyError(null); setConfirm(true) }} disabled={!!lock.disabled || pv.items.length === 0} title={lock.title}>
              Deploy…
            </button>
          }
        >
          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
            <StatusPill tone="success">{adds} to add</StatusPill>
            <StatusPill tone={repl ? 'warning' : 'neutral'}>{repl} to replace</StatusPill>
            {sett && <StatusPill tone="warning">production settings change</StatusPill>}
            {pv.running ? <StatusPill tone="warning">production {pv.production} is running</StatusPill> : null}
            {pv.sameNamespace ? <StatusPill tone="warning">same namespace as the package source</StatusPill> : null}
          </div>
          <p style={{ margin: 0, fontSize: 14 }}>
            From {info(pv.source)} to {info(pv.target)}. Target production: <span className="mono">{pv.production}</span>
          </p>
          <DataTable
            columns={[
              { key: 'name', label: 'Item', mono: true },
              { key: 'type', label: 'Type' },
              { key: 'action', label: 'What happens', render: (i: Item) => <StatusPill tone={i.action === 'add' ? 'success' : 'warning'}>{i.action === 'settings' ? 'settings applied' : i.action}</StatusPill>, text: (i: Item) => i.action },
            ]}
            rows={pv.items}
            rowKey={(i) => i.name + i.type}
          />
        </Section>
      )}
      {done && (
        <Section title={done.ok ? 'Deployed' : 'Deployment failed'}>
          {done.ok ? (
            <div className="callout" role="status">The package was applied. The rollback package below undoes it: deploy it here to roll back.</div>
          ) : (
            <div className="callout" role="alert" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>{done.error || 'The deployment did not complete (see the log). Changes were reverted automatically where possible.'}</div>
          )}
          {done.rollbackXml && (
            <div style={row}>
              <button className="btn btn-primary" onClick={() => download('rollback.xml', done.rollbackXml)}>
                Download rollback package
              </button>
              <button className="btn" onClick={() => { setPack(done.rollbackXml); setPv(null); setDone(null) }}>
                Load rollback into the box above
              </button>
            </div>
          )}
          <label htmlFor="dp-log" className="dim" style={{ fontSize: 13 }}>
            Deployment log
          </label>
          <textarea id="dp-log" className="input mono" readOnly rows={10} value={done.log} style={{ ...pre, height: 'auto', minHeight: 160 }} />
        </Section>
      )}
      {confirm && pv && (
        <ConfirmDialog
          title="Deploy this package?"
          consequence={
            <>
              Deploying changes namespace <strong>{ns}</strong>: {adds} class(es) are added, {repl} replaced and recompiled{sett ? ', and the production settings of ' + pv.production + ' are changed' : ''}.
              {pv.running ? ` The production ${pv.production} is running: items are disabled and re-enabled around the change, and the production may need an Update afterwards.` : ''} A rollback package is made and shown afterwards; if a step fails the product tries to revert automatically.
            </>
          }
          confirmLabel="Deploy"
          busy={applying}
          disabled={!!pv.sameNamespace && !allowSame}
          disabledTitle="Tick the box to deploy into the namespace the package came from"
          error={applyError}
          onClose={() => setConfirm(false)}
          onConfirm={apply}
        >
          {pv.sameNamespace ? (
            <label style={{ display: 'flex', gap: 8, alignItems: 'center', fontSize: 14 }}>
              <input type="checkbox" checked={allowSame} onChange={(e) => setAllowSame(e.target.checked)} />
              Deploy into the namespace the package came from (normally refused)
            </label>
          ) : null}
        </ConfirmDialog>
      )}
    </>
  )
}
