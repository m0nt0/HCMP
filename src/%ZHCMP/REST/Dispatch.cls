/// Root REST dispatch for the HCMP API. Every route just delegates to an %ZHCMP.Portal.* or
/// %ZHCMP.Data.* class and writes its %DynamicObject/%DynamicArray result as JSON — see
/// doc/plan.md §4 (backend is API-only; the SPA owns all rendering).
Class %ZHCMP.REST.Dispatch Extends %CSP.REST
{

Parameter HandleCorsRequest = 1;

Parameter CONTENTTYPE = "application/json";

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
<Route Url="/health" Method="GET" Call="Health"/>
<Route Url="/me" Method="GET" Call="Me"/>

<Route Url="/processes" Method="GET" Call="ProcessesList"/>
<Route Url="/processes/:job" Method="GET" Call="ProcessesGet"/>
<Route Url="/processes/:job/variables" Method="GET" Call="ProcessesVariables"/>
<Route Url="/processes/:job/terminate" Method="POST" Call="ProcessesTerminate"/>

<Route Url="/background-tasks" Method="GET" Call="BackgroundTasksList"/>
<Route Url="/background-tasks/compact" Method="POST" Call="BackgroundTasksCompact"/>
<Route Url="/background-tasks/defragment" Method="POST" Call="BackgroundTasksDefragment"/>
<Route Url="/background-tasks/truncate" Method="POST" Call="BackgroundTasksTruncate"/>

<Route Url="/csp-sessions" Method="GET" Call="CSPSessionsList"/>
<Route Url="/csp-sessions/:id" Method="DELETE" Call="CSPSessionsEnd"/>

<Route Url="/license/features" Method="GET" Call="LicenseFeatures"/>
<Route Url="/licensing/key" Method="GET" Call="LicensingKey"/>
<Route Url="/licensing/connections" Method="GET" Call="LicensingConnections"/>
<Route Url="/licensing/servers" Method="GET" Call="LicensingServers"/>

<Route Url="/monitoring/transactions" Method="GET" Call="MonitoringTransactions"/>
<Route Url="/monitoring/dashboard" Method="GET" Call="MonitoringDashboard"/>

<Route Url="/system-logs" Method="GET" Call="SystemLogsList"/>
<Route Url="/system-logs/detail" Method="GET" Call="SystemLogsRead"/>

<Route Url="/tasks" Method="GET" Call="TasksList"/>
<Route Url="/tasks" Method="POST" Call="TasksCreate"/>
<Route Url="/tasks/:id" Method="GET" Call="TasksGet"/>
<Route Url="/tasks/:id" Method="PUT" Call="TasksModify"/>
<Route Url="/tasks/:id" Method="DELETE" Call="TasksDelete"/>
<Route Url="/tasks/:id/run" Method="POST" Call="TasksRun"/>
<Route Url="/task-types" Method="GET" Call="TaskTypesList"/>
<Route Url="/task-types/:taskClass/schema" Method="GET" Call="TaskTypeSchema"/>

<Route Url="/namespaces" Method="GET" Call="NamespacesList"/>
<Route Url="/namespaces" Method="POST" Call="NamespacesCreate"/>
<Route Url="/namespaces/:name" Method="GET" Call="NamespacesGet"/>
<Route Url="/namespaces/:name" Method="PUT" Call="NamespacesModify"/>
<Route Url="/namespaces/:name" Method="DELETE" Call="NamespacesDelete"/>
<Route Url="/namespaces/:name/delete-plan" Method="GET" Call="NamespacesDeletePlan"/>

<Route Url="/databases" Method="GET" Call="DatabasesList"/>
<Route Url="/databases" Method="POST" Call="DatabasesCreate"/>
<Route Url="/databases/:name" Method="GET" Call="DatabasesGet"/>
<Route Url="/databases/:name" Method="PUT" Call="DatabasesModify"/>
<Route Url="/databases/:name" Method="DELETE" Call="DatabasesDelete"/>
<Route Url="/databases/:name/mount" Method="POST" Call="DatabasesMount"/>
<Route Url="/databases/:name/dismount" Method="POST" Call="DatabasesDismount"/>
<Route Url="/databases/:name/encrypt" Method="POST" Call="DatabasesEncrypt"/>
<Route Url="/ecp/status" Method="GET" Call="EcpStatus"/>
<Route Url="/ecp/servers/:name/databases" Method="GET" Call="EcpRemoteDatabases"/>

<Route Url="/locks" Method="GET" Call="LocksList"/>
<Route Url="/locks/remove" Method="POST" Call="LocksRemove"/>

<Route Url="/journals" Method="GET" Call="JournalsList"/>
<Route Url="/journals/records" Method="GET" Call="JournalsRecords"/>
<Route Url="/journals/purge" Method="POST" Call="JournalsPurge"/>
<Route Url="/journals/purge-all" Method="POST" Call="JournalsPurgeAll"/>

<Route Url="/mappings/:namespace/globals" Method="GET" Call="MappingsListGlobals"/>
<Route Url="/mappings/:namespace/routines" Method="GET" Call="MappingsListRoutines"/>
<Route Url="/mappings/:namespace/packages" Method="GET" Call="MappingsListPackages"/>
<Route Url="/mappings" Method="POST" Call="MappingsCreate"/>
<Route Url="/mappings/:type/:namespace/:name" Method="DELETE" Call="MappingsDelete"/>

<Route Url="/sql" Method="POST" Call="SqlExecute"/>
<Route Url="/sql/explain" Method="POST" Call="SqlExplain"/>
<Route Url="/sql/current-statements" Method="GET" Call="SqlCurrentStatements"/>
<Route Url="/sql/current-statements/cancel" Method="POST" Call="SqlCancelStatement"/>
<Route Url="/sql/cached-queries" Method="GET" Call="SqlCachedQueries"/>
<Route Url="/sql/cached-queries/purge" Method="POST" Call="SqlPurgeCache"/>

<Route Url="/users" Method="GET" Call="UsersList"/>
<Route Url="/users" Method="POST" Call="UsersCreate"/>
<Route Url="/users/:name" Method="GET" Call="UsersGet"/>
<Route Url="/users/:name" Method="PUT" Call="UsersModify"/>
<Route Url="/users/:name" Method="DELETE" Call="UsersDelete"/>

<Route Url="/roles" Method="GET" Call="RolesList"/>
<Route Url="/roles" Method="POST" Call="RolesCreate"/>
<Route Url="/roles/:name" Method="GET" Call="RolesGet"/>
<Route Url="/roles/:name" Method="PUT" Call="RolesModify"/>
<Route Url="/roles/:name" Method="DELETE" Call="RolesDelete"/>

<Route Url="/resources" Method="GET" Call="ResourcesList"/>
<Route Url="/resources" Method="POST" Call="ResourcesCreate"/>
<Route Url="/resources/:name" Method="GET" Call="ResourcesGet"/>
<Route Url="/resources/:name" Method="PUT" Call="ResourcesModify"/>
<Route Url="/resources/:name" Method="DELETE" Call="ResourcesDelete"/>

<Route Url="/applications" Method="GET" Call="ApplicationsList"/>
<Route Url="/applications" Method="POST" Call="ApplicationsCreate"/>
<!-- Application names are themselves paths (e.g. "/csp/hcmptest"), which breaks a
     single :name path-segment route even URL-encoded: the gateway decodes %2F before
     routing, so it looks like extra path segments. Use a query param instead (confirmed
     live in Phase 2: the :name path-segment version 404s on any name containing a slash). -->
<Route Url="/applications/detail" Method="GET" Call="ApplicationsGet"/>
<Route Url="/applications/detail" Method="PUT" Call="ApplicationsModify"/>
<Route Url="/applications/detail" Method="DELETE" Call="ApplicationsDelete"/>

<Route Url="/certificates" Method="GET" Call="CertificatesList"/>
<Route Url="/certificates/upload" Method="POST" Call="CertificatesUpload"/>
<Route Url="/certificates/verify-match" Method="POST" Call="CertificatesVerifyMatch"/>

<Route Url="/ssl-configs" Method="GET" Call="SSLConfigsList"/>
<Route Url="/ssl-configs" Method="POST" Call="SSLConfigsCreate"/>
<Route Url="/ssl-configs/:name" Method="GET" Call="SSLConfigsGet"/>
<Route Url="/ssl-configs/:name" Method="PUT" Call="SSLConfigsModify"/>
<Route Url="/ssl-configs/:name" Method="DELETE" Call="SSLConfigsDelete"/>

<Route Url="/services" Method="GET" Call="ServicesList"/>
<Route Url="/services/:name" Method="GET" Call="ServicesGet"/>
<Route Url="/services/:name" Method="PUT" Call="ServicesModify"/>

<Route Url="/security-settings" Method="GET" Call="SecuritySettingsGet"/>
<Route Url="/security-settings" Method="PUT" Call="SecuritySettingsModify"/>

<Route Url="/audit/events" Method="GET" Call="AuditEventsList"/>
<Route Url="/audit/events/detail" Method="PUT" Call="AuditEventsSet"/>
<Route Url="/audit/log" Method="GET" Call="AuditLogList"/>
<Route Url="/audit/log/detail" Method="GET" Call="AuditLogGet"/>

<Route Url="/phone-providers" Method="GET" Call="PhoneProvidersList"/>
<Route Url="/phone-providers" Method="POST" Call="PhoneProvidersCreate"/>
<Route Url="/phone-providers/:name" Method="GET" Call="PhoneProvidersGet"/>
<Route Url="/phone-providers/:name" Method="PUT" Call="PhoneProvidersModify"/>
<Route Url="/phone-providers/:name" Method="DELETE" Call="PhoneProvidersDelete"/>

<Route Url="/x509-credentials" Method="GET" Call="X509CredentialsList"/>
<Route Url="/x509-credentials" Method="POST" Call="X509CredentialsCreate"/>
<Route Url="/x509-credentials/:alias" Method="GET" Call="X509CredentialsGet"/>
<Route Url="/x509-credentials/:alias" Method="PUT" Call="X509CredentialsModify"/>
<Route Url="/x509-credentials/:alias" Method="DELETE" Call="X509CredentialsDelete"/>

<Route Url="/ldap-configs" Method="GET" Call="LDAPConfigsList"/>
<Route Url="/ldap-configs" Method="POST" Call="LDAPConfigsCreate"/>
<Route Url="/ldap-configs/:name" Method="GET" Call="LDAPConfigsGet"/>
<Route Url="/ldap-configs/:name" Method="PUT" Call="LDAPConfigsModify"/>
<Route Url="/ldap-configs/:name" Method="DELETE" Call="LDAPConfigsDelete"/>

<Route Url="/oauth2-clients" Method="GET" Call="OAuth2ClientsList"/>
<Route Url="/oauth2-clients/:name" Method="GET" Call="OAuth2ClientsGet"/>
<Route Url="/oauth2-clients/:name" Method="PUT" Call="OAuth2ClientsModify"/>
<Route Url="/oauth2-clients/:name" Method="DELETE" Call="OAuth2ClientsDelete"/>

<Route Url="/classes" Method="GET" Call="ClassesList"/>
<Route Url="/classes/detail" Method="GET" Call="ClassesGet"/>
<Route Url="/classes/detail" Method="DELETE" Call="ClassesDelete"/>

<Route Url="/routines" Method="GET" Call="RoutinesList"/>
<Route Url="/routines/detail" Method="GET" Call="RoutinesGet"/>
<Route Url="/routines/detail" Method="DELETE" Call="RoutinesDelete"/>

<Route Url="/globals" Method="GET" Call="GlobalsList"/>
<Route Url="/globals/browse" Method="GET" Call="GlobalsBrowse"/>
<Route Url="/globals/node" Method="PUT" Call="GlobalsSetNode"/>
<Route Url="/globals/node" Method="DELETE" Call="GlobalsKillNode"/>

<Route Url="/config-singleton/:area" Method="GET" Call="ConfigSingletonGet"/>
<Route Url="/config-singleton/:area" Method="PUT" Call="ConfigSingletonModify"/>

<Route Url="/config-meta/:area" Method="GET" Call="ConfigMetaGet"/>
<Route Url="/external-language-servers/:name/start" Method="POST" Call="ElsStart"/>
<Route Url="/external-language-servers/:name/stop" Method="POST" Call="ElsStop"/>
<Route Url="/config-list/:area" Method="GET" Call="ConfigListList"/>
<Route Url="/config-list/:area" Method="POST" Call="ConfigListCreate"/>
<Route Url="/config-list/:area/detail" Method="GET" Call="ConfigListGet"/>
<Route Url="/config-list/:area/detail" Method="PUT" Call="ConfigListModify"/>
<Route Url="/config-list/:area/detail" Method="DELETE" Call="ConfigListDelete"/>

<Route Url="/zen-report-servers" Method="GET" Call="ZenReportServersList"/>
<Route Url="/zen-report-servers/:name/start" Method="POST" Call="ZenReportServerStart"/>
<Route Url="/zen-report-servers/:name/stop" Method="POST" Call="ZenReportServerStop"/>
<Route Url="/report-servers" Method="GET" Call="ReportServersList"/>
<Route Url="/report-servers" Method="POST" Call="ReportServersCreate"/>
<Route Url="/report-servers/:name" Method="GET" Call="ReportServersGet"/>
<Route Url="/report-servers/:name" Method="PUT" Call="ReportServersModify"/>
<Route Url="/report-servers/:name" Method="DELETE" Call="ReportServersDelete"/>

<Route Url="/servers" Method="GET" Call="ServersList"/>
<Route Url="/servers" Method="POST" Call="ServersCreate"/>
<Route Url="/servers/detail" Method="GET" Call="ServersGet"/>
<Route Url="/servers/detail" Method="PUT" Call="ServersModify"/>
<Route Url="/servers/detail" Method="DELETE" Call="ServersDelete"/>

<Route Url="/mirror/status" Method="GET" Call="MirrorStatus"/>

<!-- M15 unblocked parity -->
<Route Url="/encryption" Method="GET" Call="EncryptionStatus"/>
<Route Url="/encryption/key-files" Method="POST" Call="EncryptionCreateKeyFile"/>
<Route Url="/encryption/key-files/:file" Method="GET" Call="EncryptionKeyFile"/>
<Route Url="/encryption/key-files/:file/admins" Method="POST" Call="EncryptionAddAdmin"/>
<Route Url="/encryption/key-files/:file/admins/:name" Method="DELETE" Call="EncryptionRemoveAdmin"/>
<Route Url="/encryption/key-files/:file/keys" Method="POST" Call="EncryptionAddKey"/>
<Route Url="/encryption/key-files/:file/keys/:id" Method="DELETE" Call="EncryptionRemoveKey"/>
<Route Url="/encryption/activate" Method="POST" Call="EncryptionActivate"/>
<Route Url="/encryption/deactivate" Method="POST" Call="EncryptionDeactivate"/>
<Route Url="/encryption/default-key" Method="PUT" Call="EncryptionSetDefaultKey"/>
<Route Url="/encryption/startup" Method="PUT" Call="EncryptionSetStartup"/>
<Route Url="/mft-connections" Method="GET" Call="MFTList"/>
<Route Url="/mft-connections" Method="POST" Call="MFTCreate"/>
<Route Url="/mft-connections/:name" Method="GET" Call="MFTGet"/>
<Route Url="/mft-connections/:name" Method="PUT" Call="MFTModify"/>
<Route Url="/mft-connections/:name" Method="DELETE" Call="MFTDelete"/>
<Route Url="/ml-configs" Method="GET" Call="MLConfigsList"/>
<Route Url="/ml-configs" Method="POST" Call="MLConfigsCreate"/>
<Route Url="/ml-configs/:name" Method="GET" Call="MLConfigsGet"/>
<Route Url="/ml-configs/:name" Method="PUT" Call="MLConfigsModify"/>
<Route Url="/ml-configs/:name" Method="DELETE" Call="MLConfigsDelete"/>
<Route Url="/ml-default" Method="PUT" Call="MLConfigsSetDefault"/>
<Route Url="/xdbc-errors/namespaces" Method="GET" Call="XdbcNamespaces"/>
<Route Url="/xdbc-errors" Method="GET" Call="XdbcErrorsList"/>
<Route Url="/xdbc-errors" Method="DELETE" Call="XdbcErrorsPurge"/>
<Route Url="/licensing/key/upload" Method="POST" Call="LicensingKeyUpload"/>
<Route Url="/licensing/key/validate" Method="POST" Call="LicensingKeyValidate"/>
<Route Url="/licensing/key/activate" Method="POST" Call="LicensingKeyActivate"/>
<!-- M16 mirror management -->
<Route Url="/mirror/monitor" Method="GET" Call="MirrorMonitor"/>
<Route Url="/mirror/config" Method="GET" Call="MirrorSettings"/>
<Route Url="/mirror/config" Method="PUT" Call="MirrorModify"/>
<Route Url="/mirror/databases" Method="GET" Call="MirrorDatabases"/>
<Route Url="/mirror/databases" Method="POST" Call="MirrorAddDatabase"/>
<Route Url="/mirror/databases/remove" Method="POST" Call="MirrorRemoveDatabase"/>
<Route Url="/mirror/copy" Method="GET" Call="MirrorCopyList"/>
<Route Url="/mirror/copy" Method="POST" Call="MirrorCopyStart"/>
<Route Url="/mirror/copy/needs" Method="GET" Call="MirrorCopyNeeds"/>
<Route Url="/mirror/copy/settings" Method="GET" Call="MirrorCopyStorage"/>
<Route Url="/mirror/copy/settings" Method="PUT" Call="MirrorCopySetStorage"/>
<Route Url="/mirror/copy/shared" Method="POST" Call="MirrorCopyShared"/>
<Route Url="/mirror/copy/activate" Method="POST" Call="MirrorCopyActivate"/>
<Route Url="/mirror/copy/receive/begin" Method="POST" Call="MirrorCopyRxBegin"/>
<Route Url="/mirror/copy/receive/chunk" Method="POST" Call="MirrorCopyRxChunk"/>
<Route Url="/mirror/copy/receive/finish" Method="POST" Call="MirrorCopyRxFinish"/>
<Route Url="/mirror/copy/receive/abort" Method="POST" Call="MirrorCopyRxAbort"/>
<Route Url="/mirror/copy/:id" Method="GET" Call="MirrorCopyGet"/>
<Route Url="/mirror/create" Method="POST" Call="MirrorCreate"/>
<Route Url="/mirror/join/failover" Method="POST" Call="MirrorJoinFailover"/>
<Route Url="/mirror/join/async" Method="POST" Call="MirrorJoinAsync"/>
<Route Url="/mirror/ssl" Method="PUT" Call="MirrorSSL"/>
<Route Url="/mirror/members/authorize" Method="POST" Call="MirrorAuthorize"/>
<Route Url="/mirror/promote" Method="POST" Call="MirrorPromote"/>
<Route Url="/mirror/demote" Method="POST" Call="MirrorDemote"/>
<Route Url="/mirror/members/remove" Method="POST" Call="MirrorRemoveMember"/>
<Route Url="/mirror/remove" Method="POST" Call="MirrorRemoveConfig"/>
<!-- M4 node registry + sync -->
<Route Url="/remote/:id/(.*)" Method="GET" Call="RemoteProxy"/>
<Route Url="/remote/:id/(.*)" Method="POST" Call="RemoteProxy"/>
<Route Url="/remote/:id/(.*)" Method="PUT" Call="RemoteProxy"/>
<Route Url="/remote/:id/(.*)" Method="DELETE" Call="RemoteProxy"/>
<Route Url="/instances" Method="GET" Call="InstancesList"/>
<Route Url="/instances/discover" Method="POST" Call="InstancesDiscover"/>
<Route Url="/nodes" Method="GET" Call="NodesList"/>
<Route Url="/nodes" Method="POST" Call="NodesCreate"/>
<Route Url="/nodes/suggestions" Method="GET" Call="NodesSuggestions"/>
<Route Url="/nodes/:id" Method="GET" Call="NodesGet"/>
<Route Url="/nodes/:id" Method="PUT" Call="NodesModify"/>
<Route Url="/nodes/:id" Method="DELETE" Call="NodesDelete"/>
<Route Url="/nodes/:id/test" Method="POST" Call="NodesTest"/>
<Route Url="/nodes/:id/service-account" Method="POST" Call="NodesServiceAccount"/>
<Route Url="/nodes/:id/install" Method="POST" Call="NodesInstall"/>
<Route Url="/sync/settings" Method="GET" Call="SyncSettings"/>
<Route Url="/sync/settings" Method="PUT" Call="SyncSetKeep"/>
<Route Url="/sync/inventory" Method="GET" Call="SyncInventory"/>
<Route Url="/sync/preview" Method="POST" Call="SyncPreview"/>
<Route Url="/sync/apply" Method="POST" Call="SyncApply"/>
<Route Url="/sync/import" Method="POST" Call="SyncImport"/>
<Route Url="/sync/audit" Method="GET" Call="SyncAudit"/>
<!-- M6 auto-sync -->
<Route Url="/sync/hcmp-config" Method="POST" Call="SyncHcmpConfig"/>
<Route Url="/sync/auto/status" Method="GET" Call="AutoStatus"/>
<Route Url="/sync/auto/interval" Method="PUT" Call="AutoInterval"/>
<Route Url="/sync/auto/run" Method="POST" Call="AutoRun"/>
<!-- M5 self-install -->
<Route Url="/install/probe" Method="POST" Call="InstallProbe"/>
<Route Url="/install/remote" Method="POST" Call="InstallRemote"/>
<!-- M17 sharding -->
<Route Url="/sharding/status" Method="GET" Call="ShardingStatus"/>
<Route Url="/sharding/enable" Method="POST" Call="ShardingEnable"/>
<Route Url="/sharding/initialize" Method="POST" Call="ShardingInitialize"/>
<Route Url="/sharding/attach" Method="POST" Call="ShardingAttach"/>
<Route Url="/sharding/detach" Method="POST" Call="ShardingDetach"/>
<Route Url="/sharding/verify" Method="POST" Call="ShardingVerify"/>
<Route Url="/sharding/rebalance" Method="POST" Call="ShardingRebalance"/>
<Route Url="/sharding/settings" Method="GET" Call="ShardingSettings"/>
<Route Url="/sharding/settings" Method="PUT" Call="ShardingSetSettings"/>
<Route Url="/sharding/tables" Method="GET" Call="ShardingTables"/>
<Route Url="/sharding/table-details" Method="GET" Call="ShardingTableDetails"/>
<!-- M18 phase 1: Interoperability (executed in the namespace in the URL; GET = HCMP_View, writes = HCMP_Operate, see Authz) -->
<Route Url="/interop/namespaces" Method="GET" Call="InteropNamespaces"/>
<Route Url="/interop/enableable" Method="GET" Call="InteropEnableable"/>
<Route Url="/interop/enable" Method="POST" Call="InteropEnable"/>
<Route Url="/interop/:ns/productions" Method="GET" Call="InteropProductions"/>
<Route Url="/interop/:ns/productions" Method="POST" Call="InteropProductionCreate"/>
<Route Url="/interop/:ns/productions/:name" Method="GET" Call="InteropProductionItems"/>
<Route Url="/interop/:ns/productions/:name/items/enabled" Method="POST" Call="InteropItemEnabled"/>
<Route Url="/interop/:ns/productions/:name/:action" Method="POST" Call="InteropProductionAction"/>
<Route Url="/interop/:ns/messages" Method="GET" Call="InteropMessages"/>
<Route Url="/interop/:ns/messages/:id" Method="GET" Call="InteropMessage"/>
<Route Url="/interop/:ns/messages/:id/resend" Method="POST" Call="InteropResend"/>
<Route Url="/interop/:ns/log" Method="GET" Call="InteropLog"/>
<Route Url="/interop/:ns/queues" Method="GET" Call="InteropQueues"/>
<Route Url="/interop/:ns/jobs" Method="GET" Call="InteropJobs"/>
<Route Url="/interop/:ns/rules" Method="GET" Call="InteropRules"/>
<Route Url="/interop/:ns/rules" Method="POST" Call="IxRuleCreate"/>
<Route Url="/interop/:ns/rules/:name" Method="GET" Call="IxRuleGet"/>
<Route Url="/interop/:ns/rules/:name" Method="PUT" Call="IxRuleSave"/>
<Route Url="/interop/:ns/rules/:name" Method="DELETE" Call="IxRuleDelete"/>
<Route Url="/interop/:ns/rules/:name/test" Method="POST" Call="IxRuleTest"/>
<Route Url="/interop/:ns/dtls" Method="GET" Call="InteropDTLs"/>
<Route Url="/interop/:ns/dtls" Method="POST" Call="IxDtlCreate"/>
<Route Url="/interop/:ns/dtls/:name" Method="GET" Call="IxDtlGet"/>
<Route Url="/interop/:ns/dtls/:name" Method="PUT" Call="IxDtlSave"/>
<Route Url="/interop/:ns/dtls/:name" Method="DELETE" Call="IxDtlDelete"/>
<Route Url="/interop/:ns/dtls/:name/test" Method="POST" Call="IxDtlTest"/>
<Route Url="/interop/:ns/props" Method="GET" Call="IxProps"/>
<Route Url="/interop/:ns/classes" Method="GET" Call="IxClassSearch"/>
<!-- M18 phase 4: BPL editor, record mapper, deployment -->
<Route Url="/interop/:ns/bpls" Method="GET" Call="IxBplList"/>
<Route Url="/interop/:ns/bpls" Method="POST" Call="IxBplCreate"/>
<Route Url="/interop/:ns/bpls/:name" Method="GET" Call="IxBplGet"/>
<Route Url="/interop/:ns/bpls/:name" Method="PUT" Call="IxBplSave"/>
<Route Url="/interop/:ns/bpls/:name" Method="DELETE" Call="IxBplDelete"/>
<Route Url="/interop/:ns/recmaps" Method="GET" Call="IxRecList"/>
<Route Url="/interop/:ns/recmaps" Method="POST" Call="IxRecCreate"/>
<Route Url="/interop/:ns/recmaps/:name" Method="GET" Call="IxRecGet"/>
<Route Url="/interop/:ns/recmaps/:name" Method="PUT" Call="IxRecSave"/>
<Route Url="/interop/:ns/recmaps/:name" Method="DELETE" Call="IxRecDelete"/>
<Route Url="/interop/:ns/recmaps/:name/generate" Method="POST" Call="IxRecGenerate"/>
<Route Url="/interop/:ns/recmaps/:name/test" Method="POST" Call="IxRecTest"/>
<Route Url="/interop/:ns/deploy/export" Method="POST" Call="IxDeployExport"/>
<Route Url="/interop/:ns/deploy/preview" Method="POST" Call="IxDeployPreview"/>
<Route Url="/interop/:ns/deploy/apply" Method="POST" Call="IxDeployApply"/>
<!-- M18 phase 2: production editing (HCMP_Config), credentials (HCMP_Security), default settings + lookup tables (HCMP_Config), trace, suspended, purge, test (HCMP_Operate) -->
<Route Url="/interop/:ns/config/:name/classes/:type" Method="GET" Call="IxClasses"/>
<Route Url="/interop/:ns/config/:name/settings" Method="GET" Call="IxProdSettings"/>
<Route Url="/interop/:ns/config/:name/settings" Method="PUT" Call="IxProdSettingsSave"/>
<Route Url="/interop/:ns/config/:name/items" Method="POST" Call="IxItemAdd"/>
<Route Url="/interop/:ns/config/:name/items/:item" Method="GET" Call="IxItem"/>
<Route Url="/interop/:ns/config/:name/items/:item" Method="PUT" Call="IxItemSave"/>
<Route Url="/interop/:ns/config/:name/items/:item" Method="DELETE" Call="IxItemRemove"/>
<Route Url="/interop/:ns/config/:name/items/:item/clone" Method="POST" Call="IxItemClone"/>
<Route Url="/interop/:ns/credentials" Method="GET" Call="IxCreds"/>
<Route Url="/interop/:ns/credentials" Method="POST" Call="IxCredAdd"/>
<Route Url="/interop/:ns/credentials/:id" Method="PUT" Call="IxCredSave"/>
<Route Url="/interop/:ns/credentials/:id" Method="DELETE" Call="IxCredDelete"/>
<Route Url="/interop/:ns/default-settings" Method="GET" Call="IxDefs"/>
<Route Url="/interop/:ns/default-settings" Method="POST" Call="IxDefAdd"/>
<Route Url="/interop/:ns/default-settings/:id" Method="PUT" Call="IxDefSave"/>
<Route Url="/interop/:ns/default-settings/:id" Method="DELETE" Call="IxDefDelete"/>
<Route Url="/interop/:ns/lookup" Method="GET" Call="IxLookups"/>
<Route Url="/interop/:ns/lookup" Method="DELETE" Call="IxLookupDeleteTable"/>
<Route Url="/interop/:ns/lookup/entries" Method="GET" Call="IxLookupEntries"/>
<Route Url="/interop/:ns/lookup/entries" Method="PUT" Call="IxLookupSet"/>
<Route Url="/interop/:ns/lookup/entries" Method="DELETE" Call="IxLookupDelete"/>
<Route Url="/interop/:ns/lookup/export" Method="GET" Call="IxLookupExport"/>
<Route Url="/interop/:ns/lookup/import" Method="POST" Call="IxLookupImport"/>
<Route Url="/interop/:ns/trace/:session" Method="GET" Call="IxTrace"/>
<Route Url="/interop/:ns/suspended" Method="GET" Call="IxSuspended"/>
<Route Url="/interop/:ns/suspended/:id/body" Method="GET" Call="IxSuspendedBody"/>
<Route Url="/interop/:ns/suspended/:id/resubmit" Method="POST" Call="IxResubmit"/>
<Route Url="/interop/:ns/suspended/:id/edit-resubmit" Method="POST" Call="IxEditResubmit"/>
<Route Url="/interop/:ns/suspended/:id/discard" Method="POST" Call="IxDiscard"/>
<Route Url="/interop/:ns/purge" Method="POST" Call="IxPurge"/>
<Route Url="/interop/:ns/test/targets" Method="GET" Call="IxTestTargets"/>
<Route Url="/interop/:ns/test/classes" Method="GET" Call="IxTestClasses"/>
<Route Url="/interop/:ns/test/class" Method="GET" Call="IxTestClass"/>
<Route Url="/interop/:ns/test" Method="POST" Call="IxTest"/>

<!-- M18 phase 6: Health / FHIR server administration (%ZHCMP.Portal.Health; reads HCMP_View, writes HCMP_Config, search tester HCMP_Messages, reindex HCMP_Operate, see Authz) -->
<Route Url="/fhir/info" Method="GET" Call="HlInfo"/>
<Route Url="/fhir/namespaces" Method="GET" Call="HlNamespaces"/>
<Route Url="/fhir/namespaces" Method="POST" Call="HlNamespaceCreate"/>
<Route Url="/fhir/:ns/setup" Method="GET" Call="HlSetup"/>
<Route Url="/fhir/:ns/endpoints" Method="GET" Call="HlEndpoints"/>
<Route Url="/fhir/:ns/endpoints" Method="POST" Call="HlEndpointCreate"/>
<Route Url="/fhir/:ns/endpoints/:id" Method="GET" Call="HlEndpoint"/>
<Route Url="/fhir/:ns/endpoints/:id" Method="PUT" Call="HlEndpointUpdate"/>
<Route Url="/fhir/:ns/endpoints/:id" Method="DELETE" Call="HlEndpointDelete"/>
<Route Url="/fhir/:ns/endpoints/:id/packages" Method="POST" Call="HlEndpointPackages"/>
<Route Url="/fhir/:ns/endpoints/:id/counts" Method="GET" Call="HlCounts"/>
<Route Url="/fhir/:ns/endpoints/:id/search" Method="GET" Call="HlSearch"/>
<Route Url="/fhir/:ns/endpoints/:id/reindex" Method="POST" Call="HlReindex"/>
<Route Url="/fhir/:ns/endpoints/:id/reindex" Method="DELETE" Call="HlReindexStop"/>
<Route Url="/fhir/:ns/endpoints/:id/searchparams" Method="GET" Call="HlSearchParams"/>
<Route Url="/fhir/:ns/endpoints/:id/searchparams" Method="POST" Call="HlSearchParamAdd"/>
<Route Url="/fhir/:ns/endpoints/:id/searchparams/:spid" Method="DELETE" Call="HlSearchParamDelete"/>
<Route Url="/fhir/:ns/endpoints/:id/transfers" Method="GET" Call="HlTransfers"/>
<Route Url="/fhir/:ns/endpoints/:id/transfers/:key" Method="GET" Call="HlTransfer"/>
<Route Url="/fhir/:ns/endpoints/:id/transfers/:key" Method="DELETE" Call="HlTransferCancel"/>
<Route Url="/fhir/:ns/endpoints/:id/export" Method="POST" Call="HlExport"/>
<Route Url="/fhir/:ns/endpoints/:id/import" Method="POST" Call="HlImport"/>
<Route Url="/fhir/:ns/endpoints/:id/import/upload" Method="POST" Call="HlImportUpload"/>
<Route Url="/fhir/:ns/jobs" Method="GET" Call="HlJobs"/>
<Route Url="/fhir/:ns/jobs/:key" Method="GET" Call="HlJob"/>
<Route Url="/fhir/:ns/packages" Method="GET" Call="HlPackages"/>
<Route Url="/fhir/:ns/packages/import" Method="POST" Call="HlPackageImport"/>
<Route Url="/fhir/:ns/packages/upload" Method="POST" Call="HlPackageUpload"/>
<Route Url="/fhir/:ns/packages/:id" Method="GET" Call="HlPackage"/>
<Route Url="/fhir/:ns/packages/:id" Method="DELETE" Call="HlPackageDelete"/>
<!-- M18 phase 7: HealthShare registries (%ZHCMP.Portal.HS; licence feature healthShare; reads HCMP_View, writes HCMP_Config, see Authz). The specific routes come first. -->
<Route Url="/hs/info" Method="GET" Call="HsInfo"/>
<Route Url="/hs/namespaces" Method="GET" Call="HsNamespaces"/>
<Route Url="/hs/namespaces" Method="POST" Call="HsNamespaceCreate"/>
<Route Url="/hs/:ns/options/:what" Method="GET" Call="HsOptions"/>
<Route Url="/hs/:ns/services/parse-url" Method="POST" Call="HsParseUrl"/>
<Route Url="/hs/:ns/oids/export" Method="POST" Call="HsOidExport"/>
<Route Url="/hs/:ns/oids/import" Method="POST" Call="HsOidImport"/>
<Route Url="/hs/:ns/oids/import" Method="GET" Call="HsOidImportState"/>
<Route Url="/hs/:ns/oids/import/upload" Method="POST" Call="HsOidImportUpload"/>
<Route Url="/hs/:ns/:kind" Method="GET" Call="HsList"/>
<Route Url="/hs/:ns/:kind" Method="POST" Call="HsCreate"/>
<Route Url="/hs/:ns/:kind/:id" Method="GET" Call="HsGet"/>
<Route Url="/hs/:ns/:kind/:id" Method="PUT" Call="HsUpdate"/>
<Route Url="/hs/:ns/:kind/:id" Method="DELETE" Call="HsDelete"/>
<!-- M18 phase 5: EDI schemas, DICOM, PubSub, workflow, service registry (Authz: reads HCMP_View, config writes HCMP_Config, worklist HCMP_Operate) -->
<Route Url="/interop/:ns/schemas" Method="GET" Call="IxSchemas"/>
<Route Url="/interop/:ns/schemas/render" Method="POST" Call="IxSchemaRender"/>
<Route Url="/interop/:ns/schemas/:std/import" Method="POST" Call="IxSchemaImport"/>
<Route Url="/interop/:ns/schemas/:std/:cat" Method="GET" Call="IxSchemaCat"/>
<Route Url="/interop/:ns/schemas/:std/:cat" Method="DELETE" Call="IxSchemaDelete"/>
<Route Url="/interop/:ns/schemas/:std/:cat/structures/:name" Method="GET" Call="IxSchemaStruct"/>
<Route Url="/interop/:ns/schemas/:std/:cat/segments/:name" Method="GET" Call="IxSchemaSeg"/>
<Route Url="/interop/:ns/schemas/:std/:cat/datastructures/:name" Method="GET" Call="IxSchemaDs"/>
<Route Url="/interop/:ns/dicom/associations" Method="GET" Call="IxDicomList"/>
<Route Url="/interop/:ns/dicom/associations" Method="POST" Call="IxDicomAdd"/>
<Route Url="/interop/:ns/dicom/associations/:id" Method="PUT" Call="IxDicomSave"/>
<Route Url="/interop/:ns/dicom/associations/:id" Method="DELETE" Call="IxDicomDelete"/>
<Route Url="/interop/:ns/pubsub/domains" Method="GET" Call="IxPsDomains"/>
<Route Url="/interop/:ns/pubsub/domains" Method="POST" Call="IxPsDomainAdd"/>
<Route Url="/interop/:ns/pubsub/domains/:name" Method="GET" Call="IxPsDomain"/>
<Route Url="/interop/:ns/pubsub/domains/:name" Method="PUT" Call="IxPsDomainSave"/>
<Route Url="/interop/:ns/pubsub/domains/:name" Method="DELETE" Call="IxPsDomainDelete"/>
<Route Url="/interop/:ns/pubsub/domains/:name/subscribers" Method="POST" Call="IxPsSubAdd"/>
<Route Url="/interop/:ns/pubsub/domains/:name/subscribers/:sub" Method="PUT" Call="IxPsSubSave"/>
<Route Url="/interop/:ns/pubsub/domains/:name/subscribers/:sub" Method="DELETE" Call="IxPsSubDelete"/>
<Route Url="/interop/:ns/pubsub/domains/:name/subscribers/:sub/subscriptions" Method="POST" Call="IxPsSubscrAdd"/>
<Route Url="/interop/:ns/pubsub/domains/:name/subscribers/:sub/subscriptions" Method="DELETE" Call="IxPsSubscrDelete"/>
<Route Url="/interop/:ns/workflow/roles" Method="GET" Call="IxWfRoles"/>
<Route Url="/interop/:ns/workflow/roles" Method="POST" Call="IxWfRoleAdd"/>
<Route Url="/interop/:ns/workflow/roles/:name" Method="PUT" Call="IxWfRoleSave"/>
<Route Url="/interop/:ns/workflow/roles/:name" Method="DELETE" Call="IxWfRoleDelete"/>
<Route Url="/interop/:ns/workflow/roles/:name/members" Method="POST" Call="IxWfMemberAdd"/>
<Route Url="/interop/:ns/workflow/roles/:name/members/:user" Method="DELETE" Call="IxWfMemberDelete"/>
<Route Url="/interop/:ns/workflow/users" Method="GET" Call="IxWfUsers"/>
<Route Url="/interop/:ns/workflow/users" Method="POST" Call="IxWfUserAdd"/>
<Route Url="/interop/:ns/workflow/users/:name" Method="PUT" Call="IxWfUserSave"/>
<Route Url="/interop/:ns/workflow/users/:name" Method="DELETE" Call="IxWfUserDelete"/>
<Route Url="/interop/:ns/workflow/tasks" Method="GET" Call="IxWfTasks"/>
<Route Url="/interop/:ns/workflow/tasks" Method="POST" Call="IxWfTaskAdd"/>
<Route Url="/interop/:ns/workflow/tasks/:id" Method="DELETE" Call="IxWfTaskDelete"/>
<Route Url="/interop/:ns/workflow/worklist" Method="GET" Call="IxWfWorklist"/>
<Route Url="/interop/:ns/workflow/worklist/:id/:op" Method="POST" Call="IxWfAct"/>
<Route Url="/interop/:ns/registry/services" Method="GET" Call="IxRegList"/>
<Route Url="/interop/:ns/registry/services" Method="POST" Call="IxRegAdd"/>
<Route Url="/interop/:ns/registry/services/:id" Method="GET" Call="IxRegGet"/>
<Route Url="/interop/:ns/registry/services/:id" Method="PUT" Call="IxRegSave"/>
<Route Url="/interop/:ns/registry/services/:id" Method="DELETE" Call="IxRegDelete"/>
<Route Url="/audit-log" Method="GET" Call="HcmpAuditLog"/>
</Routes>
}

/// Runs before any handler (after IRIS authentication). Two cross-cutting rules live here and only here:
/// 1. English: the CSP engine picked the language from Accept-Language (MatchLanguage, run before this hook), which
///    localizes IRIS status/role texts. Pin both the response and the process (confirmed live: %response.Language
///    + SetSessionLanguage is what MatchLanguage itself sets).
/// 2. Authorization: %ZHCMP.REST.Authz.Check, see doc/authorization.md. OPTIONS (CORS preflight) is not gated.
ClassMethod OnPreDispatch(pUrl As %String, pMethod As %String, ByRef pContinue As %Boolean) As %Status
{
    set %response.Language = "en"
    set %session.Language = "en"
    do ##class(%MessageDictionary).SetSessionLanguage("en")
    do %response.SetHeader("X-Content-Type-Options", "nosniff")
    quit:(pMethod = "OPTIONS") $$$OK
    // CSRF: a browser that cached the Basic login (IRIS answers 401 with WWW-Authenticate: Basic) would attach it to a
    // cross-site form POST. A form can send neither a JSON content type nor a custom header without a CORS preflight,
    // and HCMP grants no cross-origin access.
    if (pMethod '= "GET") && (pMethod '= "HEAD") && ($ZCONVERT($PIECE(%request.ContentType, ";"), "L") '= "application/json") && (%request.GetCgiEnv("HTTP_X_HCMP_REQUEST") = "") {
        set pContinue = 0
        set %response.Status = "415 Unsupported Media Type"
        write {"error": "Write requests must be sent as application/json (or with the X-HCMP-Request header)"}.%ToJSON()
        quit $$$OK
    }
    if '##class(%ZHCMP.REST.Authz).Check(pMethod, pUrl, .msg) {
        set pContinue = 0
        set %response.Status = "403 Forbidden"
        write {"error": (msg)}.%ToJSON()
    } elseif ##class(%ZHCMP.REST.Authz).IsUserContext($PIECE(pUrl, "?")) {
        do ##class(%ZHCMP.REST.Authz).DropEngine()
    }
    quit $$$OK
}

/// Anything a handler did not catch: IRIS refusing the caller (<PROTECT>) is a 403 with the reason, other errors a 500,
/// both as {"error": ...} instead of IRIS's raw error page.
ClassMethod Http500(pE As %Exception.AbstractException) As %Status
{
    set text = $SYSTEM.Status.GetErrorText(pE.AsStatus())
    set %response.Status = $SELECT((text [ "PROTECT") || (text [ "not privileged"): "403 Forbidden", 1: "500 Internal Server Error")
    write {"error": ($SELECT((text [ "PROTECT") || (text [ "not privileged"): "Your IRIS account lacks the privilege for this operation: ", 1: "") _ text)}.%ToJSON()
    quit $$$OK
}

ClassMethod Me() As %Status
{
    write ##class(%ZHCMP.REST.Authz).Me().%ToJSON()
    quit $$$OK
}

/// Instance name via $ZU(86) (the CPF path with "*InstanceName" appended — confirmed live this is
/// reliable; none of the newer $SYSTEM.* classes expose instance name directly). SystemMode is the
/// real portal's own "is this Live/Test/Development" flag (Config.Startup, editable from
/// Configuration → Memory and Startup) — surfaced here read-only for the top bar badge.
ClassMethod Health() As %Status
{
    set sc = ##class(Config.Startup).Get(.props)
    write {
        "status": "ok",
        "app": "HCMP",
        "hcmpVersion": (##class(%ZHCMP.Install).#Version),
        "version": ($SYSTEM.Version.GetVersion()),
        "instanceName": ($PIECE($ZU(86), "*", 2)),
        "systemMode": ($S($$$ISOK(sc): props("SystemMode"), 1: ""))
    }.%ToJSON()
    quit $$$OK
}

ClassMethod ProcessesList() As %Status
{
    write ##class(%ZHCMP.Portal.Processes).List().%ToJSON()
    quit $$$OK
}

ClassMethod ProcessesGet(job As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Processes).Get(job, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod ProcessesTerminate(job As %String) As %Status
{
    set payload = ..Body()
    set result = ##class(%ZHCMP.Portal.Processes).Terminate(job, $S(payload.%IsDefined("resjob"): +payload.resjob, 1: 1), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

/// Variable values can expose data: HCMP_Operate although it is a GET (Authz).
ClassMethod ProcessesVariables(job As %String) As %Status
{
    write ##class(%ZHCMP.Portal.Processes).Variables(job).%ToJSON()
    quit $$$OK
}

ClassMethod BackgroundTasksList() As %Status
{
    write ##class(%ZHCMP.Portal.BackgroundTasks).List().%ToJSON()
    quit $$$OK
}

ClassMethod BackgroundTasksCompact() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.BackgroundTasks).Compact(payload.directory, payload.targetPercent, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod BackgroundTasksDefragment() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.BackgroundTasks).Defragment(payload.directory, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod BackgroundTasksTruncate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.BackgroundTasks).Truncate(payload.directory, payload.targetSize, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod CSPSessionsList() As %Status
{
    write ##class(%ZHCMP.Portal.CSPSessions).List().%ToJSON()
    quit $$$OK
}

ClassMethod CSPSessionsEnd(id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.CSPSessions).EndSession(id, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod LicenseFeatures() As %Status
{
    write ##class(%ZHCMP.Portal.Licensing).Features().%ToJSON()
    quit $$$OK
}

ClassMethod LicensingKey() As %Status
{
    write ##class(%ZHCMP.Portal.Licensing).Key().%ToJSON()
    quit $$$OK
}

ClassMethod LicensingConnections() As %Status
{
    write ##class(%ZHCMP.Portal.Licensing).Connections().%ToJSON()
    quit $$$OK
}

ClassMethod LicensingServers() As %Status
{
    write ##class(%ZHCMP.Portal.Licensing).Servers().%ToJSON()
    quit $$$OK
}

ClassMethod SystemLogsList() As %Status
{
    write ##class(%ZHCMP.Portal.SystemLogs).List().%ToJSON()
    quit $$$OK
}

ClassMethod SystemLogsRead() As %Status
{
    set tailBytes = +%request.Get("tailBytes")
    if (tailBytes = 0) set tailBytes = 1048576
    set result = ##class(%ZHCMP.Portal.SystemLogs).Read(%request.Get("name"), tailBytes, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod MonitoringTransactions() As %Status
{
    write ##class(%ZHCMP.Portal.Monitoring).Transactions().%ToJSON()
    quit $$$OK
}

ClassMethod MonitoringDashboard() As %Status
{
    write ##class(%ZHCMP.Portal.Monitoring).Dashboard().%ToJSON()
    quit $$$OK
}

ClassMethod TasksList() As %Status
{
    write ##class(%ZHCMP.Portal.Tasks).List().%ToJSON()
    quit $$$OK
}

ClassMethod TasksGet(id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Tasks).Get(id, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod TasksCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Tasks).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod TasksModify(id As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Tasks).Modify(id, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod TasksDelete(id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Tasks).Delete(id, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod TasksRun(id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Tasks).Run(id, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod TaskTypesList() As %Status
{
    write ##class(%ZHCMP.Portal.Tasks).ListTypes().%ToJSON()
    quit $$$OK
}

ClassMethod TaskTypeSchema(taskClass As %String) As %Status
{
    write ##class(%ZHCMP.Portal.Tasks).GetTypeSchema(taskClass).%ToJSON()
    quit $$$OK
}

ClassMethod NamespacesList() As %Status
{
    write ##class(%ZHCMP.Portal.Namespaces).List().%ToJSON()
    quit $$$OK
}

ClassMethod NamespacesCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Namespaces).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod NamespacesGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Namespaces).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod NamespacesModify(name As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Namespaces).Modify(name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod NamespacesDelete(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Namespaces).Delete(name, .sc, +..Body().%Get("removeDependents"), +%request.Get("linked"))
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod NamespacesDeletePlan(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Namespaces).Plan(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod DatabasesEncrypt(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Databases).Encrypt(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod DatabasesList() As %Status
{
    write ##class(%ZHCMP.Portal.Databases).List().%ToJSON()
    quit $$$OK
}

ClassMethod DatabasesCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Databases).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod EcpStatus() As %Status
{
    write ##class(%ZHCMP.Portal.ECP).Status().%ToJSON()
    quit $$$OK
}

ClassMethod EcpRemoteDatabases(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Databases).RemoteDirectories(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write $SELECT($$$ISOK(sc): result.%ToJSON(), 1: {"error": ($SYSTEM.Status.GetErrorText(sc))}.%ToJSON())
    quit $$$OK
}

ClassMethod DatabasesGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Databases).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod DatabasesModify(name As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Databases).Modify(name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod DatabasesDelete(name As %String) As %Status
{
    // deleteFile comes as JSON body {"deleteFile":true} or ?deleteFile=1 (same empty-body guard as DatabasesMount)
    set payload = $SELECT(%request.Content = "": {}, 1: {}.%FromJSON(%request.Content))
    set result = ##class(%ZHCMP.Portal.Databases).Delete(name, +payload.deleteFile || +%request.Get("deleteFile"), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod DatabasesMount(name As %String) As %Status
{
    // body is optional (readOnly defaults to 0); %FromJSON on an empty request errors
    set payload = $SELECT(%request.Content = "": {}, 1: {}.%FromJSON(%request.Content))
    set result = ##class(%ZHCMP.Portal.Databases).Mount(name, payload.readOnly, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod DatabasesDismount(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Databases).Dismount(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod LocksRemove() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Locks).Remove(payload.delKey, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod JournalsList() As %Status
{
    write ##class(%ZHCMP.Portal.Journals).List().%ToJSON()
    quit $$$OK
}

/// Record values can expose data: HCMP_Operate although it is a GET (Authz).
ClassMethod JournalsRecords() As %Status
{
    set result = ##class(%ZHCMP.Portal.Journals).Records(%request.Get("file"), %request.Get("from"), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod JournalsPurge() As %Status
{
    set result = ##class(%ZHCMP.Portal.Journals).Purge(.sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod JournalsPurgeAll() As %Status
{
    set result = ##class(%ZHCMP.Portal.Journals).PurgeAll(.sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod LocksList() As %Status
{
    write ##class(%ZHCMP.Portal.Locks).List().%ToJSON()
    quit $$$OK
}

ClassMethod MappingsListGlobals(namespace As %String) As %Status
{
    write ##class(%ZHCMP.Portal.Mappings).ListGlobals(namespace).%ToJSON()
    quit $$$OK
}

ClassMethod MappingsListRoutines(namespace As %String) As %Status
{
    write ##class(%ZHCMP.Portal.Mappings).ListRoutines(namespace).%ToJSON()
    quit $$$OK
}

ClassMethod MappingsListPackages(namespace As %String) As %Status
{
    write ##class(%ZHCMP.Portal.Mappings).ListPackages(namespace).%ToJSON()
    quit $$$OK
}

ClassMethod MappingsCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Mappings).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod MappingsDelete(type As %String, namespace As %String, name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Mappings).Delete(type, namespace, name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod SqlExecute() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.SQL).Execute(payload."namespace", payload.query, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK")
    if $$$ISERR(sc) {
        write {"error": ($SYSTEM.Status.GetErrorText(sc))}.%ToJSON()
    } else {
        write result.%ToJSON()
    }
    quit $$$OK
}

ClassMethod SqlExplain() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.SQL).Explain(payload."namespace", payload.query, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK")
    if $$$ISERR(sc) {
        write {"error": ($SYSTEM.Status.GetErrorText(sc))}.%ToJSON()
    } else {
        write result.%ToJSON()
    }
    quit $$$OK
}

ClassMethod SqlCurrentStatements() As %Status
{
    write ##class(%ZHCMP.Portal.SqlAdmin).CurrentStatements().%ToJSON()
    quit $$$OK
}

ClassMethod SqlCancelStatement() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.SqlAdmin).CancelStatement(payload.processId, payload.sqlStatementId, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod SqlCachedQueries() As %Status
{
    write ##class(%ZHCMP.Portal.SqlAdmin).CachedQueries(%request.Get("namespace")).%ToJSON()
    quit $$$OK
}

ClassMethod SqlPurgeCache() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.SqlAdmin).PurgeCache(payload.namespace, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod UsersList() As %Status
{
    write ##class(%ZHCMP.Portal.Users).List().%ToJSON()
    quit $$$OK
}

ClassMethod UsersGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Users).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod UsersCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Users).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod UsersModify(name As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Users).Modify(name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod UsersDelete(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Users).Delete(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod RolesList() As %Status
{
    write ##class(%ZHCMP.Portal.Roles).List().%ToJSON()
    quit $$$OK
}

ClassMethod RolesGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Roles).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod RolesCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Roles).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod RolesModify(name As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Roles).Modify(name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod RolesDelete(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Roles).Delete(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ResourcesList() As %Status
{
    write ##class(%ZHCMP.Portal.Resources).List().%ToJSON()
    quit $$$OK
}

ClassMethod ResourcesGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Resources).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod ResourcesCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Resources).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod ResourcesModify(name As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Resources).Modify(name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ResourcesDelete(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Resources).Delete(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ApplicationsList() As %Status
{
    write ##class(%ZHCMP.Portal.Applications).List().%ToJSON()
    quit $$$OK
}

ClassMethod ApplicationsGet() As %Status
{
    set name = %request.Get("name")
    set result = ##class(%ZHCMP.Portal.Applications).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod ApplicationsCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Applications).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod ApplicationsModify() As %Status
{
    set name = %request.Get("name")
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Applications).Modify(name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ApplicationsDelete() As %Status
{
    set name = %request.Get("name")
    set result = ##class(%ZHCMP.Portal.Applications).Delete(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod CertificatesList() As %Status
{
    write ##class(%ZHCMP.Portal.Certificates).List().%ToJSON()
    quit $$$OK
}

ClassMethod CertificatesUpload() As %Status
{
    set result = ##class(%ZHCMP.Portal.Certificates).Upload(.sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod CertificatesVerifyMatch() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Certificates).VerifyMatch(payload.certPath, payload.keyPath, payload.keyPassword)
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod SSLConfigsList() As %Status
{
    write ##class(%ZHCMP.Portal.SSLConfigs).List().%ToJSON()
    quit $$$OK
}

ClassMethod SSLConfigsGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.SSLConfigs).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod SSLConfigsCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.SSLConfigs).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod SSLConfigsModify(name As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.SSLConfigs).Modify(name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod SSLConfigsDelete(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.SSLConfigs).Delete(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ServicesList() As %Status
{
    write ##class(%ZHCMP.Portal.Services).List().%ToJSON()
    quit $$$OK
}

ClassMethod ServicesGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Services).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod ServicesModify(name As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Services).Modify(name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod SecuritySettingsGet() As %Status
{
    set result = ##class(%ZHCMP.Portal.SecuritySettings).Get(.sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod SecuritySettingsModify() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.SecuritySettings).Modify(payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod AuditEventsList() As %Status
{
    write ##class(%ZHCMP.Portal.Auditing).EventsList().%ToJSON()
    quit $$$OK
}

ClassMethod AuditEventsSet() As %Status
{
    set source = %request.Get("source")
    set type = %request.Get("type")
    set name = %request.Get("name")
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Auditing).EventsSet(source, type, name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod AuditLogList() As %Status
{
    set filters = {}
    do filters.%Set("begin", %request.Get("begin"))
    do filters.%Set("end", %request.Get("end"))
    do filters.%Set("source", %request.Get("source"))
    do filters.%Set("type", %request.Get("type"))
    do filters.%Set("event", %request.Get("event"))
    do filters.%Set("username", %request.Get("username"))
    do filters.%Set("namespace", %request.Get("namespace"))
    do filters.%Set("limit", %request.Get("limit"))
    write ##class(%ZHCMP.Portal.Auditing).LogList(filters).%ToJSON()
    quit $$$OK
}

ClassMethod AuditLogGet() As %Status
{
    set result = ##class(%ZHCMP.Portal.Auditing).LogGet(%request.Get("utcTimeStamp"), %request.Get("systemId"), %request.Get("auditIndex"), .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod PhoneProvidersList() As %Status
{
    write ##class(%ZHCMP.Portal.PhoneProviders).List().%ToJSON()
    quit $$$OK
}

ClassMethod PhoneProvidersGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.PhoneProviders).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod PhoneProvidersCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.PhoneProviders).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod PhoneProvidersModify(name As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.PhoneProviders).Modify(name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod PhoneProvidersDelete(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.PhoneProviders).Delete(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod X509CredentialsList() As %Status
{
    write ##class(%ZHCMP.Portal.X509Credentials).List().%ToJSON()
    quit $$$OK
}

ClassMethod X509CredentialsCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.X509Credentials).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod X509CredentialsGet(alias As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.X509Credentials).Get(alias, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod X509CredentialsModify(alias As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.X509Credentials).Modify(alias, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod X509CredentialsDelete(alias As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.X509Credentials).Delete(alias, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod LDAPConfigsList() As %Status
{
    write ##class(%ZHCMP.Portal.LDAPConfigs).List().%ToJSON()
    quit $$$OK
}

ClassMethod LDAPConfigsGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.LDAPConfigs).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod LDAPConfigsCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.LDAPConfigs).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod LDAPConfigsModify(name As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.LDAPConfigs).Modify(name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod LDAPConfigsDelete(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.LDAPConfigs).Delete(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod OAuth2ClientsList() As %Status
{
    write ##class(%ZHCMP.Portal.OAuth2Clients).List().%ToJSON()
    quit $$$OK
}

ClassMethod OAuth2ClientsGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.OAuth2Clients).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod OAuth2ClientsModify(name As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.OAuth2Clients).Modify(name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod OAuth2ClientsDelete(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.OAuth2Clients).Delete(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ClassesList() As %Status
{
    write ##class(%ZHCMP.Portal.Classes).List(%request.Get("namespace"), %request.Get("filter"), +%request.Get("page"), +%request.Get("pageSize")).%ToJSON()
    quit $$$OK
}

ClassMethod ClassesGet() As %Status
{
    set result = ##class(%ZHCMP.Portal.Classes).Get(%request.Get("namespace"), %request.Get("name"), .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod ClassesDelete() As %Status
{
    set result = ##class(%ZHCMP.Portal.Classes).Delete(%request.Get("namespace"), %request.Get("name"), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod RoutinesList() As %Status
{
    write ##class(%ZHCMP.Portal.Routines).List(%request.Get("namespace"), %request.Get("filter"), +%request.Get("page"), +%request.Get("pageSize")).%ToJSON()
    quit $$$OK
}

ClassMethod RoutinesGet() As %Status
{
    set result = ##class(%ZHCMP.Portal.Routines).Get(%request.Get("namespace"), %request.Get("name"), .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod RoutinesDelete() As %Status
{
    set result = ##class(%ZHCMP.Portal.Routines).Delete(%request.Get("namespace"), %request.Get("name"), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod GlobalsList() As %Status
{
    set mask = %request.Get("mask")
    if mask = "" set mask = "*"
    write ##class(%ZHCMP.Portal.Globals).List(%request.Get("namespace"), mask).%ToJSON()
    quit $$$OK
}

ClassMethod GlobalsBrowse() As %Status
{
    set maxRows = +%request.Get("maxRows")
    if maxRows = 0 set maxRows = 100
    write ##class(%ZHCMP.Portal.Globals).Browse(%request.Get("namespace"), %request.Get("ref"), %request.Get("lastNode"), maxRows).%ToJSON()
    quit $$$OK
}

ClassMethod GlobalsSetNode() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Globals).SetNode(%request.Get("namespace"), %request.Get("ref"), payload.value, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod GlobalsKillNode() As %Status
{
    set killSubtree = +%request.Get("killSubtree", 1)
    set result = ##class(%ZHCMP.Portal.Globals).KillNode(%request.Get("namespace"), %request.Get("ref"), killSubtree, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ConfigSingletonGet(area As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.ConfigSingleton).Get(area, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod ConfigSingletonModify(area As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.ConfigSingleton).Modify(area, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ConfigMetaGet(area As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.ConfigMeta).Get(area, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod ZenReportServersList() As %Status
{
    write ##class(%ZHCMP.Portal.ReportServers).ZenList().%ToJSON()
    quit $$$OK
}

ClassMethod ZenReportServerStart(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.ReportServers).ZenControl(name, "start", .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ZenReportServerStop(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.ReportServers).ZenControl(name, "stop", .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ElsStart(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.ConfigList).Control(name, "start", .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ElsStop(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.ConfigList).Control(name, "stop", .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ConfigListList(area As %String) As %Status
{
    write ##class(%ZHCMP.Portal.ConfigList).List(area).%ToJSON()
    quit $$$OK
}

ClassMethod ConfigListCreate(area As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.ConfigList).Create(area, payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod ConfigListGet(area As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.ConfigList).Get(area, %request.Get("name"), .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod ConfigListModify(area As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.ConfigList).Modify(area, %request.Get("name"), payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ConfigListDelete(area As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.ConfigList).Delete(area, %request.Get("name"), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ReportServersList() As %Status
{
    write ##class(%ZHCMP.Portal.ReportServers).List().%ToJSON()
    quit $$$OK
}

ClassMethod ReportServersCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.ReportServers).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod ReportServersGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.ReportServers).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod ReportServersModify(name As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.ReportServers).Modify(name, payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ReportServersDelete(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.ReportServers).Delete(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ServersList() As %Status
{
    write ##class(%ZHCMP.Portal.Servers).List().%ToJSON()
    quit $$$OK
}

ClassMethod ServersGet() As %Status
{
    set result = ##class(%ZHCMP.Portal.Servers).Get(%request.Get("port"), %request.Get("bindAddress"), .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod ServersCreate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Servers).Create(payload, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod ServersModify() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Servers).Modify(%request.Get("port"), %request.Get("bindAddress"), payload, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod ServersDelete() As %Status
{
    set result = ##class(%ZHCMP.Portal.Servers).Delete(%request.Get("port"), %request.Get("bindAddress"), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorStatus() As %Status
{
    write ##class(%ZHCMP.Portal.Mirror).Status().%ToJSON()
    quit $$$OK
}

// ---- M5 self-install (%ZHCMP.Install.Remote); the password is only passed through, never echoed ----

ClassMethod InstallProbe() As %Status
{
    set b = ..Body()
    set sc = ##class(%ZHCMP.Install.Remote).Probe(b.baseUrl, b.user, b.password, .info)
    set r = {"info": {}}
    set k = ""
    for { set k = $order(info(k)) quit:k=""  do r.info.%Set(k, info(k)) }
    do ..Reply(r, sc, "200 OK")
    quit $$$OK
}

ClassMethod InstallRemote() As %Status
{
    set b = ..Body()
    set sc = ##class(%ZHCMP.Install.Remote).Install(b.baseUrl, b.user, b.password, .log)
    set r = {"log": []}
    for i = 1:1:+$get(log) { do r.log.%Push(log(i)) }
    do ..Reply(r, sc, "200 OK")
    quit $$$OK
}

// ---- M15 unblocked parity ----

ClassMethod EncryptionStatus() As %Status
{
    write ##class(%ZHCMP.Portal.Encryption).Status().%ToJSON()
    quit $$$OK
}

ClassMethod EncryptionCreateKeyFile() As %Status
{
    set result = ##class(%ZHCMP.Portal.Encryption).CreateKeyFile({}.%FromJSON(%request.Content), .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod EncryptionKeyFile(file As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Encryption).KeyFile(file, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorMonitor() As %Status
{
    write ##class(%ZHCMP.Portal.Mirror).Monitor().%ToJSON()
    quit $$$OK
}

ClassMethod MirrorSettings() As %Status
{
    set result = ##class(%ZHCMP.Portal.Mirror).Settings(.sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod EncryptionAddAdmin(file As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Encryption).AddAdmin(file, {}.%FromJSON(%request.Content), .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod EncryptionRemoveAdmin(file As %String, name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Encryption).RemoveAdmin(file, name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod EncryptionAddKey(file As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Encryption).AddKey(file, {}.%FromJSON(%request.Content), .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod EncryptionRemoveKey(file As %String, id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Encryption).RemoveKey(file, id, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod EncryptionActivate() As %Status
{
    set result = ##class(%ZHCMP.Portal.Encryption).Activate({}.%FromJSON(%request.Content), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod EncryptionDeactivate() As %Status
{
    set result = ##class(%ZHCMP.Portal.Encryption).Deactivate({}.%FromJSON(%request.Content), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod EncryptionSetDefaultKey() As %Status
{
    set result = ##class(%ZHCMP.Portal.Encryption).SetDefaultKey({}.%FromJSON(%request.Content), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod EncryptionSetStartup() As %Status
{
    set result = ##class(%ZHCMP.Portal.Encryption).SetStartup({}.%FromJSON(%request.Content), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod MFTList() As %Status
{
    write ##class(%ZHCMP.Portal.MFT).List().%ToJSON()
    quit $$$OK
}

ClassMethod MFTGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.MFT).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod MFTCreate() As %Status
{
    set result = ##class(%ZHCMP.Portal.MFT).Save({}.%FromJSON(%request.Content), 1, .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod MFTModify(name As %String) As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set payload.name = name
    set result = ##class(%ZHCMP.Portal.MFT).Save(payload, 0, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod MFTDelete(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.MFT).Delete(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod MLConfigsList() As %Status
{
    write ##class(%ZHCMP.Portal.MLConfigs).List().%ToJSON()
    quit $$$OK
}

ClassMethod MLConfigsGet(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.MLConfigs).Get(name, .sc)
    set %response.Status = ..StatusCode(sc, "200 OK", "404 Not Found")
    write result.%ToJSON()
    quit $$$OK
}

ClassMethod MLConfigsCreate() As %Status
{
    set result = ##class(%ZHCMP.Portal.MLConfigs).Create({}.%FromJSON(%request.Content), .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod MLConfigsModify(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.MLConfigs).Modify(name, {}.%FromJSON(%request.Content), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod MLConfigsDelete(name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.MLConfigs).Delete(name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod MLConfigsSetDefault() As %Status
{
    set result = ##class(%ZHCMP.Portal.MLConfigs).SetDefault(({}.%FromJSON(%request.Content)).name, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod XdbcNamespaces() As %Status
{
    write ##class(%ZHCMP.Portal.XdbcErrors).Namespaces().%ToJSON()
    quit $$$OK
}

ClassMethod XdbcErrorsList() As %Status
{
    set result = ##class(%ZHCMP.Portal.XdbcErrors).Errors(%request.Get("namespace"), %request.Get("filter"), .sc)
    if $$$ISERR(sc) {
        do ..Reply({}, sc, "200 OK")
    } else {
        write result.%ToJSON()
    }
    quit $$$OK
}

ClassMethod XdbcErrorsPurge() As %Status
{
    set result = ##class(%ZHCMP.Portal.XdbcErrors).Purge(%request.Get("namespace"), %request.Get("pid"), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

/// Same multipart upload as certificates (lands in <mgr>/certs), then reports whether the key is valid.
ClassMethod LicensingKeyUpload() As %Status
{
    set result = ##class(%ZHCMP.Portal.Certificates).Upload(.sc)
    if $$$ISOK(sc) {
        set info = ##class(%ZHCMP.Portal.Licensing).Validate(result.filename, .sc)
        do result.%Set("validation", info)
    }
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod LicensingKeyValidate() As %Status
{
    set result = ##class(%ZHCMP.Portal.Licensing).Validate(({}.%FromJSON(%request.Content)).filename, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod LicensingKeyActivate() As %Status
{
    set payload = {}.%FromJSON(%request.Content)
    set result = ##class(%ZHCMP.Portal.Licensing).Activate(payload.filename, +payload.confirm, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorDatabases() As %Status
{
    write ##class(%ZHCMP.Portal.Mirror).Databases().%ToJSON()
    quit $$$OK
}

ClassMethod MirrorCopyList() As %Status
{
    write ##class(%ZHCMP.Portal.MirrorCopy).List().%ToJSON()
    quit $$$OK
}

ClassMethod MirrorCopyGet(id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.MirrorCopy).Get(id, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorCopyNeeds() As %Status
{
    write ##class(%ZHCMP.Portal.MirrorCopy).Needs().%ToJSON()
    quit $$$OK
}

ClassMethod MirrorCopyStart() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorCopy).Start(..Body(), .sc), sc, "202 Accepted")
    quit $$$OK
}

ClassMethod MirrorCopyActivate() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorCopy).Activate(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorCopyRxBegin() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorCopy).ReceiveBegin(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorCopyRxChunk() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorCopy).ReceiveChunk(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorCopyRxFinish() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorCopy).ReceiveFinish(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorCopyStorage() As %Status
{
    write ##class(%ZHCMP.Portal.MirrorCopy).Storage().%ToJSON()
    quit $$$OK
}

ClassMethod MirrorCopySetStorage() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorCopy).SetStorage(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorCopyShared() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorCopy).ReceiveShared(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorCopyRxAbort() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorCopy).ReceiveAbort(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorCreate() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorAdmin).Create(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorJoinFailover() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorAdmin).JoinFailover(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorJoinAsync() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorAdmin).JoinAsync(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorModify() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorAdmin).Modify(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorAddDatabase() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorAdmin).AddDatabase(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorRemoveDatabase() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorAdmin).RemoveDatabase(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorSSL() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorAdmin).SSL(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorAuthorize() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorAdmin).Authorize(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorPromote() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorAdmin).Promote(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorDemote() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorAdmin).Demote(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorRemoveMember() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorAdmin).RemoveMember(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod MirrorRemoveConfig() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.MirrorAdmin).RemoveConfig(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod RemoteProxy(id As %String, path As %String) As %Status
{
    quit ##class(%ZHCMP.Portal.Remote).Proxy(id, path)
}

ClassMethod InstancesList() As %Status
{
    write ##class(%ZHCMP.Portal.Nodes).Instances().%ToJSON()
    quit $$$OK
}

/// Mirror members join the instance rail by themselves: registered only, HCMP is never installed without the user's
/// confirmation (Nodes.AutoRegister). A POST, not part of GET /instances: GETs have no side effects (CSRF).
ClassMethod InstancesDiscover() As %Status
{
    do ##class(%ZHCMP.Portal.Nodes).KickAutoRegister()
    set %response.Status = "202 Accepted"
    write {}.%ToJSON()
    quit $$$OK
}

ClassMethod NodesList() As %Status
{
    write ##class(%ZHCMP.Portal.Nodes).List().%ToJSON()
    quit $$$OK
}

ClassMethod NodesSuggestions() As %Status
{
    write ##class(%ZHCMP.Portal.Nodes).Suggestions().%ToJSON()
    quit $$$OK
}

ClassMethod NodesGet(id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Nodes).Get(id, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod NodesCreate() As %Status
{
    set result = ##class(%ZHCMP.Portal.Nodes).Create(..Body(), .sc)
    do ..Reply(result, sc, "201 Created")
    quit $$$OK
}

ClassMethod NodesModify(id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Nodes).Modify(id, ..Body(), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod NodesDelete(id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Nodes).Delete(id, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod NodesInstall(id As %String) As %Status
{
    // body {username,password} = an administrator login for this one install (never stored); without: the login HCMP uses there
    set result = ##class(%ZHCMP.Portal.Nodes).Install(id, .sc, ..Body())
    // a mirror member installed on the user's confirmation gets its service account too (config sync, mirror copy)
    set node = ##class(%ZHCMP.Data.Node).%OpenId(id)
    if $$$ISOK(sc), result.ok, $ISOBJECT(node), node.MirrorMemberName '= "", node.IRISUsername = "", ##class(%ZHCMP.REST.Authz).HasResource("HCMP_Security") {
        set sa = ##class(%ZHCMP.Portal.Nodes).ServiceAccount(id, .ssc)
        do:$$$ISERR(ssc) ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "nodes", "service account not set up on mirror member " _ node.MirrorMemberName _ ": " _ $SYSTEM.Status.GetErrorText(ssc), node.Hostname)
    }
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

/// Creates/rotates the HCMP_Service account (%All) on that node and stores it as the node's service account. It makes
/// a %All user, so HCMP_Security is required on top of the HCMP_Mirror that the /nodes* rule asks.
ClassMethod NodesServiceAccount(id As %String) As %Status
{
    if '##class(%ZHCMP.REST.Authz).HasResource("HCMP_Security") {
        set %response.Status = "403 Forbidden"
        write {"error": "Requires HCMP_Security:USE"}.%ToJSON()
        quit $$$OK
    }
    set result = ##class(%ZHCMP.Portal.Nodes).ServiceAccount(id, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod NodesTest(id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Nodes).Test(id, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod SyncSettings() As %Status
{
    write ##class(%ZHCMP.Portal.Sync).Settings().%ToJSON()
    quit $$$OK
}

ClassMethod SyncSetKeep() As %Status
{
    set result = ##class(%ZHCMP.Portal.Sync).SetKeep(..Body(), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

/// ?payload=0 returns hashes only (what the primary asks of members).
ClassMethod SyncInventory() As %Status
{
    write ##class(%ZHCMP.Portal.Sync).Inventory(%request.Get("payload", 1) '= 0).%ToJSON()
    quit $$$OK
}

ClassMethod SyncPreview() As %Status
{
    set result = ##class(%ZHCMP.Portal.Sync).Preview(.sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod SyncApply() As %Status
{
    set result = ##class(%ZHCMP.Portal.Sync).Apply(..Body(), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod SyncImport() As %Status
{
    set result = ##class(%ZHCMP.Portal.Sync).Import(..Body(), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod SyncHcmpConfig() As %Status
{
    set result = ##class(%ZHCMP.Portal.AutoSync).ReceiveConfig(..Body(), .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

ClassMethod AutoStatus() As %Status
{
    write ##class(%ZHCMP.Portal.AutoSync).Status().%ToJSON()
    quit $$$OK
}

ClassMethod AutoInterval() As %Status
{
    set result = ##class(%ZHCMP.Portal.AutoSync).SetInterval(..Body().seconds, .sc)
    do ..Reply(result, sc, "200 OK")
    quit $$$OK
}

/// "Sync now": starts the background worker and returns at once; the page polls /sync/auto/status.
ClassMethod AutoRun() As %Status
{
    if '##class(%ZHCMP.Portal.AutoSync).Enabled() || (##class(%ZHCMP.Portal.Sync).LocalRole() '= "Primary") {
        set %response.Status = "400 Bad Request"
        write {"error": "Auto-sync is off, or this member is not the mirror primary"}.%ToJSON()
        quit $$$OK
    }
    do ##class(%ZHCMP.Portal.AutoSync).RunNow()
    set %response.Status = "202 Accepted"
    write {"started": true}.%ToJSON()
    quit $$$OK
}

/// The one push hook (doc/plan.md §15.12): after a successful write in a mirror-relevant category, nudge auto-sync.
/// Kick() is a no-op unless the flag is on and this node is the primary, and never blocks or throws.
ClassMethod OnPostHTTP() [ ServerOnly = 1 ]
{
    try {
        if ($ZCONVERT(%request.Method, "U") '= "GET"), ($EXTRACT(%response.Status, 1) = 2) {
            set first = $PIECE($PIECE(%request.URL, "/api/hcmp/", 2), "/")
            if $LISTFIND($LISTBUILD("users", "roles", "resources", "applications", "ssl-configs", "certificates", "x509-credentials", "namespaces", "databases", "mappings", "tasks"), first) {
                do ##class(%ZHCMP.Portal.AutoSync).Kick()
            }
        }
    } catch {}
}

ClassMethod SyncAudit() As %Status
{
    write ##class(%ZHCMP.Portal.Sync).Audit(+%request.Get("limit", 200)).%ToJSON()
    quit $$$OK
}

ClassMethod ShardingStatus() As %Status
{
    write ##class(%ZHCMP.Portal.Sharding).Status().%ToJSON()
    quit $$$OK
}

ClassMethod ShardingEnable() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.Sharding).Enable(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod ShardingInitialize() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.Sharding).Initialize(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod ShardingAttach() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.Sharding).Attach(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod ShardingDetach() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.Sharding).Detach(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod ShardingVerify() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.Sharding).Verify(.sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod ShardingRebalance() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.Sharding).Rebalance(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod ShardingSettings() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.Sharding).Settings(.sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod ShardingSetSettings() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.Sharding).SetSettings(..Body(), .sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod ShardingTables() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.Sharding).Tables(.sc), sc, "200 OK")
    quit $$$OK
}

ClassMethod ShardingTableDetails() As %Status
{
    do ..Reply(##class(%ZHCMP.Portal.Sharding).TableDetails(%request.Get("name"), .sc), sc, "200 OK")
    quit $$$OK
}

/// M18 phase 1: Interoperability handlers. Errors containing "not licensed" -> 403, "not found" -> 404, other -> 400.
ClassMethod InteropReply(result, sc As %Status, okStatus As %String = "200 OK") As %Status [ Private ]
{
    if $$$ISERR(sc) {
        set text = $SYSTEM.Status.GetErrorText(sc)
        set %response.Status = $SELECT(text [ "not licensed": "403 Forbidden", text [ "not found": "404 Not Found", 1: "400 Bad Request")
        write {"error": (text)}.%ToJSON()
        quit $$$OK
    }
    set %response.Status = okStatus
    do ..InteropAudit(result)
    write result.%ToJSON()
    quit $$$OK
}

/// M18 phase 4: ONE audit line for every successful Interoperability write (any method but GET), from the request line alone:
/// actor = user, target = namespace, message = "METHOD <path after the namespace>" (+ table for lookup tables, + the compile outcome
/// of the class editors). The request BODY is never logged (credential passwords, message bodies, package XML stay out).
ClassMethod InteropAudit(result) [ Private ]
{
    quit:((%request.Method = "GET") || (%request.URL [ "/schemas/render"))
    set url = $PIECE(%request.URL, "?")
    quit:($PIECE(url, "/interop/", 2, *) = "enable")  // /interop/enable has no namespace segment and writes its own audit line
    set tail = $PIECE(url, "/interop/", 2, *)
    set ns = $PIECE(tail, "/", 1), tail = $PIECE(tail, "/", 2, *)
    set msg = %request.Method _ " " _ tail
    if %request.Get("table") '= "" set msg = msg _ " table=" _ %request.Get("table")
    if $ISOBJECT(result) && (result.%GetTypeOf("saved") '= "unassigned") && 'result.%Get("saved") set msg = msg _ " (NOT saved: " _ $SELECT(result.%Get("compiled"): "", 1: "compile/parse error, class unchanged") _ ")"
    do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "interop", $EXTRACT(msg, 1, 1000), ns)
}

/// The query string as an object (the Interop filters).
ClassMethod Query() As %DynamicObject [ Private ]
{
    set f = {}, k = ""
    for {
        set k = $ORDER(%request.Data(k))
        quit:(k = "")
        do f.%Set(k, $GET(%request.Data(k, 1)))
    }
    quit f
}

ClassMethod InteropNamespaces() As %Status
{
    set result = ##class(%ZHCMP.Portal.Interop.Util).Namespaces(.sc)
    quit ..InteropReply(result, sc)
}

ClassMethod InteropEnableable() As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Util).Enableable(), $$$OK)
}

ClassMethod InteropEnable() As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Util).Enable(..Body().%Get("namespace"), .sc), sc)
}

ClassMethod InteropProductionCreate(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Productions).Create(ns, ..Body(), .sc), sc, "201 Created")
}

ClassMethod InteropProductions(ns As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Interop.Productions).List(ns, .sc)
    quit ..InteropReply(result, sc)
}

ClassMethod InteropProductionItems(ns As %String, name As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Interop.Productions).Items(ns, name, .sc)
    quit ..InteropReply(result, sc)
}

ClassMethod InteropProductionAction(ns As %String, name As %String, action As %String) As %Status
{
    set b = ..Body()
    set result = ##class(%ZHCMP.Portal.Interop.Productions).Action(ns, name, action, b.%Get("timeout", 10), +b.%Get("force"), .sc)
    quit ..InteropReply(result, sc, "202 Accepted")
}

ClassMethod InteropItemEnabled(ns As %String, name As %String) As %Status
{
    set b = ..Body()
    set result = ##class(%ZHCMP.Portal.Interop.Productions).SetItemEnabled(ns, name, b.%Get("item"), +b.%Get("enabled"), .sc)
    quit ..InteropReply(result, sc)
}

ClassMethod InteropMessages(ns As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Interop.Messages).Search(ns, ..Query(), .sc)
    quit ..InteropReply(result, sc)
}

ClassMethod InteropMessage(ns As %String, id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Interop.Messages).Detail(ns, id, .sc)
    quit ..InteropReply(result, sc)
}

ClassMethod InteropResend(ns As %String, id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Interop.Messages).Resend(ns, id, .sc)
    quit ..InteropReply(result, sc)
}

ClassMethod InteropLog(ns As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Interop.Messages).Log(ns, ..Query(), .sc)
    quit ..InteropReply(result, sc)
}

ClassMethod InteropQueues(ns As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Interop.Monitor).Queues(ns, .sc)
    quit ..InteropReply(result, sc)
}

ClassMethod InteropJobs(ns As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Interop.Monitor).Jobs(ns, .sc)
    quit ..InteropReply(result, sc)
}

ClassMethod InteropRules(ns As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Interop.Monitor).Rules(ns, +%request.Get("system"), .sc)
    quit ..InteropReply(result, sc)
}

// ---- M18 phase 2 handlers (%ZHCMP.Portal.Interop.Config / Admin / Ops); the gate is %ZHCMP.REST.Authz

ClassMethod IxClasses(ns As %String, name As %String, type As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Config).Classes(ns, type, 1, .sc), sc)
}

ClassMethod IxProdSettings(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Config).ProductionSettings(ns, name, .sc), sc)
}

ClassMethod IxProdSettingsSave(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Config).UpdateProductionSettings(ns, name, ..Body(), .sc), sc)
}

ClassMethod IxItemAdd(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Config).AddItem(ns, name, ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxItem(ns As %String, name As %String, item As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Config).Item(ns, name, item, .sc), sc)
}

ClassMethod IxItemSave(ns As %String, name As %String, item As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Config).UpdateItem(ns, name, item, ..Body(), .sc), sc)
}

ClassMethod IxItemRemove(ns As %String, name As %String, item As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Config).Remove(ns, name, item, .sc), sc)
}

ClassMethod IxItemClone(ns As %String, name As %String, item As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Config).Clone(ns, name, item, ..Body().%Get("name"), .sc), sc, "201 Created")
}

ClassMethod IxCreds(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).Credentials(ns, .sc), sc)
}

ClassMethod IxCredAdd(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).CredentialSave(ns, "", ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxCredSave(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).CredentialSave(ns, id, ..Body(), .sc), sc)
}

ClassMethod IxCredDelete(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).CredentialDelete(ns, id, .sc), sc)
}

ClassMethod IxDefs(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).DefaultSettings(ns, .sc), sc)
}

ClassMethod IxDefAdd(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).DefaultSettingSave(ns, "", ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxDefSave(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).DefaultSettingSave(ns, id, ..Body(), .sc), sc)
}

ClassMethod IxDefDelete(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).DefaultSettingDelete(ns, id, .sc), sc)
}

ClassMethod IxLookups(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).LookupTables(ns, .sc), sc)
}

ClassMethod IxLookupEntries(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).LookupEntries(ns, %request.Get("table"), .sc), sc)
}

ClassMethod IxLookupSet(ns As %String) As %Status
{
    set b = ..Body()
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).LookupSet(ns, b.%Get("table"), b.%Get("key"), b.%Get("value"), .sc), sc)
}

ClassMethod IxLookupDelete(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).LookupDelete(ns, %request.Get("table"), %request.Get("key"), .sc), sc)
}

ClassMethod IxLookupDeleteTable(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).LookupDeleteTable(ns, %request.Get("table"), .sc), sc)
}

ClassMethod IxLookupExport(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).LookupExport(ns, %request.Get("table"), .sc), sc)
}

ClassMethod IxLookupImport(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Admin).LookupImport(ns, ..Body().%Get("xml"), .sc), sc)
}

ClassMethod IxTrace(ns As %String, session As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Ops).Trace(ns, session, .sc), sc)
}

ClassMethod IxSuspended(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Ops).Suspended(ns, ..Query(), .sc), sc)
}

ClassMethod IxSuspendedBody(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Ops).EditBody(ns, id, .sc), sc)
}

ClassMethod IxResubmit(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Ops).Resubmit(ns, id, .sc), sc)
}

/// Edit-and-resubmit changes message content: needs HCMP_Messages (Authz) AND HCMP_Operate (checked here, one resource per rule).
ClassMethod IxEditResubmit(ns As %String, id As %String) As %Status
{
    if '##class(%ZHCMP.REST.Authz).HasResource("HCMP_Operate") {
        set %response.Status = "403 Forbidden"
        write {"error": "Requires HCMP_Operate:USE"}.%ToJSON()
        quit $$$OK
    }
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Ops).EditResubmit(ns, id, ..Body().%Get("text"), .sc), sc)
}

ClassMethod IxDiscard(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Ops).Discard(ns, id, .sc), sc)
}

ClassMethod IxPurge(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Ops).Purge(ns, ..Body(), .sc), sc)
}

ClassMethod IxTestTargets(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Ops).TestTargets(ns, .sc), sc)
}

ClassMethod IxTestClasses(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Ops).RequestClassList(ns, +%request.Get("system"), .sc), sc)
}

ClassMethod IxTestClass(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Ops).RequestClassInfo(ns, %request.Get("name"), .sc), sc)
}

ClassMethod IxTest(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Ops).Test(ns, ..Body(), .sc), sc)
}

// ---- M18 phase 3 handlers (%ZHCMP.Portal.Interop.Rules / Dtl): reads HCMP_View, writes HCMP_Config, tests HCMP_Operate (Authz);
// a test that reads an existing message body also needs HCMP_Messages, checked in TestAllowed.

/// 0 + a 403 answer when the test input is an existing message and the caller lacks HCMP_Messages.
ClassMethod TestAllowed(body As %DynamicObject) As %Boolean [ Private ]
{
    quit:(body.%Get("messageId") = "") 1
    quit:##class(%ZHCMP.REST.Authz).HasResource("HCMP_Messages") 1
    set %response.Status = "403 Forbidden"
    write {"error": "Requires HCMP_Messages:USE (the test reads a message body)"}.%ToJSON()
    quit 0
}

ClassMethod IxRuleGet(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Rules).Get(ns, name, .sc), sc)
}

ClassMethod IxRuleSave(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Rules).Save(ns, name, ..Body(), .sc), sc)
}

ClassMethod IxRuleCreate(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Rules).Create(ns, ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxRuleDelete(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Rules).Delete(ns, name, .sc), sc)
}

ClassMethod IxRuleTest(ns As %String, name As %String) As %Status
{
    set b = ..Body()
    quit:'..TestAllowed(b) $$$OK
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Rules).Test(ns, name, b, .sc), sc)
}

ClassMethod IxDtlGet(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Dtl).Get(ns, name, .sc), sc)
}

ClassMethod IxDtlSave(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Dtl).Save(ns, name, ..Body(), .sc), sc)
}

ClassMethod IxDtlCreate(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Dtl).Create(ns, ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxDtlDelete(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Dtl).Delete(ns, name, .sc), sc)
}

ClassMethod IxDtlTest(ns As %String, name As %String) As %Status
{
    set b = ..Body()
    quit:'..TestAllowed(b) $$$OK
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Dtl).Test(ns, name, b, .sc), sc)
}

/// Property list of a class for the editors' pickers (class metadata only).
ClassMethod IxProps(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Defs).PropsIn(ns, %request.Get("class"), +%request.Get("depth", 3), .sc), sc)
}

// ---- M18 phase 4 handlers (%ZHCMP.Portal.Interop.Bpl / RecMap / Deploy): reads HCMP_View, writes HCMP_Config, record map test HCMP_Operate (Authz)

ClassMethod IxBplList(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Bpl).List(ns, +%request.Get("system"), .sc), sc)
}

ClassMethod IxBplGet(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Bpl).Get(ns, name, .sc), sc)
}

ClassMethod IxBplSave(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Bpl).Save(ns, name, ..Body(), .sc), sc)
}

ClassMethod IxBplCreate(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Bpl).Create(ns, ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxBplDelete(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Bpl).Delete(ns, name, .sc), sc)
}

ClassMethod IxRecList(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.RecMap).List(ns, .sc), sc)
}

ClassMethod IxRecGet(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.RecMap).Get(ns, name, .sc), sc)
}

ClassMethod IxRecSave(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.RecMap).Save(ns, name, ..Body(), .sc), sc)
}

ClassMethod IxRecCreate(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.RecMap).Create(ns, ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxRecDelete(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.RecMap).Delete(ns, name, +%request.Get("target"), .sc), sc)
}

ClassMethod IxRecGenerate(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.RecMap).Generate(ns, name, ..Body(), .sc), sc)
}

ClassMethod IxRecTest(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.RecMap).Test(ns, name, ..Body(), .sc), sc)
}

ClassMethod IxDeployExport(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Deploy).Export(ns, ..Body(), .sc), sc)
}

ClassMethod IxDeployPreview(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Deploy).Preview(ns, ..Body(), .sc), sc)
}

ClassMethod IxDeployApply(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Deploy).Apply(ns, ..Body(), .sc), sc)
}

ClassMethod IxClassSearch(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Defs).Classes(ns, %request.Get("q"), +%request.Get("system"), .sc), sc)
}

ClassMethod InteropDTLs(ns As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Interop.Monitor).DTLs(ns, +%request.Get("system"), .sc)
    quit ..InteropReply(result, sc)
}

// ---- M18 phase 6: Health / FHIR (%ZHCMP.Portal.Health). Errors "not licensed" -> 403, "not found" -> 404, other -> 400.

ClassMethod HealthReply(result, sc As %Status, okStatus As %String = "200 OK") As %Status [ Private ]
{
    if $$$ISERR(sc) {
        set text = ##class(%ZHCMP.Portal.Health).ErrorText(sc)
        set %response.Status = $SELECT(text [ "not licensed": "403 Forbidden", text [ "not found": "404 Not Found", 1: "400 Bad Request")
        write {"error": (text)}.%ToJSON()
        quit $$$OK
    }
    set %response.Status = okStatus
    do ..HealthAudit(result)
    write result.%ToJSON()
    quit $$$OK
}

/// ONE audit line for every successful Health write (any method but GET), from the request line: actor = user, target = namespace, message =
/// "METHOD <path after /fhir/>" (+ the endpoint url / namespace name the handler reports). The request body is never logged.
ClassMethod HealthAudit(result) [ Private ]
{
    quit:(%request.Method = "GET")
    set tail = $PIECE($PIECE(%request.URL, "?"), "/fhir/", 2, *)
    set ns = $PIECE(tail, "/", 1), msg = %request.Method _ " " _ tail
    if ns = "namespaces" set ns = $SELECT($ISOBJECT(result): result.%Get("name"), 1: "")
    if $ISOBJECT(result) && (result.%Get("url") '= "") set msg = msg _ " url=" _ result.%Get("url")
    if $ISOBJECT(result) && (result.%Get("path") '= "") set msg = msg _ " path=" _ result.%Get("path")
    if %request.Get("action") '= "" set msg = msg _ " action=" _ %request.Get("action")
    do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "health", $EXTRACT(msg, 1, 1000), ns)
}

ClassMethod HlInfo() As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Info(), $$$OK)
}

ClassMethod HlNamespaces() As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Namespaces(.sc), sc)
}

ClassMethod HlNamespaceCreate() As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).CreateNamespace(..Body().%Get("name"), .sc), sc, "202 Accepted")
}

ClassMethod HlSetup(ns As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Setup(ns, .sc), sc)
}

ClassMethod HlEndpoints(ns As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Endpoints(ns, .sc), sc)
}

ClassMethod HlEndpointCreate(ns As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).CreateEndpoint(ns, ..Body(), .sc), sc, "202 Accepted")
}

ClassMethod HlEndpoint(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Endpoint(ns, id, .sc), sc)
}

ClassMethod HlEndpointUpdate(ns As %String, id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Health).UpdateEndpoint(ns, id, ..Body(), .sc)
    quit ..HealthReply(result, sc, $SELECT($ISOBJECT(result) && result.%Get("accepted"): "202 Accepted", 1: "200 OK"))
}

ClassMethod HlEndpointDelete(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).DeleteEndpoint(ns, id, $SELECT(%request.Get("action") = "": "delete", 1: %request.Get("action")), .sc), sc, "202 Accepted")
}

ClassMethod HlEndpointPackages(ns As %String, id As %String) As %Status
{
    set result = ##class(%ZHCMP.Portal.Health).AddPackages(ns, id, ..Body().%Get("add"), .sc)
    quit ..HealthReply(result, sc, $SELECT($ISOBJECT(result) && result.%Get("accepted"): "202 Accepted", 1: "200 OK"))
}

ClassMethod HlCounts(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Counts(ns, id, .sc), sc)
}

ClassMethod HlSearch(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Search(ns, id, %request.Get("type"), %request.Get("query"), .sc), sc)
}

ClassMethod HlReindex(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Reindex(ns, id, ..Body().%Get("types"), .sc), sc, "202 Accepted")
}

ClassMethod HlReindexStop(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).StopReindex(ns, id, .sc), sc)
}

ClassMethod HlSearchParams(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).SearchParams(ns, id, %request.Get("type"), .sc), sc)
}

ClassMethod HlSearchParamAdd(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).AddSearchParam(ns, id, ..Body(), .sc), sc, "202 Accepted")
}

ClassMethod HlSearchParamDelete(ns As %String, id As %String, spid As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).RemoveSearchParam(ns, id, spid, .sc), sc, "202 Accepted")
}

ClassMethod HlTransfers(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Transfers(ns, id, .sc), sc)
}

ClassMethod HlTransfer(ns As %String, id As %String, key As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Transfer(ns, id, key, .sc), sc)
}

ClassMethod HlTransferCancel(ns As %String, id As %String, key As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).CancelTransfer(ns, id, key, .sc), sc)
}

ClassMethod HlExport(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).StartExport(ns, id, ..Body(), .sc), sc, "202 Accepted")
}

ClassMethod HlImport(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).StartImport(ns, id, ..Body().%Get("path"), .sc), sc, "202 Accepted")
}

/// Multipart field `file`: one FHIR file (resource, Bundle, .ndjson, .xml); read by the product's DataLoader from a staged copy.
ClassMethod HlImportUpload(ns As %String, id As %String) As %Status
{
    set up = ##class(%ZHCMP.Portal.Certificates).Upload(.sc)
    if $$$ISERR(sc) quit ..HealthReply({}, sc)
    set result = ##class(%ZHCMP.Portal.Health).StartImport(ns, id, up.path, .sc)
    do ##class(%File).Delete(up.path)
    quit ..HealthReply(result, sc, "202 Accepted")
}

ClassMethod HlJobs(ns As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Jobs(ns, .sc), sc)
}

ClassMethod HlJob(ns As %String, key As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Job(ns, key, .sc), sc)
}

ClassMethod HlPackages(ns As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Packages(ns, .sc), sc)
}

ClassMethod HlPackage(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Package(ns, id, .sc), sc)
}

ClassMethod HlPackageImport(ns As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).Import(ns, ..Body().%Get("path"), .sc), sc, "201 Created")
}

/// The .tgz arrives as the same multipart upload as certificates (lands in <mgr>/certs), is imported, then removed again.
ClassMethod HlPackageUpload(ns As %String) As %Status
{
    set up = ##class(%ZHCMP.Portal.Certificates).Upload(.sc)
    if $$$ISERR(sc) quit ..HealthReply({}, sc)
    set result = ##class(%ZHCMP.Portal.Health).Import(ns, up.path, .sc)
    do ##class(%File).Delete(up.path)
    quit ..HealthReply(result, sc, "201 Created")
}

ClassMethod HlPackageDelete(ns As %String, id As %String) As %Status
{
    quit ..HealthReply(##class(%ZHCMP.Portal.Health).DeletePackage(ns, id, .sc), sc)
}

// ---- M18 phase 7: HealthShare registries (%ZHCMP.Portal.HS). Errors "not licensed" -> 403, "not found" -> 404, other -> 400.

ClassMethod HsReply(result, sc As %Status, okStatus As %String = "200 OK") As %Status [ Private ]
{
    if $$$ISERR(sc) {
        set text = ##class(%ZHCMP.Portal.Health).ErrorText(sc)
        set %response.Status = $SELECT(text [ "not licensed": "403 Forbidden", text [ "not found": "404 Not Found", 1: "400 Bad Request")
        write {"error": (text)}.%ToJSON()
        quit $$$OK
    }
    set %response.Status = okStatus
    do ..HsAudit(result)
    write result.%ToJSON()
    quit $$$OK
}

/// ONE audit line for every successful write: actor = user, target = namespace, message = "METHOD <path after /hs/>" (+ the record id).
/// The request body is never logged.
ClassMethod HsAudit(result) [ Private ]
{
    quit:(%request.Method = "GET")
    set tail = $PIECE($PIECE(%request.URL, "?"), "/hs/", 2, *)
    set ns = $PIECE(tail, "/", 1), msg = %request.Method _ " " _ tail
    if ns = "namespaces" set ns = $SELECT($ISOBJECT(result): result.%Get("name"), 1: "")
    if $ISOBJECT(result) && (result.%Get("id") '= "") && ($PIECE(tail, "/", 3) = "") set msg = msg _ " id=" _ result.%Get("id")
    if $ISOBJECT(result) && (result.%Get("path") '= "") set msg = msg _ " path=" _ result.%Get("path")
    do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "healthshare", $EXTRACT(msg, 1, 1000), ns)
}

ClassMethod HsInfo() As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).Info(), $$$OK)
}

ClassMethod HsNamespaces() As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).Namespaces(.sc), sc)
}

ClassMethod HsNamespaceCreate() As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).CreateNamespace(..Body().%Get("name"), .sc), sc, "202 Accepted")
}

ClassMethod HsOptions(ns As %String, what As %String) As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).Options(ns, what, %request.Get("q"), .sc), sc)
}

ClassMethod HsParseUrl(ns As %String) As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).ParseURL(ns, ..Body().%Get("url"), .sc), sc)
}

ClassMethod HsOidExport(ns As %String) As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).ExportOIDs(ns, ..Body(), .sc), sc)
}

ClassMethod HsOidImport(ns As %String) As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).ImportOIDs(ns, ..Body().%Get("path"), .sc), sc, "202 Accepted")
}

ClassMethod HsOidImportState(ns As %String) As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).ImportState(ns, .sc), sc)
}

/// Multipart field `file`: an OID registry export; the upload is imported from its staged copy, which is removed afterwards.
ClassMethod HsOidImportUpload(ns As %String) As %Status
{
    set up = ##class(%ZHCMP.Portal.Certificates).Upload(.sc)
    if $$$ISERR(sc) quit ..HsReply({}, sc)
    set result = ##class(%ZHCMP.Portal.HS).ImportOIDs(ns, up.path, .sc, 1)
    do:$$$ISERR(sc) ##class(%File).Delete(up.path)
    quit ..HsReply(result, sc, "202 Accepted")
}

ClassMethod HsList(ns As %String, kind As %String) As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).List(ns, kind, %request.Get("q"), %request.Get("type"), .sc), sc)
}

ClassMethod HsCreate(ns As %String, kind As %String) As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).Save(ns, kind, "", ..Body(), .sc), sc, "201 Created")
}

ClassMethod HsGet(ns As %String, kind As %String, id As %String) As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).Get(ns, kind, id, .sc), sc)
}

ClassMethod HsUpdate(ns As %String, kind As %String, id As %String) As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).Save(ns, kind, id, ..Body(), .sc), sc)
}

ClassMethod HsDelete(ns As %String, kind As %String, id As %String) As %Status
{
    quit ..HsReply(##class(%ZHCMP.Portal.HS).Delete(ns, kind, id, .sc), sc)
}

ClassMethod Body() As %DynamicObject [ Private ]
{
    quit:'$isobject(%request.Content) {}
    quit:'%request.Content.Size {}
    quit {}.%FromJSON(%request.Content)
}

/// Maps a %Status to an HTTP status line: okStatus if sc succeeded, errStatus (default
/// "400 Bad Request") otherwise.
/// Writes the JSON result; on error adds the status text as "error" so the UI can show why it failed.
ClassMethod Reply(result, sc As %Status, okStatus As %String) [ Private ]
{
    set %response.Status = ..StatusCode(sc, okStatus)
    set:'$ISOBJECT(result) result = {}
    set:$$$ISERR(sc) result.error = $SYSTEM.Status.GetErrorText(sc)
    write result.%ToJSON()
}

// ---- M18 phase 5 handlers (%ZHCMP.Portal.Interop.Schemas / Dicom / PubSub / Workflow / Registry); the gate is %ZHCMP.REST.Authz

ClassMethod IxSchemas(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Schemas).Categories(ns, .sc), sc)
}

ClassMethod IxSchemaRender(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Schemas).RenderText(ns, ..Body().%Get("text"), ..Body().%Get("docType"), .sc), sc)
}

ClassMethod IxSchemaImport(ns As %String, std As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Schemas).Import(ns, std, ..Body().%Get("xml"), .sc), sc, "201 Created")
}

ClassMethod IxSchemaCat(ns As %String, std As %String, cat As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Schemas).Category(ns, std, cat, .sc), sc)
}

ClassMethod IxSchemaDelete(ns As %String, std As %String, cat As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Schemas).Delete(ns, std, cat, .sc), sc)
}

ClassMethod IxSchemaStruct(ns As %String, std As %String, cat As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Schemas).Structure(ns, std, cat, name, .sc), sc)
}

ClassMethod IxSchemaSeg(ns As %String, std As %String, cat As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Schemas).Element(ns, std, cat, "segments", name, .sc), sc)
}

ClassMethod IxSchemaDs(ns As %String, std As %String, cat As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Schemas).Element(ns, std, cat, "datastructures", name, .sc), sc)
}

ClassMethod IxDicomList(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Dicom).List(ns, .sc), sc)
}

ClassMethod IxDicomAdd(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Dicom).Save(ns, "", ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxDicomSave(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Dicom).Save(ns, id, ..Body(), .sc), sc)
}

ClassMethod IxDicomDelete(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Dicom).Delete(ns, id, .sc), sc)
}

ClassMethod IxPsDomains(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.PubSub).Domains(ns, .sc), sc)
}

ClassMethod IxPsDomainAdd(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.PubSub).DomainSave(ns, "", ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxPsDomain(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.PubSub).Domain(ns, name, .sc), sc)
}

ClassMethod IxPsDomainSave(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.PubSub).DomainSave(ns, name, ..Body(), .sc), sc)
}

ClassMethod IxPsDomainDelete(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.PubSub).DomainDelete(ns, name, .sc), sc)
}

ClassMethod IxPsSubAdd(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.PubSub).SubscriberSave(ns, name, "", ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxPsSubSave(ns As %String, name As %String, sub As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.PubSub).SubscriberSave(ns, name, sub, ..Body(), .sc), sc)
}

ClassMethod IxPsSubDelete(ns As %String, name As %String, sub As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.PubSub).SubscriberDelete(ns, name, sub, .sc), sc)
}

ClassMethod IxPsSubscrAdd(ns As %String, name As %String, sub As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.PubSub).SubscriptionAdd(ns, name, sub, ..Body().%Get("topic"), .sc), sc, "201 Created")
}

ClassMethod IxPsSubscrDelete(ns As %String, name As %String, sub As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.PubSub).SubscriptionDelete(ns, name, sub, %request.Get("topic"), .sc), sc)
}

ClassMethod IxWfRoles(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).Roles(ns, .sc), sc)
}

ClassMethod IxWfRoleAdd(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).RoleSave(ns, "", ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxWfRoleSave(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).RoleSave(ns, name, ..Body(), .sc), sc)
}

ClassMethod IxWfRoleDelete(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).RoleDelete(ns, name, .sc), sc)
}

ClassMethod IxWfMemberAdd(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).MemberAdd(ns, name, ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxWfMemberDelete(ns As %String, name As %String, user As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).MemberRemove(ns, name, user, .sc), sc)
}

ClassMethod IxWfUsers(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).Users(ns, .sc), sc)
}

ClassMethod IxWfUserAdd(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).UserSave(ns, "", ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxWfUserSave(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).UserSave(ns, name, ..Body(), .sc), sc)
}

ClassMethod IxWfUserDelete(ns As %String, name As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).UserDelete(ns, name, .sc), sc)
}

ClassMethod IxWfTasks(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).Tasks(ns, ..Query(), .sc), sc)
}

ClassMethod IxWfTaskAdd(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).TaskCreate(ns, ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxWfTaskDelete(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).TaskDelete(ns, id, .sc), sc)
}

ClassMethod IxWfWorklist(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).Worklist(ns, $SELECT(%request.Get("user") = "": $USERNAME, 1: %request.Get("user")), .sc), sc)
}

ClassMethod IxWfAct(ns As %String, id As %String, op As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Workflow).Act(ns, id, op, ..Body().%Get("user"), ..Body().%Get("action"), .sc), sc)
}

ClassMethod IxRegList(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Registry).List(ns, .sc), sc)
}

ClassMethod IxRegAdd(ns As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Registry).Save(ns, "", ..Body(), .sc), sc, "201 Created")
}

ClassMethod IxRegGet(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Registry).Get(ns, id, .sc), sc)
}

ClassMethod IxRegSave(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Registry).Save(ns, id, ..Body(), .sc), sc)
}

ClassMethod IxRegDelete(ns As %String, id As %String) As %Status
{
    quit ..InteropReply(##class(%ZHCMP.Portal.Interop.Registry).Delete(ns, id, .sc), sc)
}

/// HCMP audit log (HCMP_Security): filterable, paged list of %ZHCMP.Data.AuditLog.
ClassMethod HcmpAuditLog() As %Status
{
    write ##class(%ZHCMP.Portal.AuditView).Search(..Query()).%ToJSON()
    quit $$$OK
}

ClassMethod StatusCode(sc As %Status, okStatus As %String, errStatus As %String = "400 Bad Request") As %String
{
    quit $S($$$ISOK(sc):okStatus, 1:errStatus)
}

}
