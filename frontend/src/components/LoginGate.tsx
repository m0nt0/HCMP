import { useState, type FormEvent, type ReactNode } from 'react'
import { useAuth } from '../lib/auth'

export function LoginGate({ children }: { children: ReactNode }) {
  const { credentials, error, login } = useAuth()
  const [username, setUsername] = useState('')
  const [password, setPassword] = useState('')

  if (credentials) return <>{children}</>

  const submit = (e: FormEvent) => {
    e.preventDefault()
    login(username, password)
  }

  return (
    <div
      style={{
        height: '100%',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        background: 'var(--bg)',
        color: 'var(--text)',
      }}
    >
      <form onSubmit={submit} className="card" style={{ width: 320, padding: 28, display: 'flex', flexDirection: 'column', gap: 16 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
          <div className="cardicon" style={{ background: 'none' }}>
            <img src={`${import.meta.env.BASE_URL}logo-mark.png`} alt="" width={26} height={26} style={{ borderRadius: 7 }} />
          </div>
          <div>
            <div style={{ fontFamily: 'var(--serif)', fontWeight: 500, fontSize: 17 }}>IMPHC</div>
            <div style={{ fontSize: 10, color: 'var(--text-faint)' }}>HardCore Management Portal</div>
          </div>
        </div>

        {error && (
          <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
            Invalid username or password.
          </div>
        )}

        <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
          <label htmlFor="username" style={{ fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' }}>
            Username
          </label>
          <input
            id="username"
            value={username}
            onChange={(e) => setUsername(e.target.value)}
            autoFocus
            style={inputStyle}
          />
        </div>
        <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
          <label htmlFor="password" style={{ fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' }}>
            Password
          </label>
          <input id="password" type="password" value={password} onChange={(e) => setPassword(e.target.value)} style={inputStyle} />
        </div>
        <button type="submit" className="btn btn-primary">
          Sign in
        </button>
      </form>
    </div>
  )
}

const inputStyle = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '8px 10px',
  color: 'var(--text)',
}
