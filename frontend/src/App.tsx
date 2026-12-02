import { HashRouter, Navigate, Route, Routes } from 'react-router-dom'
import { AppShell } from './components/AppShell'
import { LoginGate } from './components/LoginGate'
import { AuthProvider } from './lib/auth'
import { MeProvider } from './lib/authz'
import { LicenseProvider } from './lib/license'
import { TargetProvider } from './lib/target'
import { ThemeProvider } from './lib/theme'
import { HomePage } from './pages/Home'
import {
  ApplicationsPage,
  DatabasesPage,
  LDAPConfigsPage,
  NamespacesPage,
  OAuth2ClientsPage,
  PhoneProvidersPage,
  ReportServersPage,
  ResourcesPage,
  RolesPage,
  ServersPage,
  ServicesPage,
  SSLConfigsPage,
  UsersPage,
  X509CredentialsPage,
} from './pages/lists'
import { AuditEventsPage, AuditingPage } from './pages/Auditing'
import { BackgroundTasksPage } from './pages/BackgroundTasks'
import { ClassesPage, RoutinesPage } from './pages/CodeBrowser'
import { CSPSessionsPage } from './pages/CSPSessions'
import { ConfigListPage, ConfigSingletonPage } from './pages/GenericConfig'
import { EcpStatus } from './pages/EcpStatus'
import { GlobalsPage } from './pages/Globals'
import { LicensingPage } from './pages/Licensing'
import { MappingsPage } from './pages/Mappings'
import { MirrorMonitorPage, MirrorSetupPage } from './pages/MirrorManage'
import { MirrorSyncPage } from './pages/MirrorSync'
import { MonitoringPage } from './pages/Monitoring'
import { LocksPage } from './pages/Locks'
import { JournalRecordsPage, JournalsPage } from './pages/Journals'
import { ProcessesPage } from './pages/Processes'
import { ProcessDetailPage } from './pages/ProcessDetail'
import { ShardingPage } from './pages/Sharding'
import { SqlAdminPage } from './pages/SqlAdmin'
import { SystemLogsPage } from './pages/SystemLogs'
import { SecuritySettingsPage } from './pages/SecuritySettings'
import { SqlPage } from './pages/Sql'
import { TasksPage } from './pages/Tasks'
import { InteropLogPage, InteropMessagesPage } from './pages/InteropMessages'
import { InteropJobsPage, InteropQueuesPage } from './pages/InteropMonitor'
import { InteropRuleEditorPage, InteropRulesPage } from './pages/InteropRules'
import { InteropDTLsPage, InteropDtlEditorPage } from './pages/InteropDtl'
import { InteropProductionsPage } from './pages/InteropProductions'
import { InteropCredentialsPage, InteropDefaultSettingsPage, InteropLookupPage } from './pages/InteropAdmin'
import { InteropPurgePage, InteropSuspendedPage, InteropTestingPage } from './pages/InteropOps'
import { InteropTracePage } from './pages/InteropTrace'
import { InteropBplEditorPage, InteropBplsPage } from './pages/InteropBpl'
import { InteropRecMapEditorPage, InteropRecMapsPage } from './pages/InteropRecMap'
import { InteropDeployPage } from './pages/InteropDeploy'
import { HealthEndpointDetailPage, HealthEndpointsPage } from './pages/HealthEndpoints'
import { HealthDataPage, HealthMaintenancePage, HealthPackagesPage } from './pages/HealthData'
import { HealthShareNamespacesPage, HealthShareRegistryPage } from './pages/HealthShare'
// EDI, DICOM, PubSub, workflow, service registry + HCMP audit log
import { InteropDicomPage, InteropSchemasPage } from './pages/InteropEdi'
import { InteropPubSubPage, InteropRegistryPage, InteropWorkflowPage, InteropWorklistPage } from './pages/InteropServices'
import { AuditLogPage } from './pages/AuditLog'
import { InstancesPage } from './pages/Instances'
import { EncryptionPage, MFTPage, MLConfigsPage, XdbcErrorsPage } from './pages/Misc'

// HashRouter for now since HCMP is served as a Security.Applications web app path
// rather than from a server that can rewrite arbitrary sub-paths to
// index.html; revisit if/when the web app config adds that rewrite.
function App() {
  return (
    <ThemeProvider>
      <AuthProvider>
        <LoginGate>
          <TargetProvider>
          <LicenseProvider>
          <MeProvider>
          <HashRouter>
            <AppShell>
              <Routes>
                <Route path="/" element={<HomePage />} />
                <Route path="/mirror" element={<Navigate to="/mirror/monitor" replace />} />
                <Route path="/mirror/monitor" element={<MirrorMonitorPage />} />
                <Route path="/mirror/setup" element={<MirrorSetupPage />} />
                <Route path="/mirror/nodes" element={<Navigate to="/instances" replace />} />
                <Route path="/mirror/sync" element={<MirrorSyncPage />} />
                <Route path="/sharding" element={<ShardingPage />} />
                <Route path="/processes" element={<ProcessesPage />} />
                <Route path="/processes/:job" element={<ProcessDetailPage />} />
                <Route path="/locks" element={<LocksPage />} />
                <Route path="/journals" element={<JournalsPage />} />
                <Route path="/journals/records" element={<JournalRecordsPage />} />
                <Route path="/tasks" element={<TasksPage />} />
                <Route path="/background-tasks" element={<BackgroundTasksPage />} />
                <Route path="/csp-sessions" element={<CSPSessionsPage />} />
                <Route path="/licensing" element={<LicensingPage />} />
                <Route path="/monitoring" element={<MonitoringPage />} />
                <Route path="/system-logs" element={<SystemLogsPage />} />
                <Route path="/sql" element={<SqlPage />} />
                <Route path="/sql-activity" element={<SqlAdminPage />} />
                <Route path="/classes" element={<ClassesPage />} />
                <Route path="/routines" element={<RoutinesPage />} />
                <Route path="/globals" element={<GlobalsPage />} />
                <Route path="/users" element={<UsersPage />} />
                <Route path="/roles" element={<RolesPage />} />
                <Route path="/resources" element={<ResourcesPage />} />
                <Route path="/applications" element={<ApplicationsPage />} />
                <Route path="/ssl-configs" element={<SSLConfigsPage />} />
                <Route path="/services" element={<ServicesPage />} />
                <Route path="/security-settings" element={<SecuritySettingsPage />} />
                <Route path="/auditing" element={<AuditingPage />} />
                <Route path="/audit-events" element={<AuditEventsPage />} />
                <Route path="/phone-providers" element={<PhoneProvidersPage />} />
                <Route path="/x509-credentials" element={<X509CredentialsPage />} />
                <Route path="/ldap-configs" element={<LDAPConfigsPage />} />
                <Route path="/oauth2-clients" element={<OAuth2ClientsPage />} />
                <Route path="/namespaces" element={<NamespacesPage />} />
                <Route path="/databases" element={<DatabasesPage />} />
                <Route path="/mappings" element={<MappingsPage />} />
                <Route
                  path="/config/Startup"
                  element={<ConfigSingletonPage area="Startup" title="Memory and Startup" breadcrumb="Configuration / Memory and Startup" />}
                />
                <Route
                  path="/config/ECP"
                  element={
                    <>
                      <ConfigSingletonPage area="ECP" title="ECP" breadcrumb="Configuration / ECP" />
                      <EcpStatus />
                    </>
                  }
                />
                <Route
                  path="/config-list/ECPServers"
                  element={<ConfigListPage area="ECPServers" title="ECP App/Data Servers" breadcrumb="Configuration / ECP App/Data Servers" />}
                />
                <Route
                  path="/config-list/Gateways"
                  element={<ConfigListPage area="Gateways" title="External Language Servers" breadcrumb="Configuration / External Language Servers" />}
                />
                <Route path="/config/Journal" element={<ConfigSingletonPage area="Journal" title="Journal" breadcrumb="Configuration / Journal" />} />
                <Route
                  path="/config-list/WorkQueues"
                  element={<ConfigListPage area="WorkQueues" title="Work Queue Manager" breadcrumb="Configuration / Work Queue Manager" />}
                />
                <Route
                  path="/config/Miscellaneous"
                  element={<ConfigSingletonPage area="Miscellaneous" title="Advanced Settings" breadcrumb="Configuration / Advanced" />}
                />
                <Route
                  path="/config/Cluster"
                  element={<ConfigSingletonPage area="Cluster" title="Cluster Settings" breadcrumb="Configuration / Cluster" />}
                />
                <Route
                  path="/config/Telnet"
                  element={<ConfigSingletonPage area="Telnet" title="Telnet Settings" breadcrumb="Configuration / Telnet" />}
                />
                <Route
                  path="/config-list/MagTapes"
                  element={<ConfigListPage area="MagTapes" title="Magnetic Tapes" breadcrumb="Configuration / MagTapes" />}
                />
                <Route
                  path="/config-list/Devices"
                  element={<ConfigListPage area="Devices" title="Devices" breadcrumb="Configuration / Devices" />}
                />
                <Route path="/report-servers" element={<ReportServersPage />} />
                <Route path="/servers" element={<ServersPage />} />
                <Route
                  path="/config-list/NLS.Locales"
                  element={<ConfigListPage area="NLS.Locales" title="NLS Locales" breadcrumb="Configuration / National Language Support" />}
                />
                {/* Interoperability */}
                <Route path="/interop/productions" element={<InteropProductionsPage />} />
                <Route path="/interop/messages" element={<InteropMessagesPage />} />
                <Route path="/interop/log" element={<InteropLogPage />} />
                <Route path="/interop/queues" element={<InteropQueuesPage />} />
                <Route path="/interop/jobs" element={<InteropJobsPage />} />
                <Route path="/interop/rules" element={<InteropRulesPage />} />
                <Route path="/interop/dtls" element={<InteropDTLsPage />} />
                <Route path="/interop/rules/edit" element={<InteropRuleEditorPage />} />
                <Route path="/interop/dtls/edit" element={<InteropDtlEditorPage />} />
                <Route path="/interop/bpls" element={<InteropBplsPage />} />
                <Route path="/interop/bpls/edit" element={<InteropBplEditorPage />} />
                <Route path="/interop/recmaps" element={<InteropRecMapsPage />} />
                <Route path="/interop/recmaps/edit" element={<InteropRecMapEditorPage />} />
                <Route path="/interop/deployment" element={<InteropDeployPage />} />
                {/* Interoperability: operational tools and configuration */}
                <Route path="/interop/trace" element={<InteropTracePage />} />
                <Route path="/interop/suspended" element={<InteropSuspendedPage />} />
                <Route path="/interop/purge" element={<InteropPurgePage />} />
                <Route path="/interop/testing" element={<InteropTestingPage />} />
                <Route path="/interop/credentials" element={<InteropCredentialsPage />} />
                <Route path="/interop/default-settings" element={<InteropDefaultSettingsPage />} />
                <Route path="/interop/lookup" element={<InteropLookupPage />} />
                {/* Health / FHIR */}
                <Route path="/health/endpoints" element={<HealthEndpointsPage />} />
                <Route path="/health/endpoints/detail" element={<HealthEndpointDetailPage />} />
                <Route path="/health/packages" element={<HealthPackagesPage />} />
                <Route path="/health/data" element={<HealthDataPage />} />
                <Route path="/health/maintenance" element={<HealthMaintenancePage />} />
                {/* HealthShare registries */}
                <Route path="/health/hs/namespaces" element={<HealthShareNamespacesPage />} />
                {['facilities', 'oids', 'assigning-authorities', 'coded-entries', 'configuration', 'services', 'xua', 'rsa-keys', 'fhir-csp', 'audit-exclusions'].map((k) => (
                  <Route key={k} path={`/health/hs/${k}`} element={<HealthShareRegistryPage kind={k} />} />
                ))}
                {/* Interoperability: EDI, DICOM, PubSub, workflow, service registry */}
                <Route path="/interop/schemas" element={<InteropSchemasPage />} />
                <Route path="/interop/dicom" element={<InteropDicomPage />} />
                <Route path="/interop/pubsub" element={<InteropPubSubPage />} />
                <Route path="/interop/workflow" element={<InteropWorkflowPage />} />
                <Route path="/interop/worklist" element={<InteropWorklistPage />} />
                <Route path="/interop/registry" element={<InteropRegistryPage />} />
                <Route path="/audit-log" element={<AuditLogPage />} />
                <Route path="/instances" element={<InstancesPage />} />
                {/* Encryption, MFT, IntegratedML, xDBC errors */}
                <Route path="/encryption" element={<EncryptionPage />} />
                <Route path="/mft-connections" element={<MFTPage />} />
                <Route path="/ml-configs" element={<MLConfigsPage />} />
                <Route path="/xdbc-errors" element={<XdbcErrorsPage />} />
              </Routes>
            </AppShell>
          </HashRouter>
          </MeProvider>
          </LicenseProvider>
          </TargetProvider>
        </LoginGate>
      </AuthProvider>
    </ThemeProvider>
  )
}

export default App
