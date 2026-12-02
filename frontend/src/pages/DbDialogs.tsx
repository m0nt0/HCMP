import { useEffect, useState } from 'react'
import { ConfirmDialog } from '../components/ConfirmDialog'
import { InfoIcon } from '../components/icons'
import { notify } from '../components/Notice'
import { invalidateRefs } from '../components/RefInput'
import { apiFetch } from '../lib/apiClient'
import { errText } from './pageUtil'

interface Plan {
  databases: { name: string; directory: string; role: string; action: 'delete' | 'keep'; reason: string; server?: string }[]
  applications: string[]
  roles: string[]
}

const Warn = ({ children }: { children: React.ReactNode }) => (
  <div className="callout" role="alert" style={{ background: 'var(--warning-soft)', color: 'var(--text)' }}>
    <InfoIcon />
    <span>{children}</span>
  </div>
)

/// Namespace delete: choose "only the namespace" or "everything linked", then two confirmations; the second shows the exact list
/// (GET /namespaces/:name/delete-plan, the same plan the backend then executes).
export function NamespaceDeleteDialog({ name, onClose, onDone }: { name: string; onClose: () => void; onDone: () => void }) {
  const [linked, setLinked] = useState(false)
  const [plan, setPlan] = useState<Plan | null>(null)
  const [step, setStep] = useState<1 | 2>(1)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const q = encodeURIComponent(name)

  const next = async () => {
    setBusy(true)
    setError('')
    try {
      setPlan(await apiFetch<Plan>(`/namespaces/${q}/delete-plan`))
      setStep(2)
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }
  const run = async () => {
    setBusy(true)
    setError('')
    try {
      const r = await apiFetch<{ removed?: string[]; failed?: string[] }>(`/namespaces/${q}${linked ? '?linked=1' : ''}`, { method: 'DELETE' })
      invalidateRefs()
      onDone()
      notify(`Namespace ${name} deleted${r.removed?.length ? ': ' + r.removed.join('; ') : ''}${r.failed?.length ? '. Failed: ' + r.failed.join('; ') : ''}`, 'Namespaces', r.failed?.length ? 'error' : 'info')
      onClose()
    } catch (e) {
      setError(errText(e))
      setBusy(false)
    }
  }

  if (step === 1)
    return (
      <ConfirmDialog title={`Delete ${name}`} consequence={<>Are you sure you want to delete namespace <b className="mono">{name}</b>?</>} confirmLabel="Yes" busy={busy} error={error || undefined} onConfirm={next} onClose={onClose}>
        {(['only', 'linked'] as const).map((k) => (
          <label key={k} style={{ display: 'flex', alignItems: 'flex-start', gap: 8 }}>
            <input type="radio" name="ns-del" checked={(k === 'linked') === linked} onChange={() => setLinked(k === 'linked')} />
            <span>{k === 'only' ? 'Delete only the namespace' : 'Delete the namespace and everything linked to it (its default databases, with their files, and its web applications)'}</span>
          </label>
        ))}
      </ConfirmDialog>
    )
  const apps = plan?.applications ?? []
  const dbs = plan?.databases ?? []
  const list = (items: string[]) => <ul style={{ margin: '4px 0 0', paddingLeft: 20 }}>{items.map((i) => <li key={i} className="mono">{i}</li>)}</ul>
  return (
    <ConfirmDialog title={`Delete ${name}`} consequence={<>Are you really sure? This cannot be undone.</>} confirmLabel={linked ? 'Delete namespace and linked' : 'Delete namespace'} busy={busy} error={error || undefined} onConfirm={run} onClose={onClose}>
      <div style={{ fontSize: 13 }}>
        Will be deleted: <ul style={{ margin: '4px 0 0', paddingLeft: 20 }}>
          <li>namespace <b className="mono">{name}</b></li>
          {linked && dbs.filter((d) => d.action === 'delete').map((d) => <li key={d.name}>{d.server ? <>remote database <b className="mono">{d.name}</b> ({d.role}): only the definition here, the data stays on ECP server <b>{d.server}</b></> : <>database <b className="mono">{d.name}</b> ({d.role}) and its file <span className="mono">{d.directory}</span></>}</li>)}
          {linked && apps.map((a) => <li key={a}>web application <b className="mono">{a}</b></li>)}
          {linked && (plan?.roles ?? []).map((r) => <li key={r}>role <b className="mono">{r}</b></li>)}
        </ul>
        {linked && dbs.some((d) => d.action === 'keep') && (
          <div style={{ marginTop: 8 }}>
            Kept:
            {list(dbs.filter((d) => d.action === 'keep').map((d) => `${d.name}: ${d.reason}`))}
          </div>
        )}
        {!linked && <div style={{ marginTop: 8, color: 'var(--text-dim)' }}>Its databases and web applications stay in place.</div>}
      </div>
    </ConfirmDialog>
  )
}

/// Encrypt an existing database: the backend dismounts it, encrypts it (synchronous) and mounts it again.
export function DatabaseEncryptDialog({ name, onClose, onDone }: { name: string; onClose: () => void; onDone: () => void }) {
  const [namespaces, setNamespaces] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  useEffect(() => {
    apiFetch<{ namespaces?: string }>(`/databases/${encodeURIComponent(name)}`).then((d) => setNamespaces(d.namespaces ?? ''), () => setNamespaces(''))
  }, [name])
  const run = async () => {
    setBusy(true)
    setError('')
    try {
      await apiFetch(`/databases/${encodeURIComponent(name)}/encrypt`, { method: 'POST', body: '{}' })
      notify(`Database ${name} is encrypted and mounted again.`, 'Databases')
      onDone()
      onClose()
    } catch (e) {
      setError(errText(e))
      setBusy(false)
    }
  }
  return (
    <ConfirmDialog title={`Encrypt ${name}`} consequence={<>Encrypt database <b className="mono">{name}</b> with the default database encryption key (it must be activated on the Encryption page)? The database is encrypted in one go, which can take a while for a large one.</>} confirmLabel="Encrypt" tone="primary" busy={busy} disabled={namespaces === null} error={error || undefined} onConfirm={run} onClose={onClose}>
      <Warn>
        <b>The database is dismounted while it is being encrypted.</b> The namespaces that use it and their applications may not work correctly until it is mounted again.
        {namespaces ? <> Namespaces using it: <b className="mono">{namespaces}</b>.</> : namespaces === '' ? ' No namespace uses it.' : ' Loading the namespaces…'}
      </Warn>
    </ConfirmDialog>
  )
}
