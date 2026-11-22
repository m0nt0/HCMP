# Management Portal Feature Inventory (Phase 0 output)

Source of truth: the actual compiled `%CSP.UI.Portal.*` page classes present in a locally-run
InterSystems IRIS **Community Edition 2026.1.0.234.1** Docker instance (queried directly from
`%Dictionary.ClassDefinition` — 308 portal page/dialog classes), cross-checked against
`docs.intersystems.com` ("Using the Management Portal", System Administration Guide). Ground-truth
class enumeration is more reliable for parity purposes than the docs prose, since it reflects exactly
what ships in the version being targeted — use it as the authoritative checklist; treat the docs as
narrative context for what each page does.

This supersedes the seed table in `doc/plan.md` §6 for the *full* parity matrix; that table remains
accurate for the mirror-relevant subset specifically.

## How to regenerate this list against a different IRIS version

```objectscript
zn "%SYS"
set st = ##class(%SQL.Statement).%New()
do st.%Prepare("SELECT Name FROM %Dictionary.ClassDefinition WHERE Name %STARTSWITH ? ORDER BY Name")
set r = st.%Execute("%CSP.UI.Portal.")
while r.%Next() { write r.%Get("Name"),! }
```

Re-run this against the actual target IRIS version before finalizing scope — page sets change between
releases (this list already reflects 2026.1, newer than what most published docs describe).

## Functional taxonomy

Grouped to match the Portal's real navigation (Home / System Operations / System Explorer / System
Administration), with the backing page classes and, where relevant, the underlying config API used in
`doc/zIA.xml` and confirmed live on the test instance.

### System Operations (live/runtime state — not config, not mirror-replicated)

| Area | Pages | Notes |
|---|---|---|
| Processes | `Processes`, `ProcessDetails`, `Dialog.ProcessTerminate` | |
| Locks | `Locks`, `LocksView` | |
| Background tasks | `BackgroundTasks`, `BackgroundTaskList(Popup)`, `BackgroundTaskError(Popup)`, `Background.*` (compact/defragment/truncate dialogs) | DB maintenance jobs |
| Task Manager | `TasksOnDemand`, `TasksUpcoming`, `TaskHistory`, `TaskHistoryId`, `TaskInfo`, `TaskSchedule` | scheduling UI; underlying data (`%SYS.Task`) *is* mirror-relevant, see plan §6 |
| Databases (operational) | `OpDatabases`, `DatabaseDetails`, `DatabaseTruncate`, `DatabaseVolumes`, `Dialog.ExpandVolume`, `Dialog.DBActions` | mount/dismount/compact/truncate/expand |
| Transactions | `Transactions` | in-doubt / two-phase-commit transactions |
| CSP Sessions | `CSPSessions` | active web session list |
| License usage | `LicenseUsage`, `LicenseServers`, `License.Key`, `License.Print`, `License.Utils` | see Phase 0 finding on Community Edition licensing below |
| xDBC error log | `xDBCErrors`, `xDBCErrorNamespaces` | ODBC/JDBC error log viewer |
| System logs | `ViewLog` (console log), Audit log viewer (`Audit.View`, `Audit.SystemEvents`, `Audit.UserEvents`, `Audit.Detail`) | |
| Shadowing (legacy) | `Shadow`, `Shadows`, `Dialog.ShadowDBMapping` | deprecated feature, confirm still relevant for target version |

### System Explorer

| Area | Pages |
|---|---|
| Classes | `ClassList`, `ClassList.SQLDetails` |
| Routines | `RoutineList`, `RoutineCompare` |
| Globals | `GlobalList` |
| SQL | `SQL.Home`, `SQL.CurrentStatements`, `SQL.Logs`, `SQL.PrintQuery`, `SQL.PrintTable`, `SQL.TuneTable`, `SQL.Export/ImportStatement(+Output)`, `SQL.QButtons.*` (Index Analyzer, Report Generator, Runtime Stats, Show Plan) |
| Interoperability monitor | `EnsembleMonitor`, `InteroperabilityUsage` (only relevant if Interoperability/Ensemble enabled) |

### System Administration → Configuration

| Area | Pages | Mirror-relevant config API |
|---|---|---|
| Memory and Startup | `MemoryStartup`, `Config.Memory`, `Config.Advanced*` | `%SYS` startup section — node-specific, generally **not** replicated (tune per host) |
| Namespaces | `Namespace`, `Namespaces`, `NamespaceEdit`, `Dialog.NamespaceDelete` | `Config.Namespaces` — **Yes** |
| Local Databases | `Database`, `Databases`, `DatabaseTemplate`, `Dialog.DatabaseWizard`, `Dialog.DatabaseDelete` | `Config.Databases` — **Yes** (directories are host-local; see plan §6 caveat) |
| Remote Databases | `RemoteDatabases`, `Dialog.RemoteDatabase` | `Config.RemoteDatabases`-style API — case-by-case |
| Namespace mappings | `Mappings`, `Mappings.Global/Package/Routine`, `Mappings.Template` | `Config.MapGlobals/MapRoutines/MapPackages` — **Yes** |
| Databases: Encryption | `EncryptionCreate`, `EncryptionDatabase`, `EncryptionManage(d)`, `Dialog.EncAddAdmin` | key management — **No**, keys must stay node-specific/HSM-backed, never replicate key material blindly |
| ECP | `ECP`, `ECPAppServers`, `ECPDataServers`, `Dialog.ECPDataServer` | topology config — generally **No** (defines this node's relationship to others) |
| External Language Servers | `ExternalLanguageServer(s)`, `...Start/Stop/Activities` | Python/Java/.NET/R gateway config — **Yes**, candidate |
| Report servers | `ReportServer(s)`, `ReportsPrint/Excel/RenderServer(s)`, `ZenReport*` | **Yes**, candidate |
| MFT | `MFT.Connection(List)`, `MFT.Authorize` | Managed File Transfer connections — **Yes**, candidate (check for embedded secrets) |
| ML Configurations | `ML.Configuration(s)`, `ML.API` | IntegratedML server config — **Yes**, candidate |
| Sharding | `Sharding.Configuration`, `Sharding.Dialog.*`, `Sharding.NodelevelConfig` | topology config — **No**, sharding has its own topology model, don't conflate with mirror sync |
| Mirror | `Mirror.Create`, `Mirror.Join(Failover/Async)`, `Mirror.Edit(Failover/Async)`, `Mirror.Monitor`, `Mirror.Dialog.*` | this **defines** the mirror — explicitly excluded from config-sync (plan §6) |
| Journal | `Journal` | node-specific paths — generally **No** |
| Devices/IO | `Config.Device(s)`, `Config.IO`, `Config.MagTape(s)`, `Config.Telnet`, `Config.LogDaemon` | mostly node/hardware-specific — **No** |
| SQL config | `Config.SQLDataType(s)` | **Yes**, candidate |
| NLS | `NLS`, `NLSConfigDefs`, `NLSEdit`, `NLSImport` | **Yes**, candidate |
| Work Queue Manager | `WQMCategory`, `WQMCategories` | **Yes**, candidate |
| Advanced/Compatibility | `Config.Advanced*`, `Config.Compatibility` | **No** — low-level tuning, node-specific |
| Cluster | `Config.Cluster` | **No** |
| Source Control | `SourceControl` | **Yes**, candidate |

### System Administration → Security

| Area | Pages | Backing API (confirmed) |
|---|---|---|
| Users | `User`, `Users`, `UserProfile` | `Security.Users` — **Yes** |
| Roles | `Role`, `Roles` | `Security.Roles` — **Yes** |
| Resources | `Resources` | `Security.Resources` — **Yes** |
| Services | `Services` | `Security.Services` — **No by default** (includes `%Service_Mirror`, `%Service_ECP` — enabling/disabling services is node-topology-sensitive; treat as opt-in candidate, not default-yes) |
| Web/Client/Privileged-routine/DocDB Applications | `Applications.Web(List)`, `Applications.Client(List)`, `Applications.PrivRoutine(List)`, `Applications.DocDB(List)`, `Applications.EditTemplate` | `Security.Applications` — **Yes** |
| SSL/TLS Configurations | `SSL`, `SSLList` | `Security.SSLConfigs` + cert/key files in `mgr/certs` — **Yes** |
| X.509 Credentials / Users | `X509Credential(s)` | `%SYS.X509Credentials`, `Security.X509Users` — **Yes** |
| OAuth 2.0 / OpenID Connect | `OAuth2.Administration`, `OAuth2.Client.*`, `OAuth2.ResourceServer.*`, `OAuth2.Server.*` | **Yes**, candidate (contains secrets — encrypt/redact) |
| LDAP | `LDAP`, `LDAPs`, `LDAPRO`, `LDAPsRO`, `LDAPTest` | **Yes**, candidate (contains bind credentials) |
| Two-factor phone providers | `PhoneProvider(s)`, `Dialog.PhoneProvider` | **Yes**, candidate |
| Auditing | `Audit.*` (config side: enabling events/categories, not the log viewer) | **Yes** for the *configuration* (which events are audited), **No** for the log contents themselves |
| System Security Settings / Authentication | `Authentication` | **Yes**, candidate — session/auth options |
| Encryption (system-wide) | `EncryptionManage` | **No** — key material, node-specific |

### Servers / Connectivity (top-level "Servers" menu in current versions)

| Area | Pages |
|---|---|
| Remote servers (generic) | `Server`, `Servers` |
| Machines | `Machine`, `Machines` |

### Deployment / Kits (less central, confirm relevance)

`Install`, `Installs`, `Instance`, `Instances`, `InstanceUpdate`, `Kit`, `Kits`, `Manifest`, `Manifests` —
these relate to InterSystems' own deployment/kit-install tooling; likely low priority for parity, confirm
with the user whether IMPHC needs to expose these or whether they're out of scope.

### Portal chrome / infrastructure (not user-facing "features")

`About`, `Contact`, `Default`, `Template`, `UtilsNav`, `Utils`, `Application`, `Parameters`,
`FileMan*`, `Archive(s)` — portal framework plumbing; only relevant to IMPHC insofar as the SPA needs
equivalent chrome (login, about box), not as functional parity targets.

---

## Phase 0 findings (empirically verified against the local instance)

### Finding 1 — Community Edition does **not** support mirroring (blocks plan §14 Q1)

Confirmed by direct test against the running Community Edition 2026.1 container:

```
set props("Enabled")=1
set sc=##class(Security.Services).Modify("%Service_Mirror",.props)
→ ERROR #2099: Mirroring is unavailable for current license
```

License details from the running instance: `KeyLicenseType = Concurrent User`,
`KeyLicenseCapacity = InterSystems IRIS Community license`, `KeyLicenseUnits = 8`. Mirroring is gated
off entirely for this edition — attempting to enable the `%Service_Mirror` service itself fails before
`SYS.Mirror.CreateNewMirrorSet()` can even be attempted (which separately fails with
`ERROR #2066: Mirroring Service is required but not enabled` while the service is off).

**Consequence for the build**: mirror-feature development (§7–§9 of `doc/plan.md`) cannot be developed
or tested against a bare Community Edition instance. Options, in order of preference:
1. Use InterSystems' licensed evaluation container image (time-limited eval key) for the multi-node
   mirror test lab in `doc/plan.md` §12.
2. Confirm with the user whether they have access to a licensed IRIS instance/key for this purpose.
Either way, all *non*-mirror parity work (the bulk of the feature matrix above) can proceed against plain
Community Edition with no blocker.

### Finding 2 — "One request at a time" is not an accurate description of the constraint

Confirmed empirically against the running instance's private web server (port 52773, serving
`/csp/sys/UtilHome.csp`):

- 10 concurrent `curl` requests completed in ~0.10s total (vs. ~0.04s for one request), i.e. they were
  served **in parallel**, not serialized one-at-a-time.
- The CSP Gateway pool config (`/usr/irissys/csp/bin/CSP.ini`, `[LOCAL]` section) shows
  `Minimum_Server_Connections=3`, `Maximum_Session_Connections=6` — a small pool, but not `1`.
- The real constraint is the **Community Edition license itself**: `KeyLicenseType = Concurrent User`
  with only **8 license units** total, shared across *every* kind of connection to the instance
  (terminal sessions, JDBC/ODBC, CSP/web sessions, superserver) — not a per-request web-server
  throttle. Exhausting it produces license/connection errors on new logins, not request queuing.

**Consequence for the build**: the frontend does not need to treat the private web server as
literally single-threaded. However, the underlying concern (a resource-constrained target instance)
is real in a different shape — a small number of concurrent *licensed connections* system-wide. Keep
the defensive design from `doc/plan.md` §13.3 (single in-flight request queue in the SPA client) anyway,
since it's cheap and also minimizes how many concurrent license units IMPHC's own UI consumes, but do
not architect around "the web server can only do one thing at a time" as a hard technical fact — it
isn't one. Revisit this on a licensed (non-Community) target if the deployment story changes, since
`Minimum_Server_Connections`/`Maximum_Session_Connections` are themselves configurable and may be tuned
differently in production.

---

## Open item carried forward

Exact current class names for mirror status/config are now confirmed (not just assumed) from the live
instance:
- Detection: `%SYSTEM.Mirror.IsMember()`, `.IsPrimary()`, `.IsBackup()`, `.IsAsyncMember()`,
  `.MirrorName()`, `.GetMemberStatus()`, `.GetStatus()`.
- Configuration/lifecycle: `SYS.Mirror.CreateNewMirrorSet()`, `.AddFailoverMember()`,
  `.JoinMirrorAsFailoverMember()`, `.JoinMirrorAsAsyncMember()`, `.Promote()`, `.RemoveMirrorConfiguration()`,
  member/journal status queries (`MemberStatusListExecute/Fetch`, `MirroredDatabaseListExecute/Fetch`).
- Config-file-section CRUD (iris.cpf `[Mirrors]`): `Config.Mirrors`, `Config.MirrorMember`,
  `Config.MapMirrors`.

This resolves `doc/plan.md` §14 Q2 — use these confirmed names going into M3 (mirror detection dashboard).
