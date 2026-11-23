import { useState, type FormEvent } from 'react'
import { useNavigate } from 'react-router-dom'
import { can } from '../lib/authzGate'
import { apiFetch, hasRemoteAuth, probeInstance, setRemoteAuth } from '../lib/apiClient'
import { instanceLabel, useTarget, type Instance } from '../lib/target'
import { ConfirmDialog } from './ConfirmDialog'
import { Modal } from './Modal'

/// Sign in to ONE other instance with an account that exists there (or has another password there). The login is sent
/// only to that instance (X-HCMP-Remote-Authorization through the /remote proxy); the local login is unchanged.
export function InstanceLogin({ instance, onClose, rejected }: { instance: Instance; onClose: () => void; rejected?: boolean }) {
  const [user, setUser] = useState('')
  const [pw, setPw] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const submit = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    setError('')
    setRemoteAuth(instance.id, `Basic ${btoa(`${user}:${pw}`)}`)
    const r = await probeInstance(instance.id)
    if (r.state === 'ok') {
      window.location.reload() // every page, the license and /me refetch as the new account
      return
    }
    setRemoteAuth(instance.id, null)
    setBusy(false)
    setError(r.state === 'auth' ? `Wrong username or password on ${instanceLabel(instance)}.` : `${instanceLabel(instance)} did not answer (${r.state}).`)
  }
  return (
    <Modal title={`Sign in to ${instanceLabel(instance)}`} onClose={onClose}>
      <form onSubmit={submit} style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
        <p style={{ margin: 0, fontSize: 14 }}>
          {rejected ? 'Your account is not valid on ' : 'Use another account on '}
          <b>{instance.hostname}:{instance.webServerPort}</b>. Sign in with an account of that instance; it is used only for calls to it, and
          kept until you sign out.
          {!instance.useHttps && ' Plain http: this password crosses the network unencrypted.'}
        </p>
        <label htmlFor="il-user">Username</label>
        <input id="il-user" className="input" autoComplete="off" value={user} onChange={(e) => setUser(e.target.value)} required autoFocus />
        <label htmlFor="il-pw">Password</label>
        <input id="il-pw" className="input" type="password" autoComplete="new-password" value={pw} onChange={(e) => setPw(e.target.value)} required />
        {error && (
          <p role="alert" style={{ margin: 0, color: 'var(--danger)', fontSize: 14 }}>
            {error}
          </p>
        )}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <button type="button" className="btn" onClick={onClose}>
            Cancel
          </button>
          <button type="submit" className="btn btn-primary" disabled={busy || !user || !pw}>
            Sign in
          </button>
        </div>
      </form>
    </Modal>
  )
}

/// The actions on one other instance, shared by the rail tile menu, the top-bar chip and the Instances page:
/// items(instance) = the menuitem buttons (inside a RowMenu), dialogs = the sign-in / remove dialogs to render once.
export function useInstanceActions() {
  const { select, reload, localMe, selected } = useTarget()
  const navigate = useNavigate()
  const [login, setLogin] = useState<Instance | null>(null)
  const [removing, setRemoving] = useState<Instance | null>(null)
  const [error, setError] = useState('')
  const canRemove = can(localMe, 'HCMP_Mirror')
  const remove = async () => {
    if (!removing) return
    try {
      await apiFetch(`/nodes/${removing.id}`, { method: 'DELETE' }, true) // the registry lives on THIS instance
      setRemoteAuth(removing.id, null)
      if (selected?.id === removing.id) select(null)
      setRemoving(null)
      reload()
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    }
  }
  const items = (i: Instance) => (
    <>
      <button role="menuitem" disabled={selected?.id === i.id} onClick={() => select(i.id)}>
        {selected?.id === i.id ? 'Open (current)' : 'Open'}
      </button>
      <button role="menuitem" onClick={() => setLogin(i)}>
        Sign in as another user…
      </button>
      {hasRemoteAuth(i.id) && (
        <button
          role="menuitem"
          onClick={() => {
            setRemoteAuth(i.id, null)
            window.location.reload()
          }}
        >
          Use my own login
        </button>
      )}
      <button role="menuitem" onClick={() => navigate('/instances')}>
        Manage instances…
      </button>
      {canRemove && (
        <button
          role="menuitem"
          className="menu-danger"
          onClick={() => {
            setError('')
            setRemoving(i)
          }}
        >
          Remove from list…
        </button>
      )}
    </>
  )
  const dialogs = (
    <>
      {login && <InstanceLogin instance={login} onClose={() => setLogin(null)} />}
      {removing && (
        <ConfirmDialog
          title={`Remove ${instanceLabel(removing)}`}
          consequence={
            <>
              Removes <b className="mono">{removing.hostname}:{removing.webServerPort}</b> from the instances HCMP manages from here. Nothing
              changes on that instance: HCMP stays installed there and can be added again.
            </>
          }
          confirmLabel="Remove"
          error={error || undefined}
          onConfirm={remove}
          onClose={() => setRemoving(null)}
        />
      )}
    </>
  )
  return { items, dialogs, openLogin: setLogin }
}
