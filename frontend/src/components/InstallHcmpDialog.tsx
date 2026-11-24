import { useState } from 'react'
import { useTarget, instanceLabel, type Instance } from '../lib/target'
import { AdminLoginForm, installOn } from './InstallHcmp'
import { Modal } from './Modal'
import { notify } from './Notice'

/// "Install HCMP…" on an instance that answers without HCMP (rail / Instances page): administrator login, used once, not stored.
export function InstallHcmpDialog({ instance, onClose }: { instance: Instance; onClose: () => void }) {
  const { reload } = useTarget()
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const go = async (admin: { username: string; password: string }) => {
    setBusy(true)
    setError('')
    try {
      const r = await installOn(instance.id, admin)
      reload()
      if (r.ok && r.node?.ok) {
        notify((r.log ?? []).join('\n'), `HCMP installed on ${instanceLabel(instance)}`)
        onClose()
        return
      }
      setError(r.error || r.node?.error || 'HCMP does not answer on that instance after the install.')
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    }
    setBusy(false)
  }
  return (
    <Modal title={`Install HCMP on ${instanceLabel(instance)}`} onClose={onClose}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
        <span style={{ fontSize: 13 }}>
          HCMP is not installed on <b>{instance.hostname}:{instance.webServerPort}</b>. It is installed through that instance's Atelier API: enter an
          administrator login for it (needs %Development and %Admin_Secure; used once, not stored).
        </span>
        {error && (
          <p role="alert" style={{ margin: 0, color: 'var(--danger)', fontSize: 14 }}>
            {error}
          </p>
        )}
        <AdminLoginForm busy={busy} onSubmit={go} />
      </div>
    </Modal>
  )
}
