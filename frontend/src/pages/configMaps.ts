import type { FormMap } from '../components/ConfigForm'

/// Presentation maps for the config pages (labels/units/groups). Field kinds, ranges, help text and "restart"
/// come from the IRIS classes (GET /config-meta), not from here. Keys not in `groups` fall into "Advanced".
/// Units are only the ones the IRIS class descriptions state.
export const CONFIG_MAPS: Record<string, FormMap> = {
  Startup: {
    groups: [
      {
        title: 'Startup and shutdown',
        help: 'What runs when the instance starts and how long it waits when it stops.',
        keys: ['ShutdownTimeout', 'ZSTU', 'EnsembleAutoStart', 'TempDirectory', 'SystemMode', 'JobServers', 'TerminalPrompt'],
      },
      { title: 'Network', help: 'The superserver port that clients, the web gateway and mirror members connect to.', keys: ['DefaultPort', 'DefaultPortBindAddress', 'IPv6'] },
      {
        title: 'Private web server',
        help: 'Only used when the instance serves web pages itself; containers use a separate web gateway.',
        keys: ['WebServer', 'WebServerPort', 'WebServerProtocol', 'WebServerSSLConfiguration', 'WebServerName', 'WebServerURLPrefix'],
      },
      {
        title: 'Logs and reports',
        help: 'Retention of errors, console log and daily performance reports.',
        keys: ['ErrorPurge', 'MaxConsoleLogSize', 'SystemPerformanceDailyReportsOn', 'SystemPerformanceDailyReportsRetentionDays', 'MaxIRISTempSizeAtStart'],
      },
    ],
    bool: ['SystemPerformanceDailyReportsOn'],
    refs: { WebServerSSLConfiguration: { kind: 'sslConfig' } },
    labels: {
      ZSTU: 'Run ^ZSTU at startup',
      EnsembleAutoStart: 'Start interoperability productions',
      DefaultPort: 'Superserver port',
      DefaultPortBindAddress: 'Bind address',
      ErrorPurge: 'Keep application errors',
      MaxConsoleLogSize: 'Console log size',
      SystemPerformanceDailyReportsOn: 'Daily performance reports',
      SystemPerformanceDailyReportsRetentionDays: 'Keep performance reports',
      MaxIRISTempSizeAtStart: 'IRISTEMP size at startup',
      WebServerSSLConfiguration: 'SSL/TLS configuration',
      IPv6: 'IPv6',
    },
    units: { ShutdownTimeout: 'seconds', ErrorPurge: 'days', MaxConsoleLogSize: 'MB', MaxIRISTempSizeAtStart: 'MB', SystemPerformanceDailyReportsRetentionDays: 'days' },
  },
  ECP: {
    groups: [{ title: 'Connection recovery', help: 'How clients and servers behave when an ECP connection is lost.', keys: ['ClientReconnectDuration', 'ClientReconnectInterval', 'ServerTroubleDuration'] }],
    units: { ClientReconnectInterval: 'seconds', ServerTroubleDuration: 'seconds' },
  },
  Journal: {
    groups: [
      { title: 'Journal files', help: 'Where journal files are written and how large they get.', keys: ['CurrentDirectory', 'AlternateDirectory', 'JournalFilePrefix', 'FileSizeLimit'] },
      { title: 'Purging', help: 'When old journal files are removed.', keys: ['DaysBeforePurge', 'BackupsBeforePurge', 'PurgeArchived', 'ArchiveName'] },
      { title: 'Behaviour', help: 'Error handling and what is journaled.', keys: ['FreezeOnError', 'CompressFiles', 'JournalcspSession'] },
    ],
    bool: ['FreezeOnError', 'CompressFiles', 'JournalcspSession'],
    units: { FileSizeLimit: 'MB', DaysBeforePurge: 'days' },
  },
  Miscellaneous: {
    groups: [
      {
        title: 'Errors',
        help: 'How processes receive and handle errors.',
        keys: ['AsynchError', 'AsyncDisconnectErr', 'DisconnectErr', 'PopError', 'TruncateOverflow', 'IEEEError', 'Undefined'],
      },
      { title: 'Files and globals', help: 'Sequential file and global behaviour.', keys: ['FileMode', 'OpenMode', 'GlobalKillEnabled', 'NullSubscripts', 'ExtendedDatabaseSize'] },
    ],
    hide: ['EnableLongStrings'],
  },
  Cluster: {
    groups: [{ title: 'Cluster membership', help: 'Whether this instance joins a cluster and the address it advertises.', keys: ['JoinCluster', 'CommIPAddress'] }],
    bool: ['JoinCluster'],
  },
  Telnet: { groups: [{ title: 'Telnet server', help: 'Telnet listener settings.', keys: ['Port', 'DNSLookup'] }] },
}

export const SECURITY_MAP: FormMap = {
  groups: [
    { title: 'Auditing', help: 'System-wide audit switch.', keys: ['AuditEnabled'] },
    { title: 'Password policy', help: 'Password format and expiry.', keys: ['PasswordPattern', 'PasswordExpirationDays'] },
    { title: 'Login throttling', help: 'What happens after repeated failures or long inactivity.', keys: ['InvalidLoginLimit', 'InvalidLoginAction', 'InactiveLimit'] },
    { title: 'Sessions', help: 'Cookie and escalated-login timeouts.', keys: ['LoginCookieTimeout', 'EscalateLoginTimeout', 'EscalateAuthTimeout'] },
    { title: 'Two-factor authentication', help: 'System-wide defaults.', keys: ['TwoFactorEnabled', 'TwoFactorFrom', 'TwoFactorPWIssuer', 'TwoFactorTimeout'] },
    { title: 'Security domains', help: 'Domains, SQL and configuration security.', keys: ['SecurityDomains', 'DefaultSecurityDomain', 'SQLSecurity', 'ConfigurationSecurityEnabled'] },
  ],
  advanced: false,
  bool: ['AuditEnabled', 'TwoFactorEnabled', 'SecurityDomains', 'SQLSecurity', 'ConfigurationSecurityEnabled'],
  labels: { TwoFactorFrom: 'Sender email (From)', TwoFactorPWIssuer: 'TOTP issuer name', InactiveLimit: 'Inactive account limit', EscalateLoginTimeout: 'Escalation login timeout', EscalateAuthTimeout: 'Escalation auth timeout' },
  units: { PasswordExpirationDays: 'days', InactiveLimit: 'days', LoginCookieTimeout: 'seconds', EscalateLoginTimeout: 'seconds', EscalateAuthTimeout: 'seconds', TwoFactorTimeout: 'seconds' },
  // the Security.System record also holds secrets (SMTP/KMIP passwords, JWKS): only the keys in `groups` are shown
}
