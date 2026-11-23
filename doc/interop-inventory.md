# Interoperability + Health inventory (M18, phase 0) and the phase plan

Source: IRIS for Health 2026.3 (container `irishealth:2026.3`), read from the class dictionary of an interoperability-enabled
namespace (`^oddDEF` / `%Dictionary.CompiledClass`): every class under `EnsPortal.*`, `HS.UI.*`, `HS.HC.UI.*`,
`%CSP.UI.Portal.Interop*`, `HS.FHIR*` that is a `%CSP.Page` or `%ZEN.Component.page` subclass, with its `PAGENAME` and `RESOURCE`
parameters. (`EnsPortal.*` is only visible in a namespace where interoperability is enabled, `%Library.EnsembleMgr:EnableNamespace`;
on a bare instance `EnsPortal.*` does not exist at all.) The "~148 pages" in plan 15.3 item 8 was an estimate; the real counts:

| What | Count |
|---|---|
| `EnsPortal.*` classes that are pages | 205 |
| of which real pages (own menu entry / URL) | 93 |
| of which dialogs / pop-ups used by editors and wizards (`EnsPortal.Dialog.*`, `*.Dialog.*`, small editors) | 94 |
| of which templates / internal (`Template.*`, `*.Base`, `MessageContents`, `SVG.SVGPrint`, ...) | 19 |
| `%CSP.UI.Portal.InteroperabilityUsage` (System Administration, not the Interoperability menu) | 1 |
| `HS.UI.*` / `HS.HC.UI.*` HealthShare pages (non-test) | 33 |
| `HS.Test.*` / `HS.UI.IHE.*` HealthShare test-suite pages (resource `%HS_TestSuite`) | 51, out of scope |
| FHIR server administration | no ZEN page: REST handlers `HS.FHIRServer.Config.REST.v1`, `HS.FHIRServer.Management.REST.Handler`, `HS.FHIRServer.MFE.V1.disp` (the 2026.3 FHIR Server Configuration is a single-page app on these) |

Each page is guarded by an IRIS resource (`%Ens_ProductionConfig:READ`, `%Ens_MessageHeader:USE`, `%Ens_Jobs:READ`, ...). HCMP does not
reuse these: it applies its own HCMP_View / HCMP_Operate / HCMP_Config layer (doc/authorization.md).

## Groups, what HCMP needs, phase

Phase 1 = done (this change). "Page" = real page; dialogs are folded into the page that opens them.

### Configure (29 pages)

| Pages | Backend API | Phase |
|---|---|---|
| `ProductionConfig` (the production page: items, settings, categories, alert groups) | read: `Ens.Config.Production` (`Items`, `Settings`), `Ens.Director.GetHostSettings/GetAdapterSettings`; write: `Ens.Config.Production`/`Ens.Config.Item` objects (%Save) or `Ens.Director.SetItemSettingValue`, `EnableConfigItem`, then `UpdateProduction` | read-only list **1**; editing 2 |
| `Credentials` | `Ens.Config.Credentials` (SQL/objects, passwords write-only) | 2 |
| `DefaultSettings`, `DefaultSetting` (system default settings) | `Ens.Config.DefaultSettings` (also a mirror-sync candidate, plan section 6) | 2 |
| `LookupSettings` (lookup tables) | `Ens.Util.LookupTable` (`%Import`, `%Export`, SQL on `Ens_Util.LookupTable`) | 2 |
| `ScheduleEditor`, `BusinessPartners`, `AutoStartProduction`, `ProductionShutdownGroup`, `Configuration.Settings` (Interoperability settings), `FindMsgBank` | `Ens.Schedule`, `Ens.Config.BusinessPartner`, `Ens.Director.SetAutoStart/SetProductionShutdownGroup`, `Ens.Config.*` | 2 |
| `Agents` | `Ens.Enterprise.*`/agent config | 4 |
| `PubSub.*` (7: domains, subscribers, subscriptions + edits) | `EnsLib.PubSub.*` | 5 |
| `WFRoles`, `WFUsers` (workflow configuration) | `EnsLib.Workflow.*` | 5 |
| `ServiceRegistry.External`, `.Public` (13 incl. dialogs) | `Ens.ServiceRegistry.*` | 5 |
| `DICOM.Settings`, `DICOM.Setting`, `DICOM.ASList`, `DICOM.Dictionary` (+ code list dialog) | `EnsLib.DICOM.*` | 5 |
| `PEXComponents`, `Setting.Report.Configuration` | PEX registration, `Ens.Util.*` settings report | 5 |

### Build / editors (33 pages)

| Pages | Backend API | Phase |
|---|---|---|
| `Rules` (list), `RuleEditor` | list **1** (`Ens.Rule.Definition` subclasses, last modified `%Library.RoutineMgr:TS`); editor: model `Ens.Rule.Model.ruleDefinition` (`LoadFromClass`, save to the class XData), constraints via `RuleAssistClass` | list 1, editor 3 |
| `DataTransformations` (list), `DTLEditor` | list **1** (`Ens.DataTransformDTL` subclasses); editor: `Ens.DTL.Transform` model + `Ens.DTL.Utils`, `TestTransform` dialog | list 1, editor 3 |
| `BusinessProcesses` (list), `BPLEditor` (graphical) | `Ens.BPL.*` model (`Ens.BPL.Process`, `Ens.BPL.UI.*`), compile via `%SYSTEM.OBJ` | 4 (graphical canvas) |
| `RecordMaps`, `RecordMapper`, `ComplexRecordMapper`, `CSVRecordWizard` | `EnsLib.RecordMap.*` | 4 |
| Schemas: HL7 (7), X12 (6), ASTM (6), SEF (1), XML (2), EDI validation structure (1) | `EnsLib.HL7.Schema`, `EnsLib.EDI.X12.Schema`, `EnsLib.EDI.ASTM.Schema`, `EnsLib.EDI.SEF.*`, `EnsLib.EDI.XML.Schema` (browse = read, custom schema = write) | 5 (read first) |

### View (19 pages)

| Pages | Backend API | Phase |
|---|---|---|
| `MessageViewer` (+ `MessageBodyDisplay`, `EventTextPopup`, `SearchCriteria` dialogs) | SQL on `Ens.MessageHeader` (`TimeCreated`, `SourceConfigName`, `TargetConfigName`, `Status`, `SessionId`), bodies via `MessageBodyClassName/MessageBodyId` | **1** (search, detail, ordered session trace) |
| `EventLog` | SQL on `Ens_Util.Log` | **1** |
| `Queues` | `Ens.Queue:Enumerate`, `EnumerateItem`; abort/move later (`Ens.Queue.AbortQueue/AbortItem`) | counts **1**, actions 2 |
| `Jobs` | `Ens.Job:Enumerate`; stop job (`Ens.Job.Stop`) later | list **1**, actions 2 |
| `VisualTrace` (+legend) | session messages as a graph (`EnsPortal.VisualTrace` logic, SVG) | 2 |
| `SuspendedMsg`, `BPInstances`, `RuleLog`, `LegacyRuleLog`, `ManagedAlertViewer`, `ManagedAlerts` | `Ens.MessageHeader` (status Suspended), `Ens.BusinessProcess` instances, `Ens.Rule.Log`, `Ens.Alerting.*` | 2 |
| `ProductionMonitor`, `ActivityVolumeAndDuration`, `InterfaceMaps`, `InterfaceReferences`, `Setting.Report.ProductionPorts`, `WFTasklist`, `WFWorklist`, `EDIDocumentView` | `Ens.Util.Statistics`, `Ens.Activity.*`, production item connections (`Ens.Config.Production:GetConnections`), `EnsLib.Workflow.*`, `EnsLib.EDI.*` | 2 (monitor, activity, port report), 5 (rest) |

### Manage (11 pages)

| Pages | Backend API | Phase |
|---|---|---|
| `Productions` (status, Start/Stop/Update/Recover) | `Ens.Director` (`StartProduction`, `StopProduction`, `UpdateProduction`, `RecoverProduction`, `GetProductionStatus`, `ProductionNeedsUpdate`), status list `Ens.Config.Production:ProductionStatus` | **1** |
| `MessageResend`, `MessageResendAfter`, `MessageResendEdit` | `Ens.MessageHeader.ResendDuplicatedMessage/ResendMessageBatch/ResubmitMessage` | single resend **1**, batch + edit-and-resend 2 |
| `PurgeAll`, `PurgeSettings` | `Ens.MessageHeader.Purge`, `Ens.Util.Log.Purge`, task `Ens.Util.Tasks.PurgeEverything` (existing task API) | 2 |
| `ProductionDelete`, `ProductionDocument`, `ArchiveManager`, `Deployment.DeployProductionChanges`, `Deployment.DeploymentHistory` | `Ens.Director.DeleteProduction`, `Ens.Config.Production:CreateDocumentHTML`, `Ens.Deployment.*` | 2 (delete, document), 4 (archive, deployment) |

### Test (1 page + 3 dialogs)

| Pages | Backend API | Phase |
|---|---|---|
| `TestingService` (send a message to a host), dialogs `TestTransform`, rule testing `ObjectEntry` | `EnsLib.Testing.Service`/`Process`, `Ens.Director.CreateBusinessService`, `Ens.DataTransformDTL.Transform`, `Ens.Rule.RuleSet.EvaluateRulesEx` | 2 (testing service), 3 (with the editors) |

### Health / FHIR (33 HealthShare pages + FHIR REST config)

| Pages | Backend API | Phase |
|---|---|---|
| FHIR server configuration (endpoints, metadata sets, search params, interactions, logging) | `HS.FHIRServer.Installer`, `HS.FHIRServer.API.*`, `HS.FHIRServer.Config.REST.v1` / `Management.REST.Handler` (the service behind the 2026.3 FHIR Server Configuration SPA), `HS.FHIRServer.Storage.*`; a FHIR server lives in an interoperability namespace | 6 |
| Foundation namespace / installer, `HS.UI.Installer.*`, `HS.HC.UI.Installer.Welcome` | `HS.Util.Installer.Foundation`, `HS.HC.Util.Installer` (namespace is created by `EnableNamespace`, plus `HSLIB` mappings) | 6 |
| Hub, registries, OID registry, XUA/RSA/coded-entry registries, mirror monitor (`HS.UI.Hub.*`, `HS.UI.Registry.*`, `HS.UI.OIDRegistry*`) | `HS.Registry.*`, `HS.Hub.*`; these belong to the **HealthShare** product | 7 or never (decision at phase 6) |

**Gating (plan 15.7 review note):** Interoperability pages are gated on license feature `interoperability` (`%LMF` bit 1). The Health /
FHIR menu is gated on `fhir` (bit 24) **plus** the `HSLIB` namespace being present, never on `healthShare` (bit 5, which means the
HealthShare product, false on the IRIS for Health Enterprise key). `HS.UI.*` Hub/Registry pages (HealthShare product) would need
`healthShare` and are a separate decision.

## Phases

| Phase | Content | State |
|---|---|---|
| **1** | Operational, read-mostly: namespace selector, productions list + Start/Stop/Update/Recover, read-only production configuration (+ per-item enable/disable), Message Viewer (search, detail, trace list, resend), Event Log, Queues, Jobs, rules/DTL lists | done, doc/plan.md 15.x (M18 phase 1) |
| 2 | Production configuration editing (add/clone/remove items, item and production settings, credentials, default settings, lookup tables), visual trace, suspended messages + edit-and-resubmit, purge, testing service | **done** (doc/plan.md M18 phase 2). Still open from the original phase 2 list: alert groups/schedule editors, auto-start, shutdown group, batch resend, queue/job actions, production monitor/activity, production document |
| 3 | Rule editor and DTL editor (graphical/form), test transform and rule test | **done** (doc/plan.md M18 phase 3) |
| 4 | BPL graphical editor, record mappers, deployment/archive, enterprise agents | |
| 5 | EDI schemas (HL7/X12/ASTM/XML/SEF read, then custom schema editing), DICOM, PubSub, workflow, service registry, PEX | |
| 6 | Health / FHIR: FHIR server configuration, foundation namespace installer (gated `fhir` + HSLIB) | **done**, doc/health-fhir.md |
| 7 | HealthShare Hub / registry pages (only if the HealthShare product is licensed) | **not built**. Needs license feature `healthShare` (bit 5), which is 0 on the IRIS for Health Enterprise key used for development, so the pages would be refused there (see doc/health-fhir.md) |

## Design notes of phase 1 (things the next phases rely on)

- **Namespace context.** The HCMP code lives in %SYS (IRISSYS). Interop handlers switch the process namespace (`new $NAMESPACE`,
  `HCMP.Portal.Interop.Util:Enter`), after checking the license, `%SYS.Namespace.Exists` and `%Library.EnsembleMgr.IsEnsembleNamespace`.
  Inside the target namespace the `HCMP.*` classes must still resolve, so `Enter` maps package `HCMP` and routines `HCMP.*` from
  `IRISSYS` into that namespace on first use (idempotent, `Config.MapPackages/MapRoutines`). Mapping `HCMP*` (without the dot) was
  tried first and breaks other packages that start with "HCMP": keep the dot.
- **Long actions.** Start/Stop/Update/Recover run in a `JOB` (`Productions:Run`) and answer 202; the result of the last action per
  production is kept in `^IRIS.Temp.HCMPInterop(ns, production)` and returned in the production list (`action`), which the SPA polls
  every 2 s while an action is running. A second action while one runs is refused.
- **State.** `Suspended` (a stop that kept queued messages, or a force-stop) is resumed by Start; Stop and Update need Running or
  Troubled, Recover needs Troubled.
- **Ensemble logging to the current device.** `Ens.Director` writes progress text to `$IO`; synchronous calls (item enable) are wrapped in the null device so the JSON stays clean.
- **Times.** Ensemble stores UTC; the API returns ISO-8601 with `Z`; the SPA shows local time (Local) and sends filters as UTC.
- **Value lists.** SQL logical values: message status `1..9 = Created, Queued, Delivered, Discarded, Suspended, Deferred, Aborted, Error,
  Completed` (note: Aborted/Error/Completed order), log type `1..6 = Assert, Error, Warning, Info, Trace, Alert`, message type `1 = Request, 2 = Response`.
