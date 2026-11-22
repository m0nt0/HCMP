import { useEffect, useState, type CSSProperties } from 'react'
import { InfoIcon } from '../components/icons'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

interface Settings {
  AuditEnabled: number
  PasswordPattern: string
  PasswordExpirationDays: number
  InvalidLoginLimit: number
  InvalidLoginAction: number
  InactiveLimit: number
  LoginCookieTimeout: number
  EscalateLoginTimeout: number
  EscalateAuthTimeout: number
  TwoFactorEnabled: number
  TwoFactorFrom: string
  TwoFactorPWIssuer: string
  TwoFactorTimeout: number
  SecurityDomains: number
  DefaultSecurityDomain: string
  SQLSecurity: number
  ConfigurationSecurityEnabled: number
  [key: string]: unknown
}

/// Security → System Security Settings, a single system-wide record (Security.System — same
/// singleton shape as IMPHC's own settings), so this isn't a CrudListPage list, just a form that
/// GETs once and PUTs the whole object back on save.
export function SecuritySettingsPage() {
  const lockSecurity = useLock('IMPHC_Security')
  const [values, setValues] = useState<Settings | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [saved, setSaved] = useState(false)

  useEffect(() => {
    apiFetch<Settings>('/security-settings')
      .then(setValues)
      .catch((err: Error) => setError(err.message))
  }, [])

  const set = (key: string, value: unknown) => {
    setSaved(false)
    setValues((v) => (v ? { ...v, [key]: value } : v))
  }

  const save = async () => {
    if (!values) return
    setBusy(true)
    setError(null)
    try {
      await apiFetch('/security-settings', { method: 'PUT', body: JSON.stringify(values) })
      setSaved(true)
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err))
    } finally {
      setBusy(false)
    }
  }

  return (
    <>
      <div style={{ display: 'flex', alignItems: 'flex-start', justifyContent: 'space-between' }}>
        <div>
          <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>Security / System Security Settings</div>
          <h1 style={{ fontSize: 24 }}>System Security Settings</h1>
          <p style={{ margin: '6px 0 0', fontSize: 13, color: 'var(--text-dim)', maxWidth: 640 }}>
            System-wide authentication, password policy, login throttling and two-factor defaults (Security.System). LDAP
            connection details live under Security / LDAP.
          </p>
        </div>
        <button className="btn btn-primary" disabled={!values || busy} onClick={save} {...lockSecurity}>
          {busy ? 'Saving…' : 'Save'}
        </button>
      </div>

      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>{error}</span>
        </div>
      )}
      {saved && (
        <div className="callout" style={{ background: 'var(--success-soft, var(--surface))', color: 'var(--text)' }}>
          Saved.
        </div>
      )}

      {!values && !error && (
        <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 13 }}>
          Loading…
        </div>
      )}

      {values && (
        <div style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
          <Section title="Auditing">
            <Checkbox label="Enable auditing" checked={Boolean(values.AuditEnabled)} onChange={(v) => set('AuditEnabled', v ? 1 : 0)} />
          </Section>

          <Section title="Password policy">
            <Field label="Password pattern" value={values.PasswordPattern} onChange={(v) => set('PasswordPattern', v)} placeholder="3.255ANP" />
            <Field label="Password expiration (days, 0 = never)" type="number" value={values.PasswordExpirationDays} onChange={(v) => set('PasswordExpirationDays', Number(v))} />
          </Section>

          <Section title="Login throttling">
            <Field label="Invalid login limit" type="number" value={values.InvalidLoginLimit} onChange={(v) => set('InvalidLoginLimit', Number(v))} />
            <Field label="Invalid login action (0=disable, 1=delay, 2=none)" type="number" value={values.InvalidLoginAction} onChange={(v) => set('InvalidLoginAction', Number(v))} />
            <Field label="Inactive account limit (days)" type="number" value={values.InactiveLimit} onChange={(v) => set('InactiveLimit', Number(v))} />
          </Section>

          <Section title="Sessions">
            <Field label="Login cookie timeout (seconds, 0 = session)" type="number" value={values.LoginCookieTimeout} onChange={(v) => set('LoginCookieTimeout', Number(v))} />
            <Field label="Escalation login timeout (seconds)" type="number" value={values.EscalateLoginTimeout} onChange={(v) => set('EscalateLoginTimeout', Number(v))} />
            <Field label="Escalation auth timeout (seconds)" type="number" value={values.EscalateAuthTimeout} onChange={(v) => set('EscalateAuthTimeout', Number(v))} />
          </Section>

          <Section title="Two-factor authentication">
            <Checkbox label="Enable two-factor by default" checked={Boolean(values.TwoFactorEnabled)} onChange={(v) => set('TwoFactorEnabled', v ? 1 : 0)} />
            <Field label="Sender email (From)" value={values.TwoFactorFrom} onChange={(v) => set('TwoFactorFrom', v)} />
            <Field label="TOTP issuer name" value={values.TwoFactorPWIssuer} onChange={(v) => set('TwoFactorPWIssuer', v)} />
            <Field label="Two-factor timeout (seconds)" type="number" value={values.TwoFactorTimeout} onChange={(v) => set('TwoFactorTimeout', Number(v))} />
          </Section>

          <Section title="Security domains">
            <Checkbox label="Enable security domains" checked={Boolean(values.SecurityDomains)} onChange={(v) => set('SecurityDomains', v ? 1 : 0)} />
            <Field label="Default security domain" value={values.DefaultSecurityDomain} onChange={(v) => set('DefaultSecurityDomain', v)} />
            <Checkbox label="Enable SQL security" checked={Boolean(values.SQLSecurity)} onChange={(v) => set('SQLSecurity', v ? 1 : 0)} />
            <Checkbox label="Enable configuration security" checked={Boolean(values.ConfigurationSecurityEnabled)} onChange={(v) => set('ConfigurationSecurityEnabled', v ? 1 : 0)} />
          </Section>
        </div>
      )}
    </>
  )
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div className="card" style={{ padding: 18 }}>
      <h2 style={{ fontSize: 14, fontWeight: 600, margin: '0 0 12px' }}>{title}</h2>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 12, maxWidth: 480 }}>{children}</div>
    </div>
  )
}

function Field({
  label,
  value,
  onChange,
  type = 'text',
  placeholder,
}: {
  label: string
  value: unknown
  onChange: (v: string) => void
  type?: string
  placeholder?: string
}) {
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
      <label style={{ fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' }}>{label}</label>
      <input
        type={type}
        value={String(value ?? '')}
        placeholder={placeholder}
        onChange={(e) => onChange(e.target.value)}
        style={inputStyle}
      />
    </div>
  )
}

function Checkbox({ label, checked, onChange }: { label: string; checked: boolean; onChange: (v: boolean) => void }) {
  return (
    <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 13 }}>
      <input type="checkbox" checked={checked} onChange={(e) => onChange(e.target.checked)} />
      {label}
    </label>
  )
}

const inputStyle: CSSProperties = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '8px 10px',
  color: 'var(--text)',
}
