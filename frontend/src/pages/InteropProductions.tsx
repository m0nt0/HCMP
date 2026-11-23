import { useEffect, useState, type ReactNode } from 'react'
import { ConfirmDialog } from '../components/ConfirmDialog'
import { notify } from '../components/Notice'
import { DataTable } from '../components/DataTable'
import { PageHeader, RelTime, RowMenu, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { ErrorBox, H2, Loading, Tabs } from './pageBits'
import { errText } from './pageUtil'
import { itemTone, prodTone, useApi, WithNs } from './interopBits'
import { AddItemDialog, CloneDialog, EnableInteropDialog, ItemEditor, NewProductionDialog, ProductionSettingsEditor } from './InteropEdit'

interface Action {
  action?: string
  state?: 'running' | 'done' | 'error'
  message?: string
  time?: string
}
interface Production {
  name: string
  state: string
  current: boolean
  needsUpdate: boolean
  updateReason: string
  lastStart: string
  lastStop: string
  action: Action
}
interface Setting {
  target: string
  name: string
  value: string
}
interface Item {
  name: string
  className: string
  type: 'service' | 'process' | 'operation' | 'other'
  category: string
  comment: string
  enabled: boolean
  status: string
  adapter: string
  poolSize: number
  jobs: number
  queue: number
  settings: Setting[]
}
interface Config {
  name: string
  description: string
  actorPoolSize: number
  running: boolean
  items: Item[]
  settings: Setting[]
}

type Verb = 'start' | 'stop' | 'update' | 'recover'
const ING: Record<Verb, string> = { start: 'Starting', stop: 'Stopping', update: 'Updating', recover: 'Recovering' }

/// What each action does to the running system, shown before it is confirmed.
const CONSEQUENCE: Record<Verb, (p: string) => string> = {
  start: (p) => `Starts all enabled items of ${p}: their jobs are created and the production begins receiving and processing messages. A suspended production resumes with the messages it kept queued.`,
  stop: (p) =>
    `Stops ${p}. Jobs finish the message they are processing (up to the timeout), then exit; no new messages are received. Messages still queued stay queued and are processed after the next start.`,
  update: (p) =>
    `Applies the saved configuration of ${p} to the running production: jobs of changed or disabled items are stopped and restarted, new items are started. Messages in the affected queues wait until their job is back.`,
  recover: (p) =>
    `Recovers ${p} after a crash: jobs that are no longer alive are cleaned up and the messages they were processing are moved to the suspended state. Use it only when the state is Troubled.`,
}

/// Interoperability → Productions: status + Start/Stop/Update/Recover (Ens.Director, run in a background job on the server, polled here)
/// and the read-only production configuration (items grouped by type, with their settings).
export function InteropProductionsPage() {
  const lock = useLock('HCMP_Config')
  const [enabling, setEnabling] = useState(false)
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / Productions"
        title="Productions"
        description="Production status and control for an interoperability namespace, and the production configuration: add, clone and remove items, edit item and production settings. Changes are saved first and applied to a running production with Update production."
        actions={
          <button className="btn" {...lock} onClick={() => setEnabling(true)}>
            Enable interoperability…
          </button>
        }
      />
      <WithNs>{(ns, picker) => <Productions ns={ns} picker={picker} />}</WithNs>
      {enabling && (
        <EnableInteropDialog
          onClose={() => setEnabling(false)}
          onDone={(ns) => {
            try {
              localStorage.setItem('hcmp.interop.ns', ns)
            } catch {
              /* not remembered */
            }
            window.location.reload() // the namespace list is read once per page
          }}
        />
      )}
    </>
  )
}

function Productions({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Operate')
  const configLock = useLock('HCMP_Config')
  const [creating, setCreating] = useState(false)
  const [busyPoll, setBusyPoll] = useState(false)
  const list = useApi<Production[]>(ns ? `/interop/${encodeURIComponent(ns)}/productions` : null, busyPoll ? 2000 : undefined)
  const [sel, setSel] = useState('')
  const [ask, setAsk] = useState<{ p: Production; verb: Verb } | null>(null)
  const [force, setForce] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const rows = list.data
  const working = !!rows?.some((p) => p.action?.state === 'running')
  useEffect(() => setBusyPoll(working), [working])
  useEffect(() => setSel(''), [ns])
  const shown = sel || rows?.find((p) => p.current)?.name || rows?.[0]?.name || ''

  const run = async () => {
    if (!ask) return
    setBusy(true)
    setError(null)
    try {
      await apiFetch(`/interop/${encodeURIComponent(ns)}/productions/${encodeURIComponent(ask.p.name)}/${ask.verb}`, {
        method: 'POST',
        body: JSON.stringify({ timeout: 10, force }),
      })
      setAsk(null)
      setBusyPoll(true) // the server runs it in a job: poll until the action reports done/error
      list.reload()
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }
  const open = (p: Production, verb: Verb) => {
    setForce(false)
    setError(null)
    setAsk({ p, verb })
  }

  return (
    <>
      <div style={{ display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 }}>
        {picker}
        <button className="btn" onClick={list.reload}>
          Refresh
        </button>
        <button className="btn" {...configLock} onClick={() => setCreating(true)}>
          New production…
        </button>
      </div>
      {creating && (
        <NewProductionDialog
          ns={ns}
          onClose={() => setCreating(false)}
          onCreated={(name) => {
            setCreating(false)
            setSel(name)
            list.reload()
            notify(`Production ${name} created in ${ns}. Add its items, then start it.`)
          }}
        />
      )}
      <ErrorBox text={list.error} />
      {!rows && !list.error && <Loading />}
      {rows && (
        <div>
        <DataTable
          columns={[
            {
              key: 'name',
              label: 'Production',
              mono: true,
              render: (p) => (
                <button className="btn btn-ghost mono" style={{ padding: '0 8px', minHeight: 32, height: 32 }} onClick={() => setSel(p.name)} aria-label={`Configuration of ${p.name}`}>
                  {p.name}
                </button>
              ),
              text: (p) => p.name,
            },
            {
              key: 'state',
              label: 'Status',
              render: (p) =>
                p.action?.state === 'running' ? (
                  <StatusPill tone="warning">{ING[p.action.action as Verb] ?? 'Working'}…</StatusPill>
                ) : (
                  <>
                    <StatusPill tone={prodTone(p.state)}>{p.state}</StatusPill>
                    {!!p.needsUpdate && <span className="chip" title={p.updateReason}>needs update</span>}
                  </>
                ),
              text: (p) => p.state,
            },
            { key: 'lastStart', label: 'Last start', render: (p) => <RelTime value={p.lastStart} />, text: (p) => p.lastStart },
            { key: 'lastStop', label: 'Last stop', render: (p) => <RelTime value={p.lastStop} />, text: (p) => p.lastStop },
            {
              key: 'action',
              label: 'Last action',
              render: (p) =>
                p.action?.state === 'error' ? (
                  <span style={{ color: 'var(--danger)', overflowWrap: 'anywhere' }} title={p.action.message}>
                    {p.action.action} failed: {p.action.message}
                  </span>
                ) : p.action?.action ? (
                  <span className="dim">
                    {p.action.action} {p.action.state}
                  </span>
                ) : (
                  <span className="dim">—</span>
                ),
              text: (p) => p.action?.action ?? '',
            },
          ]}
          rows={rows}
          rowKey={(p) => p.name}
          renderActions={(p) => (
            <RowMenu label={`Actions for ${p.name}`}>
              <button role="menuitem" onClick={() => setSel(p.name)}>
                Configuration
              </button>
              <button role="menuitem" onClick={() => open(p, 'start')} disabled={(p.state !== 'Stopped' && p.state !== 'Suspended') || working || !!lock.disabled} title={lock.title}>
                Start…
              </button>
              <button role="menuitem" onClick={() => open(p, 'update')} disabled={p.state !== 'Running' || working || !!lock.disabled} title={lock.title}>
                Update…
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => open(p, 'stop')} disabled={p.state === 'Stopped' || p.state === 'Suspended' || working || !!lock.disabled} title={lock.title}>
                Stop…
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => open(p, 'recover')} disabled={p.state !== 'Troubled' || working || !!lock.disabled} title={lock.title}>
                Recover…
              </button>
            </RowMenu>
          )}
        />
        </div>
      )}
      {shown && <ProductionConfig ns={ns} name={shown} reloadList={list.reload} prod={rows?.find((p) => p.name === shown)} onUpdate={(p) => open(p, 'update')} />}
      {ask && (
        <ConfirmDialog
          title={`${ask.verb[0].toUpperCase()}${ask.verb.slice(1)} ${ask.p.name}?`}
          consequence={CONSEQUENCE[ask.verb](ask.p.name)}
          confirmLabel={`${ask.verb[0].toUpperCase()}${ask.verb.slice(1)} production`}
          tone={ask.verb === 'start' || ask.verb === 'update' ? 'primary' : 'danger'}
          busy={busy}
          error={error}
          onConfirm={run}
          onClose={() => setAsk(null)}
        >
          {(ask.verb === 'stop' || ask.verb === 'update') && (
            <label style={{ display: 'flex', gap: 8, alignItems: 'center', fontSize: 14 }}>
              <input type="checkbox" checked={force} onChange={(e) => setForce(e.target.checked)} />
              Force: do not wait for jobs that do not stop within 10 s
            </label>
          )}
        </ConfirmDialog>
      )}
    </>
  )
}

type Tab = 'service' | 'process' | 'operation' | 'settings'
const TABS: [Tab, string][] = [
  ['service', 'Services'],
  ['process', 'Processes'],
  ['operation', 'Operations'],
  ['settings', 'Production settings'],
]

function ProductionConfig({ ns, name, reloadList, prod, onUpdate }: { ns: string; name: string; reloadList: () => void; prod?: Production; onUpdate: (p: Production) => void }) {
  const lock = useLock('HCMP_Operate')
  const edit = useLock('HCMP_Config')
  const [editing, setEditing] = useState<string | null>(null)
  const [adding, setAdding] = useState(false)
  const [cloning, setCloning] = useState<string | null>(null)
  const [removing, setRemoving] = useState<Item | null>(null)
  const cfg = useApi<Config>(`/interop/${encodeURIComponent(ns)}/productions/${encodeURIComponent(name)}`, 5000)
  const [tab, setTab] = useState<Tab>('service')
  const [toggle, setToggle] = useState<Item | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const c = cfg.data
  const items = (c?.items ?? []).filter((i) => i.type === tab || (tab === 'service' && i.type === 'other'))
  const count = (t: Tab) => (c?.items ?? []).filter((i) => i.type === t).length

  const run = async () => {
    if (!toggle) return
    setBusy(true)
    setError(null)
    try {
      await apiFetch(`/interop/${encodeURIComponent(ns)}/productions/${encodeURIComponent(name)}/items/enabled`, {
        method: 'POST',
        body: JSON.stringify({ item: toggle.name, enabled: !toggle.enabled }),
      })
      setToggle(null)
      cfg.reload()
      reloadList()
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }

  return (
    <section style={{ marginTop: 20, display: 'flex', flexDirection: 'column', gap: 10 }} aria-label={`Configuration of ${name}`}>
      <H2>
        Configuration: <span className="mono">{name}</span>
      </H2>
      {c?.description && <p className="dim" style={{ margin: 0 }}>{c.description}</p>}
      <ErrorBox text={cfg.error} />
      {!c && !cfg.error && <Loading />}
      {c && (
        <>
          <Tabs value={tab} onChange={setTab} items={TABS.map(([k, l]) => [k, k === 'settings' ? l : `${l} (${count(k)})`] as [Tab, string])} />
          {c.running && prod?.needsUpdate ? (
            <div className="callout" role="status" style={{ alignItems: 'center', flexWrap: 'wrap', gap: 10 }}>
              <span style={{ flex: '1 1 260px' }}>The saved configuration differs from what is running. Apply it with Update production.</span>
              <button className="btn btn-primary" onClick={() => onUpdate(prod)} {...lock}>
                Update production…
              </button>
            </div>
          ) : null}
          {tab === 'settings' ? (
            <ProductionSettingsEditor ns={ns} prod={name} onDone={() => { cfg.reload(); reloadList() }} />
          ) : editing ? (
            <ItemEditor ns={ns} prod={name} item={editing} onDone={(saved) => { setEditing(null); if (saved) { cfg.reload(); reloadList() } }} />
          ) : (
            <div>
            <div style={{ display: 'flex', justifyContent: 'flex-end', marginBottom: 8 }}>
              <button className="btn btn-primary" onClick={() => setAdding(true)} {...edit}>
                Add {tab === 'service' ? 'business service' : tab === 'process' ? 'business process' : 'business operation'}…
              </button>
            </div>
            <DataTable
              columns={[
                { key: 'name', label: 'Name', mono: true },
                { key: 'enabled', label: 'Enabled', render: (i) => <StatusPill tone={i.enabled ? 'success' : 'neutral'}>{i.enabled ? 'Enabled' : 'Disabled'}</StatusPill>, text: (i) => (i.enabled ? 'Enabled' : 'Disabled') },
                { key: 'status', label: 'Status', render: (i) => <StatusPill tone={itemTone(i.status)}>{i.status}</StatusPill>, text: (i) => i.status },
                { key: 'className', label: 'Class', mono: true },
                { key: 'adapter', label: 'Adapter', mono: true },
                { key: 'poolSize', label: 'Pool', mono: true },
                { key: 'jobs', label: 'Jobs', mono: true },
                { key: 'queue', label: 'Queue', mono: true },
                {
                  key: 'settings',
                  label: 'Settings',
                  render: (i) =>
                    i.settings.length === 0 ? (
                      <span className="dim">defaults</span>
                    ) : (
                      <span style={{ display: 'inline-flex', flexDirection: 'column', gap: 2 }}>
                        {i.settings.map((s) => (
                          <span key={s.target + s.name} className="mono" style={{ fontSize: 12.5, overflowWrap: 'anywhere' }}>
                            <span className="dim">{s.target}.</span>
                            {s.name} = {s.value}
                          </span>
                        ))}
                      </span>
                    ),
                  text: (i) => i.settings.map((s) => `${s.name}=${s.value}`).join(' '),
                },
              ]}
              rows={items}
              rowKey={(i) => i.name}
              renderActions={(i) => (
                <RowMenu label={`Actions for ${i.name}`}>
                  <button role="menuitem" onClick={() => setEditing(i.name)} disabled={!!edit.disabled} title={edit.title}>
                    Edit…
                  </button>
                  <button role="menuitem" onClick={() => setCloning(i.name)} disabled={!!edit.disabled} title={edit.title}>
                    Clone…
                  </button>
                  <button role="menuitem" onClick={() => { setError(null); setToggle(i) }} disabled={!!lock.disabled} title={lock.title}>
                    {i.enabled ? 'Disable…' : 'Enable…'}
                  </button>
                  <button role="menuitem" className="menu-danger" onClick={() => { setError(null); setRemoving(i) }} disabled={!!edit.disabled} title={edit.title}>
                    Remove…
                  </button>
                </RowMenu>
              )}
            />
            </div>
          )}
        </>
      )}
      {adding && (
        <AddItemDialog ns={ns} prod={name} type={tab === 'settings' ? 'service' : tab} onClose={() => setAdding(false)} onAdded={(n) => { setAdding(false); notify(`${n} was added to ${name}. Edit it to set its settings; a running production applies it with Update production.`, 'Item added'); cfg.reload(); reloadList() }} />
      )}
      {cloning && (
        <CloneDialog ns={ns} prod={name} item={cloning} onClose={() => setCloning(null)} onCloned={(n) => { setCloning(null); notify(`${n} was created as a disabled copy of ${cloning}.`, 'Item cloned'); cfg.reload(); reloadList() }} />
      )}
      {removing && (
        <ConfirmDialog
          title={`Remove ${removing.name}?`}
          consequence={
            <>
              <span className="mono">{removing.name}</span> ({removing.className}) and all its settings are deleted from the production definition
              {c?.running ? '; its jobs stop when you apply the change with Update production' : ''}. Messages still queued for it stay in the queue. This cannot be undone here.
            </>
          }
          confirmLabel="Remove item"
          busy={busy}
          error={error}
          onConfirm={async () => {
            setBusy(true)
            setError(null)
            try {
              await apiFetch(`/interop/${encodeURIComponent(ns)}/config/${encodeURIComponent(name)}/items/${encodeURIComponent(removing.name)}`, { method: 'DELETE' })
              setRemoving(null)
              cfg.reload()
              reloadList()
            } catch (e) {
              setError(errText(e))
            } finally {
              setBusy(false)
            }
          }}
          onClose={() => setRemoving(null)}
        />
      )}
      {toggle && (
        <ConfirmDialog
          title={`${toggle.enabled ? 'Disable' : 'Enable'} ${toggle.name}?`}
          consequence={
            toggle.enabled
              ? 'The item is disabled in the production and, when the production is running, its jobs are stopped. Messages for it stay queued.'
              : 'The item is enabled in the production and, when the production is running, its jobs are started.'
          }
          confirmLabel={toggle.enabled ? 'Disable item' : 'Enable item'}
          tone={toggle.enabled ? 'danger' : 'primary'}
          busy={busy}
          error={error}
          onConfirm={run}
          onClose={() => setToggle(null)}
        />
      )}
    </section>
  )
}

