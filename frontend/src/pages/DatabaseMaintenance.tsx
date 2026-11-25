import { useState } from 'react'
import { Modal } from '../components/Modal'
import { apiFetch } from '../lib/apiClient'
import { ErrorBox, Field } from './pageBits'
import { errText } from './pageUtil'

export type MaintAction = 'compact' | 'defragment' | 'truncate'

const TEXT: Record<MaintAction, { title: string; label: string; body: string }> = {
  compact: { title: 'Compact', label: 'Compact', body: 'Moves data to free up space at the end of the file. Runs as a background task.' },
  defragment: { title: 'Defragment', label: 'Defragment', body: 'Rewrites globals so their blocks are contiguous. Runs as a background task.' },
  truncate: {
    title: 'Truncate',
    label: 'Truncate',
    body: 'Free space at the end of the file is returned to the file system. This runs now and the database is busy while it does.',
  },
}

/// Compact / Defragment / Truncate one local database (the routes under /background-tasks, which
/// run compact and defragment as real background jobs through the portal's own launcher).
export function DatabaseMaintenanceDialog({ action, name, directory, onClose }: { action: MaintAction; name: string; directory: string; onClose: () => void }) {
  const [param, setParam] = useState(action === 'compact' ? '90' : '0')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [done, setDone] = useState<string | null>(null)
  const t = TEXT[action]

  const run = async () => {
    setBusy(true)
    setError(null)
    try {
      const body = action === 'compact' ? { directory, targetPercent: Number(param) } : action === 'truncate' ? { directory, targetSize: Number(param) } : { directory }
      const res = await apiFetch<Record<string, unknown>>(`/background-tasks/${action}`, { method: 'POST', body: JSON.stringify(body) })
      setDone(action === 'truncate' ? `Truncate finished: ${JSON.stringify(res)}` : `${t.title} started. Follow its progress under Monitoring / Background Tasks.`)
    } catch (e) {
      setError(errText(e))
    } finally {
      setBusy(false)
    }
  }

  return (
    <Modal title={`${t.title} ${name}?`} onClose={onClose}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
        <div style={{ fontSize: 15 }}>{t.body}</div>
        {action !== 'defragment' && (
          <Field label={action === 'compact' ? 'Target % free' : 'Target size (MB, 0 = as small as possible)'} id="maint-param">
            <input id="maint-param" className="input mono" inputMode="numeric" value={param} disabled={busy || !!done} onChange={(e) => setParam(e.target.value)} />
          </Field>
        )}
        <ErrorBox text={error} />
        {done && (
          <div className="mono dim" role="status" style={{ fontSize: 13, overflowWrap: 'anywhere' }}>
            {done}
          </div>
        )}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <button className="btn" onClick={onClose}>
            {done ? 'Close' : 'Cancel'}
          </button>
          {!done && (
            <button className={action === 'truncate' ? 'btn btn-danger' : 'btn btn-primary'} disabled={busy} onClick={run}>
              {busy ? 'Working…' : t.label}
            </button>
          )}
        </div>
      </div>
    </Modal>
  )
}
