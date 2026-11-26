# HCMP — Implementation Plan for Build Agent

> Formerly named IMPHC; renamed to HCMP (HardCore Management Portal).

> Source: `doc/idea` (product request) + `doc/zIA.xml` (existing internal ObjectScript backup/restore
> routine — treat as a reference implementation for "which config items matter" and "how IRIS exposes
> them programmatically", not as production code to reuse as-is).

This document is the spec to hand to the coding agent that will build the application. It intentionally
leaves some technical decisions to be confirmed during Phase 0, because they depend on facts (product
docs, local instance behavior) that must be verified empirically rather than assumed.

---

## 0. Naming

The idea doc defines the name as **HCMP** — "**I**ntersystems **M**anagement **P**ortal **H**ard**C**ore".
The working directory this project lives in is `IMHC` (no P). Treat this as a naming inconsistency to
resolve on day one:

- Use **HCMP** everywhere (package name, web application name, REST namespace, UI title, repo-internal
  identifiers) since that's the name with an explicit expansion in the source spec.
- Flag the directory-name mismatch to the user once; don't silently rename the working directory yourself.

## 1. Goals

1. Re-implement, in a new application, every functional area of the stock InterSystems IRIS Management
   Portal (System Operations, Security Management, System Administration/Configuration, SQL tools,
   task manager, web application management, etc.) — full feature parity, not a subset.
2. Make the new portal **mirror-aware**: detect if the local instance participates in a mirror, and if so,
   show its role and the other members.
3. Add a capability the stock portal does not have: **cross-node configuration replication for mirror
   members**, gated behind an explicit, off-by-default setting, with a safety confirmation on first
   enable and a selective preview of what will be copied.
4. Make HCMP **self-propagating** across mirror nodes: install it once on the first node; from then on,
   adding a node to HCMP's own node registry causes HCMP to install itself there too.
5. Ship a frontend with real UX/UI design behind it, not a raw admin-tool skin — see §13.

## 2. Non-goals / explicit exclusions

- Not a replacement for InterSystems' own installer, licensing, or upgrade tooling.
- Not required to support every legacy portal page that only exists for deprecated components (verify
  against current docs in Phase 0 which pages are still live in the current IRIS version installed
  locally — build against what's actually present, not against every historical Zen page ever shipped).
- Does not need to manage OS-level provisioning (creating VMs, installing IRIS itself on a brand-new
  host). "Self-install across nodes" (§10) means installing **HCMP** onto hosts that **already run
  IRIS** and are already configured as mirror members — not standing up IRIS itself.

## 3. Phase 0 — Discovery (do this before writing application code)

This directly implements the first sentence of `doc/idea`: gather the actual functionality list before
building against it.

1. **Enumerate the stock Management Portal.** Using `doc.intersystems.com` (System Administration Guide,
   Security Administration Guide, and the Management Portal reference pages) plus a locally running IRIS
   Community Edition instance (install one via the official Docker image if none is running), walk every
   menu/tab in the real portal (`/csp/sys/UtilHome.csp` and children) and produce a structured checklist:
   area → page → fields/actions → backing IRIS class/API. Save this as `doc/portal-inventory.md` (or
   equivalent) — it becomes the acceptance checklist for "full feature parity."
2. **Confirm what the local Community Edition instance actually supports.** In particular verify:
   - Whether Community Edition permits configuring/joining a **mirror** at all, or whether mirroring is
     gated by license (historically Community Edition has not supported mirroring). If it doesn't, mirror
     development/testing needs a licensed instance (e.g. a time-limited eval key, or InterSystems' public
     mirroring-lab container images) — flag this back to the user before deep mirror work starts, don't
     silently skip the mirror features.
   - Which ObjectScript classes are actually present/callable for each portal area (`Config.*`,
     `Security.*`, `%SYS.Task`, `SYS.Database`, `%SYS.Namespace`, `Ens.Config.DefaultSettings`, mirror
     classes such as `Config.MirrorMember`/`Config.Mirror`/`%SYS.Mirror` or their current equivalents —
     names drift across versions, confirm against the installed version's class reference, not memory).
3. **Verify the "one request at a time" constraint** mentioned in `doc/idea` before designing the
   frontend's networking layer:
   - Check current InterSystems docs for the private/bundled web server's connection-handling behavior,
     and the CSP Gateway's `Server Connections` / `Maximum Server Connections` settings for Community
     Edition specifically (this is a licensing-tied concurrency limit historically, not a hard protocol
     limit).
   - Empirically confirm against the local instance: fire several concurrent XHRs at a CSP/REST endpoint
     and observe whether they serialize.
   - Record the finding and design the frontend request layer accordingly (see §13.3) regardless of the
     outcome — a single-in-flight-request client is cheap insurance either way.
4. Output of Phase 0 is a short written report (portal inventory + mirror-support finding + concurrency
   finding) committed to `doc/` before Phase 1 implementation starts, since it changes scope/estimates.

## 4. Architecture

- **Backend**: native IRIS application. All server logic in ObjectScript classes, in a dedicated package
  (e.g. `HCMP.*`), installed into `%SYS` (needed for privileged access to `Security.*`, `Config.*`,
  system-level `%SYS.Task`, etc. — verify least-privilege alternatives in Phase 0 rather than defaulting
  to `%SYS` everywhere). Expose functionality as a JSON REST API via `%CSP.REST` dispatch classes — this
  is what both the SPA frontend and inter-node replication calls use. Do not reimplement portal pages as
  server-rendered CSP/Zen pages; keep all UI in the SPA and have the backend be API-only.
- **Frontend**: a single-page application (React + TypeScript, or the stack the design phase in §13
  settles on) served as static assets from an IRIS web application, talking only to the REST API. Own
  its state client-side; no dependence on CSP session-per-page mechanics.
- **Inter-node communication**: HCMP-to-HCMP REST calls over HTTPS, authenticated with credentials
  stored in the node registry (§6). This is the same REST API surface used by the frontend, plus a set of
  node-to-node-only endpoints (inventory export/import, install probe/bootstrap, health check).
- **Persistence**: HCMP's own config/state (node registry, sync settings, audit log) lives in dedicated
  IRIS persistent classes in a private namespace/globals — not stored as ad hoc globals the way the
  reference `zIA` routine does.

## 5. Data model (HCMP-owned persistent classes)

- `%ZHCMP.Node` — one row per mirror member HCMP knows about:
  `Id, Hostname/IP, SuperServerPort, WebServerPort, IRISUsername, IRISPasswordEncrypted,
  InstallCredential (SSH user / auth method / encrypted secret or key ref), MirrorMemberName,
  MirrorRole (Primary/Backup/Async/Unknown), HCMPInstalled (bool), LastSeen, LastSyncStatus.`
- `%ZHCMP.Settings` — singleton: `KeepMirrorConfigInSync (bool, default 0)`, sync interval, last full-scan
  timestamp.
- `%ZHCMP.SyncItem` — one row per trackable config object across the categories in §7.2 (type, name/key,
  content hash, which nodes currently have it, selected-for-replication flag from the last preview).
- `%ZHCMP.AuditLog` — every replication action, install action, and settings change: who, when, what, from
  which node, to which node(s), result.

All secrets (`IRISPasswordEncrypted`, SSH secrets) must be encrypted at rest (use IRIS's built-in
encryption facilities — confirm current API in Phase 0) and never written to the audit log or any
application log in plaintext.

## 6. Feature parity matrix (seed list — Phase 0 must validate/complete this)

Cross-reference: these are exactly the categories the existing `zIA.xml` routine already treats as
"things worth backing up/restoring for an instance," which is strong evidence they're the mirror-relevant
config surface too. Use it as the seed for the replication-relevant subset (§7.2), and as partial coverage
of the full parity matrix (§7.1) — the portal has more than this (System Operations/monitoring pages,
SQL tools, process/lock management have no equivalent in zIA.xml and must be sourced from Phase 0's
inventory instead).

| Portal area | Backing IRIS API (seed, confirm in Phase 0) | Mirror-relevant? |
|---|---|---|
| Namespaces | `%SYS.Namespace`, `Config.Namespaces` | Yes |
| Databases | `Config.Databases`, `SYS.Database` | Yes |
| Global/Routine/Package mappings | `Config.MapGlobals/MapRoutines/MapPackages` | Yes |
| Security: Resources | `Security.Resources` | Yes |
| Security: Roles | `Security.Roles` | Yes |
| Security: Users | `Security.Users` | Yes |
| Security: Web Applications | `Security.Applications` | Yes |
| Security: SSL/TLS Configs + cert/key files | `Security.SSLConfigs` + files under `mgr/certs` | Yes |
| Security: X.509 Credentials | `%SYS.X509Credentials` | Yes |
| Security: X.509 Users | `Security.X509Users` | Yes |
| Task Manager (scheduled tasks) | `%SYS.Task` | Yes |
| Interoperability default settings (per namespace) | `Ens.Config.DefaultSettings` | Yes, if Interoperability enabled |
| Relevant `iris.cpf` sections (startup, journal, ECP, etc.) | direct file + `Config.*` classes | Partially — cherry-pick node-identity-independent sections only |
| Mirroring configuration itself | mirror class(es), confirm exact name in Phase 0 | No — this is what defines the mirror; don't let sync clobber it |
| System Operations: processes, locks, system logs, background tasks | TBD from Phase 0 | No (live/runtime state) |
| SQL tools, Explain Plans | TBD from Phase 0 | No |
| Monitoring/dashboards, alerts | TBD from Phase 0 | No |

Use Phase 0's inventory to fill in every remaining portal page and mark each Yes/No for mirror-relevance;
the table above is a starting point, not the final scope.

## 7. Mirror detection

On login / dashboard load, HCMP must detect:
- Whether the local instance is a mirror member at all.
- Its role (Primary / Backup / Async / DR async).
- The full member list (name, host, ports) as configured locally.

Surface this as a "Mirror" dashboard section regardless of whether config-sync is enabled — this is
read-only situational awareness and should work even with the sync flag off.

## 8. The "keep all mirror member configs up to date" feature

This is the core differentiating feature. Implement it as a distinct flow, in this order:

### 8.1 Setting & warning

- Add `KeepMirrorConfigInSync` toggle in HCMP settings, **default off**.
- Flipping it **on** must show a blocking confirmation dialog with (at minimum) the exact warning from
  the spec: *"All the local information on the primary node will be copied to the other ones."* Only
  proceed on explicit confirmation; leave the toggle off if declined.

### 8.2 Baseline scan & selective preview (first enable only)

On confirmation:
1. Run an inventory scan of every mirror-relevant category (§6 table, "Yes" rows) on the **primary**
   node.
2. Call each registered mirror member's HCMP REST API to fetch the same inventory.
3. Diff, per item: present a review screen listing every item with its category, name, and per-node
   presence/status (missing on member / present-and-identical / present-and-different).
4. Default-check items that are **missing** on a given member (matches the spec: "if they are missing
   from other mirror members, they can be replicated"); leave "present but different" items unchecked by
   default since overwriting a divergent config is a more destructive action than filling a gap — surface
   them but don't presume the user wants an overwrite in the first pass.
5. Let the user adjust checkboxes per item per target node, then execute replication only for the
   selected set. This uses the same export/import class methods `zIA.xml` demonstrates (e.g.
   `Security.Resources`/`Roles`/`Users`/`Applications`/`SSLConfigs`/`X509Credentials`/`X509Users`
   `.Export()`/`.Import()`, `Config.Databases.Create`, `Config.Namespaces.Create`,
   `Config.MapGlobals/MapRoutines/MapPackages.Create`, `%SYS.Task.ExportTasks`/`ImportTasks`) — transport
   the exported payload (and, for SSL configs, the referenced cert/key/CA file bytes) over the
   node-to-node REST API and apply it with the corresponding `Import`/`Create` call on the target.
6. Record every applied item in `%ZHCMP.AuditLog` and update `%ZHCMP.SyncItem` baselines.

### 8.3 Ongoing auto-sync (while the flag stays on)

- Per the spec: once enabled, subsequent primary-side configuration changes replicate to all other
  members **without asking for confirmation**.
- Implementation approach: IRIS has no generic "on any config change" trigger, so implement this as a
  periodic background job (`%SYS.Task`, interval configurable in `%ZHCMP.Settings`) that re-runs the same
  inventory/diff from §8.2 and auto-applies any new/changed item in the mirror-relevant categories to
  every registered member with `HCMPInstalled = true`, no preview gate. Complement this with
  synchronous push-on-change from within HCMP's own UI actions (when an admin edits something in
  HCMP itself, push immediately rather than waiting for the next poll) — but the periodic job is the
  source of truth since changes can also happen outside HCMP (native portal, terminal, ^%SYS routines).
  Document this polling-vs-trigger tradeoff back to the user; it's a real design decision, not a detail.
- SSL certificates: when a `Security.SSLConfigs` entry changes, also replicate the underlying cert/key/CA
  files into the target node's `<install-dir>/mgr/certs/` directory (transport as base64 over the
  authenticated REST channel), so the imported SSL config isn't left pointing at files that don't exist
  on the target.
- Never let auto-sync touch the mirror topology configuration itself (see §6 table "No" row) — that would
  risk breaking the mirror while trying to keep it consistent.

## 9. Node registry & self-install across nodes

1. Admin installs HCMP manually on the first (primary) node.
2. From HCMP's UI, admin adds additional nodes, supplying: hostname/IP, IRIS superserver/web ports, an
   IRIS user+password HCMP will use for its REST API, and install-time credentials (an OS-level account
   HCMP can use to deploy itself — see below).
3. On adding a node, HCMP:
   - Probes the target for an existing HCMP health endpoint. If already installed and reachable, just
     registers it.
   - If not installed, bootstraps it: transfer the HCMP package (exported class XML + built frontend
     static assets) to the target and remotely trigger load/compile + enable the HCMP web application
     there, then re-probe until its health endpoint responds.
4. **Open technical decision for the agent to resolve in Phase 0/1, not assume:** IRIS has no built-in
   generic "push code to another instance and run it" REST endpoint. The realistic mechanism is shelling
   out to OS-level SSH/SCP (IRIS can invoke OS commands) using the install credential, then driving
   `iris session <instance>` (or equivalent) on the target to import and compile the transferred classes
   and start the web application. This requires the "install credential" to be real OS/SSH credentials,
   which is a materially different trust boundary than the IRIS REST credential also being collected —
   make sure the UI clearly separates "IRIS application credential" from "OS/SSH install credential" and
   explains why both are needed.
   - Prefer SSH key-based auth: on first use of a password credential, have HCMP generate a keypair and
     install its public key on the target (`authorized_keys`) so the plaintext password doesn't need to
     be retained after bootstrap. Treat password retention as a fallback, not the default, and warn in
     the UI if a password must be stored long-term.
5. All credentials in the node registry are encrypted at rest (§5); all inter-node traffic is HTTPS.

## 10. Security & audit

- (Built, see 15.16 and doc/authorization.md: HCMP_* resources and roles, not `%HCMP_Admin`.) HCMP needs its own authorization layer on top of IRIS auth: gate mirror-sync settings changes, node
  management, and install actions behind a dedicated resource/role (e.g. `%HCMP_Admin`), not just
  generic `%Manager`/`%All`.
- Log every settings change, replication action (what/where/who), and install action to `%ZHCMP.AuditLog`,
  visible in the UI.
- Secrets: encrypted at rest, never logged, never returned in plaintext by any REST response after
  initial entry (write-only fields in the API).

## 11. Frontend / UX

1. Once the feature/API surface from Phase 0 + §6 is finalized, run a dedicated UX/UI design pass over
   the full information architecture (nav tree mirroring the feature matrix, node-management screens, the
   mirror-sync preview/diff screen, dashboards) before building screens ad hoc — this was explicitly
   requested ("pass the web frontend to the designer application") and should produce wireframes/a
   component design system as an artifact the frontend implementation then follows, rather than skipping
   straight to markup.
2. The mirror-sync preview screen (§8.2) is the highest-risk UX surface — it's presenting a diff the user
   will trust to decide what gets overwritten across production nodes, so give it real design attention
   (clear per-item status, obvious primary-vs-target framing, no ambiguity about what "checked" will do).
3. **Dark mode is a first-class requirement, not a stretch goal.** Build the token system so every color is
   a CSS custom property on a themed root element (never a hardcoded hex in component markup), with a
   light set and a dark set, so the whole app reskins by flipping one attribute. Respect
   `prefers-color-scheme` for the initial value, let the user override it from HCMP Settings, and persist
   the override (per-user, server-side alongside the rest of `%ZHCMP.Data.Settings`, not just
   `localStorage`, so it follows the admin across devices). The UI mockup (see the published Design
   artifact from this planning phase) already proves this out with a working light/dark toggle driven
   entirely by CSS custom properties — carry that same token structure into the real frontend rather than
   inventing a second theming approach later.
4. **Networking layer**: regardless of what Phase 0's concurrency investigation (§3.3) concludes, build
   the API client with a single global request queue (max one in-flight HTTP request to the IRIS server
   at a time, FIFO, with a lightweight loading indicator) and design backend endpoints so a given screen
   needs as few round trips as possible (batch related reads into one JSON response rather than one
   request per widget). This is cheap to build defensively either way and avoids the app silently
   breaking if the constraint turns out to be real.

## 12. Testing strategy

- Unit tests for ObjectScript backend classes (`%UnitTest` or current recommended framework).
- Integration tests against a real local IRIS Community Edition instance (Docker).
- A multi-node test lab (docker-compose, 2–3 IRIS containers configured as a mirror, licensing permitting
  per the Phase 0 finding) to exercise: mirror detection, baseline sync preview/apply, ongoing auto-sync,
  and self-install-on-add — these flows cannot be meaningfully tested single-node.
- Explicit regression check for the "one request at a time" constraint once Phase 0 determines whether
  it's real: a test that fires concurrent requests and asserts the client-side queue serializes them
  without errors either way.

## 13. Suggested milestones

1. **M0** — Phase 0 discovery report (portal inventory, mirror/licensing finding, concurrency finding).
2. **M1** — Backend skeleton + read-only parity for non-mirror-relevant portal areas (System Operations,
   SQL tools, monitoring) — proves out the REST/SPA architecture end to end.
3. **M2** — Security Management + System Administration/Configuration areas (the §6 "Yes" rows), still
   single-node, read/write parity with the stock portal. **Superseded in scope by M8–M13 below** — a
   full live audit (`doc/portal-functions.md`, 2026-09-30) found M2 only covered a fraction of each
   area's real fields (e.g. the real Edit User page has ~20 fields; Web Applications has ~45), so
   M8–M13 is the real completion of what M2 started, not new work on top of a finished M2.
4. **M3** — Mirror detection dashboard (read-only).
5. **M4** — Node registry + manual baseline sync (§8.1–8.2), single confirmation, selective preview,
   no auto-sync yet.
6. **M5** — Self-install-on-add (§9).
7. **M6** — Ongoing auto-sync while flag is on (§8.3), including SSL cert file replication.
8. **M7** — UX design pass + frontend polish (§11), security/audit hardening (§10), full test suite.

**M8–M13 (added 2026-09-30) — full parity completion, sequenced ahead of M4–M6 per the standing
build-sequencing decision (§14): everything non-mirror first, mirror-sync last.** Ground truth for
scope is `doc/portal-functions.md` — live introspection of all 308 real Management Portal page/dialog
classes (fields, backing queries, actions), not the class-name-only pass M1/M2 worked from. Each
milestone below lists concrete areas with a ✅/⚠️/❌ status; treat `doc/portal-functions.md` as the
authoritative per-page detail, this list as the sequencing.

9. **M8** — Security Management completion (highest value, extends the area that's already strongest).
   **Status (2026-09-30): done except SSL/TLS cert file upload.**
   - ✅ **Users** expanded to the real ~16-field form (password confirmation, `ChangePassword`/
     `PasswordNeverExpires`/`AccountNeverExpires`, `ExpirationDate`, startup `NameSpace`/`Routine`,
     `EmailAddress`/`PhoneNumber`/`PhoneProvider`). Deferred: SMS/TOTP key-generation flow, `CopyUser`
     clone-on-create — both genuinely separate wizards, not just more fields.
   - ✅ **Applications** expanded from 5 to 19 fields (CORS, session/cookie scope, `MatchRoles`,
     login/error/change-password pages). Deferred: the four-subtype split (Web/Client/
     Privileged-Routine/DocDB) — still one generic form.
   - ✅ **Services** (`%ZHCMP.Portal.Services`, `/services`) — enable/disable + settings, fixed set,
     includes `%Service_Mirror`.
   - ✅ **Auditing** (`%ZHCMP.Portal.Auditing`, `/audit/events` + `/audit/log`) — event catalog
     enable/disable, plus a filterable Audit Log Viewer reading `%SYS.Audit` directly via SQL.
   - ✅ **System Security Settings** (`%ZHCMP.Portal.SecuritySettings`, `/security-settings`) —
     singleton form over `Security.System`: auditing on/off, password policy, login throttling,
     sessions, two-factor defaults, security domains.
   - ✅ **Two-Factor Phone Providers** (`%ZHCMP.Portal.PhoneProviders`, `/phone-providers`) — full CRUD.
   - ✅ **X.509 Credentials** (`%ZHCMP.Portal.X509Credentials`, `/x509-credentials`) — view/edit
     metadata/delete; no Create (the real portal's own creation path is a CSR/cert-import wizard,
     not a form save — confirmed live `%SYS.X509Credentials` has no `Create` method at all).
   - ✅ **LDAP** (`%ZHCMP.Portal.LDAPConfigs`, `/ldap-configs`) — full CRUD over
     `Security.LDAPConfigs` (per-connection configs; system-wide LDAP defaults are the `LDAP*`
     fields already exposed on System Security Settings).
   - ✅ **OAuth 2.0/OpenID Connect** (`%ZHCMP.Portal.OAuth2Clients`, `/oauth2-clients`) — view/edit/
     delete existing `OAuth2.Client` rows; no Create (confirmed live it requires a pre-existing
     `ServerDefinition` object plus `ClientType`/`SSLConfiguration` up front — a multi-step wizard
     the real portal also splits into a separate Server Definition page first).
   - ✅ **SSL/TLS Configs cert/key/CA file upload** (`%ZHCMP.Portal.Certificates`,
     `/certificates/*`) — product decision (2026-09-30): every cert/key/CA file lives in
     `<mgr>/certs` (created on first use), uploaded only, never a typed-in server path. When both a
     cert and a key are present, verified as a matching pair before saving (RSA sign with the key,
     verify with the certificate's public key — confirmed live this reliably detects mismatches
     without parsing ASN.1 by hand) on both SSL Configs and the new X.509 Credentials Create.
     Enabled **X.509 Credentials Create** as a side effect: confirmed live the real portal's own
     "New Credential" dialog has no lower-level Create method either — it's `%New()` +
     `LoadCertificate(path)`/`LoadPrivateKey(path)` + `%Save()`, the same file-path-based mechanism
     HCMP now uses, fed from an upload instead of a typed path. Frontend: new `FormField.type =
     'certFile'` in `CrudListPage` (upload button, shows the resulting server path, no manual entry)
     and `uploadFile()` in `apiClient.ts` (multipart, bypasses `apiFetch`'s forced
     `application/json` header). Full round-trip (upload, matching pair succeeds, mismatched pair
     blocked, on both SSLConfigs and X509Credentials) verified live.
10. **M9** — System Operations completion.
    **Status (2026-09-30): done except xDBC Error Log (abandoned) and Shadowing (skipped, legacy).**
    - ✅ **Processes** (`%ZHCMP.Portal.Processes.Get/Terminate`, `/processes/:job`,
      `/processes/:job/terminate`) — detail drill-down (commands/globals counters, OS username,
      parent PID, the three Can-Be-* capability flags) + Terminate via `$SYSTEM.Process.Terminate`.
    - ✅ **Background Tasks** (`%ZHCMP.Portal.BackgroundTasks`, `/background-tasks*`) — Compact and
      Defragment run as real async jobs through `%CSP.UI.System.BackgroundTask:RunTask` (confirmed
      live this is the exact same public launcher the stock portal's own wizards call — nothing
      reimplemented); Truncate runs synchronously via `SYS.Database:ReturnUnusedSpace`, matching
      the real portal's own Truncate dialog. List surfaces the `%SYS.BackgroundTask` extent (any
      running/finished background job, not just these three). All three verified live end-to-end
      against a throwaway test database.
    - ✅ **CSP Sessions** (`%ZHCMP.Portal.CSPSessions`, `/csp-sessions`) — `%CSP.Session:SessionInfo`
      query + End Session via `$$DeleteSession^%SYS.cspServer`, the real portal's own entry point.
    - ✅ **Licensing** (`%ZHCMP.Portal.Licensing`, `/licensing/*`) — key details, active connections,
      active license servers via `$SYSTEM.License`. No key upload/activation (file-upload scope cut,
      same reasoning as SSL/TLS certs in M8).
    - ✅ **Transactions** (`%ZHCMP.Portal.Monitoring`, `/monitoring/transactions`) — turned out to be
      a "top 5 longest-running local/ECP transactions" dashboard fed by System Monitor's live
      metrics (`^IRIS.Temp.SysMetrics`), not an in-doubt/two-phase-commit viewer as originally
      guessed; confirmed by reading the real portal's own `DrawHTML` method. Needs System Monitor
      running to show data, same as the real page.
    - ❌ **xDBC Error Log** — investigated and abandoned: `%SQL.Manager.Catalog:XdbcErrors` (the
      real page's own data source) hung in an actual infinite loop burning CPU in this environment
      (confirmed live — had to `$SYSTEM.Process.Terminate` a runaway job). Likely depends on gateway
      infrastructure (External Language Servers / JDBC-ODBC bridge) not configured in this
      container; needs re-investigation against an environment that has it before attempting again.
    - ✅ **System Logs** (`%ZHCMP.Portal.SystemLogs`, `/system-logs*`) — no single real-portal page
      covers this generically (only `%CSP.UI.Portal.ViewLog`, specifically "View System Monitor
      Log", one entry under the System Logs menu); generalized the same tail-large-files behavior
      confirmed live in that class to every real log file under `<mgr>` (messages.log, journal.log,
      alerts.log, SystemMonitor.log, ensinstall.log, iboot.log) via a fixed whitelist, never an
      arbitrary path.
    - ✅ **System Monitor Dashboard** (`%ZHCMP.Portal.Monitoring.Dashboard`, `/monitoring/dashboard`)
      — the per-subsystem OK/Warning/Troubled status grid from `^IRIS.Temp.SysMetrics`, folded into
      the same page as Transactions (now tabbed "System Monitor": Dashboard + Transactions).
    - ❌ **Shadowing** — confirmed the classes still exist (`SYS.Shadowing.*`, `Config.Shadows`) but
      per the plan's own hedge this is legacy, superseded by Mirroring; skipped rather than building
      a legacy feature nobody will use ahead of the still-pending mirror-sync work (M4–M6).
11. **M10** — System Explorer completion. **Status (2026-09-30): done.**
    - ✅ **Classes** (`%ZHCMP.Portal.Classes`, `/classes*`) — list (namespace-scoped, via
      `%Library.RoutineMgr:StudioOpenDialog`, the same query Studio's Open dialog and the real
      portal use; requires a `filter` once a namespace has more than 300 classes since that query's
      own `Filter` param confirmed live not to behave as a substring match), view source (via
      `$SYSTEM.OBJ.ExportUDL` to a temp file, read as UTF-8, temp file deleted), delete.
    - ✅ **Routines** (`%ZHCMP.Portal.Routines`, `/routines*`) — identical mechanism, scoped to
      `*.mac,*.int,*.inc`.
    - ✅ **Globals** (`%ZHCMP.Portal.Globals`, `/globals*`) — list via `%SYS.GlobalQuery:NameSpaceList`;
      browse node values via `%Library.Global:Get` (paginated via `LastNode`, confirmed live this is
      the same mechanism the real portal's own global viewer uses); set/kill a node via
      `%Studio.Global:Set/Kill` (confirmed live this is what the real portal's delete-node action
      calls). Full list/browse/set/kill round-trip verified live.
    - ✅ **SQL extensions** (`%ZHCMP.Portal.SqlAdmin`, `/sql/current-statements*`,
      `/sql/cached-queries*`) — currently-running statements (any namespace) with Cancel via
      `$SYSTEM.SQL.CancelQuery`, and the per-namespace statement cache doubling as the runtime-
      statistics view (`StatCount`/`StatAverage`/`StatTotal`/`StatStdDev` are columns on the same
      row) with a Purge action. Both confirmed live to be plain `INFORMATION_SCHEMA.CURRENT_
      STATEMENTS`/`.STATEMENTS` views under the hood — no bespoke data source, same as the real
      portal's own Current Statements page. "Saved queries"
      (`%SQL.Manager.API:GetQueryHistory`) turned out to be per-session command history, not
      named/persistent queries — skipped, low value for a stateless REST API. New page
      `pages/SqlAdmin.tsx` ("SQL Activity", tabbed).
    - ✅ **Troubleshooting report generator** — needed no new code: it's
      `%SYS.Task.DiagnosticReport`, a normal `%SYS.Task` type already fully usable through the
      generic Task Manager built in M1/M7 (confirmed live it already appears in `/task-types` with
      a working settings schema). The "loader" half (viewing a previously-generated report) is just
      opening the zip file `ArchiveDirectory` points at — not worth a dedicated feature.
    - ✅ Frontend: `pages/CodeBrowser.tsx` (shared Classes/Routines browser: namespace + filter +
      list + view-source modal + delete) and `pages/Globals.tsx` (namespace + mask list, drill-down
      browse modal with paginated node list, inline edit/kill) — routed and in the sidebar. `tsc
      --noEmit` and `vite build` both clean; deployed and smoke-tested live.
12. **M11** — System Administration/Configuration completion.
    **Status (2026-09-30): done except Source Control, Managed File Transfer, IntegratedML
    Configurations (not applicable/not found), Compatibility, LogDaemon, SQL Data Types
    (not found as separate config areas).**
    - Key discovery that shaped this whole milestone: confirmed live that almost every `Config.*`
      area shares one of exactly two shapes — a **singleton** `Get(&Properties)`/`Modify(&Properties)`
      (same as `Security.System`), or a **keyed list** `ListExecute/Fetch` (row 1 = Name) +
      `Create/Get/Modify/Delete(Name,&Properties)` (same as `Security.Users`). Rather than one
      near-identical Portal class per area, built two **generic, whitelisted** wrappers —
      `%ZHCMP.Portal.ConfigSingleton` and `%ZHCMP.Portal.ConfigList` — that `$CLASSMETHOD`-dispatch
      onto `Config.<area>` for any area on a fixed allow-list (never built from unchecked request
      input beyond picking from that list), plus two generic frontend pages
      (`pages/GenericConfig.tsx`: `ConfigSingletonPage`/`ConfigListPage`) that render every returned
      property as a plain field rather than hand-maintaining a field list per area.
    - ✅ **Memory and Startup** (`ConfigSingleton` area `Startup`).
    - ✅ **ECP** (`ConfigSingleton` area `ECP`) + **ECP App/Data Servers** (`ConfigList` area
      `ECPServers`).
    - ✅ **External Language Servers** (`ConfigList` area `Gateways`).
    - ✅ **Journal** (`ConfigSingleton` area `Journal`).
    - ✅ **Work Queue Manager** (`ConfigList` area `WorkQueues`).
    - ✅ **National Language Support** (`ConfigList` area `NLS.Locales` — same shape, confirmed live).
    - ✅ **Additional Settings**: Advanced (`Miscellaneous`, singleton), Cluster (singleton), Telnet
      (singleton), MagTapes (list), Devices (list). Compatibility/LogDaemon/SQL Data Types weren't
      found as separate `Config.*` classes — likely folded into Miscellaneous/elsewhere; not chased
      further given the plan's own "genuinely low-value" framing for this batch.
    - ✅ **Namespaces edit support** — turned out to already exist (`%ZHCMP.Portal.Namespaces.Modify`
      shipped with M2); nothing to add.
    - ✅ **Remote Databases** — turned out to be the *same* `Config.Databases` rows as Local
      Databases, just with `Server` set instead of `Directory` (confirmed live via the real
      portal's own Remote Databases page — same class, same query, different filter). Extended
      `%ZHCMP.Portal.Databases` (not a new area) to accept `server` on Create, skipping all local
      file/`SYS.Database` work when set.
    - ✅ **Local Databases remaining fields** (size/expansion/encryption/mirroring) — `Get` now
      merges in the live `SYS.Database` object's `Size`/`MaxSize`/`ExpansionSize`/`EncryptedDB`/
      `ReadOnly`/`Mirrored`/`MirrorDBName`/`MirrorSetName`; `Create` accepts initial size/max
      size/expansion size/encrypted (passed straight to `SYS.Database:CreateDatabase`, confirmed
      live it takes all of these positionally); `Modify` can resize/toggle read-only on the live
      object. Re-encrypting an existing database and moving `Directory` both need dedicated
      wizards — still out of scope, same as before.
    - ✅ **Local Databases (operational, under System Operations)** (2026-09-30) — user caught this
      live: `doc/portal-functions.md` actually lists "Local Databases" twice, once under System
      Operations (operational: mount/dismount + free-space monitoring) and once under System
      Administration/Configuration (provisioning CRUD), confirmed as one of the real portal's
      genuine intentional menu splits (same underlying `Config.Databases`/`SYS.Database` data, two
      different jobs). HCMP only had the Configuration entry. Added `Mount`/`Dismount` to
      `%ZHCMP.Portal.Databases` (`SYS.Database:MountDatabase`/`DismountDatabase`, confirmed live) +
      a `mounted` column, a `CrudListPage.extraRowActions` prop so the Mount/Dismount buttons could
      go on the *same* page instead of a forked copy, and a second sidebar entry ("Local Databases"
      under System Operations) pointing at it — one page, two doors in the menu, matching the real
      portal. Full mount/dismount round-trip verified live against a throwaway test database.
    - ✅ **Report Servers** (`%ZHCMP.Portal.ReportServers`, `/report-servers`) — backed by
      `%Report.ServerDefinition`, confirmed live a plain `%Persistent` class with no `Create`/`Get`/
      `Modify` convenience wrappers (unlike every `Security.*`/`Config.*` area), so this one uses
      `%New`/`%Save`/`%OpenId`/`%DeleteId` directly, looked up by `Name` via SQL. **Zen Report
      Servers**: investigated `%SYS.ZENReportServer` — it's a runtime rendering utility, not a
      configuration store; found no separate config class distinct from Report Servers above, so
      nothing more to build here.
    - ❌ **Source Control** — investigated (`%CSP.UI.Portal.SourceControl`, `%Studio.SourceControl.*`);
      it's a hook into an *external* source control system (a class name IRIS calls back into), not
      configuration data of its own — skipped as out of scope for a self-contained management
      portal.
    - ❌ **Managed File Transfer**, **IntegratedML Configurations** — no matching classes found in
      this Community Edition install; likely not present in this product tier. Not built.
13. **M12** — Sharding. **Status (2026-09-30): investigated, deliberately not built.** Confirmed
    live `%SYSTEM.Sharding` is a real, callable API (`EnableSharding`/`AssignShard`/`ListShards`/
    `Rebalance`/etc., not license-blocked like Mirroring) — but every meaningful operation
    (assigning a shard, rebalancing) only does something real against a genuine multi-node shard
    cluster, which this single-container discovery environment can't provide. Building a topology
    wizard here would mean shipping unverified code — the exact thing this session's audit
    (`doc/portal-functions.md`) was started to stop doing. Revisit with a real multi-node
    environment to test against.
14. **M13** — Connectivity & Servers + Deployment/Kits.
    **Status (2026-09-30): Servers done; Deployment/Kits excluded per user decision (2026-09-30) —
    out of scope, it's about installing/updating IRIS itself, not managing a running one.**
    - ✅ **Servers** (`%ZHCMP.Portal.Servers`, `/servers`) — SuperServer listener configurations
      (which protocols — ECP/Mirror/CSP/Sharding/etc. — each port+bind-address accepts), backed by
      `Security.Servers`, confirmed live via the real portal's own Servers page. Compound key
      (Port, BindAddress), same query-param detail pattern as Applications. Only List/Get verified
      live in this session — Create/Modify/Delete deliberately *not* exercised against the running
      instance's own listener (port 1972, the one this very session is connected through) to avoid
      self-disconnecting; trust the implementation by pattern-parity with the many other
      `Security.*` CRUD areas already verified this session, but flag this one for a real
      before-you-rely-on-it test.
    - ❌ **Machines** — no matching `Config.*`/`Security.*` class found; not built.

## 14. Open questions to resolve early and report back on (don't silently assume)

1. ~~Does the local Community Edition instance support mirroring at all?~~ **Resolved in Phase 0 —
   no.** Verified empirically: enabling `%Service_Mirror` on Community Edition 2026.1 fails with
   `ERROR #2099: Mirroring is unavailable for current license`. Mirror-feature development/testing
   (plan §7–§9, §12) requires a licensed instance (eval key or licensed container) — Community Edition
   alone is insufficient. See `doc/portal-inventory.md` Finding 1.
2. ~~Exact current class names for mirror configuration/status~~ **Resolved in Phase 0** — confirmed
   live against the installed version: detection via `%SYSTEM.Mirror.IsMember/IsPrimary/IsBackup/
   IsAsyncMember/MirrorName/GetStatus`; lifecycle via `SYS.Mirror.CreateNewMirrorSet/AddFailoverMember/
   JoinMirrorAsFailoverMember/JoinMirrorAsAsyncMember/Promote/RemoveMirrorConfiguration`; iris.cpf
   section CRUD via `Config.Mirrors`/`Config.MirrorMember`/`Config.MapMirrors`. See
   `doc/portal-inventory.md` "Open item carried forward".
3. Confirmed mechanism for "self-install onto a new node" — SSH+`iris session` is the working assumption
   above; confirm there isn't a cleaner IRIS-native remote-code-load path before committing to it.
   **Mostly resolved (2026-11-22)** — an IRIS-native path exists and was verified live in the 2-node lab:
   NODE1 used `%Net.HttpRequest` against NODE2's Atelier REST API (`PUT /api/atelier/v1/<ns>/doc/<cls>`
   + `POST .../action/compile`) and the pushed class ran on NODE2. No SSH/OS credential needed — see §15.4.
4. ~~Is the "one request at a time" limitation real?~~ **Resolved in Phase 0 — no, not as stated.**
   Empirically, 10 concurrent requests to the private web server completed in parallel (~0.10s total,
   not ~0.4s+). The CSP Gateway connection pool (`CSP.ini`) defaults to `Minimum_Server_Connections=3`/
   `Maximum_Session_Connections=6`, not 1. The real constraint is that the Community Edition license is
   `Concurrent User` type with only 8 total license units shared across *all* connection types
   (terminal/JDBC/ODBC/CSP/superserver) — a system-wide connection cap, not a per-request web-server
   throttle. Keep the defensive single-in-flight-request client (§13.3) regardless — cheap, and it also
   conserves license units — but don't design around "the web server serializes requests" as fact. See
   `doc/portal-inventory.md` Finding 2.
5. ~~Final naming: HCMP vs. IMHC~~ **Resolved** — product/app name is **HCMP**; the working directory
   stays `IMHC` (cosmetic, not worth renaming).

**Build sequencing decision (confirmed with user, 2026-09-28):** a licensed IRIS instance for mirror
testing is obtainable, but not yet in hand. Build order is: everything non-mirror first (M1–M3), mirror
baseline/self-install/auto-sync (M4–M6) last, once the licensed multi-node lab is available. M3's
detection dashboard can still be built and partially tested now (`%SYSTEM.Mirror.IsMember()` etc. work
fine on a non-mirrored instance, just returning "not a member") — only M4–M6's actual cross-node sync
behavior needs the licensed lab.

---

## 15. Licensed re-baseline (2026-11-22) — the new plan

Everything above was built and verified against **Community Edition 2026.1** (8 license units, no
mirroring). This section re-baselines on a **licensed** instance and replaces §13's remaining sequencing.

### 15.1 Environment (verified live)

- **IRIS for Health 2026.3 (Build 212U)**, Ubuntu 24.04 ARM64 container,
  `containers.intersystems.com/intersystems/irishealth:2026.3`.
- Key: *ISC Development — Advanced Server Enterprise, 1024 units, Concurrent User,
  Container(Ubuntu-ARM64)* (`lic/ISC Development_Keys_(2026)/YKD41-2 …`), mounted from `.iriskey/`
  (git-ignored). **Expires 2026-11-30** — every lab instance stops being licensed then.
- **No embedded web server any more** (`iris.cpf WebServer=0`, no `httpd/`): every node needs an external
  Web Gateway (`intersystems/webgateway:2026.3`). Config in `scripts/webgateway*/CSP.ini|CSP.conf`
  (routes `/` to IRIS as `CSPSystem`). Phase 0 Finding 2's "private web server" measurement no longer
  applies; the concurrency question is now the Gateway pool, not the license.
- **2-node mirror lab**: `scripts/lab-up.sh` → `hcmp-discovery` (NODE1, :52773) + `hcmp-node2`
  (NODE2, :52774), mirror `HCMPMIR`, HCMP installed on both. Local credentials `_SYSTEM` / `sys`.

### 15.2 What was verified this session

| Check | Result |
|---|---|
| All 60 GET endpoints (every area, incl. `%`-named resources/roles/services) | 60/60 → 200 |
| Write round-trips `tests/api/crud_test.py` (security, DB mount/dismount/compact, namespace, mappings, globals, SQL DDL/DML/explain, web apps, tasks, WQM, phone providers, report servers, LDAP) | 48/48, idempotent, on both nodes as primary |
| `%Service_Mirror` enable | OK (was `ERROR #2099` on Community) |
| Mirror create (NODE1) / join failover (NODE2) / failover on NODE1 stop / failback | all OK; HCMP `/mirror/status` reports roles + members correctly on both nodes |
| `$SYSTEM.Sharding.EnableSharding()` | OK |
| MFT (`%SYS.MFT.Connection.*`) and IntegratedML (`%SYS.ML.*Configuration`) classes | present (were "not found" in M11) |
| xDBC Error Log (`%SQL.Manager.Catalog:XdbcErrors`) | no longer hangs; needs a namespace arg (`<SUBSCRIPT>` without it) |
| Remote code load NODE1 → NODE2 via Atelier REST | OK (§14 Q3) |
| `%CSP.UI.Portal.*` page set 2026.3 vs 2026.1 inventory | identical (308 classes) |

**Bugs found and fixed this session** (all reloaded and re-verified on both nodes):
- `%ZHCMP.Portal.Mirror.Status`: member list always empty (passed 2 args to the 1-arg
  `SYS.Mirror:MemberStatusList`, failed silently). Now uses `CurrentRole`/`CurrentStatus`.
- `%ZHCMP.Portal.SQL.Execute`: any DDL/INSERT/UPDATE/DELETE crashed `<INVALID OREF>`, and runtime SQL
  errors (SQLCODE<0) were returned as an empty success. Now errors are reported and non-SELECTs return
  `rowCount`.
- `POST /databases/:name/mount` crashed without a JSON body.
- Every write endpoint returned `{"ok":0}` with **no reason**; new `Dispatch.Reply()` adds `error`
  (status text) and `apiClient.ts` shows it instead of raw JSON.
- `/licensing/key` `expirationDate` was a raw `$H` integer → ISO date.

**Not verified yet** (carry into M14): the SPA in a browser on the licensed instance, Servers CRUD (still
never exercised — §13 M13 caveat), Defragment/Truncate, certificate upload, OAuth2 edit, CSP session
end, process terminate, task run-now.

### 15.3 Gaps vs. the stock portal (new or newly unblocked)

1. **Database delete keeps `IRIS.DAT`** — HCMP only removes the `Config.Databases` entry; the real
   portal's delete dialog also deletes the file. Add an explicit, confirmed "also delete database file".
2. **Mirror management** — HCMP is read-only; the portal has `Mirror.Create`, `Mirror.Join(Failover|Async)`,
   `Mirror.Edit*`, `Mirror.Monitor` (+ add DB to mirror, promote, remove). Now buildable and testable.
3. **Encryption** (`EncryptionCreate/Database/Manage`) — ❌ in `doc/portal-functions.md`, never covered
   by M8–M13.
4. **MFT connections**, **IntegratedML configurations** — classes exist on this tier; build them.
5. **xDBC Error Log** — re-attempt (namespace-scoped).
6. **License key activation** (`Dialog.LicenseActivate`) — upload via the existing certificate upload
   pattern.
7. **Sharding** — now testable with the 2-node lab (M12 was blocked only by the lack of nodes).
8. **Interoperability + Health menus** — not in any inventory: ~148 `EnsPortal.*` pages
   (productions, message viewer, rules/DTL/BPL editors, credentials, default settings, PubSub, workflow,
   HL7/X12/ASTM schemas, DICOM…) plus `HS.*` Health pages (FHIR server config, Foundation namespace
   installer). `Ens.Config.DefaultSettings` and Interoperability **credentials** are also mirror-sync
   candidates (§6). Scope needs a decision (§15.6).

### 15.3a M15 status (unblocked parity) — done, verified live on a licensed 2026.3 instance

| Gap | Status | Notes (APIs confirmed live by reading the portal page classes) |
|---|---|---|
| 1. DB delete + file | done | `DELETE /databases/:name` with `{"deleteFile":true}` or `?deleteFile=1` -> `Config.Databases.Delete` + `SYS.Database.DeleteDatabase` (as `Dialog.DatabaseDelete`). Refused (reason in `error`) for system, mirrored, namespace-used, directory-sharing or remote DBs. Default stays config-only. UI: opt-in checkbox in the delete dialog. Mirrored refusal is code-only (no mirror in this lab). |
| 3. Encryption | done | `^EncryptionKey` routine (`$$Create/ActivateDB/DeactivateDB/Admin*/Key*/ActivateMK`), `$SYSTEM.Security.System`, `$$ConfigStart^DATABASE1`; key files only in `<mgr>/encryption/`; no key material/passwords in responses. KMIP startup mode and data-element (managed) key activation implemented but not exercised live. |
| 4. MFT | done | `%SYS.MFT.Connection.<Box/Dropbox/Kiteworks>` + `OAuth2.Client` via `CreateClient`; secrets write-only. Interactive "Get/Revoke access token" not built. |
| 4. IntegratedML | done | `%SYS.ML.*.Configuration:%Create`, `%SQLAlter`, `%Remove`, `%Get/SetSystemDefault`; token write-only. |
| 5. xDBC Error Log | done | namespace-scoped `NamespacesWithXdbcErrors`/`XdbcErrors` (no hang on this tier; probed in a JOB first) + `KillLastError*^%SYS.SQLSRV`; tested with a real JDBC error (`tests/api/JErr.java`). |
| 6. License activation | done | upload (Certificates pattern) -> `IsValidKey`/`CheckKeyForUpgrade` -> copy to `<mgr>/iris.key` + `%SYSTEM.License.Upgrade()`. Tested only by re-activating the already-active key. |

Tests: `tests/api/m15_test.py` (94 checks), `crud_test.py` still 48/48. Lab: `hcmp-m15` + `hcmp-m15-gw` (:52780).

### 15.4 Self-install mechanism (replaces the SSH plan in §9.4)

Use the target's **Atelier REST API** (`/api/atelier`, present on every IRIS with a Web Gateway):
1. Probe `GET http(s)://<node>/api/hcmp/health`; if 200, just register.
2. Else `PUT /api/atelier/v1/%SYS/doc/<HCMP class>.cls` for every class, `POST .../action/compile`,
   then call a bootstrap endpoint (or `%ZHCMP.Install.Setup` via a compiled helper) to create the web apps.
3. Frontend assets: Atelier can't write into `/usr/irissys/csp/hcmp`; serve the SPA **from IRIS** instead
   (bundle stored in a class XData/global, served by a small `%CSP.REST`/`%CSP.StreamServer` route) so the
   whole app is just classes. This also removes the `docker cp` step from `deploy-frontend.sh`.
4. Credentials needed: one IRIS account with `%Developer` + `%Admin_Secure` on the target (encrypted in
   `%ZHCMP.Data.Node`). No OS/SSH credential → the §9.4 dual-trust-boundary UI goes away.
Caveat: the target must have `/api/atelier` enabled; fall back to "install manually" if it is disabled.

### 15.5 Milestones (new order — licensed work first, keys expire 2026-11-30)

**Before 2026-11-30 (needs the licensed lab):**
- **M14 — Licensed regression baseline** (mostly done 2026-11-22): lab script, `tests/api/`, the five
  fixes above. Remaining: browser pass over every SPA page, the §15.2 "not verified yet" list, API suite
  against the backup (document what is refused there).
- **M16 — Full mirror management** (§15.6 Q2): create mirror, join failover/async, edit, add/remove
  mirrored DBs, promote, remove member/configuration, plus the full Mirror Monitor (latency, mirrored DB
  status, async members). Add a third container to the lab as async member. Finishes M3.
- **M4 — Node registry + baseline sync preview** on the lab.
- **M5 — Self-install via Atelier only** (§15.4, §15.6 Q3), including serving the SPA from IRIS.
  Drop the SSH/OS-credential parts of §9.
- **M6 — Auto-sync** + SSL cert file replication.
- **M17 — Sharding** (needs the 2 nodes).

**After expiry (works on `intersystems/irishealth-community`, no key):**
- **M15 — Unblocked parity**: §15.3 items 1, 3, 4, 5, 6 (DB file delete, Encryption, MFT, IntegratedML,
  xDBC, license activation UI). Encryption/MFT/ML availability on Community must be re-checked first.
- **M18 — Interoperability + Health, full parity** (§15.6 Q1): Phase-0-style inventory of the ~148
  `EnsPortal.*` pages + `HS.*` Health pages first (same introspection as `doc/portal-functions.md`),
  then build including the graphical BPL/DTL/rule and schema editors. Largest milestone by far — split
  it into sub-milestones after the inventory.
- **M7 — UX pass + hardening** (unchanged).

### 15.6 Decisions (user, 2026-11-22)

1. Interoperability/Health: **full parity**, including graphical editors.
2. Mirror: **full management** in HCMP, not read-only (supersedes §7 "read-only" and §13 M3 framing).
3. Self-install: **Atelier REST only**; no SSH fallback. If `/api/atelier` is disabled on a target, the
   UI tells the admin to install manually.
4. Licensing: **no new keys** — do the licensed work before 2026-11-30, then continue on Community.

### 15.7 License-gated menu (status: done, 2026-11-22)

`GET /license/features` (`%ZHCMP.Portal.Licensing.Features`, the one feature-name → check map: `%LMF.inc`
bits via `GetFeature(n)`; `mirror` = `NetworkEnabled()`, `ecp` = `MaxECPServers()>0`, since mirroring has
no bit) is fetched once after login (`lib/license.tsx`). Nav leaves carry `requires?: FeatureName`
(`components/Sidebar.tsx`); unlicensed leaves render disabled (`aria-disabled`, focusable, tooltip "Non
incluso nella licenza: <feature>") and `AppShell` shows a "not licensed" callout on a direct URL. Gated
today: Mirror → Status (`mirror`), ECP App/Data Servers (`ecp`). New entries (M16 mirror management, M15
IntegratedML, sharding, interoperability, health/FHIR) only need a `requires` value. Top bar shows
product + expiry, red when the key is invalid or expires in ≤14 days. Verified on Enterprise (crud 48/48)
and Community (mirror/ecp/sharding/fhir off, crud 48/48); gating logic unit-checked by
`frontend/scripts/license-gate.test.mjs`; API by `tests/api/license_test.py`. Not browser-tested.

**Review note (2026-11-22):** bit 5 `healthShare` is *false* on the IRIS for Health Enterprise key and *true*
on Community — it means the HealthShare product, not "IRIS for Health". Gate the future Health/FHIR menu
(M18) on `fhir` + presence of the `HSLIB` namespace, never on `healthShare`. UI rendering of the disabled
entries/badge verified in Chrome on both editions (2026-11-22); search and the Home mirror card are gated too.

### 15.8 M16 status — full mirror management (2026-11-22)

**Built.** Backend `%ZHCMP.Portal.Mirror` (read: `Monitor`, `Settings`, `Databases`) + new `%ZHCMP.Portal.MirrorAdmin`
(write); REST block `<!-- M16 mirror management -->` in `%ZHCMP.REST.Dispatch`:
`GET /mirror/monitor`, `GET|PUT /mirror/config`, `GET|POST /mirror/databases`, `POST /mirror/databases/remove`,
`POST /mirror/create`, `/mirror/join/failover`, `/mirror/join/async`, `/mirror/promote`, `/mirror/demote`,
`/mirror/members/remove`, `/mirror/remove`. Promote, demote, remove DB / member / configuration return 400
unless the body has `confirm: true`; the SPA (`pages/MirrorManage.tsx`, Mirror → Monitor / Setup) sends it only
from a confirmation Modal. Lab: third node `hcmp-node3` (:52775, `scripts/webgateway-node3`, started by `lab-up.sh`, not mirrored by the script).

**Confirmed live (2026.3), by introspecting `%CSP.UI.Portal.Mirror.*` / `%CSP.UI.System.Mirror` / `%Api.Admin.Endpoints.*`:**
- Queries `SYS.Mirror:MemberStatusList(mirror)`, `MirroredDatabaseList`, `MissingMirroredDatabases(mirror)`,
  `AsyncMemberList` (primary), `MirrorTrackedByAsyncMember` (async), `PendingNewMembers`.
- Create/join: `SYS.Mirror.CreateNewMirrorSet` / `JoinMirrorAsFailoverMember`; async join uses
  `SYS.Mirror.JoinMirrorAsAsyncMember` (the portal uses `SYS.MirrorConfiguration.RetrieveMirrorConfig` + `CreateNewShadow`; the wrapper worked).
- Add DB: primary `SYS.MirrorConfiguration.AddDatabaseToMirrorSet(dir, mirrorDBName)` (not `SYS.Mirror.AddDatabase`);
  the backup then lists it in `MissingMirroredDatabases`; on the backup the DB is created with
  `SYS.Database.CreateDatabase(..., mirrorDBName, mirrorSetName)` + `Config.Databases.Create` + `SYS.Mirror.CatchupDB($lb(SFN))`
  and settles at `Dejournaling` / latency `Caught up` (the backup's steady state, not `Normal`).
  Remove: `SYS.Mirror.RemoveMirroredDatabase` on each member (backup keeps listing it as missing until the primary removes it).
  A removed mirror DB's directory cannot be re-added as a copy — a fresh directory is needed.
- Edit: `Config.Mirrors.Modify` / `Config.MirrorMember.Modify`. Promote `SYS.MirrorConfiguration.PromoteToFailoverMember("",.down,"",0,vip)` with
  both failovers healthy succeeds and demotes the old backup to DR async; demote `DemoteToAsyncMember("")`; both exercised (node3 up and back, NODE2 restored).
- Leave mirror: `SYS.MirrorConfiguration.RemoveMirrorConfiguration(deleteDBs, 1|2, cleanSSL)` on node3, then re-join.
- `$SYSTEM.Mirror.MirrorName()` is empty on an async member; `Config.Mirrors.GetMirrorName()` works.

**Not verified / skipped:** `POST /mirror/members/remove` (`Config.MapMirrors.Delete`, as the portal's FailoverRemoveOthers) —
code path only, not run (it would break the lab's backup); SSL/TLS mirrors, arbiter, VIP, authorize pending members / DN updates
(`PendingNewMembers` is listed read-only), connect/disconnect (`StartMirror`/`StopMirror`), no-failover flag, primary-side removal of an async
member (an async leaves via its own Remove), DR→reporting type change side effects. The SPA pages compile (`npm run build`) and are deployed but were
not exercised in a browser. Tests: `python3 -I tests/api/mirror_test.py` (39 checks), `crud_test.py` still 48/48.

### 15.9 Wave 1 verification (2026-11-22, main session)

All three branches (license menu, M16, M15) re-tested by the main session before merging into `dev`,
then the merged `dev` re-tested on the 3-node lab: crud 48/48, mirror 39/39, license PASS (lab);
m15 94/94 on a fresh licensed instance (needs `HCMP_CONTAINER` = the instance behind `HCMP_BASE`).
Browser-checked: license gating (Community + Enterprise), Mirror Monitor/Setup, Encryption, MFT,
IntegratedML, xDBC, Licensing, DB delete modal. Fixed during review: license search/Home gating,
expired-key badge, raw mirror status flags, `Licensing.Features` name clash (M15 → `ReductionFeatures`),
mirror + IntegratedML leaves gated. Open follow-ups:
- DB delete with `deleteFile` removes `IRIS.DAT` but leaves the directory (with `stream/`) behind.
- Mirror role/status strings come back localized (Italian browser → "Primario", "Rilevati") inside an
  English UI; decide on UI language (localize the SPA, or force English server-side).
- `POST /mirror/members/remove` is exposed as a "Remove" button but never exercised live.
- System databases still show a Delete button (refused server-side, but should be hidden/disabled).
- No HCMP-specific authorization yet (§10 `%HCMP_Admin`): any IRIS login with portal rights can
  run mirror topology / encryption / license actions.

### 15.10 M4 status — node registry + baseline mirror-config sync (2026-11-22)

**Built.** `%ZHCMP.Portal.Nodes` (registry, test connection, suggestions), `%ZHCMP.Portal.Sync` (settings, inventory,
preview, apply, import), `%ZHCMP.Util.Secrets` (password encryption); routes in block `<!-- M4 node registry + sync -->`
(`/nodes[/:id|/suggestions|/:id/test]`, `/sync/settings|inventory|preview|apply|import|audit`), all `%Admin_Secure:USE`.
SPA: Mirror -> Nodes, Mirror -> Config Sync (both `requires: 'mirror'`).
- **Passwords**: AES-256-CBC (`$SYSTEM.Encryption`), random IV, key in `<mgr>/hcmp-node.key` (chmod 600, node-local, not in
  the DB). Chosen over managed-key/data-element encryption, which needs an activated key. Write-only: no endpoint, error or audit text returns it.
- **Installed** = `GET /api/hcmp/health` answers; `%ZHCMP.Portal.Nodes.InstallHook` is the (no-op) M5 hook; state `NeedsInstall` when the gateway answers but HCMP does not.
- **Toggle** `KeepMirrorConfigInSync`: enabling needs `confirm:true` (UI: blocking Modal with the product-owner wording) and the primary. Ongoing auto-sync is M6; the flag itself does not yet replicate anything.
- **Inventory** (export via `Security.*.Export` / `%SYS.Task.ExportTasks` XML; `Config.*` properties as JSON for databases, namespaces, mappings;
  `Ens.Config.DefaultSettings.%Export` per Interoperability namespace). Hash = SHA-1 of the payload minus: users: timestamps, last-modified info,
  Password/Salt/hash algorithm/work factor/HOTPKey (per-node random, so a password change alone is NOT detected); web apps: `Path`
  (kept as the member's own on overwrite); tasks: JobGUID, Last*, Suspended; databases: Directory/StreamLocation; all: `Version`, `EscalationOnly=false`.
  Out of scope: `IRIS*`, remote and mirrored databases, `%SYS` mappings, `HS.*` tasks (runtime state in Settings), mirror topology, journal/startup, keys, license.
  On the wire: the primary asks members for hashes only (`?payload=0`); apply sends payloads primary -> member. Users travel as IRIS's own export
  (password hash + salt + HOTP key, never plaintext); SSL configs without the private-key password; X.509 without private keys.
- **Preview/apply**: per item x node `missing | different | identical`; missing pre-ticked, different not. Payloads are re-exported at apply time; the member refuses imports when it is the primary; each item is re-hashed after import and audited on both sides (`category=sync`).
- **SSL**: cert/key/CA files are not copied (M6). IRIS refuses an SSL config whose file is missing (ERROR #5012), so such references are dropped on import and reported as a warning; the preview flags differing/missing files.
- Confirmed live: `Security.*.Import` overwrites an existing object; `ImportTasks` adds (so an existing task of that name is deleted first); the Import methods print to the current device, corrupting the HTTP reply unless run against `/dev/null`.

**Tests.** `python3 -I tests/api/sync_test.py` 69/69 (3-node lab), `crud_test.py` 48/48, `mirror_test.py` 39/39.
**Not verified:** SPA in a browser (build only); Interoperability default settings (no Interoperability namespace in the lab); https nodes; X.509 apply; overwriting a task whose import then fails loses the old task.

### 15.11 M5 status - self-install via Atelier (2026-11-22)

Done, verified live on two fresh 2026.3 containers (`hcmp-m5a` source, `hcmp-m5b` bare target, each behind its own Web Gateway).
- **SPA served from IRIS.** `scripts/deploy-frontend.sh` builds `frontend/dist`, `scripts/gen-assets.py` turns it into the generated class
  `%ZHCMP.Web.Assets` (a `Manifest` XData + one base64 XData per file; chosen because a class is the only thing Atelier can push, it
  compiles into the code database, and needs no installer global), and loads it with `iris session`. `%ZHCMP.REST.Static`
  (`%CSP.REST`, DispatchClass of the `/hcmp` web app) decodes and serves it: Content-Type by extension, `immutable` 1-year cache for
  `assets/*`, `no-cache` for everything else, `index.html` fallback (so `/hcmp/` and `/hcmp/index.html` both work). Byte-identical to
  `dist` (md5 checked). The app is `AutheEnabled=64` with `MatchRoles=":%DB_IRISSYS"` - without that role the unauthenticated user gets
  a bare 403 (the old "DispatchClass breaks unauthenticated access" problem was exactly that). No csp-directory files any more.
- **`%ZHCMP.Install.Remote`**: `Probe(baseUrl,user,password,.info)` and `Install(baseUrl,user,password,.log)` (stable signatures for M4).
  Calls used: `GET /api/atelier/`, `GET /api/hcmp/health`, `PUT /api/atelier/v1/%25SYS/doc/<class>.cls?ignoreConflict=1`
  (`{"enc":false,"content":[lines]}`), `POST .../%25SYS/action/compile` (all names), `POST .../%25SYS/action/query`
  `SELECT %ZHCMP.Install_SetupProc()` (Atelier has no execute call; `%ZHCMP.Install.SetupProc` is a `[SqlProc]` wrapper of `Setup()`),
  then polls `/health` (60 s). Class source comes from the local instance (`%Compiler.UDL.TextServices.GetTextAsStream`), every
  `HCMP.*` class incl. `%ZHCMP.Web.Assets` if generated. Auth is a proactive Basic header (the gateway sends no challenge). Install of
  48 classes takes ~2 s; re-install = upgrade. `/health` now also returns `hcmpVersion` (`%ZHCMP.Install` `Version` parameter).
- **Privileges actually required on the target** (tested with throwaway users): `%Developer` alone -> upload refused ("mapped from a
  database that you do not have write permission on"); `%Developer` + `%DB_IRISSYS` -> upload+compile OK but `Setup` fails with
  `#822 Access Denied`; `%Developer` + `%Admin_Secure` -> full install OK; `%Admin_Secure` alone -> 401 on `/api/atelier`.
  So: `%Developer` + `%Admin_Secure`.
- **Errors**: Atelier app disabled -> "install HCMP manually"; wrong password / no Atelier access -> "Authentication failed ...";
  missing privileges -> "Missing privileges ... needs %Developer, %Admin_Secure"; compile errors surface the first `ERROR #` line.
- **REST**: `POST /api/hcmp/install/probe` -> `{info:{reachable,authenticated,atelier,installed,version,instance,iris}}`;
  `POST /api/hcmp/install/remote` -> `{log:[...]}` (400 + `error` on failure). Body `{baseUrl,user,password}`; password is never
  echoed or logged. SPA: Mirror > "Install on node" (`/mirror/install`, `requires: 'mirror'`).
- Tests: `python3 -I tests/api/install_test.py` 13/13 (needs `hcmp-m5a` :52792 + `hcmp-m5b` :52793); `crud_test.py` 48/48 on both the
  source (after the new deploy script) and the freshly installed target.
- Not verified: the SPA panel in a browser (only `npm run build`); https targets (a default `HCMP.Client` SSL config is created
  but never exercised); a very large install through a gateway with a short response timeout (the call is synchronous, ~2 s here);
  the UI shows only the error on failure, not the partial step log.

### 15.12 M6 status - ongoing auto-sync + SSL file replication + sync edge cases (2026-11-22)

**Built.** `%ZHCMP.Portal.AutoSync` (engine, status, push hook target, settings/registry replication), `%ZHCMP.Task.AutoSync`
(`%SYS.Task.Definition`), extensions in `%ZHCMP.Portal.Sync`, one `OnPostHTTP` hook in `%ZHCMP.REST.Dispatch`, SPA panel in
Mirror -> Config Sync. New routes (all `%Admin_Secure:USE`): `GET /sync/auto/status`, `PUT /sync/auto/interval {seconds}`,
`POST /sync/auto/run` (Sync now, 202, background), `POST /sync/hcmp-config` (node-to-node). `GET /sync/settings` now carries `autoSync`.

**Auto-sync rules (decisions).**
- While `KeepMirrorConfigInSync` is on, the PRIMARY re-runs the M4 preview against every registered node in state Ready and applies every
  *missing or different* item **without confirmation** (the confirmation is the one-off Modal when the flag is switched on).
  Enabling also starts a first run immediately. Nodes that are not Ready are re-tested (quietly) at the start of each run.
- **Deletions are synced (supersedes the earlier "never deletes").** The primary remembers per member which keys it synced (applied, or found
  identical): `^%ZHCMP.Sync("synced", nodeId, <category|KEY>) = hash` (on the primary only; empty after an upgrade or a failover, so nothing is
  deleted until it has been built up again; forgotten with the node's registry row). A key in that list that is gone from the primary
  (checked against the primary's key lists, never against exports) and still on the member shows as **"deleted on primary"** in the preview and is
  deleted on the member: automatically by auto-sync, selectable (not pre-ticked) in the manual preview. Objects only the member has were never
  synced from here: still reported as "extra on member", never deleted. Deletions run after the applies in REVERSE dependency order (interop,
  tasks, web apps, mappings, namespaces, databases, x509, ssl, users, roles, resources). Per category: database = configuration entry only (IRIS.DAT
  stays; refused while a namespace still uses it); namespace = `Namespaces.Delete` with `removeDependents` (its web apps, `%EnsRole_*_<NS>`);
  the others their normal delete. Never deleted (checked again on the member): `%` objects (except `%EnsRole_*`), IRIS-supplied users, system
  databases/namespaces (incl. USER, HS*), `/csp/sys*`, `/api/hcmp*`, HCMP's own objects (HCMP database/namespace, `%ALL`, `%DB_HCMP`, `HCMP_Service`) and
  mirrored databases. Every deletion is audited like an apply (primary: `... ok (deleted (gone from the primary))`, member: `received ...`).
- **Pending (waiting for a database).** An item that needs a database (namespace -> globals/routines/temp DB; mapping -> its database and
  namespace) or a namespace (web app, task, interop item, mapping) that is not on the member is not applied and not counted as failed: status
  **"pending"** with the reason ("waiting for database ZTFHIR on NODE2 ..."), retried at every cycle, transitively (a web app of a waiting namespace
  waits too). Typical case: a database mirrored on the primary and not yet copied to the member (config sync never syncs mirrored databases; the
  inventory of a member that has it reports the "mirrored" marker, which counts as present). A plain missing database is synced first in the same
  run (ORDER); only if its apply fails do its dependents wait (each import item carries `deps`, checked on the member when it is reached). Shown
  in `/sync/auto/status` (`pending`: per node count + items with reason, also `lastRun.nodes[].pending`) and in Mirror -> Config sync.
- **Interoperability.** The namespace item carries `interop` (`EnsembleMgr.IsEnsembleNamespace`, part of its hash); after the namespace exists on the
  member, an interop namespace there that is not enabled yet is enabled with `Interop.Util:Enable` (device to /dev/null). Gated like any item that needs
  its databases. Enabling creates `/csp/healthshare/<ns>...` and `%EnsRole_*_<NS>` on the member; the synced web apps/roles then compare identical
  or are applied over them (host-specific differences are covered by the existing noop guard).
- **Task.** Task `HCMP Auto Sync` (class `%ZHCMP.Task.AutoSync`, `%SYS`, RunAsUser `_SYSTEM`) is created when the flag is enabled, suspended
  when disabled; it exists on **every** member and does nothing unless the local role is Primary and the flag is on. Task Manager's floor is
  one minute, so it fires every minute and loops inside the minute; the interval (`%ZHCMP.Data.Settings.AutoSyncIntervalSeconds`, default 60,
  minimum 10, editable in the UI) is honoured by a due-check on the last start. The task is excluded from the sync inventory (`TaskClass NOT LIKE 'HCMP.%'`).
- **Push hook.** `%ZHCMP.REST.Dispatch:OnPostHTTP` (one method): after a non-GET request with a 2xx status whose first path segment is
  users, roles, resources, applications, ssl-configs, certificates, x509-credentials, namespaces, databases, mappings or tasks it calls
  `AutoSync.Kick()`. Kick is a no-op unless flag on + primary, sets `^%ZHCMP.AutoSync("pending")` and `JOB`s `Worker()` unless one is alive
  (lock `^%ZHCMP.AutoSync("worker")`). The worker waits 2 s (a burst of writes = one run), clears `pending`, runs, and loops while `pending` is set
  again; if a run is already in progress it retries (max 12 x 5 s). Never blocks or throws into the HTTP request. Measured: push to both members within ~20 s end to end.
- **Concurrency.** `Run()` takes `^%ZHCMP.AutoSync("run")` with timeout 0: two runs never overlap (task vs worker vs Sync now). Each run stores
  `{startUTC,endUTC,trigger,ok,applied,failed,nodes[{applied,failed,extra,extraItems,errors}],errors}` in `Settings.LastAutoRun` (node-local) and writes an
  audit row (`category=sync`) when something was applied or failed. A "different" item that still differs right after our own apply (host-specific field) is remembered
  in `^%ZHCMP.AutoSync("noop")` and not re-applied every cycle until the primary's hash changes.
- **Failover / who follows whom.** `%SYS` is not mirrored, so HCMP's own settings are replicated as part of each run (`PushConfig`, only when a signature changed;
  forced when the flag is switched off, so a stale "on" cannot wake a member up after a later failover): the flag, the interval, and the **node registry**
  (hostname, port, https, SSL config, user, member name, password). Registry passwords are decrypted on the primary and sent inside the same authenticated
  node-to-node request as every other payload; the member **re-encrypts them with its own `<mgr>/hcmp-node.key`**; the key never leaves a node. (Use an https node
  entry in production: on plain http that password crosses the wire in clear, exactly like the Basic credentials of the channel itself.) A member never registers itself
  (row with its own `MirrorMemberName` skipped) and keeps rows it already had. Not replicated: last-run summary, bookkeeping, node state. After a failover the new
  primary's task (already created and enabled by the replicated flag) starts acting as soon as its role is Primary. Limitation: the registry the old primary shipped has no row
  for the old primary itself (a node does not register itself), so the new primary does not push to it until that node is registered on it (Mirror -> Nodes).
- Excluded as in M4: mirror topology, journal/startup/memory, encryption keys, license; plus `HCMP.*` tasks and `IRIS*`/mirrored databases.

**SSL/TLS files.** For an `sslconfig` item the primary adds `files[]` = `{field, path, name, exists, sha1, inCerts, data(base64)}` for CertificateFile / PrivateKeyFile / CAFile
(<= 2 MB each) plus `needsPassword`. That is everything that crosses the wire for the files, inside `/sync/import` (authenticated, same channel as the other payloads); contents are never logged
or audited (the audit/result text only has file names, "copied ... to mgr/certs", and the original path when it was outside `mgr/certs`). The member: creates `<mgr>/certs`, restricts the name to
`[A-Za-z0-9._-]` (no directory part; a hostile name is refused), writes the bytes, **re-hashes** and fails the item on mismatch, `chmod 600` the private key / `644` the others, rewrites the
paths in the imported config to `<mgr>/certs/<name>`, imports. A different file of the same name already in `mgr/certs` is **kept** as `<name>.replaced-<UTC>` (mode 600) before being replaced.
Content hash = config XML with paths reduced to file names + the files' SHA-1s, so a changed certificate counts as "different" (found by the poll even when changed outside HCMP).
Private-key passwords are still never exported; if the config has one the result warns "re-enter it on this member".

**Edge-case rules (baseline apply and auto-sync use the same code).**
- **Tasks by ID.** `ExportTasks/ImportTasks` do not carry the task ID; `ImportTasks` always takes the next ID (confirmed live). The primary's ID wins: the item carries `taskId`, the ID is part of the
  task hash, and the member places the task with the system counter `^SYS("Task","TaskD")` set to `id-1` for the import (restored to max(old,id)), under a lock. A *different* task sitting on that ID is moved
  (export, delete, re-import -> fresh ID; schedule, suspended flag and settings travel in the export) and the result says `member task #12 'X' moved to new ID #N`. A task with the same name on another
  ID is replaced and re-created on the primary's ID. Product-internal `HS.*` tasks are never moved (item fails). On any failure everything is put back at the original IDs (backup exports) and the item fails with the error.
- **Databases by name.** Same name, **different directory** and the item differs -> the member's database is renamed `NAME_LOCAL` (next free `_LOCAL2`...) with `Config.Databases.Rename`, which also re-points the
  namespaces and mappings that used it (confirmed live); directory and data are untouched; then the primary's database is created under the original name at the primary's directory (M4 rule). Same name and same directory = same
  database (config updated in place). Refused with a conflict error, nothing touched: `IRIS*` system databases, mirrored databases, and a primary directory already used by a *different* member database (any name). A rename is rolled back if the create fails.
  Decision: a same-name database whose config *hash is identical* is left alone even if its directory differs (directory is excluded from the hash because hosts differ); the rename only happens when the item would be applied anyway.
- **Preview** shows explicit `actions` per item x node (task moves, database rename with the namespaces/mappings list, different-case twins); the apply result carries `info`; both sides audit it (`sent`/`received` rows include the info text).
- **Case.** IRIS names are case-insensitive: primary and member objects are matched case-insensitively (resource, role, user, SSL, X.509, database, namespace, web app). A different-case twin is "different"; IRIS refuses
  `Security.*.Import` over it ("already exists with a different case"), so the item fails with that message and nothing is duplicated or touched: rename one side.
- **References.** Web app whose namespace is missing on the member: refused with "namespace X does not exist ... sync the namespace first". Role->missing resource, namespace->missing DB, mapping->missing DB: IRIS itself refuses with a clear error (verified live); the full chain in apply order works.
  Web app existing with another namespace: overwritten with the primary's namespace, the member keeps its own physical `Path`. User with different roles: roles replaced by the primary's (password hash is not compared).
- **Partial failure.** Items are independent and applied in dependency order; each result is reported per item; earlier items are not rolled back (no cross-item transaction), only the in-item rollbacks above (task, database rename). A failed item leaves the member as it was.
- **Node unreachable / not Ready:** preview marks it skipped with the reason; apply fails its items at once ("node is not Ready") instead of waiting on a dead host; auto-sync re-tests non-Ready nodes each run.
- **Target becomes primary / two primaries.** Members refuse `/sync/import` and `/sync/hcmp-config` while they are the primary; the primary re-checks its own role before each node and aborts the rest with per-item errors if demoted. Mirror arbitration guarantees one primary; the old primary coming back is a Backup and does nothing.

**Tests (3-node lab).** `python3 -I tests/api/autosync_test.py` 55 checks incl. a real failover (stop NODE1 -> NODE2 primary, its auto-sync pushes a new object to NODE3, NODE1 back as Backup and caught up, stop NODE2 -> NODE1 primary again, NODE2 back as Backup;
`AUTOSYNC_NO_FAILOVER=1` = 44 checks, 44/44; the full run was 53/55 twice, the only failures being a stale last-run on NODE2 from the previous run's failover, fixed in the test), `python3 -I tests/api/sync_edge_test.py` 47/47,
`sync_test.py` 69/69, `crud_test.py` 48/48, `mirror_test.py` 39/39, `npm run build` OK. Lab left as: NODE1 primary, NODE2 Backup, NODE3 Async, flag off, task `HCMP Auto Sync` suspended on all three, no ZAuto* objects/files/registry rows.
**Incident to remember:** a test cleanup that `rm -rf`'d the directory of a still-mounted (config-deleted) database froze all three Write Daemons ("Error opening volume to write block 2"); recovery needed container restarts and, on NODE2, `^STURECOV` (dismount the zauto DBs, reset journal restore). Tests now delete databases with `deleteFile=1` and only remove directories that hold no `IRIS.DAT`.
**Not verified:** the SPA panel in a browser (build + deploy only); https registry nodes; concurrent task creation by another process during the task-ID counter trick (guarded by a lock only against HCMP itself); a primary demoted in the middle of an apply (code path present, not provoked); X.509 and Interoperability items.

### 15.13 M17 status - sharding (2026-11-22)

Done, verified live on two fresh 2026.3 containers (`hcmp-sh1` :52794, `hcmp-sh2` :52795, each behind its own Web Gateway). Supersedes
the "not built" note of §13 M12. **Node-level** sharding only (the 2026.3 portal has `Sharding.NodelevelConfig`; the namespace-level
`AssignShard` wizard is legacy and not built). Not built: mirrored clusters (`InitializeMirrored`/`AttachAsMirroredNode`), compute nodes
(`AttachAsComputeNode` failed in the lab with `ERROR #5002 ... %BigData.SQMMessaging cliclose` after registering the node on sh1, so it is not offered).
- Backend `%ZHCMP.Portal.Sharding`, routes block `<!-- M17 sharding -->` (all `%Admin_Secure:USE` via `SyncAllowed`):
  `GET /sharding/status`, `POST /sharding/enable|initialize|attach|detach|verify|rebalance`, `GET|PUT /sharding/settings`,
  `GET /sharding/tables`, `GET /sharding/table-details?name=`. Every call except `status` returns `400 {"error":"...Sharding is not available with the
  current license"}` without license bit 18 (`$$Sharding^%SYS.LICENSE()`, the portal's check); `status` answers `{licensed:false}`.
- Calls (portal page -> API): Dialog.Enable -> `$SYSTEM.Sharding.EnableSharding(maxConn,1)`; Dialog.Configure -> `$SYSTEM.Cluster.Initialize(ns,master,"",host)` /
  `AttachAsDataNode(url,host)`; NodelevelConfig -> `$SYSTEM.Cluster.ClusterNamespace/GetMetadata/ListNodes`, `$SYSTEM.Sharding.VerifyShards`, `%SQL.Manager.Catalog:ListShards|ShardedTables`;
  Dialog.Rebalance -> `$SYSTEM.Sharding.Rebalance` (run in a `JOB`, like the portal's ShardRebalance task) + `CheckRebalanceProgress`; Dialog.Settings ->
  `$SYSTEM.Sharding.Get/SetOption` (AutoVerify, DropIgnoreError, MasterIPAddress, ConnectTimeout, MirrorConnectAttempts); Dialog.TableDetails -> `%SQL.Manager.Catalog:ShardTableDataDistribution`.
  Detach (not on the node-level portal page) = `$SYSTEM.Cluster.Detach()`.
- Facts confirmed live: **enable needs an instance restart, and Initialize/Attach need another** (IRIS then reports `ERROR #9378 requires restart`; the API
  turns that into `ok:true, restartRequired:true, warning`). `Detach()` acts on the *local* instance (call it on the node that leaves; node 1 is refused). With
  sharded tables a detached node is only "pending removal" (ListNodes prints `[2**]`) until `Rebalance` on node 1 moves its buckets; then it is gone. Catalog queries and
  `Rebalance` must run in the cluster namespace. Rebalance state is `^%ZHCMP.Sharding("rebalance")` (in %SYS) + `CheckRebalanceProgress`; a dead job reads as `terminated`.
- SPA: System Administration > Configuration > Sharding (`/sharding`, `requires: 'sharding'`, greyed out + route-guarded on Community). Detach asks in a Modal and sends `confirm:true`.
- Tests: `python3 -I tests/api/sharding_test.py` 35/35 on a fresh lab (enable, restart, initialize, attach, 2 nodes healthy, 100 rows split across both shards, rebalance, verify,
  detach refused without confirm / with it, rebalance completes the removal, all rows on shard 1); `crud_test.py` 48/48 on sh1; `npm run build` OK. Community 2026.3:
  `/license/features` `sharding:false`, all sharding calls return the clean license error.
- Not verified: the SPA page in a browser (build only); mirrored clusters; compute nodes; rebalancing with a time limit that expires; clusters of 3+ nodes.

### 15.14 Decisions on the wave-1 follow-ups (user, 2026-11-22)

1. **Language**: force English server-side (mirror roles/statuses and any other IRIS-localized text
   returned by the API must be English regardless of the browser's Accept-Language).
2. **Remove mirror member**: must be exercised live (on a throwaway mirror, not the main lab).
3. **DB delete with file**: also remove the database directory when it is left empty/only `stream/`.
4. **System databases**: hide the Delete button for them.
5. **Authorization**: build what is needed — dedicated HCMP resource(s)/role(s) (plan §10, e.g.
   `%HCMP_Admin`), enforced centrally on the REST API, documented, reflected in the UI.
Scheduled as wave 3b, after the sharding agent frees its two containers (8 GB Docker limit).

### 15.15 Sync edge cases + single-XML installer (user, 2026-11-22)

- **Sync edge cases** (handed to the M6 agent, it owns Sync.cls): the primary's identity wins on
  members — a member task with the same %SYS.Task ID but different content moves to a new ID; a member
  database config with the same name but a different definition is renamed (NAME_LOCAL…, namespaces and
  mappings re-pointed, data untouched); mirrored/system DBs are reported, never renamed. Shown in the
  preview, audited, plus a general edge-case audit (ordering, partial failure, case, failover mid-apply).
- **Installer** (wave 3c): ONE XML file, built by a script from the repo (`dist/HCMP.xml`), loaded with
  `$SYSTEM.OBJ.Load("HCMP.xml","ck")` in %SYS on a bare instance, creates everything: all HCMP classes,
  the SPA assets class, web applications, roles/resources (incl. the §15.14 authorization model), the
  auto-sync task definition (suspended), directories/files on the filesystem (`<mgr>/certs`, the node
  key) — via a compile-time projection or an explicit `%ZHCMP.Install` run step embedded in the XML — and
  is idempotent (re-load = upgrade, keeps data/settings). `Install.Remote` must install from the same
  artifact (same class set), so manual and remote installs can't drift.

### 15.16 Wave 3b status — the five §15.14 decisions (2026-11-22)

Built and verified live on two fresh 2026.3 containers (`hcmp-fx1`/`hcmp-fx2`, a throwaway 2-node mirror `FXMIR`).

1. **English server-side — done.** `%CSP.REST` calls `%response.MatchLanguage()` (from Accept-Language) in `Page` *before*
   `OnPreDispatch`; `%ZHCMP.REST.Dispatch:OnPreDispatch` then sets `%response.Language`, `%session.Language` = `en` and
   `%MessageDictionary.SetSessionLanguage("en")` — the one place. `tests/api/lang_test.py`: monitor, status-text errors (unknown user/role/task),
   audit events, mirror status under `it-IT`/`de-DE`/`fr-FR` all English; the same test fails on the old code (Italian "Primario/Attivo",
   "ERRORE #838: L'utente ... non esiste", French "Principal/Actif").
2. **Remove mirror member — exercised, hardened.** The portal's `Dialog.FailoverRemoveOthers.SaveData` is exactly
   `Config.MapMirrors.Delete(mirror, member)` (so the old call was right), and it also removes an async member from the primary
   (confirmed live both ways). What it does NOT do: the removed instance keeps its own mirror config (role `Unknown`/`Restart`)
   until `RemoveMirrorConfiguration` runs on it. Fixed: `RemoveMember` now applies the portal's rules (failover member only; a backup
   may not remove a failover member; not itself; member must exist) and reports `removedMemberNeedsCleanup`; the SPA offers Remove
   for async rows too with the cleanup hint; `Mirror.QueryRows` no longer 500s on an orphaned member. Also fixed: a primary left
   alone stays Primary/Active (checked). `tests/api/mirror_remove_test.py` (19 checks, destructive, opt-in): guards, remove backup,
   cleanup, re-join as async, async refusals, remove async from the primary, cleanup, re-join as failover (restores the start state).
3. **DB delete with file removes the directory — done.** After `SYS.Database.DeleteDatabase`, `Databases.RemoveEmptyDirectory` removes
   the directory when it holds nothing but an empty `stream/`; anything else keeps it and the reply carries `directoryKept` (reason).
   Tested in `m15_test.py` (empty -> gone, directory with a foreign file -> kept + reported).
4. **System databases — done.** `SYS.Database.IsSystemDB(dir)` is IRIS's own signal (what the portal page uses) but flags only the seven
   `IRIS*` databases; ENSLIB/HSLIB/HSSYS/HSCUSTOM/HSSYSLOCALTEMP return 0, so those five are a hardcoded second list
   (`Databases.IsSystem`, marked `shortcut:`). `GET /databases[/:name]` return `system`; the SPA hides Delete (`CrudListPage.canDelete`);
   `DELETE` now refuses a system DB even without `deleteFile`.
5. **Authorization — done.** `%ZHCMP.REST.Authz` (one policy table, default-deny for unmapped writes, GET default `HCMP_View`), enforced in
   `OnPreDispatch`; resources `HCMP_View/Operate/Security/Config/Mirror`, roles `HCMP_Viewer/Operator/Administrator` created by
   `Install.SetupSecurity`; `GET /me`; SPA `needs` on nav leaves, `CrudListPage` and write buttons. `%`-prefixed user names are accepted by
   IRIS but `HCMP_*` was chosen. Ad-hoc `SyncAllowed()` removed. Node-to-node routes need `HCMP_Mirror` on the member's account
   ("Test connection" says so when it lacks it). Full model, route table, caveats: `doc/authorization.md`.
   Review fix (live-found): roles that carried IRIS resources still got EMPTY lists (SQLCODE -99 on class queries, swallowed). Now the API app has
   `MatchRoles=":%All"`, the HCMP gate evaluates the caller's own roles, and SQL/globals/classes/routines drop the app role (caller's own
   IRIS rights apply, clean 4xx otherwise; `Dispatch.Http500` maps <PROTECT> to 403); roles hold only HCMP_* resources; `/tasks` writes need
   HCMP_Security. `tests/api/authz_test.py` 199 checks (incl. content equality viewer vs _SYSTEM, operator with/without USER rights) (viewer all writes 403,
   operator ops only, administrator + `_SYSTEM` everything, node registered with admin vs viewer credentials), `frontend/scripts/authz-gate.test.mjs`.

**Tests (this wave):** crud 48/48 and authz 171/171 + lang on both nodes; license PASS; `m15_test.py` 104/104 on a non-mirrored instance
(on a mirrored one two Encryption "startup/journal" checks fail by design: journal encryption needs mirror SSL); `mirror_remove_test.py` 19/19.
**Not verified:** the SPA in a browser (only `npm run build` + the gate unit test); `mirror_test.py`/`sync_test.py` (need the 3-node lab);
mirror SSL (`UseSSL=1`) member removal; removal of a member while the removed instance is *up and connected via ECP* with mirrored DBs.

**Wave 3b main-session verification (2026-11-22):** re-ran on the v1/v2 mirror pair — crud 48/48,
license, lang, authz 199/199, mirror_remove 19/19, m15 102/104 (the 2 failures are IRIS rule #2151:
journal encryption needs mirror UseSSL; 104/104 on non-mirrored instances). Viewer content check: same
non-empty lists as _SYSTEM. Gate bypass probes (case, //, /./, %-encoding, ;, query, trailing slash,
X-HTTP-Method-Override, no auth, bad password) all refused. Note: every non-de-escalated handler runs as
%All — the Authz policy table is the only barrier; keep it default-deny and review it with every new route.

### 15.17 Wave 3c status - single-XML installer (2026-11-22)

Done and verified live on a bare 2026.3 container (`hcmp-inst` behind `hcmp-inst-gw`). Operator doc: `doc/install.md`.
- **Build**: `scripts/build-installer.sh` -> `dist/HCMP.xml` (git-ignored; 53 classes, ~1.2 MB). IRIS does the export (a throwaway container
  imports `src/%ZHCMP` (+ `src/HCMPBoot`) + generated `%ZHCMP.Web.Assets`, compiles, one bootstrap class `HCMPBoot.Install` carrying `ExportPackage("%ZHCMP")`, doc/install.md), not a hand-written XML generator,
  so the file is guaranteed loadable and carries class definitions exactly as IRIS stores them.
- **Auto setup**: `%ZHCMP.Install.Projection` (`%Projection.AbstractProjection`, `DependsOn` Install/Settings/Node/AuditLog/Secrets) calls
  `%ZHCMP.Install.Setup(1)` from `CreateProjection`. Verified: fires exactly once on Load+compile (counter `^%ZHCMP.Install("runs")`,
  `%ZHCMP.Install.Runs()`), does not fire when an unrelated class (`%ZHCMP.Util.Json`) is compiled.
- **Setup** now also creates `<mgr>/certs` and the node key (`Secrets.EnsureKey`, never overwrites), prints a created/updated summary.
  `%ZHCMP.Install.Uninstall(deleteData=0)` removes web apps, `HCMP_*` roles/resources, `HCMPStatic`; keeps data globals and the key
  unless `deleteData=1`. No auto-sync task definition exists in the codebase yet, so none is created.
- **Remote.Install**: same class set (Projection included); it reads `Runs()` before/after the compile and runs `SetupProc` only if the
  projection did not fire (an unchanged-class self-install showed the compile does NOT re-fire it: counter 1 -> 2 via the fallback).
- **Tests**: `tests/api/installer_test.py` 44/44 (bare -> load -> health, SPA, crud 48/48, authz 196/196 without peer, license,
  certs/key mode 600 -> node + settings -> reload same XML, modified-Version XML (upgrade), uninstall, reinstall; node secret decrypts,
  test connection authenticates, settings/audit/key hash unchanged).
- **Not verified**: Remote.Install onto a truly bare second instance with the projection firing during the Atelier compile (only the
  fallback path was exercised, self-install); the 2026.2 or older IRIS versions; a non-`irisowner` OS user.

### 15.18 Initial copy of a newly mirrored database (2026-11-22)

**Status: implemented and verified live** (3-node lab `scripts/mirror-lab-up.sh`: primary, failover backup, DR async; the primary
role moved to c1 after a restart, the test detects roles). `tests/api/mirror_copy_test.py` 93/93 (after the online-backup revision below), `mirror_test.py` 39/39, `crud_test.py`
48/48, `authz_test.py` 208/208, frontend `tsc -p tsconfig.app.json` + `npm run build` clean. Bugs found while testing: ObjectScript
postconditionals need parentheses around `=`/`||` expressions; `%File.GetFileSize` of a missing file is -2; `SYS.Database.%ExistsId` is
true for any IRIS.DAT in a directory even when no database is configured (use Config.Databases: `Configured`); ExternalFreeze has no
auto-thaw on non-clustered IRIS (first design, replaced: see Revision); `/sync/audit` filtered the new `mirror-copy` category out.

**Revision (2026-11-22): the freeze is gone.** The first version used `Backup.General.ExternalFreeze` + a local copy of IRIS.DAT +
`ExternalThaw`. Measured on the lab (2026.3, watcher polling `IsWDSuspended()` every 10 ms): the write daemon stays suspended for the
WHOLE file copy, so the suspension grows with the DB size (about 2 s here on a very fast disk, minutes on real servers) and after
`ExternalFreezeTimeOut` user processes stall. That is unacceptable, so **no code in `src/` calls ExternalFreeze / SuspendWD any more**
(`mirror_copy_test.py` greps for it). The copy now uses the multi-process online backup, whose WD pauses are internal, short and constant.

**Proven by hand (2026.3):** `Backup.Online.Run("F", dir, desc)` backs up the databases in the `Backup.General` list (names, not
directories; `ClearDatabaseList` + `AddDatabaseToList(name)`), writes `manifest.json` (`firstJournalForRecovery`, per DB `restoreTo`,
`mirrorName`) + one dir per DB; on the member `Backup.Online.Restore(dir, .dj, "", $lb(dbDir))` + `FinishRestore()` restores it and leaves
the mirrored DB with `MirrorActivationRequired = 1`; then `SYS.Mirror.ActivateMirroredDatabase(dir)` + `CatchupDB($lb(sfn))` (both
return plain 1) -> monitor row `Dejournaling / Caught up`. `Config.Databases.Create(name, Directory)` for a missing config.

**Design (`%ZHCMP.Portal.MirrorCopy`)**
- `POST /mirror/databases {copy: "auto"|"manual"}` (primary; absent = manual). `auto` starts a background job (`JOB`); `POST /mirror/copy
  {directory, stagingDir}` starts one for a DB that is already mirrored (retry, or after registering another node). Job state
  in `^%ZHCMP.MirrorCopy(id)`, polled via `GET /mirror/copy[/:id]` (state Queued/Backing up/Hashing/Sending/Done/Partial/Failed + per member
  state: Sending n/total bytes, Activating, Verifying, Done, Failed, manual-needed; field `firstJournalForRecovery` = the manifest's).
  Audited in `%ZHCMP.Data.AuditLog` (category `mirror-copy`).
- Primary: run lock `^%ZHCMP.MirrorCopy("run")`; refuses while a backup abort is in progress; saves the `Backup.General` database list,
  replaces it by this DB, `Backup.Online.Run("F", <mgr>/hcmp-copy/copy<id>/)`, reads the manifest, and ALWAYS puts the original list back (also
  after an error; tested with a failing staging dir). IRIS has no "is a backup running" call: `AbortBackup` is NOT used as a probe (it
  would kill someone else's backup); `Backup.Online.Run` itself fails when another backup is active, and that error fails the job.
  Then sha256 per file of the backup dir, transfer, delete the staging dir.
- Members come from `Monitor().members` and are matched to the node registry by `MirrorMemberName` (set by "Test connection"). Not in the
  registry / never tested -> `manual-needed`, the job ends `Partial`. Otherwise `/mirror/copy/receive/begin|chunk|finish|abort` over
  `Nodes.Call`, once per backup file (`begin {directory, name, size, sha256, group, file, total}`; 1 MB raw chunks, base64 in JSON, offset
  checked; `finish` verifies size + sha256 of that file, the last one sends `install: true`), then the sender polls the member's
  `/mirror/monitor` until the DB is `Caught up` (3 min). Staging on the member: `<mgr>/hcmp-copy/rx<group>/`, needs 2x the backup size free.
- Member install: manifest must exist; config created if missing (dir created), DB dismounted, `Backup.Online.Restore` of that DB into
  the same directory + `FinishRestore`, mount, Activate (only if `MirrorActivationRequired`) + CatchupDB. Any failure rolls back (dismount,
  delete the config it created, delete the file it placed) and the staging dir is deleted: no half mounted DB. A DB that is already active
  in the mirror is skipped ("Already an active mirrored database"); a non-mirrored DB at the directory is refused.
- Manual mode on the member: `GET /mirror/copy/needs` (missing mirrored DBs + local mirrored DBs with `MirrorActivationRequired`
  ("activate") or not `InActiveMirror` ("catchup", e.g. dismounted); works on any member, also long after the first copy) and
  `POST /mirror/copy/activate {directory, name?}` ("Activate + Catch up"; registers the DB config first when the directory holds an
  IRIS.DAT but is not configured). The user does the backup/restore by hand (`Backup.Online.Run` on the primary, `Restore` + `FinishRestore`
  on the member). UI: Mirror / Monitor (add dialog: Automatic / Manual, size, the online-backup note below; "waiting for activation"
  table; "I copied the file..." dialog; job progress card).
- Authz: all new POSTs need HCMP_Mirror (explicit `W /mirror/copy*` rule), GETs HCMP_View; added to `authz_test.py` WRITES.
- Storage settings, per node (`%ZHCMP.Data.Settings` `CopyBackupDir`, `CopyRestoreDir`, `CopySharedStorage`; `GET|PUT /mirror/copy/settings`,
  card "Initial copy storage" on Mirror / Monitor). Backup path = where this node writes the backup as primary (default `<mgr>/hcmp-copy/`);
  restore path = where it receives (or finds) a backup as member (default = its backup path). A path must be absolute and writable (probe file).
  Before any backup (`POST /mirror/copy`, and `POST /mirror/databases` with `copy: auto` BEFORE the DB becomes mirrored) `Preflight` refuses
  with 400 when the backup path has less free space than IRIS.DAT + 10%; the add dialog shows the free space and the same warning.
  Backup folder: `copy<id>-<member>` (on a share another primary's job ids start at 1 too).
- Shared storage (`CopySharedStorage` of the primary; the share is mounted on every member): no transfer. Only `manifest.json` is hashed;
  per member `POST /mirror/copy/shared {directory, name, backup, files {rel: size}, manifestSha256, replace, install}`: the member checks
  that every file is visible under ITS restore path with the right size, the manifest sha256 and the free space in the DB directory; the
  primary retries that check every 5 s for 2 minutes (NFS attribute caching), then sends `install: true` (restore from the share, same
  `Install`). Not visible -> that member Failed with the missing files and a hint to fix its restore path; the others go on. The primary
  deletes the backup folder at the end. Test: `mirror_share_test.py` on `SHARED=1 scripts/mirror-lab-up.sh` (one docker volume at /share).

**Write daemon, measured (`mirror_copy_test.py` watchdog: own IRIS session, `IsWDSuspended()` every 10 ms + one timed write per loop
into the DB being copied; asserts total suspension < 10 s, longest pause < 5 s, max write latency < 1 s on every automatic copy):**

| DB | WD suspended in total | longest single pause | max write latency |
|----|-----------------------|----------------------|-------------------|
| 5000 small nodes | 4.01 s | 2.01 s | 0.001 s |
| 61 MB file (50 MB of data) | 3.99 s | 2.00 s | 0.003 s |
| 735 MB file (600 MB of data) | 4.01 s | 3.01 s | 0.402 s |

So the suspension is constant (a few internal pauses), not size-dependent; `mirror_copy_test.py` asserts big <= 1.5 x small + 1 s. IRIS cannot
take a consistent copy of a live database with zero pauses. The old freeze held the WD for the whole copy.

**Limits / notes**: a full `Backup.Online` of a DB can affect the incremental tracking of that DB: after an automatic copy give it a new full
backup in the regular backup chain (also stated in the UI). Do not interleave with `^BACKUP` / task-manager backups (IRIS doc). The backup is
held 1x on the primary and 2x on the member temporarily; the transfer is base64 over HTTP (about 1.4x the bytes, single stream); the
"backup running" guard is only our run lock + `Backup.Online.Run` failing; encrypted databases (key must exist on the member), an
existing non-empty target DB and members with an https registry entry without a trusted certificate were not looked at; one job at a time.
Not tested: an actual failover after the copy (data was verified by global counts on the backup and the async, including writes made
during the copy), DBs above ~1 GB, encrypted DBs, https node registry entries, a copy while a scheduled task-manager backup runs.

### 15.19 TLS lab + SSL mirror (2026-11-22) - verified live

- **Certs** `scripts/tls/gen-certs.sh`: openssl CA + one cert/key per node (CN `hcmp-tN`, SAN = IRIS host, gateway host `hcmp-tN-gw`,
  localhost, 127.0.0.1; server+client EKU) into `<repo>/.tls/` (gitignored with `*.pem *.crt *.key`). Idempotent. Never committed.
- **Lab** `scripts/tls/lab-up.sh` (`NODES="3"` re-creates one node; `HCMP_KEY_DIR` = dir with iris.key): `hcmp-t1/t2/t3` + gateways
  `hcmp-tN-gw`, host ports http 5280N / https 5281N. Gateway config from `scripts/tls/webgateway/` (`CSP.conf` loads `mod_ssl` +
  `socache_shmcb`, `Listen 443`, vhost with the node cert mounted at `/tls`). Each instance gets `<mgr>/certs/{ca.pem,node.pem,node.key}`.
  The mirror is created by `tests/api/tls_test.py` through the HCMP API, not by the script.
- **Product**: `SYS.Mirror.CreateNewMirrorSet/JoinMirrorAs*Member` take a by-ref `SSLInfo` (class docs): with `UseSSL=1` on create (join takes
  it from the primary) they create/update `%MirrorServer` + `%MirrorClient` (`SYS.Mirror.UpdateMirrorSSL`). HCMP: payload `ssl:{CAFile,
  CertificateFile, PrivateKeyFile, PrivateKeyPassword, TLSMinVersion, TLSMaxVersion}` (server-side paths, e.g. files in `<mgr>/certs`; omitted
  = existing configs) on `POST /mirror/create`, `/mirror/join/failover`, `/mirror/join/async` (`MirrorAdmin.SSLInfo`); `PUT /mirror/ssl`
  (update the two configs and/or `useSSL` via `UpdateMirrorUseSSL`, needs `confirm`; not exercised by a test); `POST /mirror/members/authorize
  {dns:[...]}`. `useSSL` is in `/mirror/status` and `/mirror/monitor`. Authz: covered by the existing `W /mirror/* HCMP_Mirror` line.
- **How an SSL mirror really behaves** (live): a joining member (failover AND async) shows up in the primary's pending list
  (`SYS.Mirror:PendingNewMembers`, DN in column `SSLComputerName`) and is not part of the mirror until the primary authorizes that DN
  (`AuthorizePendingMembers`, takes a `$LIST`). The join call itself returns before that; the member becomes Backup/Async some seconds to a
  minute after the authorization. `SYS.Mirror.AddFailoverMember` on the primary is NOT a substitute: it recorded the wrong DN (broke the
  pair on failover). A `remove` + rejoin of a member needs a new authorization.
- **Bugs found and fixed**
  1. `Mirror.QueryRows`: `PendingNewMembers` has no SQL projection (`%PrepareClassQuery` fails), so the pending list was always empty
     (also on non-SSL mirrors); falls back to `%ResultSet`.
  2. Auto-sync replicated `%MirrorServer`/`%MirrorClient` (SSL config + files) from the primary to the members, overwriting each member's own
     `node.pem/node.key` (mirror identity, DN) with the primary's; fixed in `Sync.Keys` by excluding those two configs (node identity, never
     synced). `tls_test` has a regression check.
- **UI**: Mirror Setup: "Use SSL/TLS" checkbox + cert/key/CA/password fields (create and both joins) and a note about authorization; Status:
  "Encryption"; Monitor: SSL badge + "Authorize pending members" (primary); settings header shows SSL on/off. `tsc` clean, UI not driven in a browser.
- **Tests (TLS lab, self-signed CA)**: tls_test 30/30 (fresh lab: SSL create + both joins + authorize, failover/failback, https nodes with verifying CA + negative test, reinstall over https, auto-sync over https, SSL config + files and X.509 sync); m15_test on t1 104/104 (the two journal-encryption checks now pass); mirror_test 39/39 (HCMP_SSL=1); autosync_test 56/56 (AUTOSYNC_HTTPS=1, incl. failover/failback); sync_test 69/69 (http nodes, SSL mirror); authz_test 196/196.
- **Reproduce**: `HCMP_KEY_DIR=<repo>/.iriskey bash scripts/tls/lab-up.sh && python3 -I tests/api/tls_test.py` (about 15 min incl. failover and
  failback); then `m15_test` with `HCMP_BASE=http://localhost:52801/api/hcmp HCMP_CONTAINER=hcmp-t1 HCMP_KEY_FILE=<repo>/.iriskey/iris.key`;
  `mirror_test` with `HCMP_BASE/BACKUP/ASYNC=:52801/2/3 HCMP_PRIMARY_HOST=hcmp-t1 HCMP_ASYNC_HOST=hcmp-t3 HCMP_SSL=1`; `autosync_test` with
  `AUTOSYNC_HTTPS=1 HCMP_BASE/BACKUP/ASYNC=:52801/2/3 HCMP_NODE2_HOST=hcmp-t2-gw HCMP_NODE3_HOST=hcmp-t3-gw HCMP_C1/C2/C3=hcmp-t1/2/3`;
  `sync_test` with `HCMP_BASE/BACKUP/ASYNC` and the two NODE hosts (http nodes); `authz_test` with `HCMP_BASE=:52801`. Teardown:
  `docker rm -f hcmp-t{1,2,3} hcmp-t{1,2,3}-gw`.
- **Limits**: lab certs only (RSA 3072, 365 days, keys readable in the container); the `ssl` payload sets BOTH mirror configs from one
  cert/key pair (like the portal); typed server-side paths are accepted here, unlike the upload-only rule of Security / SSL; `PUT /mirror/ssl`,
  the React pages and the `ssl` payload on async-only edits are untested live; `mirror_test` after an SSL rejoin may need a manual
  authorization if the 60 s pending poll misses it; the join blocks for a while on SSL mirrors.

## UI redesign wave A (shared foundation)

Before: white text on the accent (2.5:1), Anthropic fonts that never loaded, several sidebar sections open by
default, Italian licence strings, 28 px buttons, every row action a visible button, wrapped words in table cells,
no mobile layout. After (all in shared code; pages only configure):

- **Tokens** (`frontend/src/styles/tokens.css`): `--success`, `--warning`, `--on-accent`, `--on-danger` (+ soft
  variants), dark and light; contrast ratios are in the file header (light accent 1F62B8 with white 6.0:1, success
  5.1, warning 5.8, faint text 5.2). Fonts are bundled (`@fontsource-variable/*`, latin subset, no CDN):
  Inter (UI), Source Serif 4 (titles), JetBrains Mono (identifiers). `scripts/gen-assets.py` now maps
  `.woff2`/`.woff`; `%ZHCMP.REST.Static` takes the content type from the generated manifest, so it needed no change.
- **Buttons**: `.btn` (secondary), `.btn-primary`, `.btn-ghost`, `.btn-danger`, `.iconbtn`; 40 px, 44 px under 900 px.
  A global `:focus-visible` ring.
- **Shell**: only the section owning the route is expanded (others show their item count, still toggleable);
  under 900 px the sidebar is an off-canvas drawer (menu button, Esc/backdrop/navigation close it, focus moves in);
  dead entries (HCMP > Settings, Audit Log) removed; Ctrl/Cmd+K focuses the search; instance chip = name + mirror
  role + dot; `LicenseBadge` (English; amber within 30 days, red only when expired, links to Licensing).
- **Lists**: `DataTable` (quick filter + optional "Column filters" row, nowrap mono identifiers, ellipsis + title
  for long text, cards under 900 px), `RowMenu` (the ... menu), `ChipList`, `StatusPill`, `RelTime`, `SystemTag`,
  `PageHeader` in `components/ui.tsx`; `CrudListPage` gained `isProtected` and `summary`. Users, Roles, Resources and
  Databases use them. `lib/relativeTime.ts` has a test (`node scripts/relative-time.test.mjs`).
- Not done: the Users status segmented control from the mockup; a "Disable" menu entry (no API call for it).

## UI redesign wave B3 (remaining pages)

Every page outside Users/Roles/Resources/Databases (wave A), GenericConfig/SecuritySettings and Mirror*/Install*/Sharding
(other agents) now uses `PageHeader` (breadcrumb, serif title, one-line description, actions), `.input`/`.btn` classes,
`label for=id`, and inline API errors (`role="alert"`). New helpers in `frontend/src/pages/pageBits.tsx` (+ `pageUtil.ts`):
`ErrorBox`, `Loading`, `YesNo` (1/0/Yes/No -> pill), `Field`, `Tabs`, `H2` and `Confirm` (Modal-based confirmation that states
the consequence and shows the API error inline). API calls are unchanged.

- **Lists** (`lists.tsx`): Yes/No pills instead of raw values (Databases "Mounted" is now Mounted/Dismounted, the raw 1/0 is gone), ChipList for
  roles/permissions/hosts, RelTime for certificate expiry, mono identifiers. Protected ("system", no Delete): Applications (`/csp/sys*`, `/csp/broker`,
  `/api/atelier|mgmnt|deepsee|iknow|monitor|docdb|iam|sql`, `/isc/`, ...; conservative regex), Namespaces (`%*`, USER, HSLIB, HSCUSTOM, HSSYS, ENSLIB, DOCBOOK, SAMPLES),
  Services (all), the system-default Server listener.
- **Operations**: Processes (state pill RUN/RUNW, job number opens details, `...` menu: Details / Terminate with confirm), Web Sessions
  (End session in menu + confirm), Task Manager (Enabled/Suspended pill, RowMenu, delete confirm, form with real labels), Background Tasks
  (labelled form, Truncate confirms), Licensing (expiry pill, definition-list key card, activation confirm lists the reductions), System Monitor
  (metric cards with OK/Warning/Troubled tones), System Logs (list + viewer: mono, wrapped, WARN/SEVERE/FATAL marked and coloured).
- **Explorer**: SQL (mono editor, Ctrl/Cmd+Enter, results in `DataTable`), SQL Activity (cancel / purge confirm), Classes/Routines (menu, delete confirm), Globals
  (Yes/No pills, kill confirm).
- **Config/Security**: Mappings (DataTable + remove confirm), Auditing (Audited pill; disabling an event confirms), M15 (MFT, IntegratedML, xDBC, Encryption:
  key actions in menus, every destructive step confirms).
- **Home**: instance name + version (`/health`), mirror health (`/mirror/status`, link to Monitor), licence status/expiry, databases mounted (`/databases`),
  quick links. No external requests; the built `dist/` contains no remote hosts.
- Not done: Databases Dismount and the generic Delete in `CrudListPage` still use the shared component's behaviour (window confirm for Delete); the Databases list has no
  read-only/journal state because `/databases` does not return it.

## UI redesign wave B1 (configuration forms)

Config singleton pages (`/config/Startup|ECP|Journal|Miscellaneous|Cluster|Telnet`), the `/config-list/*` edit modals and
System Security Settings now use typed controls instead of text boxes.

- **Metadata endpoint**: `GET /config-meta/:area` (`%ZHCMP.Portal.ConfigMeta`, HCMP_View via the default GET rule, no Authz
  change). `area` is whitelisted (the ConfigSingleton + ConfigList areas, plus `SecuritySettings` = `Security.System`).
  Reads `%Dictionary.CompiledProperty` (present on every instance, offline): `{"area","class","props":{Name:{type:
  boolean|integer|enum|string, min, max, values[], labels[], help, restart}}}`. `help` = first sentence of the class
  Description with tags stripped; `restart` is true only when the Description contains "restart" (IRIS's own wording).
  Part of the HCMP package, so `build-installer.sh` and `%ZHCMP.Install.Remote` (both work by package prefix) carry it.
- **Frontend**: `components/ConfigForm.tsx` (Field, FieldList, ConfigForm with sticky dirty bar, Advanced `<details>`,
  leave-guard), `pages/configMaps.ts` (groups/labels/units/bool overrides for the six pages and Security). Labels: map or
  CamelCase split, raw key in mono; changed fields are highlighted; Save PUTs only changed fields (still compatible with
  full-object PUTs); errors show the API text. Keys IRIS types as string/integer but that are flags (Security.System,
  Journal.FreezeOnError...) are listed in `bool`. Units only where the IRIS description states them.
- Leave-guard: `beforeunload` plus a capture-phase click guard on in-app `#` links (HashRouter has no blocker API); the
  browser Back button is not guarded.
- Security.System: only the fields in the map are shown (the record also holds SMTP/KMIP passwords and JWKS).
- Not done: no "restart" markers beyond what IRIS descriptions say; enum labels for `Undefined`/`OpenMode` (IRIS gives no DISPLAYLIST).

## UI redesign wave B2 (mirror area, dialogs, instance chip)

- **Modal** (`components/Modal.tsx`): Escape closes, Tab/Shift+Tab trapped, focus returns to the opener, `role=dialog`
  `aria-modal` `aria-labelledby`, full-screen under 900 px. Every dialog in the app gets this.
- **ConfirmDialog** (`components/ConfirmDialog.tsx`): consequence text + Cancel/confirm; `typeToConfirm` keeps the button
  disabled until the exact name is typed. Used by the mirror actions and Sharding "Detach this node".
- **Mirror Monitor**: header with the mirror name, health pill ("Healthy - N of N members connected", warning/danger
  otherwise), SSL pill ("Traffic not encrypted" as a warning), "You are on NODE1 (primary)", Refresh with "updated N s ago".
  One card per member (journal/database latency as pills: caught up/active = success, behind = warning, N/A = neutral).
  Member actions live in a `RowMenu`. Pending SSL members: warning banner with Authorize. Mirrored databases has an
  empty state explaining the initial copy. The old Members table was dropped (the cards carry the same data); async and
  tracked-mirror tables, missing/needs-activation tables and the initial-copy job card stay.
- **Danger zone**: Demote / Promote, Remove mirror configuration (type the mirror name). Remove member (type the member
  name) is in the member card menu; Remove database from mirror is in the row menu. API calls and `confirm:true`
  payloads unchanged.
- **Other pages**: Status, Nodes (state pills, relative "last seen"), Config Sync (activity log nowrap with relative
  time + exact tooltip; preview uses new/different/extra/identical pills), Setup (numbered steps), Install, Sharding
  use `PageHeader`/`StatusPill`/button classes.
- **Instance chip**: shows the mirror member name (from `/sync/settings` memberName, fetched by `useMirrorStatus`)
  and role, else the instance name.
- Offline: no external URL added; the built `dist/` was grepped for `http(s)://` (only library error-message strings and
  placeholders). Not done: member host (not in the monitor data); the shell's `.content` lets `overflow:hidden` cards
  shrink, worked around with `flexShrink: 0` in these pages (a shared `.content > * { flex-shrink: 0 }` would be cleaner).

## M18 phase 1 status - Interoperability, operational and read-mostly (2026-11-22)

Inventory and phase plan: **doc/interop-inventory.md** (205 `EnsPortal.*` page classes = 93 real pages + 94 dialogs + 19 templates; 33
HealthShare UI pages; FHIR administration is REST/SPA based). Phase 1 delivers, for any interoperability-enabled namespace
(selector in the SPA, `GET /interop/namespaces`):

- **Productions** (`%ZHCMP.Portal.Interop.Productions`): list with Running/Stopped/Suspended/Troubled, Start/Stop/Update/Recover with
  ConfirmDialog (consequence text; Force option for Stop/Update). The actions run in a server-side JOB and answer 202; the SPA polls
  the list (last action kept in `^IRIS.Temp.HCMPInterop`). Read-only configuration as tabs Services / Processes / Operations /
  Production settings: enabled, status (from live jobs), adapter, pool size, jobs, queue count and the configured item settings;
  per-item Enable/Disable (confirmed).
- **Message Viewer** (`...Messages`): search by time range, source, target, status, session with server-side paging; detail with
  header, body (text / XML / property list) and the session trace as an ordered list; Resend (new message, confirmed).
- **Event Log**: type filter (Error/Warning/Info/Alert/Trace), source, session, text, paging.
- **Queues**, **Jobs** (`...Monitor`, auto-refresh), **Business Rules** and **Data Transformations** lists (name, last modified).
- Routes `/interop/...` in `%ZHCMP.REST.Dispatch`; authorization: GET = `HCMP_View`, every write (start/stop/update/recover, item enable,
  resend) = `HCMP_Operate` (one rule `W /interop/*`; production *editing* in phase 2 will be `HCMP_Config`); license gating on feature
  `interoperability` (bit 1): API 403 "not licensed", sidebar section disabled, route guard. Not testable on the licensed lab (see
  `tests/api/interop_test.py` header).
- **Fixture, not shipped**: `tests/fixtures/HCMPDemo/*` + `tests/fixtures/load-interop-demo.sh` (namespace HCMPDEMO created and enabled
  by the script; production HCMPDemo.Production: a service that makes a message every 5 s, a router, a file operation, an operation that
  always fails).
- Tests: `tests/api/interop_test.py` 64/64, `authz_test.py` 238/238 (matrix extended), `crud_test.py` 55/55 on a standalone instance.
- Limits: configuration is read-only (phase 2 edits); no visual trace (phase 2); the production list/Start need the namespace's
  production class to be compiled there; `Enter` maps package `HCMP` + routines `HCMP.*` into the interop namespace on first use (the
  only change this feature makes to a user namespace); Message Viewer counts use `COUNT(*)` with the same filters (slow on tens of millions of rows).
## M18 phase 2 status - Interoperability editing and operational tools (2026-11-23)

Classes: `%ZHCMP.Portal.Interop.Config` (production editing), `...Admin` (credentials, default settings, lookup tables), `...Ops` (trace,
suspended, purge, testing); routes `/interop/:ns/...` in `%ZHCMP.REST.Dispatch` (`Ix*` handlers); rules in `%ZHCMP.REST.Authz` and
doc/authorization.md "Interoperability". Nothing new is created at install time (the package/routine mapping of phase 1 is all it needs),
so Uninstall has nothing more to clean.

- **Production editing** (`Productions` page, tabs Services/Processes/Operations/Production settings): add (class picker of the
  namespace's business service/process/operation classes, name, category, comment, pool size, enabled), clone (copy starts disabled),
  remove (ConfirmDialog), edit item (enabled, pool size, comment, category, schedule, trace; host and adapter settings as typed controls
  from the `EnumerateSettings` metadata of the host/adapter class: switch, number with min/max, select from VALUELIST, text, description
  as help; empty value / "use default" drops the override), edit production settings (description, actor pool, testing, general trace,
  ShutdownTimeout etc.). Saved with the portal's own sequence (`%Save` of `Ens.Config.Production`/`Item`, then `SaveToClass`, which
  rewrites the `ProductionDefinition` XData; the test reads the class source back). Server-side validation before anything is touched.
  A banner offers "Update production" when the list says `needsUpdate`.
- **Credentials** (`HCMP_Security`): list (user name, password set yes/no), create, edit (password only when typed), delete.
- **System default settings** and **lookup tables** (`HCMP_Config`): CRUD; lookup tables also export/import as XML text (the portal's
  `<lookupTable><entry table key>` format through `Ens.Util.LookupTable:%Export/%Import` on a temp file; paste or file chooser read in the
  browser, download as a blob). Import merges, it does not clear tables first.
- **Visual trace** (`/interop/trace?session=`): SVG sequence diagram (hosts = columns by first appearance, arrow per message, response
  dashed, error red, click for details and "Open message"), the session's Error log entries and a list as text alternative; scrolls
  sideways inside its box on phones. Headers only; the body needs HCMP_Messages through the message dialog.
- **Suspended messages**: list (Status = Suspended), resubmit (`Ens.MessageHeader:ResubmitMessage`, the original message), discard
  (status Discarded), edit-and-resubmit for XML (`%XML.Adaptor`) and JSON (`%JSON.Adaptor`) bodies, resubmit only for other classes.
- **Purge**: messages, event log, business process data, managed alerts; keep N days (0..36500), keep integrity, bodies too; dry run
  counts by age first, ConfirmDialog with the counts. Counts are by age (the real purge with keep integrity can delete fewer).
- **Testing service**: target (processes and operations of the running production with Testing Enabled), request class (the host's own
  message map first), properties form or pasted XML, `EnsLib.Testing.Service:SendTestRequest` (synchronous), response XML or error text,
  link to the trace of the session.
- Tests: `tests/api/interop2_test.py` 206/206, `interop_test.py` 66/66, `authz_test.py` 336/336 (matrix extended), `crud_test.py` 55/55,
  `remote_test.py` 32/32. Fixture additions: `HCMPDemo.Util` (makes Suspended messages) and `HCMPDemo.Msg.Plain` (non-XML body).
- Limits: no audit line for configuration edits (the portal writes an Ens audit event, HCMP does not yet); no source-control hooks;
  alert groups / schedule editors, auto-start, shutdown group, queue/job actions, production monitor are still open (inventory); lookup
  import merges; a body whose class is neither XML nor JSON enabled (e.g. HL7 messages) is resubmit-only; item category/adapter
  `selector` hints (class/dtl/schedule pickers) are not used, those fields are text.

## M18 phase 3 status - Rule editor and DTL editor (2026-11-23)

Classes: `%ZHCMP.Portal.Interop.Rules` (business rules), `...Dtl` (data transformations), `...Defs` (shared: class checks, write + compile +
restore, property trees, class search, building a test input and dumping a result). Routes `/interop/:ns/rules[/:name[/test]]`,
`/interop/:ns/dtls[/:name[/test]]`, `/interop/:ns/props?class=&depth=`, `/interop/:ns/classes?q=` in `%ZHCMP.REST.Dispatch`; rules in
`%ZHCMP.REST.Authz` and doc/authorization.md "Interoperability". Nothing is created at install time (the HCMP package mapping of phase 1 is
enough), so Uninstall has nothing more to clean; the editors write only the rule/DTL classes the user edits.

- **Rules.** `Ens.Rule.Model.ruleDefinition` (`LoadFromClass` / `SaveAs`, what the portal uses) is turned into a JSON tree: rule sets >
  rules > when / otherwise > actions (send, return, assign, delete, trace, debug, delegate, comment, foreach with its own when/otherwise).
  The assist class of the rule says which actions are valid (`GetValidActions`). The SPA edits the tree (add / remove / reorder rules,
  conditions and actions; property picker for the message class or the context class), Save rebuilds the model, writes the class and
  **compiles** it. New rule class: routing, HL7 routing or general (own context class), with production.
- **Save semantics.** `Defs.Finish`: before writing, the class definition is exported; if the compile fails the class is put back (or
  removed when it was new) and the answer is **200 `{saved:false, compiled:false, errors:[...]}`**, a result and not an HTTP error. The compile
  is what validates conditions (an unparseable expression fails there). Malformed requests (unknown action type, no rule set) are 400,
  unknown classes 404; product classes (Ens., EnsLib., ...) and deployed classes cannot be written or deleted.
- **Rule test.** `Ens.Rule.Definition:EvaluateRules` on a fresh context object, no session id, log level empty: nothing is sent and no rule
  log row is written (`rule_test` checks the message count). Routing rules: the context is a new routing engine object, Document = the message
  (an existing message id, or pasted XML/HL7 text read into the given class), Source = the sending item. General rules: a new object of the
  context class with property values from the request. The result lists which rule/branch fired (parsed from `reason`) and the actions
  (`send:target:transform`), evaluation errors are in `error`. Trace/debug actions may write to the event log if tracing is on for the item.
- **DTL.** The model is `Ens.DTL.Transform`, parsed from the class XData `DTL` (`Ens.DTL.Compiler:ParseStream`) into JSON and written back with
  `Ens.DTL.Utils:SaveDTLToClass` + compile, same restore rule. Editable actions: assign (set/append/clear/insert/remove), if (true/false),
  for each, sub-transform, group, trace, comment, switch/case/default (conditions and nested actions); **code and SQL actions are shown read-only
  and written back unchanged**. New DTL class (source + target class), delete. Class pickers search the namespace (`/classes?q=`); the property
  tree comes from the dictionary (`/props`, objects walked to 4 levels, `%` properties left out).
- **Mapping view.** Source tree | SVG | target tree; a line for every assign that writes a target property and uses source properties (solid
  = value is the source property itself, dashed = an expression, stub = constant), with a text table of the same mappings. Lines inside
  if / for each / switch count.
- **DTL test.** The compiled class's `Transform()` on the input (existing message id or pasted text); the target is returned as XML (XML
  enabled), HL7 text (EDI document) or JSON/properties, errors in `error`; nothing is saved.
- **Authorization.** reads `HCMP_View`; writes (create, save, delete) `HCMP_Config`; tests `HCMP_Operate`, and **`HCMP_Messages` too when the
  input is an existing message** (handler check, `Dispatch:TestAllowed`). Matrix rows in `tests/api/authz_test.py`.
- **Frontend.** `InteropRules.tsx`, `InteropDtl.tsx`, `interopDefs.tsx` (shared: document by path, class input, property picker, test input,
  list page); the lists of phase 1 are replaced by lists with New / Open / Delete; routes `/interop/rules/edit?class=` and
  `/interop/dtls/edit?class=`. No new dependency, no external URL (`npm run build` offline check passes).
- Tests: `tests/api/interop3_test.py` 134/134, `interop_test.py` 66/66, `interop2_test.py` 206/206, `authz_test.py` 368/368 on a standalone
  instance.
- Limits: virtual documents (HL7/X12 DocType) have no property tree or mapping view (their actions are still editable as text); the
  assist class decides the property root, the property picker needs the message class to be typed for routing rules; rule constraints,
  expression objects, variables and rule set versions are preserved but not editable; foreach only has when/otherwise; no source-control
  hooks, no audit line; DTL for-each keys and `Rule()`/lookup functions are free text; the editors are single-user (the last save wins).

## M18 phase 4 status - BPL editor, record mapper, deployment, audit (2026-11-23)

Classes: `%ZHCMP.Portal.Interop.Xml` (XML <-> generic node tree {t,a,x,c}, KeepWhiteSpace so code keeps its indentation), `...Bpl`, `...RecMap`,
`...Deploy`; routes `/interop/:ns/bpls|recmaps|deploy/...`. Nothing is created at install time, so Uninstall has nothing more to clean.
- **BPL**: the XData `BPL` is edited as a node tree, so every activity (also code, scope, flow, switch ...) round-trips. Save = rebuild XML, check with
  `Ens.BPL.Parser`, write the XData (as `BPLDocument:SaveBPLClass`), compile; parse/compile errors are `{saved:false, errors}` and the old class is put back (`Defs.Finish`).
  New process (empty sequence, request class defaults to Ens.Request), delete. SPA: `bplDiagram.tsx` (plain SVG flow: start/end, sequence, if/switch/flow lanes,
  while/until/foreach/scope frames, focusable activities, Enter opens the side panel, text outline alternative, scrolls inside its box on phones),
  `InteropBpl.tsx` (add/remove/move, properties panel incl. call request/response assignments, context properties, request/response classes). Code is read-only.
- **Record maps**: list (simple + complex), view/edit structure (type, separators, terminator, fields with datatype/width, composites), save (validated by
  `EnsLib.RecordMap.Model.Record`) + compile, **Regenerate** (`Generator:GenerateObject`), test parse of pasted data (temp file + `GetObject`, objects returned as XML).
  Terminator notation is `\x0d\x0a`. Complex record maps: list + view only.
- **Deployment**: export (production class / settings document / chosen classes, `Ens.Deployment.Utils`), preview (items add/replace/settings, source/target, running),
  apply (`DeployCode` with rollback; returns log + rollback package XML, deploy it to undo). Same-namespace deploys need `allowSame`. Temp files only.
- **Audit**: one hook, `Dispatch:InteropAudit` (called from `InteropReply`), see doc/authorization.md. Sync audit list now includes category `interop`.
- **Sidebar**: Interoperability entries carry `sub` (Monitor / Build / Configure / Tools) and a small `.navsub` heading is drawn between runs.
- Tests: `interop4_test.py` 141/141, `interop` 66/66, `interop2` 206/206, `interop3` 134/134, `authz_test` 412/412 on a standalone instance.
- Limits: BPL xpos/ypos are not maintained; code/sql activities not editable; no BPL test run; record map delete leaves the object class unless `?target=1` (API only);
  sample data parsed as UTF-8; no deployment history list or "rollback last" button (the rollback package is returned); no complex record map editing.

## M18 phase 5 status - EDI schemas, DICOM, PubSub, workflow, service registry, HCMP audit log (2026-11-23)

Classes in `%ZHCMP.Portal.Interop`: `Schemas`, `Dicom`, `PubSub`, `Workflow`, `Registry`; `%ZHCMP.Portal.AuditView` (+ `GET /audit-log`). Routes are in
`Dispatch` in one block after `/interop/:ns/test`, rules in `Authz` (doc/authorization.md "phase 5"). Nothing is created at install time, so Uninstall has
nothing more to clean (temp files are deleted right after use).
- **EDI schemas** (`EnsLib.HL7.Schema`, `EnsLib.EDI.X12.Schema`, `EnsLib.EDI.ASTM.Schema`): categories per standard, per category the message types / structures /
  segments / data structures, structure tree (`GetContentArray`), fields of a segment or components of a data structure. Import of a custom category from XML text
  (`SchemaXML.Import`), delete of a custom one (`SchemaDocument.Delete`); standard categories are read-only. EDIFACT has no store of its own: listed under X12.
  `POST /schemas/render` (HCMP_View, not audited) and the Message Viewer render an HL7 message segment by segment with name / description / type / usage per field and a
  flag for segments outside the DocType structure; DocType is guessed from MSH-9 and MSH-12 when missing.
- **DICOM**: association contexts (AE title pair + presentation contexts) list/create/edit/delete (the AE titles are the key and immutable). The Message Viewer shows the
  command set and dataset of an `EnsLib.DICOM.Document` as an element tree (the product writes XML to a device: it goes to a temp file). Not covered: dictionary page, live associations.
- **PubSub**: domains, subscribers, subscriptions CRUD; a topic is only the text of a subscription (listed from them, stored upper-case by the product).
- **Workflow**: roles, members, users, tasks (list, create for a role, delete) under HCMP_Config; worklist of a workflow user with take / release / complete under HCMP_Operate.
  A task made here (Source HCMP) is completed locally; a task of a business process is completed through `Engine.CompleteTask`, which needs the production running.
  A role with open tasks cannot be deleted. Note: `Role`, `User`, `Domain` are SQL reserved words (columns RoleName/UserName are used; `ORDER BY ID` for the registry).
- **Service registry** (`Ens.ServiceRegistry.External.*`): list, view, create, edit (core fields, topics, attributes), delete. Contacts/actions/files read-only; no public registry.
- **Audit Log**: `GET /audit-log` (HCMP_Security), filters category / user / target / text / from / to, paging; sidebar group "HCMP". Interop writes are already audited centrally.
- **Sidebar**: Worklist (Monitor), EDI Schemas (Build), DICOM Settings, Publish and Subscribe, Workflow, Service Registry (Configure), HCMP > Audit Log.
- Tests: `interop5_test.py` 278/278, `interop` 66/66, `interop2` 206/206, `interop3` 134/134, `interop4` 141/141, `authz_test` 528/528 on a standalone instance.
- Left: SEF / XML schema import, EDI validation structure page, EDIFACT schema store, schema export; DICOM dictionary and live association monitor; PubSub export/import;
  workflow forms and action definitions, task reassignment, BAM statistics; public service registry, registry contacts/actions/files editing, schema documents; PEX components.

## Instance rail and remote proxy

Manage N instances from one HCMP: `/remote/:id/<path>` proxy (`%ZHCMP.Portal.Remote`) forwarding as the logged-in user, a left rail of
registered instances, selection switches the whole portal. Design, checks, authorization and limits: doc/authorization.md "Remote
instances". Install HCMP on the others from the first one via the "+" dialog (existing Atelier install, admin login used once).

- **Backend**: `Remote.cls`; routes `/remote/:id/(.*)` and `GET /instances` (Dispatch); policy `* /remote/* HCMP_View`; `%ZHCMP.Data.Node`
  gets `DisplayName` (optional); username/password on a node are optional (Save no longer requires a username); `Nodes.Call`
  without stored credentials carries the caller's header (Test); Install refuses a node with no credentials.
- **Frontend**: `lib/target.tsx` (TargetProvider: instances, health probes every 30 s, selection in sessionStorage `hcmp-target`, children
  keyed by target so licence, /me, mirror chip and every page refetch), `apiClient` (`setTarget`, `/remote/:id` prefix, `apiFetch(path, init, local)`
  for the registry itself, remote 401 does not log out, `probeInstance`), `components/InstanceRail.tsx` (rail on desktop, list inside the
  drawer on phones, roving arrow keys, `aria-current`), `AddInstance.tsx`, banner "Managing <name>" + amber top border + "Managing <name>" chip
  in the top bar. Sidebar.tsx only got a `children` slot.
- **Tests**: `tests/api/remote_test.py`; `/remote/*` rows in `authz_test.py`.

## Reference pickers

A form field that names an object defined elsewhere in the portal is a search dropdown over THAT kind only (`components/RefInput.tsx`;
`kind` is required, there is no generic mode). `lib/refKinds.ts` maps each kind to exactly one existing GET list endpoint (no new endpoints):
role `/roles`, resource `/resources`, database `/databases`, localDatabase `/databases` without ECP, ecpServer `/config-list/ECPServers`,
remoteDirectory `/ecp/servers/:server/databases` (the data server's databases, value = directory on the data server), namespace `/namespaces`, user `/users`,
sslConfig `/ssl-configs`, phoneProvider `/phone-providers`, credential `/interop/:ns/credentials`, lookupTable `/interop/:ns/lookup`,
item `/interop/:ns/productions/:prod` (items). Lists load on first focus, are cached per instance + endpoint, and are dropped after any CRUD save/delete.
A 403 or any failed fetch leaves a plain text field without an error. Multi fields (`refMulti`) show chips and keep the comma-separated wire format.
A name that does not exist gets an inline warning (never blocks saving: the API decides); only where creation really happens (`create`) it is
offered as "new" instead. Selects over a fixed set, and selects that already list only one kind (Sql/Globals/Classes/Routines/SqlAdmin namespace,
mirror add-database, Health/Interop namespace pickers, Testing Service target, rule send target datalist) were left as they are.
`scripts/ref-kinds.test.mjs` (endpoint + suggestions only from the kind's list) and `scripts/ref-inventory.test.mjs` (explicit kind everywhere;
this table equals the code) check it. Add a row here when you add a field.

| File | Field | Kind |
|---|---|---|
| lists.tsx | Users: Roles (multi) | role |
| lists.tsx | Users: Startup namespace | namespace |
| lists.tsx | Users: Phone provider | phoneProvider |
| lists.tsx | Roles: Resources (multi, NAME:PERM) | resource |
| lists.tsx | Roles: Granted Roles (multi) | role |
| lists.tsx | Applications: Namespace | namespace |
| lists.tsx | Applications: Resource | resource |
| lists.tsx | Applications: Match Roles (multi) | role |
| lists.tsx | Databases: ECP Server | ecpServer |
| lists.tsx | Databases: Directory on the ECP server | remoteDirectory |
| lists.tsx | Namespaces: Globals Database (new name when "create database") | database |
| lists.tsx | Namespaces: Routines Database | database |
| lists.tsx | X.509 Credentials: Owners (multi) | user |
| lists.tsx | OAuth 2.0 clients: SSL/TLS Configuration | sslConfig |
| lists.tsx | Servers: SSL/TLS Configuration | sslConfig |
| M15.tsx | MFT connections: SSL/TLS configuration | sslConfig |
| M15.tsx | ML configurations: Owner | user |
| Instances.tsx | Node: client SSL/TLS configuration (this instance) | sslConfig |
| AddInstance.tsx | Instance: SSL/TLS configuration (this instance) | sslConfig |
| Tasks.tsx | Task: Namespace | namespace |
| Tasks.tsx | Task: Run As User | user |
| Mappings.tsx | Mappings: Database | database |
| InteropAdmin.tsx | Lookup entry: Table (new name creates it) | lookupTable |
| InteropEdit.tsx | Item setting Credentials | credential |
| InteropEdit.tsx | Item setting TargetConfigNames (multi) | item |
| InteropEdit.tsx | Item setting TargetConfigName | item |
| configMaps.ts | Startup: WebServerSSLConfiguration | sslConfig |
| HealthEndpoints.tsx | FHIR endpoint: resource repository database | localDatabase |
| HealthEndpoints.tsx | FHIR endpoint: version history database | localDatabase |

Not converted: item Schedule and AlertGroups (no list endpoint; a new one was not worth it), Application dispatch class (class search needs an
interoperability namespace), Database ECP server (config-list endpoint, not a kind yet), mirror SSL fields (uploaded file paths, not SSL
configuration names), lookup tables typed inside DTL/rule expressions (part of an expression, not a field).
