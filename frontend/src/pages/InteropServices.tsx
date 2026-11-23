import { useState, type ReactNode } from 'react'
import { DataTable } from '../components/DataTable'
import { notify } from '../components/Notice'
import { PageHeader, RelTime, RowMenu, StatusPill } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { ErrorBox, Field, H2, Loading, Tabs, YesNo } from './pageBits'
import { errText } from './pageUtil'
import { useApi, WithNs } from './interopBits'
import { DeleteDialog, FormDialog } from './InteropAdmin'
import { Section } from './interopDefs'

/// M18 phase 5: Publish/Subscribe, workflow (configuration + a user's worklist) and the external service registry.
/// Configuration needs HCMP_Config (reads HCMP_View), the worklist HCMP_Operate.

const enc = encodeURIComponent
const bar = { display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 } as const
const chip = { display: 'inline-flex', alignItems: 'center', gap: 4, border: '1px solid var(--border)', borderRadius: 999, padding: '1px 4px 1px 10px', margin: '2px 4px 2px 0', fontSize: 13 } as const

/// A small ✕ button inside a chip.
function ChipX({ label, onClick, disabled, title }: { label: string; onClick: () => void; disabled?: boolean; title?: string }) {
  return (
    <button type="button" className="iconbtn" aria-label={label} title={title ?? label} onClick={onClick} disabled={disabled} style={{ width: 22, height: 22, minHeight: 22 }}>
      ✕
    </button>
  )
}

/// Text field bound to a form object.
function Txt<T extends Record<string, string>>({ f, setF, k, label, id, mono, disabled, type }: { f: T; setF: (v: T) => void; k: keyof T & string; label: string; id: string; mono?: boolean; disabled?: boolean; type?: string }) {
  return (
    <Field label={label} id={id}>
      <input id={id} className={mono ? 'input mono' : 'input'} type={type} value={f[k]} disabled={disabled} onChange={(e) => setF({ ...f, [k]: e.target.value })} autoComplete="off" />
    </Field>
  )
}

// ------------------------------------------------------------------ Publish / Subscribe

interface Domain {
  name: string
  description: string
  subscribers: number
  subscriptions: number
}
interface Sub {
  id: string
  name: string
  target: string
  address: string
  topics: string[]
}
interface DomainDetail {
  name: string
  description: string
  subscribers: Sub[]
  topics: { topic: string; subscribers: number }[]
}

export function InteropPubSubPage() {
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / Publish and Subscribe"
        title="Publish and Subscribe"
        description="Domains, their subscribers (a business host plus an address) and the topics each subscriber listens to. A topic has no object of its own: it is the text of a subscription and may contain wildcards."
      />
      <WithNs>{(ns, picker) => <PubSub ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function PubSub({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Config')
  const list = useApi<Domain[]>(`/interop/${enc(ns)}/pubsub/domains`)
  const [open, setOpen] = useState('')
  const [edit, setEdit] = useState<Domain | 'new' | null>(null)
  const [del, setDel] = useState<Domain | null>(null)
  return (
    <>
      <div style={bar}>
        {picker}
        <button className="btn btn-primary" onClick={() => setEdit('new')} {...lock}>
          New domain…
        </button>
      </div>
      <ErrorBox text={list.error} />
      {!list.data && !list.error && <Loading />}
      {list.data && (
        <DataTable
          columns={[
            { key: 'name', label: 'Domain', mono: true, render: (d: Domain) => <button className="btn btn-ghost mono" style={{ padding: '0 6px', minHeight: 28, height: 28 }} onClick={() => setOpen(d.name)}>{d.name}</button>, text: (d) => d.name },
            { key: 'description', label: 'Description' },
            { key: 'subscribers', label: 'Subscribers', mono: true },
            { key: 'subscriptions', label: 'Subscriptions', mono: true },
          ]}
          rows={list.data}
          rowKey={(d) => d.name}
          renderActions={(d) => (
            <RowMenu label={`Actions for ${d.name}`}>
              <button role="menuitem" onClick={() => setOpen(d.name)}>
                Open
              </button>
              <button role="menuitem" onClick={() => setEdit(d)} disabled={!!lock.disabled} title={lock.title}>
                Edit description…
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => setDel(d)} disabled={!!lock.disabled} title={lock.title}>
                Delete…
              </button>
            </RowMenu>
          )}
        />
      )}
      {open && list.data?.some((d) => d.name === open) && <DomainPanel key={open} ns={ns} name={open} onChanged={list.reload} />}
      {edit && (
        <DomainDialog ns={ns} d={edit === 'new' ? null : edit} onClose={() => setEdit(null)} onSaved={(n) => { setEdit(null); list.reload(); setOpen(n) }} />
      )}
      {del && (
        <DeleteDialog
          title={`Delete domain ${del.name}?`}
          consequence="The domain with all its subscribers and subscriptions is deleted. Messages published to it will find no subscriber."
          path={`/interop/${enc(ns)}/pubsub/domains/${enc(del.name)}`}
          label="Delete domain"
          onClose={() => setDel(null)}
          onDone={() => { setDel(null); if (open === del.name) setOpen(''); list.reload() }}
        />
      )}
    </>
  )
}

function DomainDialog({ ns, d, onClose, onSaved }: { ns: string; d: Domain | null; onClose: () => void; onSaved: (name: string) => void }) {
  const [f, setF] = useState({ name: d?.name ?? '', description: d?.description ?? '' })
  return (
    <FormDialog
      title={d ? `Edit domain ${d.name}` : 'New domain'}
      onClose={onClose}
      valid={!!f.name.trim()}
      label="Save domain"
      save={async () => {
        await apiFetch(`/interop/${enc(ns)}/pubsub/domains${d ? `/${enc(d.name)}` : ''}`, { method: d ? 'PUT' : 'POST', body: JSON.stringify(f) })
        onSaved(f.name)
      }}
    >
      <Txt f={f} setF={setF} k="name" label="Name" id="ps-dn" mono disabled={!!d} />
      <Txt f={f} setF={setF} k="description" label="Description" id="ps-dd" />
    </FormDialog>
  )
}

function DomainPanel({ ns, name, onChanged }: { ns: string; name: string; onChanged: () => void }) {
  const lock = useLock('HCMP_Config')
  const d = useApi<DomainDetail>(`/interop/${enc(ns)}/pubsub/domains/${enc(name)}`)
  const [sub, setSub] = useState<Sub | 'new' | null>(null)
  const [topic, setTopic] = useState<Sub | null>(null)
  const [delSub, setDelSub] = useState<Sub | null>(null)
  const [err, setErr] = useState<string | null>(null)
  const base = `/interop/${enc(ns)}/pubsub/domains/${enc(name)}`
  const done = () => { d.reload(); onChanged() }
  const dropTopic = async (s: Sub, t: string) => {
    setErr(null)
    try {
      await apiFetch(`${base}/subscribers/${enc(s.name)}/subscriptions?topic=${enc(t)}`, { method: 'DELETE' })
      done()
    } catch (e) {
      setErr(errText(e))
    }
  }
  return (
    <Section
      title={`Domain ${name}`}
      actions={
        <button className="btn btn-primary" onClick={() => setSub('new')} {...lock}>
          New subscriber…
        </button>
      }
    >
      <ErrorBox text={d.error ?? err} />
      {!d.data && !d.error && <Loading />}
      {d.data && (
        <>
          <DataTable
            columns={[
              { key: 'name', label: 'Subscriber', mono: true },
              { key: 'target', label: 'Target host', mono: true },
              { key: 'address', label: 'Address', mono: true },
              {
                key: 'topics',
                label: 'Topics',
                render: (s: Sub) => (
                  <span>
                    {s.topics.length === 0 && <span className="dim">none</span>}
                    {s.topics.map((t) => (
                      <span key={t} style={chip}>
                        <span className="mono">{t}</span>
                        <ChipX label={`Remove topic ${t} from ${s.name}`} onClick={() => dropTopic(s, t)} disabled={!!lock.disabled} title={lock.title} />
                      </span>
                    ))}
                  </span>
                ),
                text: (s) => s.topics.join(' '),
              },
            ]}
            rows={d.data.subscribers}
            rowKey={(s) => s.name}
            renderActions={(s) => (
              <RowMenu label={`Actions for ${s.name}`}>
                <button role="menuitem" onClick={() => setTopic(s)} disabled={!!lock.disabled} title={lock.title}>
                  Add topic…
                </button>
                <button role="menuitem" onClick={() => setSub(s)} disabled={!!lock.disabled} title={lock.title}>
                  Edit…
                </button>
                <button role="menuitem" className="menu-danger" onClick={() => setDelSub(s)} disabled={!!lock.disabled} title={lock.title}>
                  Delete…
                </button>
              </RowMenu>
            )}
          />
          <H2>Topics ({d.data.topics.length})</H2>
          {d.data.topics.length === 0 ? <p className="dim">No topic yet: add one to a subscriber.</p> : (
            <p style={{ margin: 0 }}>
              {d.data.topics.map((t) => (
                <span key={t.topic} style={{ ...chip, paddingRight: 10 }}>
                  <span className="mono">{t.topic}</span> <span className="dim">{t.subscribers} subscriber{t.subscribers === 1 ? '' : 's'}</span>
                </span>
              ))}
            </p>
          )}
        </>
      )}
      {sub && <SubDialog base={base} s={sub === 'new' ? null : sub} onClose={() => setSub(null)} onSaved={() => { setSub(null); done() }} />}
      {topic && (
        <TopicDialog base={base} s={topic} onClose={() => setTopic(null)} onSaved={() => { setTopic(null); done() }} />
      )}
      {delSub && (
        <DeleteDialog
          title={`Delete subscriber ${delSub.name}?`}
          consequence="The subscriber and all its subscriptions are removed from the domain."
          path={`${base}/subscribers/${enc(delSub.name)}`}
          label="Delete subscriber"
          onClose={() => setDelSub(null)}
          onDone={() => { setDelSub(null); done() }}
        />
      )}
    </Section>
  )
}

function SubDialog({ base, s, onClose, onSaved }: { base: string; s: Sub | null; onClose: () => void; onSaved: () => void }) {
  const [f, setF] = useState({ name: s?.name ?? '', target: s?.target ?? '', address: s?.address ?? '' })
  return (
    <FormDialog
      title={s ? `Edit subscriber ${s.name}` : 'New subscriber'}
      onClose={onClose}
      valid={!!f.name.trim()}
      label="Save subscriber"
      save={async () => {
        await apiFetch(`${base}/subscribers${s ? `/${enc(s.name)}` : ''}`, { method: s ? 'PUT' : 'POST', body: JSON.stringify(f) })
        onSaved()
      }}
    >
      <Txt f={f} setF={setF} k="name" label="Name" id="ps-sn" mono disabled={!!s} />
      <Txt f={f} setF={setF} k="target" label="Target business host" id="ps-st" mono />
      <Txt f={f} setF={setF} k="address" label="Address" id="ps-sa" mono />
    </FormDialog>
  )
}

function TopicDialog({ base, s, onClose, onSaved }: { base: string; s: Sub; onClose: () => void; onSaved: () => void }) {
  const [f, setF] = useState({ topic: '' })
  return (
    <FormDialog
      title={`Add a topic to ${s.name}`}
      onClose={onClose}
      valid={!!f.topic.trim()}
      label="Add topic"
      save={async () => {
        await apiFetch(`${base}/subscribers/${enc(s.name)}/subscriptions`, { method: 'POST', body: JSON.stringify(f) })
        onSaved()
      }}
    >
      <Txt f={f} setF={setF} k="topic" label="Topic (wildcards: * and ?)" id="ps-tp" mono />
    </FormDialog>
  )
}

// ------------------------------------------------------------------ Workflow configuration

interface Role {
  name: string
  description: string
  capacity: number
  members: { user: string; ranking: number; title: string }[]
}
interface WUser {
  name: string
  fullName: string
  isActive: boolean
  roles: string[]
}
interface Task {
  id: number
  subject: string
  message: string
  priority: number
  actions: string
  role: string
  assignedTo: string
  complete: boolean
  action: string
  created: string
  completed: string
}

export function InteropWorkflowPage() {
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / Workflow"
        title="Workflow"
        description="Workflow roles, users and tasks. Tasks normally come from business processes; one created here is assigned like any other. A user works on tasks in the Worklist page."
      />
      <WithNs>{(ns, picker) => <Workflow ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function Workflow({ ns, picker }: { ns: string; picker: ReactNode }) {
  const [tab, setTab] = useState<'roles' | 'users' | 'tasks'>('roles')
  return (
    <>
      <div style={bar}>
        {picker}
        <Tabs value={tab} onChange={setTab} items={[['roles', 'Roles'], ['users', 'Users'], ['tasks', 'Tasks']]} />
      </div>
      {tab === 'roles' && <Roles ns={ns} />}
      {tab === 'users' && <Users ns={ns} />}
      {tab === 'tasks' && <Tasks ns={ns} />}
    </>
  )
}

function Roles({ ns }: { ns: string }) {
  const lock = useLock('HCMP_Config')
  const list = useApi<Role[]>(`/interop/${enc(ns)}/workflow/roles`)
  const users = useApi<WUser[]>(`/interop/${enc(ns)}/workflow/users`)
  const [edit, setEdit] = useState<Role | 'new' | null>(null)
  const [member, setMember] = useState<Role | null>(null)
  const [del, setDel] = useState<Role | null>(null)
  const [err, setErr] = useState<string | null>(null)
  const base = `/interop/${enc(ns)}/workflow/roles`
  return (
    <>
      <div style={bar}>
        <button className="btn btn-primary" onClick={() => setEdit('new')} {...lock}>
          New role…
        </button>
      </div>
      <ErrorBox text={list.error ?? err} />
      {!list.data && !list.error && <Loading />}
      {list.data && (
        <DataTable
          columns={[
            { key: 'name', label: 'Role', mono: true },
            { key: 'description', label: 'Description' },
            { key: 'capacity', label: 'Capacity', mono: true },
            {
              key: 'members',
              label: 'Members',
              render: (r: Role) => (
                <span>
                  {r.members.length === 0 && <span className="dim">none</span>}
                  {r.members.map((m) => (
                    <span key={m.user} style={chip} title={m.title ? `${m.title}, ranking ${m.ranking}` : `ranking ${m.ranking}`}>
                      <span className="mono">{m.user}</span>
                      <ChipX
                        label={`Remove ${m.user} from ${r.name}`}
                        disabled={!!lock.disabled}
                        title={lock.title}
                        onClick={async () => {
                          setErr(null)
                          try {
                            await apiFetch(`${base}/${enc(r.name)}/members/${enc(m.user)}`, { method: 'DELETE' })
                            list.reload()
                          } catch (e) {
                            setErr(errText(e))
                          }
                        }}
                      />
                    </span>
                  ))}
                </span>
              ),
              text: (r) => r.members.map((m) => m.user).join(' '),
            },
          ]}
          rows={list.data}
          rowKey={(r) => r.name}
          renderActions={(r) => (
            <RowMenu label={`Actions for ${r.name}`}>
              <button role="menuitem" onClick={() => setMember(r)} disabled={!!lock.disabled} title={lock.title}>
                Add member…
              </button>
              <button role="menuitem" onClick={() => setEdit(r)} disabled={!!lock.disabled} title={lock.title}>
                Edit…
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => setDel(r)} disabled={!!lock.disabled} title={lock.title}>
                Delete…
              </button>
            </RowMenu>
          )}
        />
      )}
      {edit && <RoleDialog base={base} r={edit === 'new' ? null : edit} onClose={() => setEdit(null)} onSaved={() => { setEdit(null); list.reload() }} />}
      {member && <MemberDialog base={base} r={member} users={users.data ?? []} onClose={() => setMember(null)} onSaved={() => { setMember(null); list.reload() }} />}
      {del && (
        <DeleteDialog
          title={`Delete role ${del.name}?`}
          consequence="The role and its memberships are deleted. A role with open tasks cannot be deleted."
          path={`${base}/${enc(del.name)}`}
          label="Delete role"
          onClose={() => setDel(null)}
          onDone={() => { setDel(null); list.reload() }}
        />
      )}
    </>
  )
}

function RoleDialog({ base, r, onClose, onSaved }: { base: string; r: Role | null; onClose: () => void; onSaved: () => void }) {
  const [f, setF] = useState({ name: r?.name ?? '', description: r?.description ?? '', capacity: String(r?.capacity ?? '') })
  return (
    <FormDialog
      title={r ? `Edit role ${r.name}` : 'New role'}
      onClose={onClose}
      valid={!!f.name.trim()}
      label="Save role"
      save={async () => {
        await apiFetch(`${base}${r ? `/${enc(r.name)}` : ''}`, { method: r ? 'PUT' : 'POST', body: JSON.stringify({ ...f, capacity: Number(f.capacity) || 0 }) })
        onSaved()
      }}
    >
      <Txt f={f} setF={setF} k="name" label="Name" id="wf-rn" mono disabled={!!r} />
      <Txt f={f} setF={setF} k="description" label="Description" id="wf-rd" />
      <Txt f={f} setF={setF} k="capacity" label="Capacity (tasks per user, 0 = unlimited)" id="wf-rc" type="number" />
    </FormDialog>
  )
}

function MemberDialog({ base, r, users, onClose, onSaved }: { base: string; r: Role; users: WUser[]; onClose: () => void; onSaved: () => void }) {
  const free = users.filter((u) => !r.members.some((m) => m.user === u.name))
  const [f, setF] = useState({ user: free[0]?.name ?? '', ranking: '3', title: '' })
  return (
    <FormDialog
      title={`Add a member to ${r.name}`}
      onClose={onClose}
      valid={!!f.user}
      label="Add member"
      save={async () => {
        await apiFetch(`${base}/${enc(r.name)}/members`, { method: 'POST', body: JSON.stringify({ ...f, ranking: Number(f.ranking) || 3 }) })
        onSaved()
      }}
    >
      {free.length === 0 && <p className="dim">Every workflow user is already a member. Create the user first (Users tab).</p>}
      <Field label="User" id="wf-mu">
        <select id="wf-mu" className="input mono" value={f.user} onChange={(e) => setF({ ...f, user: e.target.value })}>
          {free.map((u) => (
            <option key={u.name}>{u.name}</option>
          ))}
        </select>
      </Field>
      <Txt f={f} setF={setF} k="ranking" label="Ranking (1 = highest, 5)" id="wf-mr" type="number" />
      <Txt f={f} setF={setF} k="title" label="Title" id="wf-mt" />
    </FormDialog>
  )
}

function Users({ ns }: { ns: string }) {
  const lock = useLock('HCMP_Config')
  const list = useApi<WUser[]>(`/interop/${enc(ns)}/workflow/users`)
  const [edit, setEdit] = useState<WUser | 'new' | null>(null)
  const [del, setDel] = useState<WUser | null>(null)
  const base = `/interop/${enc(ns)}/workflow/users`
  return (
    <>
      <div style={bar}>
        <button className="btn btn-primary" onClick={() => setEdit('new')} {...lock}>
          New workflow user…
        </button>
      </div>
      <ErrorBox text={list.error} />
      {!list.data && !list.error && <Loading />}
      {list.data && (
        <DataTable
          columns={[
            { key: 'name', label: 'User', mono: true },
            { key: 'fullName', label: 'Full name' },
            { key: 'isActive', label: 'Active', render: (u: WUser) => <YesNo value={u.isActive} />, text: (u) => (u.isActive ? 'Yes' : 'No') },
            { key: 'roles', label: 'Roles', render: (u: WUser) => <span className="mono">{u.roles.join(', ') || '—'}</span>, text: (u) => u.roles.join(' ') },
          ]}
          rows={list.data}
          rowKey={(u) => u.name}
          renderActions={(u) => (
            <RowMenu label={`Actions for ${u.name}`}>
              <button role="menuitem" onClick={() => setEdit(u)} disabled={!!lock.disabled} title={lock.title}>
                Edit…
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => setDel(u)} disabled={!!lock.disabled} title={lock.title}>
                Delete…
              </button>
            </RowMenu>
          )}
        />
      )}
      {edit && <UserDialog base={base} u={edit === 'new' ? null : edit} onClose={() => setEdit(null)} onSaved={() => { setEdit(null); list.reload() }} />}
      {del && (
        <DeleteDialog
          title={`Delete workflow user ${del.name}?`}
          consequence="The user leaves every role and loses the tasks assigned to them."
          path={`${base}/${enc(del.name)}`}
          label="Delete user"
          onClose={() => setDel(null)}
          onDone={() => { setDel(null); list.reload() }}
        />
      )}
    </>
  )
}

function UserDialog({ base, u, onClose, onSaved }: { base: string; u: WUser | null; onClose: () => void; onSaved: () => void }) {
  const [f, setF] = useState({ name: u?.name ?? '', fullName: u?.fullName ?? '' })
  const [active, setActive] = useState(u?.isActive ?? true)
  return (
    <FormDialog
      title={u ? `Edit workflow user ${u.name}` : 'New workflow user'}
      onClose={onClose}
      valid={!!f.name.trim()}
      label="Save user"
      save={async () => {
        await apiFetch(`${base}${u ? `/${enc(u.name)}` : ''}`, { method: u ? 'PUT' : 'POST', body: JSON.stringify({ ...f, isActive: active ? 1 : 0 }) })
        onSaved()
      }}
    >
      <Txt f={f} setF={setF} k="name" label="User name (the IRIS user the tasks belong to)" id="wf-un" mono disabled={!!u} />
      <Txt f={f} setF={setF} k="fullName" label="Full name" id="wf-uf" />
      <label style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
        <input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> Active
      </label>
    </FormDialog>
  )
}

function Tasks({ ns }: { ns: string }) {
  const lock = useLock('HCMP_Config')
  const [open, setOpen] = useState(true)
  const list = useApi<Task[]>(`/interop/${enc(ns)}/workflow/tasks${open ? '?complete=0' : ''}`)
  const roles = useApi<Role[]>(`/interop/${enc(ns)}/workflow/roles`)
  const [adding, setAdding] = useState(false)
  const [del, setDel] = useState<Task | null>(null)
  return (
    <>
      <div style={bar}>
        <button className="btn btn-primary" onClick={() => setAdding(true)} {...lock}>
          New task…
        </button>
        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
          <input type="checkbox" checked={open} onChange={(e) => setOpen(e.target.checked)} />
          Open tasks only
        </label>
        <button className="btn" onClick={list.reload}>
          Refresh
        </button>
      </div>
      <ErrorBox text={list.error} />
      {!list.data && !list.error && <Loading />}
      {list.data && <TaskTable rows={list.data} actions={(t) => (
        <RowMenu label={`Actions for task ${t.id}`}>
          <button role="menuitem" className="menu-danger" onClick={() => setDel(t)} disabled={!!lock.disabled} title={lock.title}>
            Delete…
          </button>
        </RowMenu>
      )} />}
      {adding && <TaskDialog ns={ns} roles={roles.data ?? []} onClose={() => setAdding(false)} onSaved={() => { setAdding(false); list.reload() }} />}
      {del && (
        <DeleteDialog
          title={`Delete task ${del.id}?`}
          consequence="The task and its worklist entries are removed. A business process waiting for its response is not told."
          path={`/interop/${enc(ns)}/workflow/tasks/${del.id}`}
          label="Delete task"
          onClose={() => setDel(null)}
          onDone={() => { setDel(null); list.reload() }}
        />
      )}
    </>
  )
}

function TaskTable({ rows, actions }: { rows: Task[]; actions: (t: Task) => ReactNode }) {
  return (
    <DataTable
      columns={[
        { key: 'id', label: 'ID', mono: true },
        { key: 'subject', label: 'Subject' },
        { key: 'role', label: 'Role', mono: true },
        { key: 'assignedTo', label: 'Assigned to', mono: true },
        { key: 'complete', label: 'Status', render: (t: Task) => <StatusPill tone={t.complete ? 'success' : 'warning'}>{t.complete ? `Done${t.action ? `: ${t.action}` : ''}` : t.assignedTo ? 'Assigned' : 'Open'}</StatusPill>, text: (t) => (t.complete ? 'Done' : t.assignedTo ? 'Assigned' : 'Open') },
        { key: 'priority', label: 'Priority', mono: true },
        { key: 'created', label: 'Created', render: (t: Task) => <RelTime value={t.created} />, text: (t) => t.created },
      ]}
      rows={rows}
      rowKey={(t) => String(t.id)}
      renderActions={actions}
    />
  )
}

function TaskDialog({ ns, roles, onClose, onSaved }: { ns: string; roles: Role[]; onClose: () => void; onSaved: () => void }) {
  const [f, setF] = useState({ role: roles[0]?.name ?? '', subject: '', message: '', actions: '', priority: '3', user: '' })
  const members = roles.find((r) => r.name === f.role)?.members ?? []
  return (
    <FormDialog
      title="New task"
      onClose={onClose}
      valid={!!f.role && !!f.subject.trim()}
      label="Create task"
      save={async () => {
        await apiFetch(`/interop/${enc(ns)}/workflow/tasks`, { method: 'POST', body: JSON.stringify({ ...f, priority: Number(f.priority) || 0 }) })
        onSaved()
      }}
    >
      <Field label="Role" id="wf-tr">
        <select id="wf-tr" className="input mono" value={f.role} onChange={(e) => setF({ ...f, role: e.target.value, user: '' })}>
          {roles.map((r) => (
            <option key={r.name}>{r.name}</option>
          ))}
        </select>
      </Field>
      <Txt f={f} setF={setF} k="subject" label="Subject" id="wf-ts" />
      <Txt f={f} setF={setF} k="message" label="Message" id="wf-tm" />
      <Txt f={f} setF={setF} k="actions" label="Actions (comma separated, e.g. Approve,Reject)" id="wf-ta" />
      <Txt f={f} setF={setF} k="priority" label="Priority" id="wf-tp" type="number" />
      <Field label="Assign to (optional, a member of the role)" id="wf-tu">
        <select id="wf-tu" className="input mono" value={f.user} onChange={(e) => setF({ ...f, user: e.target.value })}>
          <option value="">Leave open for the role</option>
          {members.map((m) => (
            <option key={m.user}>{m.user}</option>
          ))}
        </select>
      </Field>
    </FormDialog>
  )
}

// ------------------------------------------------------------------ Worklist

interface Worklist {
  user: string
  assigned: Task[]
  available: Task[]
}

export function InteropWorklistPage() {
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / Worklist"
        title="Worklist"
        description="The tasks of a workflow user: the ones assigned to them and the open tasks of their roles. Take an open task, release one back to its role, or complete it with one of its actions."
      />
      <WithNs>{(ns, picker) => <WorklistView ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function WorklistView({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Operate')
  const users = useApi<WUser[]>(`/interop/${enc(ns)}/workflow/users`)
  const [user, setUser] = useState('')
  const cur = user || users.data?.[0]?.name || ''
  const wl = useApi<Worklist>(cur ? `/interop/${enc(ns)}/workflow/worklist?user=${enc(cur)}` : null)
  const [err, setErr] = useState<string | null>(null)
  const [act, setAct] = useState<Record<number, string>>({})
  const run = async (t: Task, op: 'take' | 'release' | 'complete') => {
    setErr(null)
    try {
      await apiFetch(`/interop/${enc(ns)}/workflow/worklist/${t.id}/${op}`, { method: 'POST', body: JSON.stringify({ user: cur, action: act[t.id] ?? t.actions.split(',')[0] ?? '' }) })
      notify(`Task ${t.id}: ${op} done.`, 'Worklist')
      wl.reload()
    } catch (e) {
      setErr(errText(e))
    }
  }
  const rows = (list: Task[], assigned: boolean) => (
    <DataTable
      columns={[
        { key: 'id', label: 'ID', mono: true },
        { key: 'subject', label: 'Subject', render: (t: Task) => <span title={t.message}>{t.subject}</span>, text: (t) => t.subject },
        { key: 'role', label: 'Role', mono: true },
        { key: 'priority', label: 'Priority', mono: true },
        {
          key: 'actions',
          label: assigned ? 'Complete with' : 'Actions',
          render: (t: Task) =>
            assigned ? (
              <span style={{ display: 'inline-flex', gap: 6 }}>
                {t.actions.includes(',') || t.actions ? (
                  <select aria-label={`Action for task ${t.id}`} className="input" value={act[t.id] ?? t.actions.split(',')[0]} onChange={(e) => setAct({ ...act, [t.id]: e.target.value })}>
                    {t.actions.split(',').map((a) => (
                      <option key={a}>{a}</option>
                    ))}
                  </select>
                ) : (
                  <span className="dim">no actions defined</span>
                )}
                <button className="btn btn-primary" onClick={() => run(t, 'complete')} {...lock}>
                  Complete
                </button>
                <button className="btn" onClick={() => run(t, 'release')} {...lock}>
                  Release
                </button>
              </span>
            ) : (
              <button className="btn btn-primary" onClick={() => run(t, 'take')} {...lock}>
                Take
              </button>
            ),
          text: (t) => t.actions,
        },
      ]}
      rows={list}
      rowKey={(t) => String(t.id)}
    />
  )
  return (
    <>
      <div style={bar}>
        {picker}
        <Field label="Workflow user" id="wl-user">
          <select id="wl-user" className="input mono" value={cur} onChange={(e) => setUser(e.target.value)}>
            {(users.data ?? []).map((u) => (
              <option key={u.name}>{u.name}</option>
            ))}
          </select>
        </Field>
        <button className="btn" onClick={wl.reload}>
          Refresh
        </button>
      </div>
      <ErrorBox text={users.error ?? wl.error ?? err} />
      {users.data && users.data.length === 0 && <p className="dim">No workflow users in this namespace (Workflow page, Users tab).</p>}
      {wl.data && (
        <>
          <H2>Assigned to {cur} ({wl.data.assigned.length})</H2>
          {wl.data.assigned.length === 0 ? <p className="dim">Nothing assigned.</p> : rows(wl.data.assigned, true)}
          <H2>Open in {cur}&apos;s roles ({wl.data.available.length})</H2>
          {wl.data.available.length === 0 ? <p className="dim">No open task.</p> : rows(wl.data.available, false)}
        </>
      )}
    </>
  )
}

// ------------------------------------------------------------------ Service registry

interface Svc {
  id: string
  name: string
  domain: string
  version: string
  stage: string
  protocol: string
  endpoint: string
  description: string
  lastModified: string
}
interface SvcDetail extends Svc {
  responseStyle: string
  topics: string[]
  attributes: { name: string; value: string }[]
  contacts: { identity: string; type: string; details: string; businessPartner: string }[]
  actions: { name: string; verb: string; ref: string; description: string }[]
  files: { filename: string; mimeType: string; size: string }[]
}

export function InteropRegistryPage() {
  return (
    <>
      <PageHeader
        breadcrumb="Interoperability / Service Registry"
        title="Service Registry"
        description="External services known to the namespace (name, domain and version). Edit the core fields, topics and attributes; contacts, actions and files are shown read-only. The public registry is not part of this page."
      />
      <WithNs>{(ns, picker) => <Registry ns={ns} picker={picker} />}</WithNs>
    </>
  )
}

function Registry({ ns, picker }: { ns: string; picker: ReactNode }) {
  const lock = useLock('HCMP_Config')
  const list = useApi<{ rows: Svc[]; stages: string; styles: string }>(`/interop/${enc(ns)}/registry/services`)
  const [edit, setEdit] = useState<string | 'new' | null>(null)
  const [del, setDel] = useState<Svc | null>(null)
  return (
    <>
      <div style={bar}>
        {picker}
        <button className="btn btn-primary" onClick={() => setEdit('new')} {...lock}>
          New service…
        </button>
      </div>
      <ErrorBox text={list.error} />
      {!list.data && !list.error && <Loading />}
      {list.data && (
        <DataTable
          columns={[
            { key: 'name', label: 'Name', mono: true, render: (s: Svc) => <button className="btn btn-ghost mono" style={{ padding: '0 6px', minHeight: 28, height: 28 }} onClick={() => setEdit(s.id)}>{s.name}</button>, text: (s) => s.name },
            { key: 'domain', label: 'Domain', mono: true },
            { key: 'version', label: 'Version', mono: true },
            { key: 'stage', label: 'Stage' },
            { key: 'protocol', label: 'Protocol' },
            { key: 'endpoint', label: 'Endpoint', mono: true },
            { key: 'lastModified', label: 'Modified', render: (s: Svc) => <RelTime value={s.lastModified} />, text: (s) => s.lastModified },
          ]}
          rows={list.data.rows}
          rowKey={(s) => s.id}
          renderActions={(s) => (
            <RowMenu label={`Actions for ${s.name}`}>
              <button role="menuitem" onClick={() => setEdit(s.id)}>
                {lock.disabled ? 'View…' : 'View / edit…'}
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => setDel(s)} disabled={!!lock.disabled} title={lock.title}>
                Delete…
              </button>
            </RowMenu>
          )}
        />
      )}
      {edit && list.data && <SvcDialog ns={ns} id={edit === 'new' ? null : edit} stages={list.data.stages.split(',')} styles={list.data.styles.split(',')} onClose={() => setEdit(null)} onSaved={() => { setEdit(null); list.reload() }} />}
      {del && (
        <DeleteDialog
          title={`Delete service ${del.name} ${del.version}?`}
          consequence="The registry entry with its attributes, contacts, actions and files is deleted."
          path={`/interop/${enc(ns)}/registry/services/${enc(del.id)}`}
          label="Delete service"
          onClose={() => setDel(null)}
          onDone={() => { setDel(null); list.reload() }}
        />
      )}
    </>
  )
}

function SvcDialog({ ns, id, stages, styles, onClose, onSaved }: { ns: string; id: string | null; stages: string[]; styles: string[]; onClose: () => void; onSaved: () => void }) {
  const lock = useLock('HCMP_Config')
  const cur = useApi<SvcDetail>(id ? `/interop/${enc(ns)}/registry/services/${enc(id)}` : null)
  if (id && !cur.data) {
    return (
      <FormDialog title="Service" onClose={onClose} valid={false} label="Save" save={async () => undefined}>
        <ErrorBox text={cur.error} />
        {!cur.error && <Loading />}
      </FormDialog>
    )
  }
  return <SvcForm ns={ns} id={id} d={cur.data} stages={stages} styles={styles} readOnly={!!lock.disabled} onClose={onClose} onSaved={onSaved} />
}

function SvcForm({ ns, id, d, stages, styles, readOnly, onClose, onSaved }: { ns: string; id: string | null; d: SvcDetail | null; stages: string[]; styles: string[]; readOnly: boolean; onClose: () => void; onSaved: () => void }) {
  const [f, setF] = useState({ name: d?.name ?? '', domain: d?.domain ?? '', version: d?.version ?? '', endpoint: d?.endpoint ?? '', protocol: d?.protocol ?? '', description: d?.description ?? '', topics: (d?.topics ?? []).join(', ') })
  const [stage, setStage] = useState(d?.stage ?? 'Concept')
  const [style, setStyle] = useState(d?.responseStyle ?? '')
  const [attrs, setAttrs] = useState(d?.attributes ?? [])
  return (
    <FormDialog
      title={id ? `Service ${d?.name} ${d?.version}` : 'New service'}
      onClose={onClose}
      valid={!readOnly && !!f.name.trim() && !!f.domain.trim() && !!f.version.trim()}
      label="Save service"
      save={async () => {
        const body = { ...(id ? {} : { name: f.name, domain: f.domain, version: f.version }), endpoint: f.endpoint, protocol: f.protocol, description: f.description, stage, responseStyle: style, topics: f.topics.split(',').map((t) => t.trim()).filter(Boolean), attributes: attrs.filter((a) => a.name.trim()) }
        await apiFetch(`/interop/${enc(ns)}/registry/services${id ? `/${enc(id)}` : ''}`, { method: id ? 'PUT' : 'POST', body: JSON.stringify(body) })
        onSaved()
      }}
    >
      {readOnly && <p className="dim" style={{ margin: 0 }}>Read-only: editing needs the HCMP_Config permission.</p>}
      <Txt f={f} setF={setF} k="name" label="Name" id="sr-n" mono disabled={!!id} />
      <Txt f={f} setF={setF} k="domain" label="Domain" id="sr-d" mono disabled={!!id} />
      <Txt f={f} setF={setF} k="version" label="Version" id="sr-v" mono disabled={!!id} />
      <Field label="Stage" id="sr-s">
        <select id="sr-s" className="input" value={stage} onChange={(e) => setStage(e.target.value)} disabled={readOnly}>
          {stages.map((s) => (
            <option key={s}>{s}</option>
          ))}
        </select>
      </Field>
      <Txt f={f} setF={setF} k="protocol" label="Protocol" id="sr-p" disabled={readOnly} />
      <Txt f={f} setF={setF} k="endpoint" label="Endpoint" id="sr-e" mono disabled={readOnly} />
      <Field label="Response style" id="sr-r">
        <select id="sr-r" className="input" value={style} onChange={(e) => setStyle(e.target.value)} disabled={readOnly}>
          <option value="">(none)</option>
          {styles.map((s) => (
            <option key={s}>{s}</option>
          ))}
        </select>
      </Field>
      <Txt f={f} setF={setF} k="topics" label="Topics (comma separated)" id="sr-t" disabled={readOnly} />
      <Txt f={f} setF={setF} k="description" label="Description" id="sr-x" disabled={readOnly} />
      <H2>Attributes</H2>
      {attrs.map((a, i) => (
        <div key={i} style={{ display: 'flex', gap: 8 }}>
          <input aria-label={`Attribute ${i + 1} name`} className="input mono" value={a.name} disabled={readOnly} onChange={(e) => setAttrs(attrs.map((x, j) => (j === i ? { ...x, name: e.target.value } : x)))} />
          <input aria-label={`Attribute ${i + 1} value`} className="input" style={{ flex: 1 }} value={a.value} disabled={readOnly} onChange={(e) => setAttrs(attrs.map((x, j) => (j === i ? { ...x, value: e.target.value } : x)))} />
          <button type="button" className="iconbtn" aria-label={`Remove attribute ${i + 1}`} disabled={readOnly} onClick={() => setAttrs(attrs.filter((_, j) => j !== i))}>
            ✕
          </button>
        </div>
      ))}
      <div>
        <button type="button" className="btn" disabled={readOnly} onClick={() => setAttrs([...attrs, { name: '', value: '' }])}>
          Add attribute
        </button>
      </div>
      {d && (d.contacts.length > 0 || d.actions.length > 0 || d.files.length > 0) && (
        <>
          <H2>Contacts, actions, files (read-only)</H2>
          <ul style={{ margin: 0, paddingLeft: 18, fontSize: 13.5 }}>
            {d.contacts.map((c, i) => <li key={`c${i}`}>Contact: {c.identity} ({c.type}) {c.details}</li>)}
            {d.actions.map((a, i) => <li key={`a${i}`}>Action: <span className="mono">{a.verb} {a.name} {a.ref}</span> {a.description}</li>)}
            {d.files.map((x, i) => <li key={`f${i}`}>File: <span className="mono">{x.filename}</span> {x.mimeType} {x.size}</li>)}
          </ul>
        </>
      )}
    </FormDialog>
  )
}
