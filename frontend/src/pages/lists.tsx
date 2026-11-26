import { CrudListPage } from '../components/CrudListPage'
import { DataTable } from '../components/DataTable'
import { notify, notifyError } from '../components/Notice'
import { ChipList, RowMenu, RelTime, StatusPill } from '../components/ui'
import { apiFetch } from '../lib/apiClient'
import { useLock } from '../lib/authz'
import { useEffect, useState } from 'react'
import { DatabaseMaintenanceDialog, type MaintAction } from './DatabaseMaintenance'
import { DatabaseEncryptDialog, NamespaceDeleteDialog } from './DbDialogs'
import { ErrorBox, H2, YesNo } from './pageBits'
import { isYes } from './pageUtil'
import { applicationsCrud, editOnlyCrud, noCreateCrud, restCrud, serversCrud } from '../lib/crudApis'

// Task Manager moved to pages/Tasks.tsx (full CRUD with a per-type dynamic form).

// --- Full CRUD areas ---

/// Built-in accounts the backend/IRIS depend on: tagged "system", no Delete in the ⋯ menu.
const SYSTEM_USERS = new Set(['CSPSystem', 'SuperUser', 'Admin', 'UnknownUser', 'IAM', 'HS_Services', 'irisowner'])
const isSystemUser = (u: { name: string }) => /^[_%]/.test(u.name) || SYSTEM_USERS.has(u.name)
const isSystemPrefixed = (r: { name: string }) => r.name.startsWith('%')
const yesNo = <T extends object>(key: keyof T & string, label: string) => ({
  key: key as keyof T,
  label,
  text: (r: T) => (isYes(r[key as keyof T]) ? 'Yes' : 'No'),
  render: (r: T) => <YesNo value={r[key as keyof T]} />,
})

interface User {
  name: string
  enabled: string
  roles: string
  lastLoginTime: string
}

export function UsersPage() {
  return (
    <CrudListPage<User>
      needs="HCMP_Security"
      breadcrumb="Security / Users"
      title="Users"
      api={restCrud<User>('/users')}
      rowKey={(r) => r.name}
      isProtected={isSystemUser}
      summary={(rows) => {
        const off = rows.filter((u) => u.enabled !== 'Yes').length
        return `${rows.length} users · ${off} disabled · ${rows.filter(isSystemUser).length} system accounts are protected`
      }}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        {
          key: 'enabled',
          label: 'Status',
          text: (r) => (r.enabled === 'Yes' ? 'Enabled' : 'Disabled'),
          render: (r) => <StatusPill tone={r.enabled === 'Yes' ? 'success' : 'neutral'}>{r.enabled === 'Yes' ? 'Enabled' : 'Disabled'}</StatusPill>,
        },
        { key: 'roles', label: 'Roles', render: (r) => <ChipList items={r.roles} empty="No roles" /> },
        { key: 'lastLoginTime', label: 'Last login', text: (r) => r.lastLoginTime || 'never', render: (r) => <RelTime value={r.lastLoginTime} /> },
      ]}
      // Field set matches the real "Edit User" page (doc/portal-functions.md — 20 fields there;
      // deliberately deferred here: CopyUser clone-on-create, and TOTP/SMS two-factor setup, which
      // needs its own careful secret-display UI rather than a generic text field).
      fields={[
        { key: 'Name', label: 'Username', onlyOnCreate: true },
        { key: 'Password', label: 'Password', type: 'password', onlyOnCreate: true },
        { key: 'PasswordVer', label: 'Confirm password', type: 'password', onlyOnCreate: true, clientOnly: true },
        { key: 'FullName', label: 'Full name' },
        { key: 'EmailAddress', label: 'Email address' },
        { key: 'PhoneNumber', label: 'Phone number' },
        { key: 'PhoneProvider', label: 'Phone provider (SMS gateway)', refKind: 'phoneProvider' },
        { key: 'Roles', label: 'Roles', placeholder: 'search roles, e.g. %All', refKind: 'role', refMulti: true },
        { key: 'NameSpace', label: 'Startup namespace', refKind: 'namespace' },
        { key: 'Routine', label: 'Startup routine' },
        { key: 'Comment', label: 'Comment' },
        { key: 'ExpirationDate', label: 'Expiration date', type: 'date' },
        { key: 'Enabled', label: 'Enabled', type: 'checkbox' },
        { key: 'ChangePassword', label: 'Must change password at next login', type: 'checkbox' },
        { key: 'PasswordNeverExpires', label: 'Password never expires', type: 'checkbox' },
        { key: 'AccountNeverExpires', label: 'Account never expires', type: 'checkbox' },
      ]}
      validate={(v) => {
        if (v.Password && v.Password !== v.PasswordVer) return 'Password and confirmation do not match.'
        return null
      }}
    />
  )
}

interface Role {
  name: string
  description: string
  grantedRoles: string
  canBeEdited: string
}

export function RolesPage() {
  return (
    <CrudListPage<Role>
      needs="HCMP_Security"
      breadcrumb="Security / Roles"
      title="Roles"
      description="Named bundles of privileges that are granted to users and other roles. Built-in % roles are protected."
      api={restCrud<Role>('/roles')}
      rowKey={(r) => r.name}
      isProtected={isSystemPrefixed}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'description', label: 'Description' },
        { key: 'grantedRoles', label: 'Granted Roles', render: (r) => <ChipList items={r.grantedRoles} empty="None" /> },
      ]}
      fields={[
        { key: 'Name', label: 'Name', onlyOnCreate: true },
        { key: 'Description', label: 'Description' },
        { key: 'Resources', label: 'Resources', placeholder: 'search resources, e.g. %DB_USER:RW', refKind: 'resource', refMulti: true, refPerm: 'R' },
        { key: 'GrantedRoles', label: 'Granted Roles', placeholder: 'search roles', refKind: 'role', refMulti: true },
      ]}
    />
  )
}

interface Resource {
  name: string
  description: string
  publicPermission: string
  type: string
}

export function ResourcesPage() {
  return (
    <CrudListPage<Resource>
      needs="HCMP_Security"
      breadcrumb="Security / Resources"
      title="Resources"
      description="Securable assets (databases, services, applications) that roles grant access to. Built-in % resources are protected."
      api={restCrud<Resource>('/resources')}
      rowKey={(r) => r.name}
      isProtected={isSystemPrefixed}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'description', label: 'Description' },
        { key: 'publicPermission', label: 'Public Permission', render: (r) => <ChipList items={r.publicPermission} empty="None" /> },
        { key: 'type', label: 'Type' },
      ]}
      fields={[
        { key: 'Name', label: 'Name', onlyOnCreate: true },
        { key: 'Description', label: 'Description' },
        { key: 'PublicPermission', label: 'Public Permission', placeholder: 'e.g. Read,Write,Use (blank = none)' },
        { key: 'Type', label: 'Type', type: 'number', placeholder: '0 = Resource' },
      ]}
    />
  )
}

const BUILTIN_APP = /^\/(csp\/(sys|broker|documatic|docbook|bin)\b|api\/(atelier|mgmnt|deepsee|iknow|monitor|docdb|iam|sql)\b|isc\/|oauth2\b|csp\/healthshare\b)/i
const isBuiltInApp = (r: { name: string }) => BUILTIN_APP.test(r.name)

interface Application {
  name: string
  namespace: string
  enabled: string
  type: string
  dispatchClass: string
}

export function ApplicationsPage() {
  return (
    <CrudListPage<Application>
      needs="HCMP_Security"
      breadcrumb="Security / Applications"
      title="Applications"
      description="Web applications and REST endpoints served by this instance. IRIS built-in applications are protected."
      isProtected={isBuiltInApp}
      // Field set covers the general-purpose CSP/REST settings from the real ~45-field form
      // (doc/portal-functions.md); deliberately deferred: WSGI/ASGI (Python gateway) and
      // JWT/DeepSee-specific fields, which are their own narrower feature, not general parity.
      api={applicationsCrud<Application>()}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'namespace', label: 'Namespace', mono: true },
        yesNo<Application>('enabled', 'Enabled'),
        { key: 'type', label: 'Type' },
        { key: 'dispatchClass', label: 'Dispatch Class', mono: true },
      ]}
      fields={[
        { key: 'Name', label: 'Path', placeholder: '/csp/myapp', onlyOnCreate: true },
        { key: 'NameSpace', label: 'Namespace', placeholder: 'USER', refKind: 'namespace' },
        { key: 'Description', label: 'Description' },
        // stock portal's "Enable" choice (REST / CSP-ZEN); derived from DispatchClass, which the backend clears for CSP
        {
          key: 'AppType',
          label: 'Application type',
          type: 'select',
          choices: [['CSP', 'CSP/ZEN (normal application)'], ['REST', 'REST']],
          initial: (v) => (v.DispatchClass ? 'REST' : 'CSP'),
        },
        { key: 'DispatchClass', label: 'Dispatch Class (required)', show: (v) => v.AppType === 'REST' },
        { key: 'Resource', label: 'Resource', placeholder: 'gating resource, e.g. %DB_USER', refKind: 'resource' },
        { key: 'MatchRoles', label: 'Match Roles', placeholder: 'search roles', refKind: 'role', refMulti: true },
        { key: 'LoginPage', label: 'Login Page' },
        { key: 'ChangePasswordPage', label: 'Change Password Page' },
        { key: 'ErrorPage', label: 'Error Page' },
        { key: 'Timeout', label: 'Session timeout (seconds)', type: 'number' },
        { key: 'CookiePath', label: 'Cookie Path' },
        { key: 'UseCookies', label: 'Use Cookies', type: 'number', placeholder: '0=Never 1=Always 2=Autodetect' },
        { key: 'SessionScope', label: 'Session Scope', type: 'number', placeholder: '0=Private 1=Public' },
        { key: 'ServeFiles', label: 'Serve Files', type: 'number', placeholder: '0=No 1=Always 2=Always+Cached 3=Use CSP security', show: (v) => v.AppType !== 'REST' },
        { key: 'IsNameSpaceDefault', label: 'Default app for this namespace', type: 'checkbox' },
        { key: 'CSPZENEnabled', label: 'Zen enabled', type: 'checkbox', show: (v) => v.AppType !== 'REST' },
        { key: 'CSRFToken', label: 'CSRF token required', type: 'checkbox', show: (v) => v.AppType !== 'REST' },
        { key: 'CorsCredentialsAllowed', label: 'Allow CORS credentials', type: 'checkbox' },
        { key: 'Enabled', label: 'Enabled', type: 'checkbox' },
      ]}
    />
  )
}

interface SSLConfig {
  name: string
  description: string
  enabled: string
  type: string
}

export function SSLConfigsPage() {
  return (
    <CrudListPage<SSLConfig>
      needs="HCMP_Security"
      breadcrumb="Security / SSL/TLS Configs"
      title="SSL/TLS Configurations"
      description="Named TLS settings (certificates, keys, protocols) referenced by servers and connections."
      api={restCrud<SSLConfig>('/ssl-configs')}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'description', label: 'Description' },
        yesNo<SSLConfig>('enabled', 'Enabled'),
        { key: 'type', label: 'Type' },
      ]}
      fields={[
        { key: 'Name', label: 'Name', onlyOnCreate: true },
        { key: 'Description', label: 'Description' },
        { key: 'Type', label: 'Type', type: 'number', placeholder: '0 = Client, 1 = Server' },
        { key: 'Enabled', label: 'Enabled', type: 'checkbox' },
        { key: 'CertificateFile', label: 'Certificate', type: 'certFile' },
        { key: 'PrivateKeyFile', label: 'Private Key', type: 'certFile' },
        { key: 'PrivateKeyPassword', label: 'Private Key Password', type: 'password' },
        { key: 'CAFile', label: 'CA Certificate(s)', type: 'certFile' },
        { key: 'VerifyPeer', label: 'Verify Peer (0=None, 1=Require, 2=RequireIfPeerCert)', type: 'number' },
      ]}
    />
  )
}

interface Database {
  name: string
  directory: string
  server: string
  mountRequired: string
  mountAtStartup: string
  mounted: string
  encrypted?: string
  mirrored?: string
  system?: boolean // IRIS system / product database: no Delete button (the backend refuses it too)
}

/// Rendered both under Configuration (create/edit/delete the registration) and under System
/// Operations (this same page, for the Mount/Dismount actions) — the real portal keeps these as
/// two separate menu entries pointing at overlapping data for the same reason (confirmed live,
/// doc/portal-functions.md "Local Databases (operational)" vs "Local Databases" under
/// Configuration): day-to-day operators taking a database offline/online live under Operations,
/// while provisioning a new one lives under Configuration. One page, two doors in the sidebar.
export function DatabasesPage() {
  const lockOperate = useLock('HCMP_Operate')
  const lockSecurity = useLock('HCMP_Security')
  const [maint, setMaint] = useState<{ action: MaintAction; name: string; directory: string } | null>(null)
  const [encrypt, setEncrypt] = useState<{ name: string; reload: () => void } | null>(null)
  return (
    <>
    <CrudListPage<Database>
      needs="HCMP_Config"
      breadcrumb="Configuration / Databases"
      title="Databases"
      description="Local and remote (ECP) databases. Create registers the entry and the database file; mount, dismount, compact, defragment or truncate from the row menu."
      api={{
        ...restCrud<Database>('/databases'),
        remove: (key, deleteFile) =>
          apiFetch(`/databases/${encodeURIComponent(key)}`, {
            method: 'DELETE',
            body: deleteFile ? JSON.stringify({ deleteFile: true }) : undefined,
          }),
      }}
      isProtected={(r) => Boolean(r.system)}
      deleteOption={{
        label:
          'Also permanently delete the database file (IRIS.DAT) from disk. Leave unchecked to only remove the configuration entry and keep the file. Refused for mirrored, system or namespace-used databases.',
      }}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'directory', label: 'Directory', mono: true },
        { key: 'server', label: 'ECP Server', mono: true },
        {
          key: 'mounted',
          label: 'Mounted',
          // a remote database is mounted on its data server, not here
          text: (r) => (r.server ? 'Remote' : isYes(r.mounted) ? 'Mounted' : 'Dismounted'),
          render: (r) =>
            r.server ? <StatusPill tone="neutral">Remote</StatusPill> : <StatusPill tone={isYes(r.mounted) ? 'success' : 'warning'}>{isYes(r.mounted) ? 'Mounted' : 'Dismounted'}</StatusPill>,
        },
        {
          key: 'encrypted',
          label: 'Encrypted',
          text: (r) => (r.server ? '' : isYes(r.encrypted) ? 'Encrypted' : 'No'),
          render: (r) => (r.server ? null : isYes(r.encrypted) ? <StatusPill tone="success">Encrypted</StatusPill> : <span style={{ color: 'var(--text-faint)' }}>No</span>),
        },
        yesNo<Database>('mountRequired', 'Mount required'),
        yesNo<Database>('mountAtStartup', 'Mount at startup'),
      ]}
      extraRowActions={(row, reload) => {
        if (row.server) return null
        const setMount = async (mount: boolean) => {
          try {
            await apiFetch(`/databases/${encodeURIComponent(row.name)}/${mount ? 'mount' : 'dismount'}`, {
              method: 'POST',
              body: JSON.stringify({ readOnly: false }),
            })
            reload()
          } catch (err) {
            notifyError(err, mount ? 'Mount failed' : 'Dismount failed')
          }
        }
        const maintItem = (action: MaintAction, label: string) => (
          <button role="menuitem" onClick={() => setMaint({ action, name: row.name, directory: row.directory })} {...lockOperate}>
            {label}…
          </button>
        )
        return (
          <>
            {isYes(row.mounted) ? (
              <button role="menuitem" onClick={() => setMount(false)} {...lockOperate}>
                Dismount
              </button>
            ) : (
              <button role="menuitem" onClick={() => setMount(true)} {...lockOperate}>
                Mount
              </button>
            )}
            {isYes(row.mounted) && maintItem('compact', 'Compact')}
            {isYes(row.mounted) && maintItem('defragment', 'Defragment')}
            {isYes(row.mounted) && maintItem('truncate', 'Truncate')}
            {isYes(row.mounted) && !isYes(row.encrypted) && !isYes(row.mirrored) && !row.system && (
              <button role="menuitem" onClick={() => setEncrypt({ name: row.name, reload })} {...lockSecurity}>
                Encrypt…
              </button>
            )}
          </>
        )
      }}
      fields={[
        { key: 'name', label: 'Name', onlyOnCreate: true },
        { key: 'server', label: 'ECP Server (leave blank for a local database)', onlyOnCreate: true, refKind: 'ecpServer', placeholder: 'an ECP App/Data Server' },
        { key: 'directory', label: 'Directory', placeholder: '/usr/irissys/mgr/mydb/', onlyOnCreate: true, show: (v) => !v.server },
        {
          key: 'directory',
          label: 'Directory of the database on the ECP data server',
          onlyOnCreate: true,
          refKind: 'remoteDirectory',
          refScope: (v) => [String(v.server ?? '')],
          placeholder: 'pick one, or type the path',
          show: (v) => !!v.server,
        },
        { key: 'size', label: 'Initial Size (MB, local only)', type: 'number', onlyOnCreate: true, placeholder: '1', show: (v) => !v.server },
        { key: 'maxSize', label: 'Max Size (MB, 0 = unlimited)', type: 'number' },
        { key: 'expansionSize', label: 'Expansion Size (MB, 0 = default)', type: 'number' },
        { key: 'encrypted', label: 'Encrypted (local only, at creation)', type: 'checkbox', onlyOnCreate: true, show: (v) => !v.server },
        { key: 'readOnly', label: 'Read-Only', type: 'checkbox' },
        { key: 'mountAtStartup', label: 'Mount at startup', type: 'checkbox' },
      ]}
    />
    {maint && <DatabaseMaintenanceDialog {...maint} onClose={() => setMaint(null)} />}
    {encrypt && <DatabaseEncryptDialog name={encrypt.name} onDone={encrypt.reload} onClose={() => setEncrypt(null)} />}
    </>
  )
}

const SYSTEM_NAMESPACES = new Set(['HCMP', 'HSSYSLOCALTEMP', 'USER', 'HSLIB', 'HSCUSTOM', 'HSSYS', 'ENSLIB', 'DOCBOOK', 'SAMPLES'])

interface Namespace {
  name: string
  globalsDatabase: string
  routinesDatabase: string
}

export function NamespacesPage() {
  const lock = useLock('HCMP_Config')
  const [del, setDel] = useState<{ name: string; reload: () => void } | null>(null)
  const isSystemNs = (r: Namespace) => r.name.startsWith('%') || SYSTEM_NAMESPACES.has(r.name.toUpperCase())
  return (
    <>
    <CrudListPage<Namespace>
      needs="HCMP_Config"
      breadcrumb="Configuration / Namespaces"
      title="Namespaces"
      description="Logical groupings of globals and routines. Built-in namespaces are protected."
      api={restCrud<Namespace>('/namespaces')}
      extraRowActions={(row, reload) =>
        isSystemNs(row) ? null : (
          <button role="menuitem" className="menu-danger" onClick={() => setDel({ name: row.name, reload })} {...lock}>
            Delete…
          </button>
        )
      }
      rowKey={(r) => r.name}
      isProtected={isSystemNs}
      columns={[
        { key: 'name', label: 'Namespace', mono: true },
        { key: 'globalsDatabase', label: 'Globals Database', mono: true },
        { key: 'routinesDatabase', label: 'Routines Database', mono: true },
      ]}
      fields={[
        { key: 'name', label: 'Name', onlyOnCreate: true },
        { key: 'createDatabase', label: 'Create a new local database (named as below, or like the namespace if empty; in <mgr>/<name>/)', type: 'checkbox', onlyOnCreate: true },
        { key: 'globalsDatabase', label: 'Globals Database', placeholder: 'existing database, or the new one’s name', refKind: 'database', refCreate: (v) => (v.createDatabase ? 'local database' : undefined) },
        { key: 'routinesDatabase', label: 'Routines Database', placeholder: 'defaults to Globals DB', refKind: 'database' },
      ]}
    />
    {del && <NamespaceDeleteDialog name={del.name} onDone={del.reload} onClose={() => setDel(null)} />}
    </>
  )
}

interface Service {
  name: string
  enabled: string
  public: string
  description: string
}

export function ServicesPage() {
  return (
    <CrudListPage<Service>
      needs="HCMP_Security"
      breadcrumb="Security / Services"
      title="Services"
      description="Fixed set of built-in services: enable and configure, but not create or delete."
      api={editOnlyCrud<Service>('/services')}
      rowKey={(r) => r.name}
      isProtected={() => true}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        yesNo<Service>('enabled', 'Enabled'),
        yesNo<Service>('public', 'Public'),
        { key: 'description', label: 'Description' },
      ]}
      fields={[
        { key: 'Description', label: 'Description' },
        { key: 'ClientSystems', label: 'Allowed Client Systems', placeholder: 'comma-separated IPs/hostnames, blank = any' },
        { key: 'Enabled', label: 'Enabled', type: 'checkbox' },
        { key: 'TwoFactorEnabled', label: 'Require two-factor authentication', type: 'checkbox' },
        { key: 'HttpOnlyCookies', label: 'HTTP-only cookies', type: 'checkbox' },
      ]}
    />
  )
}

interface PhoneProvider {
  name: string
  smsGateway: string
}

export function PhoneProvidersPage() {
  return (
    <CrudListPage<PhoneProvider>
      needs="HCMP_Security"
      breadcrumb="Security / Two-Factor Phone Providers"
      title="Two-Factor Phone Providers"
      description="SMS gateways used to deliver two-factor codes via text message."
      api={restCrud<PhoneProvider>('/phone-providers')}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'smsGateway', label: 'SMS Gateway', mono: true },
      ]}
      fields={[
        { key: 'Name', label: 'Name', onlyOnCreate: true },
        { key: 'SMSGateway', label: 'SMS Gateway', placeholder: 'e.g. txt.att.net' },
      ]}
    />
  )
}

interface X509Credential {
  alias: string
  subjectDN: string
  issuerDN: string
  validityNotAfter: string
  hasPrivateKey: string
}

export function X509CredentialsPage() {
  return (
    <CrudListPage<X509Credential>
      needs="HCMP_Security"
      breadcrumb="Security / X.509 Credentials"
      title="X.509 Credentials"
      description="Certificate and key pairs used for SSL client auth, JWT and document signing."
      api={restCrud<X509Credential>('/x509-credentials')}
      rowKey={(r) => r.alias}
      columns={[
        { key: 'alias', label: 'Alias', mono: true },
        { key: 'subjectDN', label: 'Subject DN' },
        { key: 'issuerDN', label: 'Issuer DN' },
        { key: 'validityNotAfter', label: 'Expires', text: (r) => r.validityNotAfter || 'never', render: (r) => <RelTime value={r.validityNotAfter} /> },
        yesNo<X509Credential>('hasPrivateKey', 'Private key'),
      ]}
      fields={[
        { key: 'Alias', label: 'Alias', onlyOnCreate: true },
        { key: 'CertificatePath', label: 'Certificate', type: 'certFile', onlyOnCreate: true },
        { key: 'PrivateKeyPath', label: 'Private Key (optional)', type: 'certFile', onlyOnCreate: true },
        { key: 'PrivateKeyPassword', label: 'Private Key Password', type: 'password', onlyOnCreate: true },
        { key: 'CAFile', label: 'CA Certificate', type: 'certFile' },
        { key: 'OwnerList', label: 'Owners', placeholder: 'search users', refKind: 'user', refMulti: true },
        { key: 'PeerNames', label: 'Allowed Peer Names', placeholder: 'comma-separated' },
      ]}
    />
  )
}

interface LDAPConfig {
  name: string
  description: string
  ldapHostNames: string
  ldapBaseDN: string
}

export function LDAPConfigsPage() {
  return (
    <CrudListPage<LDAPConfig>
      needs="HCMP_Security"
      breadcrumb="Security / LDAP"
      title="LDAP Configurations"
      description="Per-connection LDAP settings used for LDAP authentication."
      api={restCrud<LDAPConfig>('/ldap-configs')}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'ldapHostNames', label: 'Host Names', render: (r) => <ChipList items={r.ldapHostNames} empty="None" /> },
        { key: 'ldapBaseDN', label: 'Base DN', mono: true },
        { key: 'description', label: 'Description' },
      ]}
      fields={[
        { key: 'Name', label: 'Name', onlyOnCreate: true },
        { key: 'Description', label: 'Description' },
        { key: 'LDAPHostNames', label: 'Host Names', placeholder: 'comma-separated hostnames' },
        { key: 'LDAPBaseDN', label: 'Base DN', placeholder: 'DC=example,DC=com' },
        { key: 'LDAPBaseDNForGroups', label: 'Base DN for Groups', placeholder: 'DC=example,DC=com' },
        { key: 'LDAPSearchUsername', label: 'Search Username', placeholder: 'cn=admin,dc=example,dc=com' },
        { key: 'LDAPSearchPassword', label: 'Search Password', type: 'password' },
      ]}
    />
  )
}

interface OAuth2Client {
  applicationName: string
  clientId: string
  clientType: string
  enabled: string
  description: string
}

export function OAuth2ClientsPage() {
  return (
    <CrudListPage<OAuth2Client>
      needs="HCMP_Security"
      breadcrumb="Security / OAuth 2.0"
      title="OAuth 2.0 / OpenID Connect Clients"
      description="OAuth 2.0 / OpenID Connect clients of this instance. Edit or delete existing ones; creating needs a server definition."
      api={noCreateCrud<OAuth2Client>('/oauth2-clients')}
      rowKey={(r) => r.applicationName}
      columns={[
        { key: 'applicationName', label: 'Application', mono: true },
        { key: 'clientId', label: 'Client ID', mono: true },
        { key: 'clientType', label: 'Type' },
        yesNo<OAuth2Client>('enabled', 'Enabled'),
        { key: 'description', label: 'Description' },
      ]}
      fields={[
        { key: 'Description', label: 'Description' },
        { key: 'Enabled', label: 'Enabled', type: 'checkbox' },
        { key: 'DefaultScope', label: 'Default Scope' },
        { key: 'IssuerEndpoint', label: 'Issuer Endpoint' },
        { key: 'SSLConfiguration', label: 'SSL/TLS Configuration', refKind: 'sslConfig' },
        { key: 'SigningAlgorithm', label: 'Signing Algorithm' },
      ]}
    />
  )
}

interface ReportServer {
  name: string
  host: string
  port: number
  ssoEnabled: boolean
}

export function ReportServersPage() {
  return (
    <>
    <CrudListPage<ReportServer>
      needs="HCMP_Config"
      breadcrumb="Configuration / Report Servers"
      title="Report Servers"
      description="Zen Reports rendering back-ends (PDF/print generation)."
      api={restCrud<ReportServer>('/report-servers')}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'host', label: 'Host', mono: true },
        { key: 'port', label: 'Port', mono: true },
        yesNo<ReportServer>('ssoEnabled', 'SSO'),
      ]}
      fields={[
        { key: 'Name', label: 'Name', onlyOnCreate: true },
        { key: 'Host', label: 'Host' },
        { key: 'Port', label: 'Port', type: 'number' },
        { key: 'SSOEnabled', label: 'SSO Enabled', type: 'checkbox' },
      ]}
    />
    <ZenRenderServers />
    </>
  )
}

interface ZenRenderServer {
  name: string
  server: string
  port: string
  pingPort: string
  running: number
}

/// Zen Report render servers (%ZEN.Report.RenderServer): status + start/stop only; define them in the stock portal.
function ZenRenderServers() {
  const lockOperate = useLock('HCMP_Operate')
  const [rows, setRows] = useState<ZenRenderServer[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const load = () => {
    apiFetch<ZenRenderServer[]>('/zen-report-servers')
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])
  const control = async (r: ZenRenderServer, action: 'start' | 'stop') => {
    try {
      await apiFetch(`/zen-report-servers/${encodeURIComponent(r.name)}/${action}`, { method: 'POST', body: '{}' })
      notify(`${r.name} ${action === 'start' ? 'started' : 'stopped'}.`)
    } catch (err) {
      notifyError(err, `Cannot ${action}`)
    }
    load()
  }
  return (
    <section style={{ display: 'flex', flexDirection: 'column', gap: 10 }} aria-label="Zen Report render servers">
      <H2>Zen Report render servers</H2>
      <ErrorBox text={error} />
      {rows && (
        <DataTable
          columns={[
            { key: 'name', label: 'Name', mono: true },
            { key: 'server', label: 'Host', mono: true },
            { key: 'port', label: 'Port', mono: true },
            { key: 'pingPort', label: 'Ping port', mono: true },
            { key: 'running', label: 'Status', render: (r) => <StatusPill tone={r.running ? 'success' : 'neutral'}>{r.running ? 'Running' : 'Stopped'}</StatusPill> },
          ]}
          rows={rows}
          rowKey={(r) => r.name}
          renderActions={(r) => (
            <RowMenu label={`Actions for ${r.name}`}>
              <button role="menuitem" onClick={() => control(r, r.running ? 'stop' : 'start')} {...lockOperate}>
                {r.running ? 'Stop' : 'Start'}
              </button>
            </RowMenu>
          )}
        />
      )}
    </section>
  )
}

interface ServerListener {
  port: string
  bindAddress: string
  enabled: string
  systemDefault: string
}

export function ServersPage() {
  return (
    <CrudListPage<ServerListener>
      needs="HCMP_Config"
      breadcrumb="Configuration / Servers"
      title="Servers"
      description="SuperServer listeners and the protocols each port accepts. Editing the port you are connected through can disconnect you."
      api={serversCrud<ServerListener>()}
      rowKey={(r) => `${r.port}|${r.bindAddress}`}
      isProtected={(r) => isYes(r.systemDefault)}
      columns={[
        { key: 'port', label: 'Port', mono: true },
        { key: 'bindAddress', label: 'Bind Address', mono: true },
        yesNo<ServerListener>('enabled', 'Enabled'),
        yesNo<ServerListener>('systemDefault', 'System default'),
      ]}
      fields={[
        { key: 'Port', label: 'Port', type: 'number', onlyOnCreate: true },
        { key: 'BindAddress', label: 'Bind Address', onlyOnCreate: true, placeholder: '0.0.0.0 = all interfaces' },
        { key: 'Description', label: 'Description' },
        { key: 'Enabled', label: 'Enabled', type: 'checkbox' },
        { key: 'EnableECP', label: 'Allow ECP', type: 'checkbox' },
        { key: 'EnableMirror', label: 'Allow Mirror', type: 'checkbox' },
        { key: 'EnableCSP', label: 'Allow CSP/Web Gateway', type: 'checkbox' },
        { key: 'EnableSharding', label: 'Allow Sharding', type: 'checkbox' },
        { key: 'SSLConfig', label: 'SSL/TLS Configuration', refKind: 'sslConfig' },
      ]}
    />
  )
}
