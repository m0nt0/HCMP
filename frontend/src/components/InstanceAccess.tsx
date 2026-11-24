import { useState, type FormEvent } from 'react'
import { useNavigate } from 'react-router-dom'
import { can } from '../lib/authzGate'
import { apiFetch, hasRemoteAuth, probeInstance, setRemoteAuth } from '../lib/apiClient'
import { instanceLabel, useTarget, type Instance } from '../lib/target'
import { ConfirmDialog } from './ConfirmDialog'
import { notify } from './Notice'
import { InstallHcmpDialog } from './InstallHcmpDialog'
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
  const { select, reload, localMe, selected, health } = useTarget()
  const navigate = useNavigate()
  const [login, setLogin] = useState<Instance | null>(null)
  const [removing, setRemoving] = useState<Instance | null>(null)
  const [installing, setInstalling] = useState<Instance | null>(null)
  const [error, setError] = useState('')
  const canRemove = can(localMe, 'HCMP_Mirror')
  const canService = canRemove && can(localMe, 'HCMP_Security')
  const [service, setService] = useState<Instance[] | null>(null)
  const [serviceBusy, setServiceBusy] = useState(false)
  // HCMP_Service (%All, random 64-char password nobody sees) on each node, stored as its service account
  const setUpService = async () => {
    if (!service) return
    setServiceBusy(true)
    setError('')
    const lines: string[] = []
    for (const i of service) {
      try {
        const r = await apiFetch<{ created: boolean; connected: boolean }>(`/nodes/${i.id}/service-account`, { method: 'POST' }, true)
        lines.push(`${instanceLabel(i)}: HCMP_Service ${r.created ? 'created' : 'password rotated'}${r.connected ? ', connected' : ', but the test failed'}`)
      } catch (e) {
        lines.push(`${instanceLabel(i)}: failed - ${e instanceof Error ? e.message : String(e)}`)
      }
    }
    setServiceBusy(false)
    setService(null)
    reload()
    notify(lines.join('\n'), 'Service accounts')
  }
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
      {canRemove && health[i.id] === 'missing' && (
        <button role="menuitem" onClick={() => setInstalling(i)}>
          Install HCMP…
        </button>
      )}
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
      {canService && (
        <button role="menuitem" onClick={() => setService([i])}>
          Set up service account…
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
      {service && (
        <ConfirmDialog
          title={service.length === 1 ? `Service account on ${instanceLabel(service[0])}` : `Service accounts on ${service.length} instances`}
          consequence={
            <>
              Creates (or, if it exists, resets) the user <b className="mono">HCMP_Service</b> with role <b className="mono">%All</b> on{' '}
              {service.map(instanceLabel).join(', ')}, with a random 64-character password that nobody sees. HCMP stores it encrypted and
              uses it for background work from here: mirror config sync and the initial copy of mirrored databases. It is created with your
              login on each instance; running this again rotates the password.
            </>
          }
          confirmLabel={serviceBusy ? 'Working…' : 'Set up'}
          tone="primary"
          busy={serviceBusy}
          onConfirm={setUpService}
          onClose={() => setService(null)}
        />
      )}
      {installing && <InstallHcmpDialog instance={installing} onClose={() => setInstalling(null)} />}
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
  return { items, dialogs, openLogin: setLogin, setUpServiceFor: canService ? setService : null }
}
