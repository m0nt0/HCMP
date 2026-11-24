/// Definitions of the HealthShare registry pages (HealthShare.tsx renders them): columns of the list, fields of the create/edit dialog
/// (names are the JSON of %ZHCMP.Portal.HS), option lists. One entry per product page (see doc/health-fhir.md, "HealthShare registries").

export type Form = Record<string, string | boolean | string[]>

/// An option list: GET /hs/:ns/<path>, items as strings or objects (value/label = the named properties).
export interface Opt {
  path: string | ((f: Form) => string | null)
  value?: string
  label?: string
}

export interface FieldDef {
  key: string // dotted path in the JSON ("contact.firstName", "settings.Host")
  label: string
  kind?: 'text' | 'number' | 'area' | 'bool' | 'select' | 'combo' | 'multi' | 'lines'
  required?: boolean
  options?: Opt
  choices?: { value: string; label: string }[]
  default?: string | boolean
  fixedOnEdit?: boolean // shown read-only when editing, never sent again
  createOnly?: boolean // only in the create dialog
  virtual?: boolean // helps the form (a region picker), not part of the JSON
  show?: (f: Form) => boolean
  hint?: string
  mono?: boolean
  readOnly?: boolean
}

export interface Column {
  key: string
  label: string
  mono?: boolean
  bool?: boolean
}

export interface Spec {
  kind: string
  title: string
  single: string
  description: string
  columns: Column[]
  fields: FieldDef[]
  idKey?: string
  search?: boolean
  typeFilter?: { label: string; options?: Opt; choices?: { value: string; label: string }[]; required?: boolean; default?: string; bodyKey?: string }
  copy?: boolean
  noEdit?: boolean
  readOnly?: boolean
  addLabel?: string
  intro?: string
  deleteNote?: string
  valid?: (f: Form) => boolean
  onChange?: (key: string, value: string | boolean | string[]) => Form
}

const text = (key: string, label: string, more: Partial<FieldDef> = {}): FieldDef => ({ key, label, ...more })
const bool = (key: string, label: string, more: Partial<FieldDef> = {}): FieldDef => ({ key, label, kind: 'bool', ...more })
const oidCodes = (type: string): Opt => ({ path: `oids?type=${type}`, value: 'identityCode' })
const anyOidCode: Opt = { path: 'oids', value: 'identityCode' }

const SERVICE_TYPES = [
  { value: 'FileType', label: 'File' },
  { value: 'FTP', label: 'FTP' },
  { value: 'HTTP', label: 'HTTP' },
  { value: 'SOAP', label: 'SOAP' },
  { value: 'TCP', label: 'TCP' },
  { value: 'UDP', label: 'UDP' },
]
const inTypes =
  (...t: string[]) =>
  (f: Form) =>
    t.includes(String(f.type))

const setting = (name: string, label: string, types: string[], more: Partial<FieldDef> = {}): FieldDef => ({ key: `settings.${name}`, label, show: inTypes(...types), ...more })

export const hsSpecs: Record<string, Spec> = {
  facilities: {
    kind: 'facilities',
    title: 'Facility Registry',
    single: 'facility',
    description: 'HealthShare facilities (HS.UI.Hub.Facilities): contact, time zone, edge gateway, IP addresses and the OID in the OID registry. The facility code is the key and cannot change: add a new facility for a new code.',
    columns: [
      { key: 'facilityCode', label: 'Facility code', mono: true },
      { key: 'name', label: 'Name' },
      { key: 'description', label: 'Description' },
      { key: 'contact', label: 'Contact' },
      { key: 'facilityId', label: 'Facility ID', mono: true },
      { key: 'gatewayName', label: 'Edge gateway' },
    ],
    addLabel: 'New facility…',
    deleteNote: 'The facility is deleted. Its OID registry entry and assigning authority stay (as in the product).',
    fields: [
      text('facilityCode', 'Facility code', { required: true, fixedOnEdit: true, hint: 'No apostrophes.' }),
      text('name', 'Name', { mono: false }),
      text('facilityId', 'Facility ID'),
      text('description', 'Description', { mono: false }),
      text('contact.firstName', 'Contact first name', { mono: false }),
      text('contact.lastName', 'Contact last name', { mono: false }),
      text('contact.organization', 'Contact organization', { mono: false }),
      text('contact.email', 'Contact e-mail'),
      text('contact.telephone', 'Contact telephone'),
      text('tier', 'Tier', { kind: 'number' }),
      bool('home', 'Home facility'),
      { key: 'timezoneRegion', label: 'Time zone region', kind: 'select', options: { path: 'options/timezone-regions' }, virtual: true },
      { key: 'timezone', label: 'Time zone', kind: 'select', options: { path: (f) => (f.timezoneRegion ? `options/timezones?q=${encodeURIComponent(String(f.timezoneRegion))}` : null) } },
      text('consentGroup', 'Consent group'),
      bool('externalHIE', 'External HIE'),
      text('oid', 'OID', { hint: 'Written to the OID registry (type Facility); empty removes the entry.' }),
      { key: 'gateway', label: 'Edge gateway', kind: 'select', options: { path: 'options/gateways', value: 'id', label: 'name' } },
      bool('assigningAuthority', 'Create assigning authority', { default: true }),
      { key: 'ipAddresses', label: 'IP addresses (one per line)', kind: 'lines' },
      bool('overwrite', 'Replace the facility if this code already exists', { createOnly: true }),
    ],
    onChange: (k): Form => {
      const patch: Form = {}
      if (k === 'timezoneRegion') patch.timezone = ''
      return patch
    },
  },
  oids: {
    kind: 'oids',
    title: 'OID Registry',
    single: 'OID registry item',
    description: 'Codes with their OID and/or URL (HS.UI.OIDRegistry): identity types, aliases, export to and import from an XML file.',
    search: true,
    typeFilter: { label: 'Identity type', options: { path: 'options/oid-types', value: 'id', label: 'description' } },
    columns: [
      { key: 'identityCode', label: 'Code', mono: true },
      { key: 'types', label: 'Types' },
      { key: 'oid', label: 'OID', mono: true },
      { key: 'description', label: 'Description' },
      { key: 'url', label: 'URL', mono: true },
      { key: 'aliases', label: 'Aliases' },
    ],
    addLabel: 'Add OID…',
    deleteNote: 'The item is removed. An OID that an XUA configuration uses cannot be deleted.',
    fields: [
      text('identityCode', 'Code', { required: true }),
      text('oid', 'OID'),
      text('url', 'URL'),
      text('description', 'Description', { mono: false }),
      { key: 'types', label: 'Types', kind: 'multi', options: { path: 'options/oid-types', value: 'id', label: 'description' } },
      { key: 'aliases', label: 'Aliases (one per line)', kind: 'lines' },
    ],
    valid: (f) => String(f.oid ?? '').trim() !== '' || String(f.url ?? '').trim() !== '',
    intro: 'At least one of OID and URL is required.',
  },
  'coded-entries': {
    kind: 'coded-entries',
    title: 'Coded Entry Registry',
    single: 'coded entry',
    description: 'HS.IHE.CodedEntry values (HS.UI.Registry.CodedEntry): a code, its scheme and the conversions to HTML, other and SDA.',
    search: true,
    typeFilter: { label: 'Code type', options: { path: 'options/code-types' } },
    columns: [
      { key: 'codeType', label: 'Code type' },
      { key: 'code', label: 'Code', mono: true },
      { key: 'scheme', label: 'Scheme', mono: true },
      { key: 'description', label: 'Description' },
      { key: 'toHTML', label: 'ToHTML' },
      { key: 'toOther', label: 'ToOther' },
      { key: 'toSDA', label: 'ToSDA' },
    ],
    addLabel: 'Add code…',
    fields: [
      { key: 'codeType', label: 'Code type', kind: 'select', required: true, options: { path: 'options/code-types' } },
      text('code', 'Code', { required: true }),
      text('scheme', 'Scheme', { required: true }),
      text('description', 'Description', { mono: false }),
      text('toHTML', 'ToHTML'),
      text('toOther', 'ToOther'),
      text('toSDA', 'ToSDA'),
    ],
  },
  configuration: {
    kind: 'configuration',
    title: 'Configuration Registry',
    single: 'configuration entry',
    description: 'Key/value pairs of HS.Registry.Config (HS.UI.Registry.Configuration).',
    columns: [
      { key: 'key', label: 'Key', mono: true },
      { key: 'value', label: 'Value' },
    ],
    addLabel: 'Add value…',
    fields: [text('regKey', 'Key', { required: true }), text('regValue', 'Value')],
  },
  'rsa-keys': {
    kind: 'rsa-keys',
    title: 'Trusted RSA Keys',
    single: 'trusted RSA key',
    description: 'Trusted RSA public keys (HS.UI.Registry.RSAConfig): alias, modulus and exponent, Base64 encoded.',
    columns: [
      { key: 'alias', label: 'Alias' },
      { key: 'modulus', label: 'Public key modulus (Base64)', mono: true },
      { key: 'exponent', label: 'Public key exponent (Base64)', mono: true },
    ],
    addLabel: 'Add trusted key…',
    fields: [
      text('alias', 'Alias', { required: true, mono: false }),
      { key: 'modulus', label: 'Public key modulus (Base64 encoded)', kind: 'area', required: true },
      text('exponent', 'Public key exponent (Base64 encoded)', { required: true }),
    ],
  },
  xua: {
    kind: 'xua',
    title: 'XUA Registry',
    single: 'XUA configuration',
    description: 'XUA (SAML assertion) configurations (HS.UI.Registry.XUAConfig), used by SOAP services of the service registry.',
    columns: [
      { key: 'name', label: 'Name' },
      { key: 'organization', label: 'Organization OID' },
      { key: 'creatorClass', label: 'Creator class', mono: true },
      { key: 'processorClass', label: 'Processor class', mono: true },
    ],
    addLabel: 'Add XUA configuration…',
    deleteNote: 'The configuration is removed. One that a SOAP service uses cannot be deleted.',
    fields: [
      text('name', 'Name', { required: true, mono: false }),
      { key: 'organizationOID', label: 'Organization OID', kind: 'select', options: { path: 'options/organization-oids', value: 'id', label: 'identityCode' } },
      text('creatorClass', 'Creator class'),
      text('issuer', 'Issuer'),
      text('issuerX509', 'Issuer X509'),
      bool('signCreatedAssertion', 'Sign assertion'),
      bool('useWSSSignature', 'Sign using WS-Security signature (off: Signature)'),
      text('processorClass', 'Processor class'),
      text('domainPrefix', 'Domain prefix'),
      text('defaultSecurityDomain', 'Default security domain'),
      text('organizationURL', 'Organization URL'),
      bool('requireSignature', 'Require signature'),
      bool('checkSignerIdentity', 'Check signer identity'),
    ],
  },
  services: {
    kind: 'services',
    title: 'Service Registry',
    single: 'service',
    description: 'File, FTP, HTTP, SOAP, TCP and UDP services (HS.UI.Registry.Services): name and type are unique, the type cannot be changed, Copy makes a new service from an existing one.',
    search: true,
    copy: true,
    typeFilter: { label: 'Service type', choices: SERVICE_TYPES },
    columns: [
      { key: 'name', label: 'Name' },
      { key: 'type', label: 'Type' },
      { key: 'info', label: 'Info', mono: true },
    ],
    addLabel: 'Add service…',
    fields: [
      { key: 'type', label: 'Service type', kind: 'select', required: true, fixedOnEdit: true, choices: SERVICE_TYPES },
      text('name', 'Name', { required: true, mono: false }),
      { key: 'aliases', label: 'Aliases (one per line)', kind: 'lines' },
      text('timeout', 'Timeout', { kind: 'number' }),
      { key: 'deviceID', label: 'Device', kind: 'combo', options: oidCodes('Device'), hint: 'Code from the OID registry' },
      { key: 'homeCommunityID', label: 'Home community', kind: 'combo', options: oidCodes('HomeCommunity') },
      { key: 'assigningAuthorityID', label: 'Assigning authority', kind: 'combo', options: oidCodes('AssigningAuthority') },
      { key: 'repositoryID', label: 'Repository', kind: 'combo', options: oidCodes('Repository') },
      { key: 'deviceFunction', label: 'Device function', kind: 'combo', options: { path: 'options/device-functions' } },
      bool('push', 'Delivery destination'),
      setting('Filename', 'File name', ['FileType', 'FTP']),
      setting('FilePath', 'File path', ['FileType', 'FTP']),
      { ...setting('Overwrite', 'Overwrite existing file', ['FileType', 'FTP']), kind: 'bool' },
      setting('Host', 'Host', ['TCP', 'HTTP', 'SOAP', 'FTP', 'UDP'], { required: false }),
      setting('Port', 'Port', ['TCP', 'HTTP', 'SOAP', 'FTP', 'UDP'], { kind: 'number', hint: '1 to 65535 (empty is fine for HTTP and SOAP)' }),
      { ...setting('SSLConfig', 'SSL configuration', ['TCP', 'HTTP', 'SOAP']), kind: 'combo', options: { path: 'options/ssl-configs' } },
      { ...setting('StayConnected', 'Stay connected', ['TCP']), kind: 'bool' },
      { ...setting('ReceivingApplication', 'Receiving application', ['TCP']), kind: 'combo', options: anyOidCode },
      { ...setting('ReceivingFacility', 'Receiving facility', ['TCP']), kind: 'combo', options: anyOidCode },
      { ...setting('UserCredentialsConfig', 'User credentials', ['FTP']), kind: 'combo', options: { path: 'options/credentials' } },
      { ...setting('UsePassive', 'Use passive', ['FTP']), kind: 'bool' },
      setting('ProxyHost', 'Proxy host', ['HTTP', 'SOAP']),
      setting('ProxyPort', 'Proxy port', ['HTTP', 'SOAP'], { kind: 'number' }),
      setting('URL', 'URL', ['HTTP', 'SOAP']),
      { ...setting('HTTPCredentialsConfig', 'HTTP credentials', ['HTTP', 'SOAP']), kind: 'combo', options: { path: 'options/credentials' } },
      { ...setting('ProxyHTTPS', 'Proxy HTTPS', ['HTTP', 'SOAP']), kind: 'bool' },
      { ...setting('ProxyHTTPTunnel', 'Proxy tunnel', ['HTTP', 'SOAP']), kind: 'bool' },
      { ...setting('ProxyHTTPSSLConnect', 'Proxy HTTPS SSL connect', ['HTTP', 'SOAP']), kind: 'bool' },
      { ...setting('SignX509TokenProfile', 'X509 token profile for digital signing', ['HTTP', 'SOAP']), kind: 'combo', options: { path: 'options/x509' } },
      setting('SOAPVersion', 'SOAP version', ['SOAP']),
      { ...setting('UsernameTokenProfileConfig', 'Username token profile', ['SOAP']), kind: 'combo', options: { path: 'options/credentials' } },
      { ...setting('EncryptX509TokenProfile', 'X509 token profile for encryption', ['SOAP']), kind: 'combo', options: { path: 'options/x509' } },
      { ...setting('MTOM', 'MTOM', ['SOAP']), kind: 'bool' },
      { ...setting('XUAConfiguration', 'XUA configuration', ['SOAP']), kind: 'select', options: { path: 'options/xua-configs', value: 'id', label: 'name' } },
      {
        ...setting('SendSAMLAssertion', 'Send SAML assertion', ['SOAP']),
        kind: 'select',
        choices: [
          { value: '0', label: 'No' },
          { value: '1', label: 'Forward' },
          { value: '2', label: 'Create' },
          { value: '3', label: 'Create then forward' },
          { value: '4', label: 'Forward then create' },
          { value: '5', label: 'Forward or create' },
        ],
      },
      setting('SecurityClass', 'Security class', ['SOAP'], { hint: 'Optional: overrides the default signing and encryption (HS.Util.SOAPClient.Base:AddSecurity)' }),
      { ...setting('SSLCheckServerIdentity', 'Check server identity', ['SOAP']), kind: 'bool' },
      setting('UDPSenderCommand', 'UDP sender command', ['UDP']),
    ],
  },
  'fhir-csp': {
    kind: 'fhir-csp',
    title: 'FHIR CSP Configuration',
    single: 'FHIR CSP configuration',
    description: 'Deprecated in the product (HS.UI.Registry.FHIRCSPConfig: "use HS.FHIRServer.*"): FHIR CSP application behaviours. The FHIR Servers pages replace it.',
    columns: [
      { key: 'url', label: 'URL', mono: true },
      { key: 'serviceConfigName', label: 'Service config name' },
      { key: 'serviceClassName', label: 'Service class name', mono: true },
      { key: 'conformanceId', label: 'Capability resource Id' },
      { key: 'fhirVersion', label: 'FHIR version' },
      { key: 'disableCORS', label: 'Disable CORS', bool: true },
      { key: 'useOAuth', label: 'Use OAuth', bool: true },
      { key: 'resourceServerOAuthClient', label: 'OAuth client' },
    ],
    addLabel: 'Add…',
    fields: [
      text('url', 'URL (CSP application name)', { required: true }),
      text('serviceConfigName', 'Service config name', { required: true }),
      text('serviceClassName', 'Service class name', { required: true }),
      text('conformanceId', 'Capability resource Id', { required: true }),
      { key: 'fhirVersion', label: 'FHIR version', kind: 'select', required: true, choices: [{ value: 'DSTU2', label: 'DSTU2' }, { value: 'STU3', label: 'STU3' }] },
      bool('disableCORS', 'Disable CORS'),
      bool('useOAuth', 'Use OAuth'),
      text('resourceServerOAuthClient', 'OAuth client (resource server)', { show: (f) => f.useOAuth === true }),
    ],
    valid: (f) => f.useOAuth !== true || String(f.resourceServerOAuthClient ?? '').trim() !== '',
  },
  'assigning-authorities': {
    kind: 'assigning-authorities',
    title: 'Assigning Authority Registry',
    single: 'assigning authority',
    description: 'Assigning authorities per identifier type (HS.UI.Hub.AssigningAuthorities). Works on the local registry of the namespace; the Hub variant of the product page sends the same data to a HealthShare Hub web service.',
    typeFilter: { label: 'Identifier type', options: { path: 'options/identifier-types', value: 'id', label: 'name' }, required: true, bodyKey: 'identifierType' },
    columns: [
      { key: 'name', label: 'Name' },
      { key: 'code', label: 'Code', mono: true },
      { key: 'otherId', label: 'Other ID', mono: true },
    ],
    addLabel: 'Add assigning authority…',
    fields: [
      text('name', 'Name', { required: true, mono: false }),
      text('code', 'Code', { required: true, fixedOnEdit: true, hint: 'No apostrophes. The code cannot change: add a new assigning authority for a new code.' }),
      text('otherId', 'Other ID'),
      { key: 'numberType', label: 'Number type', kind: 'select', options: { path: 'options/number-types' }, show: (f) => f._type === 'DN' },
    ],
  },
  'audit-exclusions': {
    kind: 'audit-exclusions',
    title: 'Excluded Audit Event Types',
    single: 'excluded event type',
    description: 'Audit event types that the audit repository does not store or aggregate (HS.UI.Hub.AuditExclusion). An entry cannot be edited: delete it and add another.',
    idKey: 'eventType',
    noEdit: true,
    columns: [{ key: 'eventType', label: 'Event type', mono: true }],
    addLabel: 'Exclude an event type…',
    deleteNote: 'The event type is stored and aggregated again.',
    fields: [{ key: 'eventType', label: 'Event type', kind: 'combo', required: true, options: { path: 'options/audit-event-types' }, hint: 'Pick one the audit service knows, or type any name.' }],
  },
}
