import { useEffect, useState, type CSSProperties, type FormEvent, type ReactNode } from 'react'
import { DataTable } from '../components/DataTable'
import { Modal } from '../components/Modal'
import { RefInput } from '../components/RefInput'
import { PageHeader, RelTime, RowMenu, StatusPill } from '../components/ui'
import { Confirm, ErrorBox, Loading, type Ask } from './pageBits'
import { isYes } from './pageUtil'
import { notify, notifyError } from '../components/Notice'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

interface TaskRow {
  id: string
  name: string
  type: string
  namespace: string
  suspended: string
  lastFinished: string
  nextScheduled: string
}

interface TaskDetail {
  id: string
  name: string
  namespace: string
  description: string
  taskClass: string
  runAsUser: string
  suspended: number
  timePeriod: number
  timePeriodEvery: string
  timePeriodDay: string
  dailyFrequency: number
  dailyFrequencyTime: string
  dailyIncrement: string
  dailyStartTime: string
  dailyEndTime: string
  startDate: string
  endDate: string
  typeSettings: Record<string, unknown>
}

interface SchemaField {
  name: string
  type: string
}

const WEEKDAY_LABELS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']

interface FormState {
  name: string
  namespace: string
  description: string
  runAsUser: string
  taskClass: string
  suspended: boolean
  timePeriod: number
  timePeriodEvery: string
  weekDays: boolean[]
  monthDay: string
  dailyFrequency: number
  dailyFrequencyTime: number
  dailyIncrement: string
  dailyStartTime: string
  dailyEndTime: string
  startDate: string
  endDate: string
  typeSettings: Record<string, string>
}

function emptyForm(): FormState {
  return {
    name: '',
    namespace: 'USER',
    description: '',
    runAsUser: '',
    taskClass: '',
    suspended: false,
    timePeriod: 0,
    timePeriodEvery: '1',
    weekDays: new Array(7).fill(false),
    monthDay: '1',
    dailyFrequency: 0,
    dailyFrequencyTime: 0,
    dailyIncrement: '',
    dailyStartTime: '00:00',
    dailyEndTime: '',
    startDate: new Date().toISOString().slice(0, 10),
    endDate: '',
    typeSettings: {},
  }
}

function detailToForm(d: TaskDetail): FormState {
  const weekDays = new Array(7).fill(false)
  if (d.timePeriod === 1) {
    for (const ch of d.timePeriodDay) {
      const n = Number(ch)
      if (n >= 1 && n <= 7) weekDays[n - 1] = true
    }
  }
  return {
    name: d.name,
    namespace: d.namespace,
    description: d.description ?? '',
    runAsUser: d.runAsUser ?? '',
    taskClass: d.taskClass,
    suspended: Boolean(d.suspended),
    timePeriod: d.timePeriod ?? 0,
    timePeriodEvery: String(d.timePeriodEvery || '1'),
    weekDays,
    monthDay: d.timePeriod === 2 ? d.timePeriodDay || '1' : '1',
    dailyFrequency: d.dailyFrequency ?? 0,
    dailyFrequencyTime: Number(d.dailyFrequencyTime || 0),
    dailyIncrement: String(d.dailyIncrement ?? ''),
    dailyStartTime: (d.dailyStartTime || '00:00:00').slice(0, 5),
    dailyEndTime: (d.dailyEndTime || '').slice(0, 5),
    startDate: d.startDate || new Date().toISOString().slice(0, 10),
    endDate: d.endDate || '',
    typeSettings: Object.fromEntries(Object.entries(d.typeSettings || {}).map(([k, v]) => [k, String(v)])),
  }
}

function buildPayload(form: FormState) {
  let timePeriodDay = ''
  if (form.timePeriod === 1) {
    timePeriodDay = form.weekDays.map((on, i) => (on ? String(i + 1) : '')).join('')
  } else if (form.timePeriod === 2) {
    timePeriodDay = form.monthDay
  }
  return {
    name: form.name,
    namespace: form.namespace,
    description: form.description,
    runAsUser: form.runAsUser,
    taskClass: form.taskClass,
    suspended: form.suspended,
    timePeriod: form.timePeriod,
    timePeriodEvery: form.timePeriod === 5 ? '' : form.timePeriodEvery,
    timePeriodDay,
    dailyFrequency: form.dailyFrequency,
    dailyFrequencyTime: form.dailyFrequency === 1 ? form.dailyFrequencyTime : '',
    dailyIncrement: form.dailyFrequency === 1 ? form.dailyIncrement : '',
    dailyStartTime: form.dailyStartTime,
    dailyEndTime: form.dailyFrequency === 1 ? form.dailyEndTime : '',
    startDate: form.startDate,
    endDate: form.endDate,
    typeSettings: form.typeSettings,
  }
}

/// System Operations / Task Manager — full CRUD, form driven by the selected task type
/// (%ZHCMP.Portal.Tasks: GET /task-types for the dropdown, GET /task-types/:class/schema for
/// that type's own fields). Scheduling supports Daily/Weekly/Monthly/On Demand — RunAfter (chain
/// off another task) and MonthlySpecial ("2nd Saturday of the month") are deliberately left out
/// of this form (real but niche modes; would need a task picker / week+day picker respectively).
export function TasksPage() {
  const lockOperate = useLock('HCMP_Security')
  const [rows, setRows] = useState<TaskRow[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [taskTypes, setTaskTypes] = useState<string[]>([])
  const [modal, setModal] = useState<null | { mode: 'create' } | { mode: 'edit'; id: string }>(null)
  const [form, setForm] = useState<FormState>(emptyForm())
  const [schema, setSchema] = useState<SchemaField[]>([])
  const [formError, setFormError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [ask, setAsk] = useState<Ask | null>(null)

  const load = () => {
    setError(null)
    apiFetch<TaskRow[]>('/tasks')
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }

  useEffect(load, [])
  useEffect(() => {
    apiFetch<string[]>('/task-types').then(setTaskTypes).catch(() => setTaskTypes([]))
  }, [])

  const loadSchema = (taskClass: string) => {
    if (!taskClass) {
      setSchema([])
      return
    }
    apiFetch<SchemaField[]>(`/task-types/${encodeURIComponent(taskClass)}/schema`)
      .then(setSchema)
      .catch(() => setSchema([]))
  }

  const openCreate = () => {
    setForm(emptyForm())
    setSchema([])
    setFormError(null)
    setModal({ mode: 'create' })
  }

  const openEdit = async (row: TaskRow) => {
    setFormError(null)
    try {
      const detail = await apiFetch<TaskDetail>(`/tasks/${row.id}`)
      setForm(detailToForm(detail))
      loadSchema(detail.taskClass)
      setModal({ mode: 'edit', id: row.id })
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err))
    }
  }

  const run = async (row: TaskRow) => {
    try {
      const res = await apiFetch<{ ok: boolean; error?: string }>(`/tasks/${row.id}/run`, { method: 'POST' })
      if (!res.ok) throw new Error(res.error || 'Run failed.')
      notify(`Task "${row.name}" is queued: the task manager runs it within a minute.`, 'Run task')
      load()
      setTimeout(load, 65000) // RunNow only queues it: the task manager picks it up on its next minute tick
    } catch (err) {
      notifyError(err, 'Run task')
    }
  }

  const remove = (row: TaskRow) =>
    setAsk({
      title: `Delete task "${row.name}"?`,
      body: 'The task and its schedule are removed permanently; it will not run again. This cannot be undone.',
      label: 'Delete task',
      run: async () => {
        await apiFetch(`/tasks/${row.id}`, { method: 'DELETE' })
        load()
      },
    })

  const submit = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    setFormError(null)
    try {
      const payload = buildPayload(form)
      const res =
        modal?.mode === 'create'
          ? await apiFetch<{ ok: boolean; error?: string }>('/tasks', { method: 'POST', body: JSON.stringify(payload) })
          : await apiFetch<{ ok: boolean; error?: string }>(`/tasks/${modal!.id}`, { method: 'PUT', body: JSON.stringify(payload) })
      if (!res.ok) {
        setFormError(res.error || 'Save failed.')
        return
      }
      setModal(null)
      load()
    } catch (err) {
      setFormError(err instanceof Error ? err.message : String(err))
    } finally {
      setBusy(false)
    }
  }

  return (
    <>
      <PageHeader
        breadcrumb="Monitoring / Task Manager"
        title="Task Manager"
        description={rows ? `${rows.length} scheduled tasks · ${rows.filter((r) => isYes(r.suspended)).length} suspended` : 'Scheduled and on-demand tasks on this instance.'}
        actions={
          <button className="btn btn-primary" onClick={openCreate} {...lockOperate}>
            + New Task
          </button>
        }
      />

      {!rows && !error && <Loading />}
      <ErrorBox text={error && `Could not reach the HCMP API: ${error}`} />
      {rows && (
        <DataTable<TaskRow>
          columns={[
            { key: 'name', label: 'Name', mono: true },
            { key: 'type', label: 'Type' },
            { key: 'namespace', label: 'Namespace', mono: true },
            {
              key: 'suspended',
              label: 'Status',
              text: (r) => (isYes(r.suspended) ? 'Suspended' : 'Enabled'),
              render: (r) => <StatusPill tone={isYes(r.suspended) ? 'warning' : 'success'}>{isYes(r.suspended) ? 'Suspended' : 'Enabled'}</StatusPill>,
            },
            { key: 'lastFinished', label: 'Last finished', text: (r) => r.lastFinished || 'never', render: (r) => <RelTime value={r.lastFinished} /> },
            { key: 'nextScheduled', label: 'Next scheduled', mono: true },
          ]}
          rows={rows}
          rowKey={(r) => r.id}
          renderActions={(row) => (
            <RowMenu label={`Actions for ${row.name}`}>
              <button role="menuitem" onClick={() => openEdit(row)} {...lockOperate}>
                Edit
              </button>
              <button role="menuitem" onClick={() => run(row)} {...lockOperate}>
                Run
              </button>
              <button role="menuitem" className="menu-danger" onClick={() => remove(row)} {...lockOperate}>
                Delete…
              </button>
            </RowMenu>
          )}
        />
      )}
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}

      {modal && (
        <Modal title={modal.mode === 'create' ? 'New Task' : `Edit ${form.name}`} onClose={() => setModal(null)}>
          <form onSubmit={submit} style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
            <ErrorBox text={formError} />

            <Field label="Name">
              <input className="input" value={form.name} onChange={(e) => setForm((f) => ({ ...f, name: e.target.value }))} required />
            </Field>
            <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
              <Field label="Namespace" style={{ flex: '1 1 140px' }}>
                <RefInput kind="namespace" className="input mono" value={form.namespace} onChange={(v) => setForm((f) => ({ ...f, namespace: v }))} required />
              </Field>
              <Field label="Run As User" style={{ flex: '1 1 140px' }}>
                <RefInput kind="user" value={form.runAsUser} onChange={(v) => setForm((f) => ({ ...f, runAsUser: v }))} />
              </Field>
            </div>
            <Field label="Description">
              <input className="input" value={form.description} onChange={(e) => setForm((f) => ({ ...f, description: e.target.value }))} />
            </Field>

            <Field label="Task Type">
              <select
                className="input"
                value={form.taskClass}
                onChange={(e) => {
                  const taskClass = e.target.value
                  setForm((f) => ({ ...f, taskClass, typeSettings: {} }))
                  loadSchema(taskClass)
                }}
                required
              >
                <option value="" disabled>
                  Select a task type…
                </option>
                {taskTypes.map((t) => (
                  <option key={t} value={t}>
                    {t.replace('%SYS.Task.', '')}
                  </option>
                ))}
              </select>
            </Field>

            {schema.length > 0 && (
              <div className="card" style={{ padding: 14, display: 'flex', flexDirection: 'column', gap: 12, background: 'var(--bg)' }}>
                <div style={{ fontSize: 13, fontWeight: 600, color: 'var(--text-dim)' }}>
                  {form.taskClass.replace('%SYS.Task.', '')} settings
                </div>
                {schema.map((field) => (
                  <Field key={field.name} label={field.name}>
                    {field.type === '%Boolean' ? (
                      <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 14 }}>
                        <input
                          type="checkbox"
                          checked={form.typeSettings[field.name] === '1'}
                          onChange={(e) =>
                            setForm((f) => ({
                              ...f,
                              typeSettings: { ...f.typeSettings, [field.name]: e.target.checked ? '1' : '0' },
                            }))
                          }
                        />
                        Enabled
                      </label>
                    ) : (
                      <input
                        type={field.type === '%Integer' || field.type === '%Numeric' ? 'number' : 'text'}
                        className="input"
                        value={form.typeSettings[field.name] ?? ''}
                        onChange={(e) =>
                          setForm((f) => ({ ...f, typeSettings: { ...f.typeSettings, [field.name]: e.target.value } }))
                        }
                      />
                    )}
                  </Field>
                ))}
              </div>
            )}

            <div className="card" style={{ padding: 14, display: 'flex', flexDirection: 'column', gap: 12, background: 'var(--bg)' }}>
              <div style={{ fontSize: 13, fontWeight: 600, color: 'var(--text-dim)' }}>
                Schedule
              </div>

              <Field label="Repeat">
                <select
                  className="input"
                  value={form.timePeriod}
                  onChange={(e) => setForm((f) => ({ ...f, timePeriod: Number(e.target.value) }))}
                >
                  <option value={0}>Daily</option>
                  <option value={1}>Weekly</option>
                  <option value={2}>Monthly</option>
                  <option value={5}>On Demand (manual only)</option>
                </select>
              </Field>

              {form.timePeriod !== 5 && (
                <Field label={form.timePeriod === 0 ? 'Every N days' : form.timePeriod === 1 ? 'Every N weeks' : 'Every N months'}>
                  <input
                    type="number"
                    min={1}
                    className="input"
                    value={form.timePeriodEvery}
                    onChange={(e) => setForm((f) => ({ ...f, timePeriodEvery: e.target.value }))}
                  />
                </Field>
              )}

              {form.timePeriod === 1 && (
                <fieldset style={{ border: 0, padding: 0, margin: 0 }}>
                  <legend style={{ fontSize: 13, fontWeight: 500, color: 'var(--text-dim)', marginBottom: 5 }}>On these days</legend>
                  <div style={{ display: 'flex', gap: 12, flexWrap: 'wrap' }}>
                    {WEEKDAY_LABELS.map((label, i) => (
                      <label key={label} style={{ display: 'flex', alignItems: 'center', gap: 5, fontSize: 14 }}>
                        <input
                          type="checkbox"
                          checked={form.weekDays[i]}
                          onChange={(e) =>
                            setForm((f) => {
                              const weekDays = [...f.weekDays]
                              weekDays[i] = e.target.checked
                              return { ...f, weekDays }
                            })
                          }
                        />
                        {label}
                      </label>
                    ))}
                  </div>
                </fieldset>
              )}

              {form.timePeriod === 2 && (
                <Field label="Day of month (31 = last day)">
                  <input
                    type="number"
                    min={1}
                    max={31}
                    className="input"
                    value={form.monthDay}
                    onChange={(e) => setForm((f) => ({ ...f, monthDay: e.target.value }))}
                  />
                </Field>
              )}

              {form.timePeriod !== 5 && (
                <>
                  <Field label="Frequency">
                    <select
                      className="input"
                      value={form.dailyFrequency}
                      onChange={(e) => setForm((f) => ({ ...f, dailyFrequency: Number(e.target.value) }))}
                    >
                      <option value={0}>Once</option>
                      <option value={1}>Several times</option>
                    </select>
                  </Field>

                  {form.dailyFrequency === 0 ? (
                    <Field label="Time">
                      <input
                        type="time"
                        className="input"
                        value={form.dailyStartTime}
                        onChange={(e) => setForm((f) => ({ ...f, dailyStartTime: e.target.value }))}
                      />
                    </Field>
                  ) : (
                    <>
                      <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
                        <Field label="Every" style={{ flex: '1 1 140px' }}>
                          <input
                            type="number"
                            min={1}
                            className="input"
                            value={form.dailyIncrement}
                            onChange={(e) => setForm((f) => ({ ...f, dailyIncrement: e.target.value }))}
                          />
                        </Field>
                        <Field label="Unit" style={{ flex: '1 1 140px' }}>
                          <select
                            className="input"
                            value={form.dailyFrequencyTime}
                            onChange={(e) => setForm((f) => ({ ...f, dailyFrequencyTime: Number(e.target.value) }))}
                          >
                            <option value={0}>Minutes</option>
                            <option value={1}>Hours</option>
                          </select>
                        </Field>
                      </div>
                      <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
                        <Field label="Start time" style={{ flex: '1 1 140px' }}>
                          <input
                            type="time"
                            className="input"
                            value={form.dailyStartTime}
                            onChange={(e) => setForm((f) => ({ ...f, dailyStartTime: e.target.value }))}
                          />
                        </Field>
                        <Field label="End time" style={{ flex: '1 1 140px' }}>
                          <input
                            type="time"
                            className="input"
                            value={form.dailyEndTime}
                            onChange={(e) => setForm((f) => ({ ...f, dailyEndTime: e.target.value }))}
                          />
                        </Field>
                      </div>
                    </>
                  )}
                </>
              )}

              <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
                <Field label="Start date" style={{ flex: '1 1 140px' }}>
                  <input
                    type="date"
                    className="input"
                    value={form.startDate}
                    onChange={(e) => setForm((f) => ({ ...f, startDate: e.target.value }))}
                    required
                  />
                </Field>
                <Field label="End date (optional)" style={{ flex: '1 1 140px' }}>
                  <input
                    type="date"
                    className="input"
                    value={form.endDate}
                    onChange={(e) => setForm((f) => ({ ...f, endDate: e.target.value }))}
                  />
                </Field>
              </div>

              <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 13 }}>
                <input
                  type="checkbox"
                  checked={form.suspended}
                  onChange={(e) => setForm((f) => ({ ...f, suspended: e.target.checked }))}
                />
                Suspended
              </label>
            </div>

            <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
              <button type="button" className="btn" onClick={() => setModal(null)}>
                Cancel
              </button>
              <button type="submit" className="btn btn-primary" disabled={busy}>
                {busy ? 'Saving…' : 'Save'}
              </button>
            </div>
          </form>
        </Modal>
      )}
    </>
  )
}

/// Wrapping <label>: the control inside is the labelled one (no ids needed).
function Field({ label, children, style }: { label: string; children: ReactNode; style?: CSSProperties }) {
  return (
    <label style={{ display: 'flex', flexDirection: 'column', gap: 5, minWidth: 0, ...style }}>
      <span style={{ fontSize: 13, fontWeight: 500, color: 'var(--text-dim)' }}>{label}</span>
      {children}
    </label>
  )
}
