import { CrudListPage } from '../components/CrudListPage'
import { ListPage } from '../components/ListPage'
import { ChipList, RelTime, StatusPill } from '../components/ui'
import { apiFetch } from '../lib/apiClient'
import { useLock } from '../lib/authz'
import { applicationsCrud, editOnlyCrud, noCreateCrud, restCrud, serversCrud } from '../lib/crudApis'

// --- Read-only areas (no sensible Create/Edit/Delete semantics — see the areas' Portal
// classes: Locks are live runtime state, Task Manager per-type CRUD is deferred) ---
// Processes moved to its own file (pages/Processes.tsx) — needs a detail drill-down + Terminate
// action, which ListPage doesn't support.

interface LockRow {
  resource: string
  owner: string
  mode: string
  counts: string
  namespace: string
}

export function LocksPage() {
  return (
    <ListPage<LockRow>
      breadcrumb="System Operations / Locks"
      title="Locks"
      description="Locks currently held on this instance. Read-only — locks are transient runtime state."
      apiPath="/locks"
      rowKey={(r) => r.resource + r.owner}
      columns={[
        { key: 'resource', label: 'Resource', mono: true },
        { key: 'owner', label: 'Owner (PID)', mono: true },
        { key: 'mode', label: 'Mode' },
        { key: 'counts', label: 'Count' },
      ]}
    />
  )
}

// Task Manager moved to pages/Tasks.tsx (full CRUD with a per-type dynamic form).

// --- Full CRUD areas ---

/// Built-in accounts the backend/IRIS depend on: tagged "system", no Delete in the ⋯ menu.
const SYSTEM_USERS = new Set(['CSPSystem', 'SuperUser', 'Admin', 'UnknownUser', 'IAM', 'HS_Services', 'irisowner'])
const isSystemUser = (u: { name: string }) => /^[_%]/.test(u.name) || SYSTEM_USERS.has(u.name)
const isSystemPrefixed = (r: { name: string }) => r.name.startsWith('%')

interface User {
  name: string
  enabled: string
  roles: string
  lastLoginTime: string
}

export function UsersPage() {
  return (
    <CrudListPage<User>
      needs="IMPHC_Security"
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
        { key: 'PhoneProvider', label: 'Phone provider (SMS gateway)' },
        { key: 'Roles', label: 'Roles', placeholder: 'comma-separated, e.g. %All' },
        { key: 'NameSpace', label: 'Startup namespace' },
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
      needs="IMPHC_Security"
      breadcrumb="Security / Roles"
      title="Roles"
      api={restCrud<Role>('/roles')}
      rowKey={(r) => r.name}
      isProtected={isSystemPrefixed}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'description', label: 'Description' },
        { key: 'grantedRoles', label: 'Granted Roles', mono: true },
      ]}
      fields={[
        { key: 'Name', label: 'Name', onlyOnCreate: true },
        { key: 'Description', label: 'Description' },
        { key: 'Resources', label: 'Resources', placeholder: 'e.g. %DB_USER:RW' },
        { key: 'GrantedRoles', label: 'Granted Roles', placeholder: 'comma-separated' },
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
      needs="IMPHC_Security"
      breadcrumb="Security / Resources"
      title="Resources"
      api={restCrud<Resource>('/resources')}
      rowKey={(r) => r.name}
      isProtected={isSystemPrefixed}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'description', label: 'Description' },
        { key: 'publicPermission', label: 'Public Permission' },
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
      needs="IMPHC_Security"
      breadcrumb="Security / Applications"
      title="Applications"
      // Field set covers the general-purpose CSP/REST settings from the real ~45-field form
      // (doc/portal-functions.md); deliberately deferred: WSGI/ASGI (Python gateway) and
      // JWT/DeepSee-specific fields, which are their own narrower feature, not general parity.
      api={applicationsCrud<Application>()}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'namespace', label: 'Namespace', mono: true },
        { key: 'enabled', label: 'Enabled' },
        { key: 'type', label: 'Type' },
        { key: 'dispatchClass', label: 'Dispatch Class', mono: true },
      ]}
      fields={[
        { key: 'Name', label: 'Path', placeholder: '/csp/myapp', onlyOnCreate: true },
        { key: 'NameSpace', label: 'Namespace', placeholder: 'USER' },
        { key: 'Description', label: 'Description' },
        { key: 'DispatchClass', label: 'Dispatch Class' },
        { key: 'Resource', label: 'Resource', placeholder: 'gating resource, e.g. %DB_USER' },
        { key: 'MatchRoles', label: 'Match Roles', placeholder: 'comma-separated' },
        { key: 'LoginPage', label: 'Login Page' },
        { key: 'ChangePasswordPage', label: 'Change Password Page' },
        { key: 'ErrorPage', label: 'Error Page' },
        { key: 'Timeout', label: 'Session timeout (seconds)', type: 'number' },
        { key: 'CookiePath', label: 'Cookie Path' },
        { key: 'UseCookies', label: 'Use Cookies', type: 'number', placeholder: '0=Never 1=Always 2=Autodetect' },
        { key: 'SessionScope', label: 'Session Scope', type: 'number', placeholder: '0=Private 1=Public' },
        { key: 'ServeFiles', label: 'Serve Files', type: 'number', placeholder: '0=No 1=Always 2=Always+Cached 3=Use CSP security' },
        { key: 'IsNameSpaceDefault', label: 'Default app for this namespace', type: 'checkbox' },
        { key: 'CSPZENEnabled', label: 'Zen enabled', type: 'checkbox' },
        { key: 'CSRFToken', label: 'CSRF token required', type: 'checkbox' },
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
      needs="IMPHC_Security"
      breadcrumb="Security / SSL/TLS Configs"
      title="SSL/TLS Configurations"
      api={restCrud<SSLConfig>('/ssl-configs')}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'description', label: 'Description' },
        { key: 'enabled', label: 'Enabled' },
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
  system?: boolean // IRIS system / product database: no Delete button (the backend refuses it too)
}

/// Rendered both under Configuration (create/edit/delete the registration) and under System
/// Operations (this same page, for the Mount/Dismount actions) — the real portal keeps these as
/// two separate menu entries pointing at overlapping data for the same reason (confirmed live,
/// doc/portal-functions.md "Local Databases (operational)" vs "Local Databases" under
/// Configuration): day-to-day operators taking a database offline/online live under Operations,
/// while provisioning a new one lives under Configuration. One page, two doors in the sidebar.
export function DatabasesPage() {
  const lockOperate = useLock('IMPHC_Operate')
  return (
    <CrudListPage<Database>
      needs="IMPHC_Config"
      breadcrumb="Configuration / Databases"
      title="Databases"
      description="Local databases: Create registers the CPF entry and physically creates the directory + database file. Remote (ECP) databases: set Server to an existing ECP App/Data Server instead of a directory."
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
        { key: 'server', label: 'ECP Server' },
        { key: 'mounted', label: 'Mounted' },
        { key: 'mountRequired', label: 'Mount Required' },
        { key: 'mountAtStartup', label: 'Mount At Startup' },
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
            alert(err instanceof Error ? err.message : String(err))
          }
        }
        return String(row.mounted) === '1' ? (
          <button role="menuitem" onClick={() => setMount(false)} {...lockOperate}>
            Dismount
          </button>
        ) : (
          <button role="menuitem" onClick={() => setMount(true)} {...lockOperate}>
            Mount
          </button>
        )
      }}
      fields={[
        { key: 'name', label: 'Name', onlyOnCreate: true },
        { key: 'server', label: 'ECP Server (leave blank for a local database)', onlyOnCreate: true, placeholder: 'name of an existing ECP App/Data Server' },
        { key: 'directory', label: 'Directory (local databases only)', placeholder: '/usr/irissys/mgr/mydb/', onlyOnCreate: true },
        { key: 'size', label: 'Initial Size (MB, local only)', type: 'number', onlyOnCreate: true, placeholder: '1' },
        { key: 'maxSize', label: 'Max Size (MB, 0 = unlimited)', type: 'number' },
        { key: 'expansionSize', label: 'Expansion Size (MB, 0 = default)', type: 'number' },
        { key: 'encrypted', label: 'Encrypted (local only, at creation)', type: 'checkbox', onlyOnCreate: true },
        { key: 'readOnly', label: 'Read-Only', type: 'checkbox' },
        { key: 'mountAtStartup', label: 'Mount at startup', type: 'checkbox' },
      ]}
    />
  )
}

interface Namespace {
  name: string
  globalsDatabase: string
  routinesDatabase: string
}

export function NamespacesPage() {
  return (
    <CrudListPage<Namespace>
      needs="IMPHC_Config"
      breadcrumb="System Administration / Configuration / Namespaces"
      title="Namespaces"
      description="Logical groupings of globals and routines on this instance."
      api={restCrud<Namespace>('/namespaces')}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Namespace', mono: true },
        { key: 'globalsDatabase', label: 'Globals Database', mono: true },
        { key: 'routinesDatabase', label: 'Routines Database', mono: true },
      ]}
      fields={[
        { key: 'name', label: 'Name', onlyOnCreate: true },
        { key: 'globalsDatabase', label: 'Globals Database', placeholder: 'USER' },
        { key: 'routinesDatabase', label: 'Routines Database', placeholder: 'defaults to Globals DB' },
      ]}
    />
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
      needs="IMPHC_Security"
      breadcrumb="Security / Services"
      title="Services"
      description="Fixed set of built-in services — enable/disable and configure, no create or delete (includes %Service_Mirror)."
      api={editOnlyCrud<Service>('/services')}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name', mono: true },
        { key: 'enabled', label: 'Enabled' },
        { key: 'public', label: 'Public' },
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
      needs="IMPHC_Security"
      breadcrumb="Security / Two-Factor Phone Providers"
      title="Two-Factor Phone Providers"
      description="SMS gateways used to deliver two-factor codes via text message."
      api={restCrud<PhoneProvider>('/phone-providers')}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name' },
        { key: 'smsGateway', label: 'SMS Gateway' },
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
      needs="IMPHC_Security"
      breadcrumb="Security / X.509 Credentials"
      title="X.509 Credentials"
      description="Certificate/key pairs used for SSL client auth, JWT signing and document signing. Upload a certificate (and optionally its private key — if both are given they're checked for a match before saving)."
      api={restCrud<X509Credential>('/x509-credentials')}
      rowKey={(r) => r.alias}
      columns={[
        { key: 'alias', label: 'Alias', mono: true },
        { key: 'subjectDN', label: 'Subject DN' },
        { key: 'issuerDN', label: 'Issuer DN' },
        { key: 'validityNotAfter', label: 'Expires' },
        { key: 'hasPrivateKey', label: 'Has Private Key' },
      ]}
      fields={[
        { key: 'Alias', label: 'Alias', onlyOnCreate: true },
        { key: 'CertificatePath', label: 'Certificate', type: 'certFile', onlyOnCreate: true },
        { key: 'PrivateKeyPath', label: 'Private Key (optional)', type: 'certFile', onlyOnCreate: true },
        { key: 'PrivateKeyPassword', label: 'Private Key Password', type: 'password', onlyOnCreate: true },
        { key: 'CAFile', label: 'CA Certificate', type: 'certFile' },
        { key: 'OwnerList', label: 'Owners', placeholder: 'comma-separated usernames' },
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
      needs="IMPHC_Security"
      breadcrumb="Security / LDAP"
      title="LDAP Configurations"
      description="Per-connection LDAP configurations for LDAP authentication. System-wide LDAP defaults live under System Security Settings."
      api={restCrud<LDAPConfig>('/ldap-configs')}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name' },
        { key: 'ldapHostNames', label: 'Host Names' },
        { key: 'ldapBaseDN', label: 'Base DN' },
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
      needs="IMPHC_Security"
      breadcrumb="Security / OAuth 2.0"
      title="OAuth 2.0 / OpenID Connect Clients"
      description="Client-role OAuth2 configurations (this instance acting as a client of another authorization server). New clients require a paired Server Definition, created via the InterSystems terminal for now — edit or delete existing clients here."
      api={noCreateCrud<OAuth2Client>('/oauth2-clients')}
      rowKey={(r) => r.applicationName}
      columns={[
        { key: 'applicationName', label: 'Application' },
        { key: 'clientId', label: 'Client ID', mono: true },
        { key: 'clientType', label: 'Type' },
        { key: 'enabled', label: 'Enabled' },
        { key: 'description', label: 'Description' },
      ]}
      fields={[
        { key: 'Description', label: 'Description' },
        { key: 'Enabled', label: 'Enabled', type: 'checkbox' },
        { key: 'DefaultScope', label: 'Default Scope' },
        { key: 'IssuerEndpoint', label: 'Issuer Endpoint' },
        { key: 'SSLConfiguration', label: 'SSL/TLS Configuration' },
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
    <CrudListPage<ReportServer>
      needs="IMPHC_Config"
      breadcrumb="Configuration / Report Servers"
      title="Report Servers"
      description="Zen Reports rendering back-ends (PDF/print generation)."
      api={restCrud<ReportServer>('/report-servers')}
      rowKey={(r) => r.name}
      columns={[
        { key: 'name', label: 'Name' },
        { key: 'host', label: 'Host', mono: true },
        { key: 'port', label: 'Port' },
        { key: 'ssoEnabled', label: 'SSO Enabled' },
      ]}
      fields={[
        { key: 'Name', label: 'Name', onlyOnCreate: true },
        { key: 'Host', label: 'Host' },
        { key: 'Port', label: 'Port', type: 'number' },
        { key: 'SSOEnabled', label: 'SSO Enabled', type: 'checkbox' },
      ]}
    />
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
      needs="IMPHC_Config"
      breadcrumb="Connectivity / Servers"
      title="Servers"
      description="SuperServer listener configurations — which protocols (ECP, Mirror, CSP, Sharding…) each port accepts. Editing the port this session is connected through can disconnect you."
      api={serversCrud<ServerListener>()}
      rowKey={(r) => `${r.port}|${r.bindAddress}`}
      columns={[
        { key: 'port', label: 'Port', mono: true },
        { key: 'bindAddress', label: 'Bind Address', mono: true },
        { key: 'enabled', label: 'Enabled' },
        { key: 'systemDefault', label: 'System Default' },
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
        { key: 'SSLConfig', label: 'SSL/TLS Configuration' },
      ]}
    />
  )
}
