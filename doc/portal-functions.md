# InterSystems IRIS Management Portal — Full Functional Inventory

Ground truth for this document: **live introspection of the compiled Management Portal classes** on the discovery instance (IRIS Community Edition 2026.1.0.234.1), not documentation prose or memory. `%ZHCMP.Tools.PortalScan` (throwaway, run once, not part of the HCMP codebase) walked every `%CSP.UI.Portal.*` class (308 total), read each one's compiled XData page-layout block(s), and regex-extracted: every input field's tag+id, every `tablePane`'s backing `queryClass`/`queryName`/`OnExecuteResultSet`, every literal `sql=` attribute, and every button/link caption. This supersedes `doc/portal-inventory.md` (Phase 0), which only listed class names — this version says what's actually *on* each page.

**How to regenerate**: the scanning class and its raw/parsed output aren't checked in (scratch artifacts of a single investigation session) — re-run the same approach (`%Dictionary.XDataDefinition` per class + `%Regex.Matcher` over the XData source) against the actual target IRIS version before finalizing scope for a milestone, since page sets and fields change between releases.

**Totals**: 308 portal page/dialog classes scanned. Status legend: ✅ done · ⚠️ partial · ❌ not started.

---

## System Operations

### ❌ Audit Log Viewer

*IMHC status: Distinct from Auditing *configuration* below.*

- **Audit.CopyLog** (Form)
  - Fields: `Namespace`, `AuditFlag`
- **Audit.Detail** (Other)
  - Actions: Close
- **Audit.ExportLog** (Form)
  - Fields: `FileName`
  - Actions: Browse...
- **Audit.PurgeLog** (Other)
- **Audit.SystemEvents** (List) — backing: `Security.Events:ListByFilter`
  - Actions:  Selective SQL Auditing Wizard 
- **Audit.UserEvent** (Form)
  - Fields: `Source`, `SourceSelect`, `Type`, `TypeSelect`, `Name`, `NameSelect`, `Description`, `Enabled`
- **Audit.UserEvents** (List) — backing: `Security.Events:ListByFilter`
- **Audit.View** (List) — backing: `%SYS.Audit:List; callback:ExecuteRS`
  - Fields: `selNamespace`, `BeginDate`, `EndDate`, `EventSource`, `EventType`, `EventName`, `SQLEventName`, `PID1`, `Users`, `JSONSearch`, `Namespace1`, `SystemID`, `MaxRows`
  - Actions: Reset Values; Search

### ❌ Background Tasks

*IMHC status: DB compact/defragment/truncate maintenance-job wizards.*

- **Background.Dialog.DatabaseCompact** (Dialog)
  - Fields: `txtTarget`
- **Background.Dialog.DatabaseDefragment** (Dialog)
- **Background.Dialog.DatabaseTruncate** (Dialog)
  - Fields: `txtTarget`
- **Background.Dialog.TaskInfo** (Dialog)
  - Actions: Cancel Task; Pause; Resume; Close
- **Background.TaskInfoOutput** (Other)
- **Background.Utils** (Other)
- **BackgroundTaskList** (List) — backing: `%CSP.UI.System.BackgroundTask:EnumerateTasks`
- **BackgroundTaskListPopup** (Other)
- **BackgroundTasks** (List) — backing: `%CSP.UI.System.BackgroundTask:EnumerateTasks`

### ❌ Background Tasks - Error Log

- **BackgroundTaskError** (List) — backing: `%CSP.UI.System.BackgroundTask:ErrorLog`
- **BackgroundTaskErrorPopup** (Other)

### ❌ CSP Sessions

- **CSPSessions** (List) — backing: `%CSP.Session:SessionInfo`

### ❌ Dialogs

*IMHC status: Broadcast message, escalate login, process terminate, license activate, etc.*

- **Dialog.Broadcast** (List) — backing: `SYS.Process:CONTROLPANEL`
  - Fields: `txtMsg`
  - Actions: Broadcast; Cancel
- **Dialog.DBActions** (Dialog)
  - Fields: `chkClustered`, `chkReadOnly`, `chkCatchup`
- **Dialog.DatabaseDelete** (Dialog)
  - Fields: `DeleteDatFile`
  - Actions: Cancel; Finish
- **Dialog.EscalateLogin** (Dialog)
  - Fields: `selRole`, `txtPassword`
- **Dialog.ExpandVolume** (Dialog)
  - Fields: `VolSize`, `idVolSizeUnit`
- **Dialog.Integ** (Dialog)
  - Fields: `chkStopAfterError`
  - Actions: Back; Next; Run; Cancel
- **Dialog.IntegLog** (Dialog)
  - Actions: Close
- **Dialog.IntegLogContent** (Dialog)
- **Dialog.IntegOutput** (Dialog)
- **Dialog.ProcessTerminate** (Dialog)
  - Fields: `chkResjob`
  - Actions: Cancel; Terminate

### ❌ Interoperability Usage

*IMHC status: Only relevant if Interoperability/Ensemble is enabled.*

- **InteroperabilityUsage** (List) — backing: `SYS.Monitor.Interop.Interface.Utils/%SYS.Monitor.Interop.Messages.Utils/%SYS.Monitor.Interop.DatabaseImpact.Utils:InteropInterfaces/MetricsPerType/MetricsPerNamespace/Impact/ImpactPerNamespace`
  - Fields: `startDate`, `endDate`

### ✅ Licensing

*IMHC status: Key details, connections/servers, and key upload+activation (M15).*


- **Dialog.LicenseActivate** (Dialog)
  - Fields: `txtLicenseFile`
  - Actions: Print; Cancel; Activate; Browse...
- **License.Print** (Other)
  - Actions: Print; Close
- **License.Utils** (Other)
- **LicenseUsage** (List) — backing: `%SYSTEM.License:Summary/ProcessList/UserList/ConnectionList; callback:ExecuteRS2,ExecuteRS3`

### ❌ Local Databases

*M15: delete now optionally deletes the database file.*

- **DatabaseDetails** (List) — backing: `SYS.Database:VolumeFiles`
  - Fields: `tableviewSwitch`
- **OpDatabases** (List) — backing: `Config.Databases/SYS.Database:LocalDatabaseList/FreeSpace`
  - Fields: `freespaceSwitch`

### ⚠️ Local Databases (operational)

*IMHC status: Covered by the same Databases CRUD page as the config-time view; no separate mount/dismount/compact operational actions.*

- **DatabaseTruncate** (Form)
  - Fields: `txtTarget`
  - Actions:  OK ; Cancel; Done
- **DatabaseVolumes** (List) — backing: `SYS.Database:VolumeDirectories/VolumeFiles`
  - Fields: `VolThreshold`, `idThresholdUnit`, `currentVolDir`, `tableviewSwitch`
  - Actions: Browse...

### ✅ Locks

*IMHC status: Read-only list (Portal/Locks.cls) — matches the read-only nature of this data; real portal has no create/edit here either, only release/refresh.*

- **Locks** (Other)
- **LocksView** (List) — backing: `%SYS.Namespace/%SYS.LockQuery:List/WebListFilter`
  - Fields: `namespaceFilter`

### ❌ Mirror

- **Mirror.Monitor** (List) — backing: `SYS.Mirror/%CSP.UI.System.Mirror:MissingMirroredDatabases/MirroredDatabaseList`
  - Fields: `action`
  - Actions: Go

### ⚠️ Processes

*IMHC status: Read-only list (Portal/Processes.cls, ListPage) — missing process detail drill-down and Terminate action.*

- **ProcessDetails** (List) — backing: `SYS.Process:VariableByPid`
- **Processes** (List) — backing: `SYS.Process:CONTROLPANEL; callback:ExecuteRS`

### ❌ Shadowing (legacy)

*IMHC status: Deprecated feature — confirm still worth building for the target IRIS version.*

- **Shadow** (List) — backing: `Security.SSLConfigs/Config.MapShadows:ListNames/List`
  - Fields: `Name`, `Address`, `Port`, `JournalDirectory`, `SSLConfig`, `FilterRoutine`, `DaysBeforePurge`, `MaxErrors`, `DisableJournalUpdates`
  - Actions: Show Advanced Settings; Browse...; Add Database Mapping
- **Shadows** (List) — backing: `SYS.Shadowing.Shadow:List`

### ❌ System Logs

*IMHC status: Console log (messages.log) viewer.*

- **ViewLog** (Form)
  - Fields: `searchText`
  - Actions: Search; Clear Highlight

### ❌ System Monitor Dashboard

- **Monitoring** (Form)
  - Fields: `SNMPEnabled`, `OTELMetrics`, `OTELLogs`, `OTELInterval`, `OTELLogLevel`, `ExcludedMetrics`

### ✅ Task Manager

*IMHC status: Full CRUD with a per-task-type dynamic form (Portal/Tasks.cls, pages/Tasks.tsx) — genuinely ahead of a first-pass port here; still missing On-Demand "Run Now" trigger, and the RunAfter/MonthlySpecial scheduling modes are explicitly out of scope.*

- **TaskHistory** (List) — backing: `%SYS.Task.History:DescendingTaskHistoryFilter`
  - Fields: `chkUserOnly`
- **TaskHistoryId** (List) — backing: `%SYS.Task.History:DescendingTaskHistoryForTask`
- **TaskInfo** (Other)
- **TaskSchedule** (List) — backing: `%SYS.Task:TaskListFilter`
  - Actions: Suspend
- **TasksOnDemand** (List) — backing: `%SYS.Task:OnDemandTasksFilter`
- **TasksUpcoming** (List) — backing: `%SYS.Task:UpcomingTasksFilter`
  - Fields: `radSelection`, `txtDate`, `maxRows`

### ❌ Transactions

*IMHC status: In-doubt / two-phase-commit transaction viewer.*

- **Transactions** (Other)

### ✅ xDBC Error Log

*IMHC status: done in M15 (doc/plan.md §15.3a).*

- **xDBCErrorNamespaces** (List) — backing: `%SQL.Manager.Catalog:NamespacesWithXdbcErrors`
- **xDBCErrors** (List) — backing: `%SQL.Manager.Catalog:XdbcErrors`
  - Fields: `chkAllowSelectRow`

---

## System Explorer

### ❌ Classes

- **ClassList** (List) — backing: `%RoutineMgr:StudioOpenDialog; callback:ExecuteRS`
  - Fields: `chkAlwaysFullView`, `chkAllowSelectRow`, `selType`, `selNamespace`, `chkShowSys`, `chkShowGen`, `chkShowMap`, `chkShowSql`, `beginDate`, `endDate`, `txtSpec`, `maxRows`
  - Actions: full_view; Search
- **ClassList.SQLDetails** (List) — backing: `%SQL.Manager.Catalog:Indices`

### ❌ Globals

- **GlobalList** (List) — backing: `%SYS.GlobalQuery:NameSpaceList; callback:ExecuteRS`
  - Fields: `selType`, `selNamespace`, `chkShowSys`, `chkShowSql`, `beginDate`, `endDate`, `txtSpec`, `maxRows`
  - Actions: Search

### ❌ Interoperability Monitor

*IMHC status: Only relevant if Interoperability/Ensemble is enabled.*

- **EnsembleMonitor** (Other)

### ❌ Routines

- **RoutineCompare** (Form)
  - Fields: `Namespace1`, `Namespace2`, `txtRoutine1`, `txtRoutine2`, `browseselect`
  - Actions: Compare; Browse...
- **RoutineList** (List) — backing: `%RoutineMgr:StudioOpenDialog; callback:ExecuteRS`
  - Fields: `chkAlwaysFullView`, `chkAllowSelectRow`, `selType`, `selNamespace`, `chkShowSys`, `chkShowGen`, `chkShowMap`, `beginDate`, `endDate`, `txtSpec`, `maxRows`
  - Actions: full_view; *.mac; *.int; *.inc; *.bas; *.mvb

### ✅ SQL

*IMHC status: Arbitrary query runner + Show Plan (Portal/SQL.cls, pages/Sql.tsx) — missing: current running statements, SQL statement log/index (cached-query history), saved queries, runtime stats.*

- **SQL.Configure.ISQL** (Form)
  - Fields: `DELIMIDENT`, `TRACE`, `FUNCTIONRETURNSSET`, `RESERVEDWORDPREFIX`
- **SQL.Configure.SQL** (Form)
  - Fields: `Comment`, `SaveMAC`, `TimePrecision`, `LockThreshold`, `TODATEDefaultFormat`, `AutoStatsForFixedStatsTable`, `AutoStatsForRemoteGlobalTable`, `AutoStatsForEfficientSamplingTableOnly`, `ODBCVarcharMaxlen`, `DefaultSchema`, `AutoParallel`, `IdKey`, `IgnoreRedundant`, `FastDistinct`, `AdaptiveMode`, `ParameterSampling`, `DisableNLSCollationMismatchLogging`, `LockTimeout`, `TCPKeepAlive`, `ClientMaxIdleTime`, `SelectMode`, `Dialect`, `Path`, `ColAlign`, `CommandPrefix`, `DisplayMode`, `DisplayFile`, `DisplayPath`, `DisplayTranslateTable`, `ExecuteMode`, `EchoMode`, `MessagesMode`, `EscapeCondition`
  - Actions: Schedule; Run Task Now
- **SQL.Configure.TSQL** (Form)
  - Fields: `DIALECT`, `ANSI_NULLS`, `CASEINSCOMPARE`, `QUOTED_IDENTIFIER`
- **SQL.CurrentStatements** (List) — backing: `callback:ExecuteRS`
- **SQL.ExportOutput** (Other)
- **SQL.ExportStatement** (Form)
  - Fields: `ExportTo`, `FileName`, `DocName`, `chkBackground`
  - Actions: Cancel; Export; Browse...
- **SQL.Home** (List) — backing: `%SQL.Manager.Catalog:Fields/Indices/Triggers/Constraints/CachedQueryTable/StatementIndex/Partitions/PartitionMappings/CachedQueryColumnMetadata/CachedQueryColumnMetadataBasic/CachedQueryParameterMetadata/QueryHistory/Schemas/TablesOnly/ViewsOnly/Procedures/CachedQueryInfo/StatementIndexAll; callback:ListSchemas`
  - Fields: `radCatalog`, `radCatalogView`, `radCatalogProc`, `radCatalogCQ`, `txtOpenTableMaxRows`, `selRuntimeMode`, `txtMaxRows`, `selDialect`, `chkShowRowNum`, `selPlanFormat`, `chkForeground`, `QueryText`, `txtFilter`, `selFilter`, `cmbProcOption`, `chkSystem`, `chkDeprecated`, `cmbSchema`
  - Actions: Execute; Cancel; Export; Show Plan; Show History; Query Builder
- **SQL.ImportOutput** (Other)
- **SQL.ImportStatement** (Form)
  - Fields: `InputType`, `FileName`, `chkBackground`
  - Actions: Cancel; Import; Browse...
- **SQL.Logs** (List) — backing: `callback:ExecuteRS`
  - Fields: `txtFilter`
- **SQL.PrintQuery** (Form)
  - Fields: `radExport`, `selDisplayMode`, `txtFileName`
  - Actions: Browse...; Click here to view the background tasks page.; Query; Close; Cancel; Print
- **SQL.PrintTable** (List) — backing: `%SQL.Manager.Catalog:Fields/Indices/Triggers/Constraints`
  - Actions: Print; Close; Indices; Triggers; Constraints
- **SQL.QButtons.IndexAnalyzer** (List) — backing: `%SQL.Manager.Catalog/%SYS.PTools.UtilSQLAnalysis:Schemas/indexUsage; callback:ListSchemas,ExecuteRS`
  - Fields: `schemaSelection`, `selPlanFormat`, `chkSkipSys`, `chkSkipInsStmts`, `chkSkipIDKeys`
  - Actions: Reset; Queries with Table Scans; Queries with Temp Indices; Index Usage; Queries with Missing JOIN Indices; Queries with Outlier Indices
- **SQL.QButtons.OpenDetails** (Other)
- **SQL.QButtons.ReportLoaderOutput** (Other)
- **SQL.QButtons.RuntimeStats** (List) — backing: `%SQL.Manager.Catalog/%SYS.PTools.StatsSQL:QueryHistory/ViewStatsSQL/ViewStatsSQLDetails`
  - Fields: `selPlanFormat`, `chkBackground`, `QueryText`
  - Actions: Change Settings; Show Plan with SQL Stats; Show History; View Process; Copy; Refresh Table
- **SQL.QButtons.RuntimeStatsDetails** (List) — backing: `%SYS.PTools.StatsSQL:ViewStatsSQLDetails`
- **SQL.QButtons.RuntimeStatsSettings** (Form)
  - Fields: `radTurnOnStats_0`, `radTurnOnStats_1`, `radTurnOnStats_2`, `radTurnOnStats_3`, `timeoutOption`, `txtHours`, `txtMinutes`, `ExpirationDate`, `txtExpHour`, `txtExpMinute`, `resetOption`
  - Actions: Cancel; Save
- **SQL.QButtons.SaveQueryOutput** (Other)
- **SQL.QButtons.ShowPlanAlt** (List) — backing: `%CSP.UI.Portal.SQL.QButtons.ShowPlanAlt/%SQL.Manager.Catalog/%SYS.PTools.StatsSQL:possiblePlans/QueryHistory/possiblePlansStats; callback:ExecuteRS,ExecuteRSCompare`
  - Fields: `selPlanFormat`, `chkBackground`, `QueryText`
  - Actions: Show Plan Options; Show History; View Process; Compare Show Plans with Stats
- **SQL.QButtons.ShowPlanOutput** (Other)
- **SQL.QButtons.Utils** (Other)
- **SQL.TuneTable** (List)
  - Fields: `txtExtentSize`, `chkKeepClassUpToDate`, `txtItemSelectivity`, `txtItemOutSelectivity`, `txtItemOutValue`, `txtItemAverageFieldSize`, `txtItemSizeMB`
  - Actions: Collect statistics now; Clear fixed statistics; Close; edit; Save
- **SQL.Utils** (Other)

### ❌ SQL dialogs

- **Dialog.ColumnPriv** (Dialog) — backing: `%SQL.Manager.Catalog:TablesOnly`
  - Fields: `cmbSchema`, `cmbTable`, `chkAdd`, `chkPriv`, `chkPriv1`, `chkPriv2`, `chkPriv3`, `chkPriv4`, `chkGrant`, `chkGrant1`, `chkGrant2`, `chkGrant3`, `chkGrant4`
  - Actions: Apply; Cancel
- **Dialog.SQLParametersPrompt** (Dialog)
- **Dialog.SQLReportGenerator** (Dialog)
  - Fields: `FileName`
  - Actions: Browse...; Mail to
- **Dialog.SQLStatementDetails** (List) — backing: `%SQL.Manager.Catalog:StatementLocations/StatementRelations`
  - Fields: `txtSQLStatementID`, `txtHash`, `txtPlanFirst`, `txtPlanState`, `txtPlanCount`, `txtPlanAverageCount`, `txtPlanTotal`, `txtPlanAverage`, `txtPlanStdDev`, `txtPlanFrozenDifferent`, `txtPlanRowCount`, `txtPlanAverageRowCount`, `txtPlanCommands`, `txtPlanAverageCommands`, `txtCompileMode`, `txtUserName`, `txtClientIP`, `txtDefaultSchema`, `txtSchemaPath`, `txtClientName`, `txtPlanVersion`, `txtPlanTS`, `txtClientApp`, `txtCallStack`, `txtPlanError`, `StatementText`
  - Actions: Freeze Plan; Un-Freeze Plan; Clear SQL Statistics; Export; Refresh Page; Close
- **Dialog.SQLTuneTables** (Dialog) — backing: `%SQL.Manager.Catalog:Schemas; callback:ListSchemas`
  - Fields: `cmbSchema`, `chkKeep`, `chkClear`, `chkBackground`, `FileName`, `chkDisplay`
  - Actions: Cancel; Finish; Browse...
- **Dialog.SQLTuneTablesOutput** (Dialog)
- **Dialog.SQLView** (Dialog) — backing: `%SQL.Manager.Catalog:Schemas; callback:ListSchemas`
  - Fields: `radOption`, `cmbSchema`, `txtNewSchema`, `txtViewName`, `selCheckOption`, `chkPublic`, `ViewText`
  - Actions: Cancel; Save; Query Builder
- **Dialog.SchemaPriv** (Dialog)
  - Fields: `cmbSchema`, `chkPriv`, `chkPriv1`, `chkPriv2`, `chkPriv3`, `chkPriv4`, `chkPriv5`, `chkPriv6`, `chkPriv7`, `chkPriv8`, `chkGrant`, `chkGrant1`, `chkGrant2`, `chkGrant3`, `chkGrant4`, `chkGrant5`, `chkGrant6`, `chkGrant7`, `chkGrant8`
  - Actions: Apply; Cancel

### ❌ Troubleshooting Report Generator

- **SQL.QButtons.ReportGenerator** (List) — backing: `%SQL.Manager.QButtons.Base:SavedQueries`
  - Fields: `WRCNum`, `QueryText`, `includeresults`, `selPlanFormat`, `chkBackground`
  - Actions: Clear; View Process

### ❌ Troubleshooting Report Loader

- **SQL.QButtons.ReportLoader** (Form)
  - Fields: `FileName`
  - Actions: Create New Namespace; Browse...

---

## Security Management

### ⚠️ Applications

*IMHC status: See Configuration/Web Applications above — same underlying gap.*

- **Applications.DocDB** (Form)
  - Fields: `Name`, `Namespace`, `Description`, `Enabled`, `Resource`
- **Applications.Utils** (Other)

### ❌ Auditing (configuration)

*IMHC status: Which events get audited — distinct from the log viewer.*

- **Audit.ActionTemplate** (Form)
  - Fields: `DaysOption`, `ActionDays`
  - Actions:  OK ; Cancel
- **Audit.EventsTemplate** (Other)
- **Audit.SelectiveWizard** (Form)
  - Fields: `All`, `Query`, `DDL`, `DML`, `Utility`, `Dynamic`, `DynamicStatementQuery`, `DynamicStatementDDL`, `DynamicStatementDML`, `DynamicStatementUtility`, `Embedded`, `EmbeddedStatementQuery`, `EmbeddedStatementDDL`, `EmbeddedStatementDML`, `EmbeddedStatementUtility`, `XDBC`, `XDBCStatementQuery`, `XDBCStatementDDL`, `XDBCStatementDML`, `XDBCStatementUtility`
  - Actions: On; Off

### ❌ Client Applications

- **Applications.Client** (Form)
  - Fields: `Name`, `Description`, `Enabled`, `Resource`
  - Actions: Click here to create a new client application.; Browse...
- **Applications.ClientList** (List) — backing: `Security.Applications:List; callback:ExecuteApplicationList`

### ❌ Dialogs

- **Dialog.ChangePassword** (Dialog)
  - Fields: `txtExistingPassword`, `txtNewPassword`, `txtNewPassword1`
- **Dialog.EncAddAdmin** (Dialog)
  - Fields: `txtExistingName`, `txtExistingPassword`, `txtNewName`, `txtNewPassword`, `txtNewPassword1`, `selCipher`, `txtDescription`
- **Dialog.ExportResource** (Dialog)
  - Fields: `FileName`
  - Actions: Cancel; Export; Done; Browse...
- **Dialog.GenerateQRCode** (Dialog)
- **Dialog.Resource** (Dialog)
  - Fields: `Name`, `Description`, `PublicPermissionRead`, `PublicPermissionWrite`, `PublicPermissionUse`
  - Actions: Cancel; Save
- **Dialog.RoleResourceEdit** (Dialog)
  - Actions: Apply; Cancel;  OK 
- **Dialog.RoleResourceNew** (Dialog)
- **Dialog.Service** (Dialog)
  - Fields: `Description`, `Enabled`, `HttpOnlyCookies`, `AutheUnauthenticated`, `AutheOS`, `AutheOSLDAP`, `AutheCache`, `AutheKB`, `AutheK5API`, `AutheK5Prompt`, `AutheK5CCache`, `AutheKBIntegrity`, `AutheKBEncryption`, `AutheK5KeyTab`, `AutheDelegated`, `AutheLDAP`, `AutheTwoFactorPW`, `AutheTwoFactorSMS`, `AutheMutualTLS`, `AutheOAuth2`, `AutheOSDelegated`
  - Actions: Cancel; Save; Configure ECP Settings; Configure Monitor Settings; Configure Shadow Server Settings; Configure System-Wide Authentication Settings
- **Dialog.WebAppPctAccess** (Dialog)
  - Fields: `Name`, `AllowType`, `Class`, `Package`, `AllowAccess`, `AllApplications`

### ❌ DocDB Applications

- **Applications.DocDBList** (List) — backing: `Security.DocDBs:List`

### ✅ Encryption

*IMHC status: done in M15 (doc/plan.md §15.3a).*

*IMHC status: Key management — doc/plan.md §6 flags as node-specific, never sync it.*

- **EncryptionCreate** (Form)
  - Fields: `txtKeyFile`, `txtAdmName`, `Password1`, `Password2`, `selCipher`, `txtDescription`
  - Actions: Browse...
- **EncryptionDatabase** (Form)
  - Fields: `txtKeyFile`, `txtAdmName`, `Password1`, `selStartup`, `selKMIP`, `txtKeyFile2`, `txtAdmName2`, `Password2`, `selIRISSecurity`, `selIRISTemp`, `selJournalFile`, `selAuditEncrypt`
  - Actions: Browse...; Activate; Cancel; Save
- **EncryptionManage** (Form)
  - Fields: `txtKeyFile`
  - Actions: Browse...; OK
- **EncryptionManaged** (Form)
  - Fields: `txtKeyFile`, `txtAdmName`, `Password1`
  - Actions: Browse...; Activate; Cancel

### ❌ LDAP

- **LDAP** (Form)
  - Fields: `Name`, `Description`, `KerberosConnection`, `LDAPConnection`, `CopyLDAPConfig`, `LDAPEnabled`, `LDAPActiveDirectory`, `LDAPDomainName`, `LDAPHostNames`, `LDAPSearchUsername`, `PWOptions`, `LDAPSearchPassword`, `LDAPSearchPasswordVer`, `LDAPBaseDN`, `LDAPBaseDNForGroups`, `LDAPUniqueDNIdentifier`, `LDAPServerTimeout`, `LDAPClientTimeout`, `LDAPTLSConnection`, `LDAPCACertFile`, `LDAPAllowISCLDAPCONFIGURATION`, `LDAPUseGroups`, `LDAPUseNestedGroups`, `OrganizationId`, `GroupId`, `InstanceId`, `RoleId`, `EscalationRoleId`, `NamespaceId`, `RoutineId`, `DelimiterId`, `LDAPUniversalGroups`, `ExampleResults1`, `LDAPGroupId`, `ExampleResults2`, `LDAPInstanceId`, `ExampleResults3`, `LDAPAttributeNameSpace`, `LDAPAttributeRoutine`, `LDAPAttributeRoles`, `LDAPAttributeEscalationRoles`, `LDAPAttributeComment`, `LDAPAttributeFullName`, `LDAPAttributeMail`, `LDAPAttributeMobile`, `LDAPAttributeMobileProvider`, `Attributes`
  - Actions: Browse...; Advanced Settings
- **LDAPRO** (Form)
  - Fields: `Name`, `Description`, `KerberosConnection`, `LDAPConnection`, `LDAPEnabled`, `LDAPActiveDirectory`, `LDAPDomainName`, `LDAPHostNames`, `LDAPSearchUsername`, `LDAPBaseDN`, `LDAPBaseDNForGroups`, `LDAPUniqueDNIdentifier`, `LDAPServerTimeout`, `LDAPClientTimeout`, `LDAPTLSConnection`, `LDAPCACertFile`, `LDAPAllowISCLDAPCONFIGURATION`, `LDAPUseGroups`, `LDAPUseNestedGroups`, `OrganizationId`, `GroupId`, `InstanceId`, `RoleId`, `EscalationRoleId`, `NamespaceId`, `RoutineId`, `DelimiterId`, `LDAPUniversalGroups`, `ExampleResults1`, `LDAPGroupId`, `ExampleResults2`, `LDAPInstanceId`, `ExampleResults3`, `LDAPAttributeNameSpace`, `LDAPAttributeRoutine`, `LDAPAttributeRoles`, `LDAPAttributeComment`, `LDAPAttributeFullName`, `LDAPAttributeMail`, `LDAPAttributeMobile`, `LDAPAttributeMobileProvider`, `Attributes`
  - Actions: Advanced Settings
- **LDAPTest** (Form)
  - Fields: `LDAPTestUsername`, `LDAPTestPassword`, `TestResults`
  - Actions: Test
- **LDAPs** (List) — backing: `Security.LDAPConfigs:List`
- **LDAPsRO** (List) — backing: `%SYS.LDAP:List`

### ❌ OAuth 2.0 / OpenID Connect

- **OAuth2.Administration** (Form)
  - Fields: `Name`
  - Actions: Revoke
- **OAuth2.Client.Configuration** (Form)
  - Fields: `Name`, `ClientName`, `Description`, `Enabled`, `ClientType`, `SSLConfiguration`, `redirectURL`, `UseSSL`, `addr`, `port`, `prefix`, `FrontChannelUri`, `ProvidedFrontChannelUri`, `FrontChannelSessionRequired`, `GrantType1`, `GrantType2`, `GrantType3`, `GrantType4`, `GrantType5`, `AuthenticationType`, `AuthSigning`, `JWTAud`, `LogoUri`, `ClientUri`, `PolicyUri`, `TosUri`, `DefaultScope`, `Contacts`, `DefaultMaxAge`, `chkCreateJWT`, `ClientCredentials`, `ClientPassword`, `TextSigning`, `TextEncryption`, `TextKey`, `IDTokenSigning`, `IDTokenEncryption`, `IDTokenKey`, `UserinfoSigning`, `UserinfoEncryption`, `UserinfoKey`, `AccessTokenSigning`, `AccessTokenEncryption`, `AccessTokenKey`, `RequestSigning`, `RequestEncryption`, `RequestKey`, `ClientId`, `ClientIdIssuedAt`, `ClientSecret`, `ClientSecretExpiresAt`, `RegistrationClientUri`
- **OAuth2.Client.ConfigurationList** (List) — backing: `OAuth2.Client:ListForServer`
- **OAuth2.Client.ServerConfiguration** (List) — backing: `OAuth2.Server.Metadata:ListProperties`
  - Fields: `browseselect`, `IssuerEndpoint`, `SSLConfiguration`, `InitialAccessToken`, `AuthorizationEndpoint`, `TokenEndpoint`, `UserinfoEndpoint`, `IntrospectionEndpoint`, `RevocationEndpoint`, `EndSessionEndpoint`, `selJWTOptions`, `JWTURL`, `JWTFile`, `ServerCredentials`
  - Actions: Authorization Server Documentation; Authorization Server Policy; Authorization Server Terms of Service.; Browse...
- **OAuth2.Client.ServerList** (List) — backing: `OAuth2.ServerDefinition:List`
- **OAuth2.ResourceServer.Configuration** (Form)
  - Fields: `Name`, `Description`, `Enabled`, `ServerDefinition`, `txtAudience`, `ScopeRequiredToConnect`, `AccessTokenIsJWT`, `AlwaysCallIntrospection`, `UseOIDC`, `ClientId`, `ClientSecret`, `IntrospectionAuthMethod`, `authNamespace`, `authImplementation`
  - Actions: View Server Definitions; Add; OK; Remove; Cancel
- **OAuth2.ResourceServer.ConfigurationList** (List) — backing: `OAuth2.ResourceServer/OAuth2.ResourceServer.Mapping:List/ListByService`
  - Fields: `mapService`, `mapKey`, `mapDefault`, `mapRS`
  - Actions: New; Save; Cancel
- **OAuth2.Server.Client** (Form)
  - Fields: `browseselect`, `Name`, `Description`, `ClientType`, `RedirectURL`, `GrantType1`, `GrantType2`, `GrantType3`, `GrantType4`, `GrantType5`, `ResponseType1`, `ResponseType2`, `ResponseType3`, `ResponseType4`, `AuthenticationType`, `AuthSigning`, `ClientId`, `ClientSecret`, `LaunchURL`, `ClientName`, `LogoUri`, `ClientUri`, `PolicyUri`, `TosUri`, `Contacts`, `DefaultMaxAge`, `DefaultScope`, `FrontChannelUri`, `FrontChannelSessionRequired`, `selJWTOptions`, `JWTURL`, `JWTFile`, `ClientCredentials`, `TextSigning`, `TextEncryption`, `TextKey`, `IDTokenSigning`, `IDTokenEncryption`, `IDTokenKey`, `UserinfoSigning`, `UserinfoEncryption`, `UserinfoKey`, `AccessTokenSigning`, `AccessTokenEncryption`, `AccessTokenKey`, `RequestSigning`, `RequestEncryption`, `RequestKey`
  - Actions: Add URL; OK; Remove; Cancel; show; Browse...
- **OAuth2.Server.ClientList** (List) — backing: `OAuth2.Server.Client:List`
- **OAuth2.Server.Configuration** (Form)
  - Fields: `Description`, `redirectURL`, `addr`, `port`, `prefix`, `AudRequired`, `SupportSession`, `AllowPublicClientRefresh`, `ForcePKCEForPublicClients`, `ForcePKCEForConfidentialClients`, `FrontChannelLogoutSupported`, `FrontChannelSessionSupported`, `ReturnRefreshToken`, `GrantType1`, `GrantType2`, `GrantType3`, `GrantType4`, `GrantType5`, `ServiceUri`, `PolicyUri`, `TosUri`, `SSLConfiguration`, `SupportedScope`, `SupportedScopeDesc`, `AllowUnsupportedScope`, `DefaultScope`, `AccessTokenInterval`, `AuthorizationCodeInterval`, `RefreshTokenInterval`, `SessionInterval`, `ClientSecretInterval`, `chkCreateJWT`, `ServerCredentials`, `ServerPassword`, `SigningAlgorithm`, `KeyAlgorithm`, `EncryptionAlgorithm`, `AuthenticateClass`, `ValidateUserClass`, `SessionClass`, `GenerateTokenClass`, `RevokeTokenClass`, `CustomizationNamespace`
  - Actions: Add Supported Scope; OK; Remove; Cancel

### ❌ Privileged Routine Applications

- **Applications.PrivRoutine** (Form)
  - Fields: `Name`, `Description`, `Enabled`, `Resource`, `Location`, `RoutineName`, `isClass`
  - Actions: Click here to create a new client application.; Assign
- **Applications.PrivRoutineList** (List) — backing: `Security.Applications:List; callback:ExecuteApplicationList`

### ✅ Resources

- **Resources** (List) — backing: `Security.Resources:List; callback:ExecuteRS`
  - Fields: `PermissionRead`, `PermissionWrite`, `PermissionUse`, `PermissionNo`, `txtSpec`, `maxRows`
  - Actions: Search

### ✅ Roles

*IMHC status: Name/Description/Resources/GrantedRoles CRUD — matches the real form closely.*

- **Role** (Form)
  - Fields: `Name`, `CopyRole`, `Description`, `EscalationOnly`
  - Actions: Click here to create a new role.
- **Roles** (List) — backing: `%SQL.Manager.CatalogPriv:RolesFilter`

### ⚠️ SSL/TLS Configurations

*IMHC status: Config-record CRUD only (Portal/SSLConfigs.cls) — no cert/key/CA file upload or viewing, which doc/plan.md §8.3 already flags as needed for the eventual mirror-sync cert replication.*

- **SSL** (Form)
  - Fields: `Name`, `Description`, `Enabled`, `Type`, `VerifyPeer`, `VerifyPeer1`, `CAFile`, `CRLFile`, `CertificateFile`, `PrivateKeyFile`, `PrivateKeyType`, `PWOptions`, `PrivateKeyPassword`, `PrivateKeyPassword1`, `TLSMinVersion`, `TLSMaxVersion`, `CipherList`, `Ciphersuites`, `DHBits`, `OCSP`, `IssuerFile`, `RespFile`, `OCSPTimeout`
  - Actions: Browse...
- **SSLList** (List) — backing: `Security.SSLConfigs:List`

### ❌ Services

*IMHC status: %Service_* enable/disable + per-service settings (incl. %Service_Mirror, relevant once mirror work resumes).*

- **Servers** (List) — backing: `Security.Servers:ListFilter`
- **Services** (List) — backing: `Security.Services:Detail`

### ❌ System Security Settings

*IMHC status: Authentication/session options.*

- **Authentication** (Form)
  - Fields: `AutheUnauthenticated`, `AutheOS`, `AutheOSDelegated`, `AutheOSLDAP`, `AutheCache`, `AutheDelegated`, `AutheAlwaysTryDelegated`, `AutheKB`, `AutheLDAP`, `AutheLDAPCache`, `AutheOAuth2`, `AutheLoginToken`, `LoginCookieTimeout`, `AutheTwoFactorPW`, `TwoFactorPWIssuer`, `AutheTwoFactorSMS`, `TwoFactorTimeout`, `SMTPServer`, `TwoFactorFrom`, `SMTPUsername`, `passwordChoice`, `SMTPPassword`, `SMTPPasswordVer`, `JWTIssuer`, `JWTSigAlg`
  - Actions: Reset Key Store

### ❌ Two-Factor Phone Providers

- **Dialog.PhoneProvider** (Dialog)
  - Fields: `Name`, `SMSGateway`
- **PhoneProvider** (Form)
  - Fields: `Name`, `SMSGateway`
- **PhoneProviders** (List) — backing: `%SYS.PhoneProviders:List`

### ⚠️ Users

*IMHC status: Basic CRUD (Portal/Users.cls) — real Edit User has ~20 fields: CopyUser (clone), password-confirm, ChangePassword/PasswordNeverExpires/AccountNeverExpires flags, ExpirationDate, startup NameSpace/Routine, EmailAddress, Phone+Provider, SMS/app-password 2FA toggles, TOTP key generation. Only Name/Password/Roles/FullName/Enabled/Comment implemented.*

- **User** (Form)
  - Fields: `Name`, `CopyUser`, `FullName`, `Comment`, `passwordChoice`, `Password`, `PasswordVer`, `ChangePassword`, `PasswordNeverExpires`, `Enabled`, `AccountNeverExpires`, `ExpirationDate`, `NameSpace`, `Routine`, `EmailAddress`, `PhoneProvider`, `PhoneNumber`, `AutheTwoFactorSMS`, `AutheTwoFactorPW`, `HOTPKeyDisplay`
  - Actions: Click here to create a new user.; Create a new provider; Generate a new Time-based One-time Password Key
- **UserProfile** (Other)
- **Users** (List) — backing: `Security.Users:Detail`

### ❌ Web Applications

- **Applications.EditTemplate** (Other)
- **Applications.Web** (List) — backing: `Security.WebAppPctAccess:List`
  - Fields: `Name`, `CopyApp`, `Description`, `NameSpace`, `IsNameSpaceDefault`, `Enabled`, `RESTEnabled`, `DispatchClass`, `RedirectEmptyPath`, `RESTTraceEnabled`, `JWTAuthEnabled`, `JWTAccessTokenTimeout`, `JWTRefreshTokenTimeout`, `WSGIEnabled`, `WSGIAppName`, `WSGICallable`, `WSGIAppLocation`, `WSGIMode`, `ASGIMode`, `WSGIDebug`, `CSPZENEnabled`, `DeepSeeEnabled`, `InbndWebServicesEnabled`, `CSRFToken`, `CSPTraceEnabled`, `Resource`, `GroupById`, `PermittedClasses`, `Timeout`, `EventClass`, `UseCookies`, `CookiePath`, `SessionScope`, `UserCookieScope`, `ServeFiles`, `ServeFilesTimeout`, `Path`, `Package`, `SuperClass`, `Recurse`, `AutoCompile`, `LockCSPName`, `LoginPage`, `ChangePasswordPage`, `ErrorPage`, `newOriginElement`, `newHeaderElement`, `CorsCredentialsAllowed`
  - Actions: Click here to create a new web application.; Browse...; Add New; Delete All; Create...
- **Applications.WebList** (List) — backing: `Security.Applications:List`

### ❌ X.509 Credentials/Users

*IMHC status: Explicitly scoped out of M2 (doc/plan.md M2 notes) — doesn't follow the uniform Get/CreateOne/Modify/Delete convention the other areas do.*

- **X509Credential** (Form)
  - Fields: `PID`, `browseselect`, `txtAlias`, `txtCertificate`, `txtPrivateKey`, `chkHasPrivateKey`, `radPrivateKeyType`, `PrivateKeyPassword`, `confirmpassword`, `txtCAFile`, `txtOwnerList`, `txtPeerNames`
  - Actions: Browse...
- **X509Credentials** (List) — backing: `%SYS.X509Credentials:ListDetails`

---

## System Administration / Configuration

### ❌ Additional Settings

*IMHC status: Advanced/Compatibility/Cluster/Devices/MagTape/Telnet/LogDaemon/SQLDataTypes — mostly node-specific tuning, low priority per doc/plan.md §6.*

- **Config.Advanced** (Other)
- **Config.AdvancedEdit** (Other)
- **Config.AdvancedList** (Other)
- **Config.AdvancedTable** (Other)
- **Config.Cluster** (Form)
  - Fields: `JoinCluster`, `CommIPAddress`, `pijdir`
  - Actions: Browse...
- **Config.Compatibility** (Other)
- **Config.Device** (Form)
  - Fields: `Name`, `PhysicalDevice`, `Type`, `SubType`, `OpenParameters`, `Description`, `Alias`, `AlternateDevice`, `Prompt`
- **Config.Devices** (List) — backing: `Config.Devices:List`
- **Config.IO** (Form)
  - Fields: `File`, `MagTape`, `Other`, `Terminal`
- **Config.LogDaemon** (Form)
  - Fields: `Enabled`, `ChildProcessLaunchCommand`, `Level`, `Format`, `Interval`, `EventFilter`
- **Config.MagTape** (Form)
  - Fields: `Name`, `SystemDevice`
- **Config.MagTapes** (List) — backing: `Config.MagTapes:List`
- **Config.Memory** (Other)
- **Config.SQLDataType** (Form)
  - Fields: `Name`, `Datatype`
- **Config.SQLDataTypes** (List) — backing: `Config.SqlSysDatatypes:List`
- **Config.Startup** (Other)
- **Config.SubType** (Form)
  - Fields: `Name`, `ScreenLength`, `RightMargin`, `Backspace`, `CursorControl`, `EraseEOF`, `EraseEOL`, `FormFeed`, `ZU22Backspace`, `ZU22FormFeed`
- **Config.SubTypes** (List) — backing: `Config.DeviceSubTypes:List`
- **Config.Telnet** (Form)
  - Fields: `DNSLookup`, `Port`
- **Config.ValueEditor** (Other)
- **ObjectSettings** (Form)
  - Fields: `ThrowSwizzleError`

### ❌ Dialogs

- **Dialog.ArchiveWizard** (Dialog)
  - Fields: `Name`, `Type`, `Location`
- **Dialog.Compile** (Dialog)
  - Fields: `co-1`, `co-2`, `co-3`, `Flags`, `chkBackground`
  - Actions: Cancel; Compile
- **Dialog.CompileOutput** (Dialog)
- **Dialog.DBMirrorAdd** (List) — backing: `Config.Databases:LocalDatabaseCanMirrorList`
  - Fields: `txtDBName`, `chkBackground`
  - Actions: Cancel; Add
- **Dialog.DatabaseWizard** (Dialog)
  - Fields: `DBName`, `Directory`, `Size`, `BlockSize`, `VolThreshold`, `idThresholdUnit`, `GlobalJournalState`, `Encrypted`, `Mirrored`, `MirrorDBName`, `MirrorSetName`, `radR1`, `radR2`, `radR3`, `ResourceName`
  - Actions: Browse...; I understand. Proceed!
- **Dialog.ECPDataServer** (Dialog)
  - Fields: `ServerName`, `HostName`, `IPPort`, `MirrorConnection`, `BatchMode`, `SSLConfig`, `Status`
  - Actions: Cancel; Save
- **Dialog.Export** (Dialog)
  - Fields: `ExportTo`, `FileName`, `DocName`, `Charset`, `OutputFormat`, `RecordFormat`, `chkExportOBJ`, `chkBackground`
  - Actions: Cancel; Export; Browse...
- **Dialog.ExportOutput** (Dialog)
- **Dialog.ExternalLanguageServerStopDialog** (Dialog)
  - Actions: Wait for Soft Shutdown; Shutdown Gateway Now; Cancel
- **Dialog.Import** (Dialog)
  - Fields: `InputType`, `ImportType`, `FileName`, `Charset`, `chkRecurse`, `chkCompile`, `txtCompile`, `chkBackground`
  - Actions: Back; Next; Import; Cancel; Done; Browse...
- **Dialog.ImportOutput** (Dialog)
- **Dialog.MirrorDBActions** (List) — backing: `%CSP.UI.System.Mirror:MirroredDatabaseList`
  - Fields: `chkReadOnly`, `chkCatchup`, `chkBackground`
  - Actions: Cancel; Close; Click here to view the background tasks page.
- **Dialog.MirrorPromote** (Dialog)
  - Fields: `VirtualAddressInterface`
  - Actions: Promote; Cancel; Close
- **Dialog.NamespaceDelete** (List) — backing: `Security.Applications:NamespaceList`
  - Actions: Cancel; Finish
- **Dialog.RemoteDatabase** (Dialog) — backing: `Config.ECPServers/SYS.Database:StatusList/RemoteDatabaseListSMP`
  - Fields: `Server`, `selectList`, `Directory`, `NameRemoteDatabase`, `StreamLocation`
- **Dialog.ReportsExcelServerAction** (Dialog)
  - Fields: `LogFile`
  - Actions: Browse...; Open
- **Dialog.ReportsPrintServerAction** (Dialog)
  - Fields: `LogFile`
  - Actions: Browse...; Open
- **Dialog.ReportsRenderServerAction** (Dialog)
  - Fields: `LogFile`
  - Actions: Browse...; Open
- **Dialog.ShadowDBMapping** (Dialog) — backing: `Config.Shadows/Config.Databases:SourceDatabases/List`
  - Fields: `FromDB`, `ToDB`
  - Actions: Cancel; Save
- **Dialog.WizardTemplate** (Dialog)
  - Actions: Back; Next; Finish; Cancel; Help
- **Dialog.XSLTGatewayTest** (Dialog)
- **Dialog.ZenReportExcelServerAction** (Dialog)
  - Fields: `LogFile`
  - Actions: Browse...; Open
- **Dialog.ZenReportPrintServerAction** (Dialog)
  - Fields: `LogFile`
  - Actions: Browse...; Open
- **Dialog.ZenReportRenderServerAction** (Dialog)
  - Fields: `LogFile`
  - Actions: Browse...; Open

### ❌ ECP

*IMHC status: Topology config — doc/plan.md §6 flags this as generally not mirror-sync-relevant either.*

- **ECP** (Form)
  - Fields: `MaxServers`, `ClientReconnectDuration`, `ClientReconnectInterval`, `MaxServerConn`, `ServerTroubleDuration`, `SSLECP`

### ❌ ECP - Application Servers

- **ECPAppServers** (List) — backing: `SYS.ECP:ClientList/SSLPendingConnections/SSLAuthorizedConnections`

### ❌ ECP - Data Servers

- **ECPDataServers** (List) — backing: `Config.ECPServers:StatusListSMPFilter`

### ❌ External Language Servers

- **ExternalLanguageServer** (Form)
  - Fields: `Name`, `Type`, `Address`, `Port`, `FilePath`, `DotNetVersion`, `ClassPath`, `JVMArgs`, `JavaHome`, `PythonPath`, `PythonOptions`, `Resource`, `LogFile`, `BindToIPAddress`, `UseSharedMemory`, `SSLConfigurationServer`, `SSLConfigurationClient`, `VerifySSLHostName`, `Exec32`, `InitializationTimeout`, `ConnectionTimeout`
  - Actions: Browse...; Show; Hide
- **ExternalLanguageServerActivities** (List) — backing: `%Net.Remote.ActivityLog:ByName`
- **ExternalLanguageServerStart** (Other)
  - Actions: Done
- **ExternalLanguageServerStop** (Other)
  - Actions: Done
- **ExternalLanguageServers** (List) — backing: `Config.Gateways:ListShort`

### ✅ IntegratedML Configurations

*IMHC status: done in M15 (doc/plan.md §15.3a).*

- **Dialog.MLConfigurationPriv** (Dialog)
  - Fields: `chkPriv8`, `chkGrant8`
  - Actions: Apply; Cancel
- **ML.API** (Other)
- **ML.Configuration** (Form)
  - Fields: `Name`, `Type`, `Description`, `Using`, `Owner`, `url`, `dataURL`, `apiToken`, `javaTlsConfigFile`
  - Actions: Browse...
- **ML.Configurations** (List) — backing: `%SQL.Manager.Catalog:MLConfigurations/MLConfigurationsFull`
  - Fields: `defaultConfig`

### ❌ Journal

*IMHC status: Node-specific paths — doc/plan.md §6 flags as generally not sync-relevant.*

- **Journal** (Form) — backing: `Config.Archives:List`
  - Fields: `CurrentDirectory`, `AlternateDirectory`, `FileSizeLimit`, `JournalFilePrefix`, `ArchiveName`, `PurgeArchived`, `DaysBeforePurge`, `BackupsBeforePurge`, `FreezeOnError`, `JournalcspSession`, `CompressFiles`, `wijdir`, `targwijsz`
  - Actions: Browse...; Create New Archive Target...

### ❌ License Key

*IMHC status: Home dashboard shows live license-unit usage (§ System Operations/Licensing) but not the key-management page.*

- **License.Key** (Other)
- **LicenseServers** (List) — backing: `Config.LicenseServers:List`
  - Fields: `txtName`, `txtAddress`, `txtPort`, `txtKeyDirectory`
  - Actions: Browse...; Save; Cancel

### ⚠️ Local Databases

*IMHC status: Full CRUD incl. real directory + .DAT creation (Portal/Databases.cls) — missing: size/expansion, encryption, mirroring, cluster options, resource assignment.*

- **Database** (Form)
  - Fields: `Name`, `txtDirectory`, `Size`, `ExpansionSize`, `MaxSize`, `ResourceName`, `NewGlobalCollation`, `GlobalJournalState`, `NewGlobalIsKeep`, `ReadOnly`, `MountRequired`, `StreamLocation`, `ClusterMountMode`, `MountAtStartup`, `VolThreshold`, `idThresholdUnit`
  - Actions: undo; Create New Resource...; Browse...
- **DatabaseMirror** (Form)
  - Fields: `NameText`, `txtDirectory`, `StreamLocation`, `ResourceName`, `NewGlobalCollation`, `NewGlobalIsKeep`, `ReadOnly`, `MountRequired`, `ClusterMountMode`, `MountAtStartup`, `VolThreshold`, `idThresholdUnit`
  - Actions: undo; Browse...
- **DatabaseTemplate** (Other)
- **Databases** (List) — backing: `Config.Databases:LocalDatabaseListFilter`

### ✅ Managed File Transfer

*IMHC status: done in M15 (doc/plan.md §15.3a).*

- **MFT.Authorize** (Form)
  - Fields: `Name`, `Scope`
  - Actions: Get Access Token; Revoke Access Token
- **MFT.Connection** (Form)
  - Fields: `Name`, `Service`, `SSLConfiguration`, `Username`, `URL`, `ApplicationName`, `ClientId`, `ClientSecret`, `redirectURL`, `UseSSL`, `addr`, `port`, `prefix`
- **MFT.ConnectionList** (List) — backing: `%SYS.MFT.Connection.Base:List`

### ❌ Memory and Startup

- **MemoryStartup** (Form)
  - Fields: `radConfigure`, `globals4kb`, `globals8kb`, `globals16kb`, `globals32kb`, `globals64kb`, `radRoutines`, `routines`, `bbsiz`, `AutoMode`, `DefaultPort`, `SystemMode`

### ⚠️ Mirror

*IMHC status: Read-only detection only (Portal/Mirror.cls) by design — doc/plan.md build-sequencing decision defers mirror *configuration* until a licensed multi-node lab exists.*

- **Mirror.Create** (Form)
  - Fields: `MirrorName`, `UseSSL`, `UseArbiter`, `ArbiterAddress`, `ArbiterPort`, `UseVIP`, `VirtualAddress`, `CIDRMask`, `VirtualAddressInterface`, `FOCmpMode`, `FOCmpType`, `ASYNCmpMode`, `ASYNCmpType`, `MultiDejournal`, `Name`, `ECPAddress`, `AgentPort`, `QOSTimeout`, `MirrorAddress`, `AgentAddress`
  - Actions: Advanced Settings
- **Mirror.Dialog.AsyncEdit** (List) — backing: `Config.MapMirrors:List`
  - Actions: Close
- **Mirror.Dialog.AsyncRemoveConfig** (Dialog)
  - Fields: `DeleteDBs`, `DeleteJrn`, `DeleteSSL`
  - Actions: Cancel; Remove
- **Mirror.Dialog.AsyncStopTracking** (Dialog)
  - Fields: `DeleteDBs`, `DeleteJrn`
  - Actions: Cancel; Remove
- **Mirror.Dialog.DNUpdates** (List) — backing: `SYS.Mirror:PendingDNUpdates`
  - Actions: Authorize; Cancel; Close
- **Mirror.Dialog.EditFilter** (Dialog)
  - Fields: `DejournalFilter`
  - Actions: Cancel; Save
- **Mirror.Dialog.FailoverRemoveConfig** (Dialog)
  - Fields: `DeleteDBs`, `DeleteJrn`
  - Actions: Cancel; Remove
- **Mirror.Dialog.FailoverRemoveOthers** (Dialog)
  - Actions: Cancel; Remove
- **Mirror.Dialog.JoinNewMember** (Dialog)
  - Fields: `testjsonText`, `JoinType`, `radAsyncMemberType_0`, `radAsyncMemberType_1`, `radAsyncMemberType_2`, `EncryptCommunication`, `Ourname`, `MirrorAddress`, `SuperServer`, `AgentAddress`, `VirtualAddressInterface`, `idxnum`
  - Actions: Cancel; Finish; Setup Mirror SSL Configuration Now
- **Mirror.Dialog.NodeAddressEdit** (Dialog)
  - Fields: `AgentAddress`, `AgentPort`, `SSAddress`, `ECPAddress`, `SSPort`
  - Actions: Cancel; Save
- **Mirror.Dialog.RemoveLocalConfig** (Dialog)
  - Fields: `DeleteDBs`, `DeleteJournals`
  - Actions: Cancel; Remove Mirror from Local Config
- **Mirror.Dialog.SSL** (Dialog)
  - Fields: `Enabled`, `CAFile`, `CRLFile`, `CertificateFile`, `PrivateKeyFile`, `PrivateKeyType`, `PWOptions`, `PrivateKeyPassword`, `PrivateKeyPassword1`, `TLSMinVersion`, `TLSMaxVersion`, `CipherList`, `Ciphersuites`, `DHBits`, `OCSP`, `IssuerFile`, `RespFile`, `OCSPTimeout`
  - Actions: Cancel; Save; Browse...
- **Mirror.EditAsync** (List) — backing: `SYS.Mirror/Config.Databases:MirrorTrackedByAsyncMember/MirrorDatabaseList`
  - Fields: `MemberType`, `ClearFailoverDB`, `JournalUseSystemSetting`
  - Actions: Verify SSL
- **Mirror.EditFailover** (List) — backing: `Config.MapMirrors/SYS.Mirror:List/PendingDNUpdates/PendingNewMembers`
  - Fields: `UseSSL`, `UseArbiter`, `ArbiterAddress`, `ArbiterPort`, `UseVIP`, `VirtualAddress`, `CIDRMask`, `VirtualAddressInterface`, `QOSTimeout`, `FOCmpMode`, `FOCmpType`, `ASYNCmpMode`, `ASYNCmpType`, `MultiDejournal`
  - Actions: Verify SSL; Authorize; Reject
- **Mirror.JoinAsync** (Form)
  - Fields: `MirrorName`, `AgentAddress`, `AgentPort`, `InstanceName`, `ShadowName`, `ShadowAddr`, `LocalAgentAddr`, `ShadowType`
- **Mirror.JoinFailover** (Form)
  - Fields: `MirrorName`, `AgentAddress`, `AgentPort`, `InstanceName`
  - Actions: Advanced Settings
- **Mirror.Utils** (Other)

### ✅ Namespace Mappings

*IMHC status: Global/Routine/Package mapping CRUD per namespace (Portal/Mappings.cls, pages/Mappings.tsx).*

- **Mappings** (List)
- **Mappings.Global** (Form) — backing: `Config.Databases:List`
  - Fields: `Database`, `GlobalName`, `Subscript`, `Collation`, `LockDatabase`
  - Actions: Click here to see examples; Advanced Settings
- **Mappings.Package** (Form) — backing: `Config.Databases/Config.MapPackages:List/ListPackages`
  - Fields: `Database`, `selectList`, `PackageName`, `NewPackageName`
- **Mappings.Routine** (Form) — backing: `Config.Databases:List`
  - Fields: `Database`, `RoutineName`
- **Mappings.Template** (Other)

### ⚠️ Namespaces

*IMHC status: Full CRUD (Portal/Namespaces.cls) but only Globals/Routines DB — no Mappings-tab integration on the same page, no Package deletion default handling.*

- **Namespace** (Form) — backing: `Config.Namespaces/Config.Databases:List`
  - Fields: `NamespaceName`, `CopyFrom`, `IsRemote`, `DBName`, `IsRemoteRtns`, `DBNameRtns`, `DefineCSP`, `CopyMapsFrom`, `EnsembleEnable`
  - Actions: Create New Database...
- **NamespaceEdit** (Form) — backing: `Config.Databases:List`
  - Fields: `Name`, `Globals`, `Routines`, `TempGlobals`
- **Namespaces** (List) — backing: `Config.Namespaces:ListFilter`

### ❌ National Language Support

- **NLS** (Form) — backing: `Config.NLS.Locales:List; callback:ExecuteRS`
  - Fields: `CurrentLocale`, `cmbDefault`, `cmbLocale`, `txtCopy`, `txtDescription`, `txtExport`, `txtInstall`, `cmbTable`
  - Actions: Properties; Validate; Copy; Export; Install; Load Table
- **NLSConfigDefs** (Other)
- **NLSEdit** (Form) — backing: `Config.NLS.Tables:List; callback:ExecuteOutputTo,ExecuteInputFrom`
  - Fields: `Description`, `Currency`, `DateFormat`, `DateSeparator`, `TimeFormat`, `TimeSeparator`, `TimePrecision`, `MinusSign`, `PlusSign`, `DecimalSeparator`, `NumericGroupSeparator`, `NumericGroupSize`, `txtIOTable`, `cmbOutputTo`, `cmbInputFrom`, `PatternTable`, `IdentifierTable`, `UpperCaseTable`, `LowerCaseTable`, `TitleCaseTable`, `AccentTable`, `CollationTable`, `XYTable`, `TranZCVT`, `TranProgrammer`, `TranTerminal`, `TranSequential`, `TranMagTape`, `TranTCP`, `TranSystemCall`, `TranPrinter`, `AM`, `PM`, `Noon`, `Midnight`, `WeekdayName1`, `WeekdayName2`, `WeekdayName3`, `WeekdayName4`, `WeekdayName5`, `WeekdayName6`, `WeekdayName7`, `WeekdayAbbr1`, `WeekdayAbbr2`, `WeekdayAbbr3`, `WeekdayAbbr4`, `WeekdayAbbr5`, `WeekdayAbbr6`, `WeekdayAbbr7`, `MonthName1`, `MonthName2`, `MonthName3`, `MonthName4`, `MonthName5`, `MonthName6`, `MonthName7`, `MonthName8`, `MonthName9`, `MonthName10`, `MonthName11`, `MonthName12`, `MonthAbbr1`, `MonthAbbr2`, `MonthAbbr3`, `MonthAbbr4`, `MonthAbbr5`, `MonthAbbr6`, `MonthAbbr7`, `MonthAbbr8`, `MonthAbbr9`, `MonthAbbr10`, `MonthAbbr11`, `MonthAbbr12`
  - Actions: Select a Different Locale; Return; Save; &lt;; &gt;; Add
- **NLSImport** (Form)
  - Fields: `Type`, `FileName`
  - Actions: Browse...; Import

### ❌ Remote Databases

- **RemoteDatabases** (List) — backing: `Config.Databases:ListFilter`

### ❌ Report Servers

- **ReportServer** (Form)
  - Fields: `Name`, `Host`, `Port`, `SSO`
- **ReportServerConfiguration** (List) — backing: `Report.ExternalUser:AllReportRoles`
  - Actions: sign in manually.
- **ReportServers** (List) — backing: `%Report.ServerDefinition:ByName`
- **Reports** (Form)
  - Fields: `transformerpath`, `radUse`, `transformerconfig`, `radIgnore`, `renderserverport`
  - Actions: Browse...; Verify Now
- **ReportsExcelServer** (Form)
  - Fields: `Name`, `Server`, `Port`, `PingPort`, `NumThreads`, `NumPingThreads`, `LogLevel`, `LogFile`, `MaxLogFileSize`, `LogRotationCount`, `InitializationTimeout`, `ConnectionTimeout`, `JavaHome`, `JVMArgs`
  - Actions: Browse...
- **ReportsExcelServers** (List) — backing: `%ZEN.Report.ExcelServer:ByServer`
- **ReportsPrintServer** (Form)
  - Fields: `Name`, `Server`, `Port`, `PingPort`, `NumThreads`, `NumPingThreads`, `PrintEngine`, `Key`, `LogLevel`, `LogFile`, `MaxLogFileSize`, `LogRotationCount`, `InitializationTimeout`, `ConnectionTimeout`, `JavaHome`, `JVMArgs`
  - Actions: Browse...
- **ReportsPrintServers** (List) — backing: `%ZEN.Report.PrintServer:ByServer`
- **ReportsRenderServer** (Form)
  - Fields: `Name`, `Server`, `Port`, `PingPort`, `NumThreads`, `NumPingThreads`, `Renderer`, `RendererFile`, `ConfigFile`, `LogLevel`, `LogFile`, `MaxLogFileSize`, `LogRotationCount`, `InitializationTimeout`, `ConnectionTimeout`, `InitQueueSize`, `MemoryThreshold`, `ThresholdPollingPeriod`, `JavaHome`, `JVMArgs`
  - Actions: Browse...
- **ReportsRenderServers** (List) — backing: `%ZEN.Report.RenderServer:ByServer`

### ✅ Sharding

*IMHC status: node-level sharding built (M17, doc/plan.md §15.13) - `%ZHCMP.Portal.Sharding`, SPA System Administration > Configuration > Sharding, license-gated (`sharding`). Namespace-level wizard (`Configuration`, `Dialog.Assign`), mirrored clusters and compute nodes are not built.*

- **Sharding.Configuration** (List) — backing: `%SQL.Manager.Catalog:ListShards/ShardedTables`
  - Fields: `selNamespace`
- **Sharding.Dialog.Assign** (Dialog)
  - Fields: `MasterNamespace`, `ShardHost`, `ShardPort`, `ShardNamespace`, `Role`, `Mirrored`, `MirrorName`, `MirrorHost`, `MirrorPort`, `MirrorVIP`, `DataShardNumber`
  - Actions: Cancel; Finish
- **Sharding.Dialog.Configure** (Dialog)
  - Fields: `rad1`, `rad2`, `selClusterNamespace`, `selMasterNamespace`, `txtHostName`, `chkMirror`, `txtArbiterIP`, `txtArbiterPort`, `txtClusterURL`, `selRole21`, `txtHostName2`, `chkCheckMirror`, `selRole22`, `txtArbiterIP2`, `txtArbiterPort2`
- **Sharding.Dialog.Enable** (Dialog)
  - Fields: `MaxConn`
- **Sharding.Dialog.Rebalance** (Dialog)
  - Fields: `TimeLimit`
  - Actions: Cancel; Start
- **Sharding.Dialog.RebalanceOutput** (Dialog)
- **Sharding.Dialog.Settings** (Dialog)
  - Fields: `AutoVerify`, `ConnectTimeout`, `MasterIPAddress`, `MirrorConnectAttempts`, `DropIgnoreError`, `MaxConn`
- **Sharding.Dialog.TableDetails** (List) — backing: `%SQL.Manager.Catalog:ShardTableDataDistribution`
- **Sharding.NodelevelConfig** (List) — backing: `%SQL.Manager.Catalog:ListShards/ShardedTables`
- **Sharding.Utils** (Other)

### ❌ Source Control

- **SourceControl** (Form)
  - Fields: `txtSpec`

### ❌ Work Queue Manager

- **WQMCategories** (List) — backing: `Config.WorkQueues:ListFilter`
- **WQMCategory** (Form)
  - Fields: `categoryCtl`, `usercategoryPrefixCtl`, `MaxActiveWorkersCtl`, `DefaultWorkersCtl`, `MaxWorkersCtl`

### ❌ Zen Report Servers

- **ZenReport** (Form)
  - Fields: `transformerpath`, `adobepath`, `radUse`, `transformerconfig`, `radIgnore`, `renderserverport`
  - Actions: Browse...; Verify Now
- **ZenReportExcelServer** (Form)
  - Fields: `Name`, `Server`, `Port`, `PingPort`, `NumThreads`, `NumPingThreads`, `LogLevel`, `LogFile`, `MaxLogFileSize`, `LogRotationCount`, `InitializationTimeout`, `ConnectionTimeout`, `JavaHome`, `JVMArgs`
  - Actions: Browse...
- **ZenReportExcelServers** (List) — backing: `%ZEN.Report.ExcelServer:ByServer`
- **ZenReportPrintServer** (Form)
  - Fields: `Name`, `Server`, `Port`, `PingPort`, `NumThreads`, `NumPingThreads`, `PrintEngine`, `Key`, `LogLevel`, `LogFile`, `MaxLogFileSize`, `LogRotationCount`, `InitializationTimeout`, `ConnectionTimeout`, `JavaHome`, `JVMArgs`
  - Actions: Browse...
- **ZenReportPrintServers** (List) — backing: `%ZEN.Report.PrintServer:ByServer`
- **ZenReportRenderServer** (Form)
  - Fields: `Name`, `Server`, `Port`, `PingPort`, `NumThreads`, `NumPingThreads`, `Renderer`, `RendererFile`, `ConfigFile`, `LogLevel`, `LogFile`, `MaxLogFileSize`, `LogRotationCount`, `InitializationTimeout`, `ConnectionTimeout`, `InitQueueSize`, `MemoryThreshold`, `ThresholdPollingPeriod`, `JavaHome`, `JVMArgs`, `HowOftenToClean`, `NumFilesToClean`, `XEPHOMEValue`
  - Actions: Browse...
- **ZenReportRenderServers** (List) — backing: `%ZEN.Report.RenderServer:ByServer`

---

## Connectivity & Servers

### ❌ Machines

- **Machine** (Form)
  - Fields: `PID`, `browseselect`, `OneOrMany`, `Name`, `Description`, `DNSName`, `Username`, `Password`, `PasswordConfirm`, `KeyFile`, `DNSNameMany`, `StartingDNSNameNumber`, `EndingDNSNameNumber`, `DescriptionMany`, `UsernameMany`, `PasswordMany`, `PasswordConfirmMany`, `KeyFileMany`
  - Actions: Browse...
- **Machines** (List) — backing: `Provider.Machines:List`

### ❌ Remote Servers

- **Server** (Form)
  - Fields: `Description`, `Port`, `BindAddress`, `SystemDefault`, `Enabled`, `EnableClients`, `EnableCSP`, `EnableDataCheck`, `EnableCacheDirect`, `EnableShadows`, `SSLSupportLevel`, `SSLConfig`, `EnableECP`, `EnableMirror`, `EnableSharding`, `EnableSNMP`, `EnableWebLink`, `EnableNodeJS`
  - Actions: Legacy Settings

---

## Deployment / Kits

### ❌ Deployment

*IMHC status: InterSystems-internal deployment/kit tooling — low priority, flagged as such in doc/plan.md §6.*

- **Install** (Form)
  - Fields: `PID`, `browseselect`, `Name`, `Description`, `Kit`, `Manifest`
- **Installs** (List) — backing: `Provider.Installs:List`
- **Instance** (List) — backing: `Provider.Machines:List`
  - Fields: `InstanceName`, `InstallDirectory`, `InstallKit`, `Description`, `ManagerGroup`, `CacheGroup`, `CacheUser`, `CachePassword`, `CachePasswordConfirm`, `Unicode`, `SecurityType`
- **InstanceUpdate** (List) — backing: `Provider.Instances:List`
  - Fields: `InstallKit`
- **Instances** (List) — backing: `Provider.Instances:List`
- **Kit** (Form)
  - Fields: `PID`, `browseselect`, `Name`, `Description`, `TarFile`, `TarFileDefault`
  - Actions: Browse...
- **Kits** (List) — backing: `Provider.Kits:List`
- **Manifest** (Form)
  - Fields: `PID`, `browseselect`, `Name`, `Description`, `TarFile`, `TarFileDefault`, `Product`, `Version`, `BuildNumber`, `Platform`, `Type`
  - Actions: Browse...
- **Manifests** (List) — backing: `Provider.Manifests:List`

---

## Portal Chrome / Infrastructure (not functional parity targets)

### ❌ Chrome

- **API** (Other)
- **About** (Other)
- **Application** (Other)
- **Archive** (Form)
  - Fields: `Name`, `Type`, `Location`
- **Archives** (List) — backing: `Config.Archives:List`
- **Contact** (Form)
  - Fields: `Description`
- **Default** (Form)
  - Fields: `PID`, `browseselect`, `Name`, `InstanceName`, `InstallDirectory`, `KitDirectory`, `ManifestDirectory`, `Username`, `Password`, `PasswordConfirm`, `KeyFile`, `ManagerGroup`, `CacheGroup`, `CacheUser`, `Unicode`, `SecurityType`
- **FileMan** (List) — backing: `%FileMan.File:ListFilesByName`
  - Fields: `txtFileName`
  - Actions: Search; Map All; Select All; Back; Next; Cancel
- **FileManConfigure** (Other)
- **FileManTemplate** (Form)
  - Fields: `owner`, `package`, `superClasses`, `tableNameFormat`, `childTableNameFormat`, `nameLength`, `fieldNameFormat`, `dateType`, `datetimeType`, `strictData`, `expandPointers`, `expandSetOfCodes`, `variablePointerValueField`, `setOfCodesEnum`, `requiredType`, `extendedMapping`, `ienFieldName`, `retainClass`, `recursion`, `wpIsList`, `readonly`, `logFile`, `compile`, `compileQSpec`, `deleteQSpec`, `display`
  - Actions: Save as Default; Next; Cancel; Browse...
- **Parameters** (Form)
  - Fields: `AuditEnabled`, `AuditFlags`, `ConfigurationSecurityEnabled`, `SQLSecurity`, `DefaultSecurityDomain`, `DefaultSecurityDomainPrev`, `InactiveLimit`, `InvalidLoginLimit`, `InvalidLoginAction`, `PasswordExpirationDays`, `PasswordPattern`, `PasswordValidationRoutine`, `RequiredRole`, `PercentGlobalWrite`, `WebAppPctAccess`, `SecurityDomains`, `SecurityDomainsPrev`, `SSLTelnetServer`, `DefaultSignatureHash`, `EscalateLoginTimeout`, `EscalateAuthTimeout`
- **Template** (Other)
- **Utils** (Other)
- **UtilsNav** (Other)

---
