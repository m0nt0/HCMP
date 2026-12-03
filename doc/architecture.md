# HCMP architecture

How HCMP is built, for people who work on its code. Installing it is in `install-guide.md` (operators) and `install.md`
(developers); the permission model is in `authorization.md`.

## Layers

| Layer | Where | What it does |
|---|---|---|
| SPA | `frontend/` (React 19, TypeScript, Vite) | All rendering. Talks only to the REST API. Built into the class `%ZHCMP.Web.Assets` (`scripts/gen-assets.py`), so the whole application is classes and can be installed on another instance through the Atelier API. Loads nothing from the internet (checked after every build). |
| Static web app | `%ZHCMP.REST.Static`, web application `/hcmp` | Serves the SPA out of `%ZHCMP.Web.Assets`, with security headers. Runs in namespace `HCMP` with a minimal role. |
| REST API | `%ZHCMP.REST.Dispatch`, web application `/api/hcmp` | One `%CSP.REST` dispatch class. Every request passes `%ZHCMP.REST.Authz:Check` first (one policy table, first match wins), then a handler that delegates to a `%ZHCMP.Portal.*` class and writes its JSON. Password authentication. |
| Portal logic | `src/%ZHCMP/Portal/` | One class per area (Users, Databases, Mirror, Interop.*, Health, ...). Each calls the same product APIs the stock Management Portal uses (`Security.*`, `Config.*`, `SYS.*`, `Ens.*`, `HS.*`), so validation and side effects are the product's own. |
| Data | `src/%ZHCMP/Data/` | `Node` (registered instances, passwords encrypted), `Settings` (singleton), `AuditLog` (append-only). |
| Utilities | `src/%ZHCMP/Util/` | `Secrets` (AES-256 with the node key `<mgr>/hcmp-node.key`), `Json` (dynamic objects to and from the arrays the `Config.*` APIs take), `Compat` (differences between IRIS versions). |
| Install | `preload/HCMPBoot/`, `src/%ZHCMP/Install*`, `module.xml` | The single-XML bootstrap, `Setup`/`Uninstall`, and the remote install through Atelier. |

Everything lives in database `HCMP`, reached from every namespace through three `%ALL` mappings; HCMP writes nothing into a
system database. Details: `install.md`.

## Requests

- The SPA sends at most one request per destination at a time (FIFO queue in `lib/apiClient.ts`). This keeps the license's
  connection count low; calls to different instances never wait for each other.
- Writes must be `application/json` or carry the `X-HCMP-Request` header (CSRF guard); GET requests never change anything.
- Errors come back as JSON `{ "error": "..." }` in English, whatever the browser language.

## Licence-gated menu

`%ZHCMP.Portal.Licensing:Features` is the one map from a feature name to a licence check (`interoperability`, `fhir`,
`healthShare`, `sharding`, `integratedML`, `mirror`, `ecp`, ...). `GET /license/features` returns it and the sidebar hides what the
key does not allow. The API refuses the same calls with 403, so hiding is never the only protection.

## Several instances

- **Instance rail.** Every registered instance (`%ZHCMP.Data.Node`) appears in the rail on the left. Selecting one sends every
  call through `/api/hcmp/remote/:id/<path>` (`%ZHCMP.Portal.Remote`), which forwards it to that instance's HCMP **as the logged-in
  user**: the remote instance authenticates, authorizes and audits that user itself. Stored service credentials are never used by
  the proxy.
- **Self-install.** `%ZHCMP.Install.Remote` installs HCMP on another instance through its Atelier REST API: it uploads the bootstrap
  class and compiles it, which installs everything else. No SSH, no file copy by hand. It only runs after the user confirms.
- **Discovery.** On a mirror primary, `POST /instances/discover` registers every mirror member whose Web Gateway answers.

## Mirror configuration sync

The mirror replicates databases, not configuration. HCMP closes that gap.

- **Baseline** (`%ZHCMP.Portal.Sync`). An inventory of the mirror-relevant categories, in dependency order: resources, roles, users,
  SSL/TLS configurations (with their certificate and key files), X.509 credentials, databases, namespaces, global/routine/package
  mappings, web applications, tasks, Interoperability settings. Each item carries the object's own IRIS export and a hash of its
  canonical content (host-specific fields removed). The primary compares its inventory with each member's and shows a preview:
  missing items are ticked, different ones are not. The user applies the selection.
- **Auto-sync** (`%ZHCMP.Portal.AutoSync`, task `%ZHCMP.Task.AutoSync`). When "Keep all mirror member configs up to date" is on
  (off by default, switching it on asks for confirmation), the primary repeats the diff every cycle and applies every difference,
  deletions included, without asking. A write made through HCMP triggers a cycle right away; the task catches changes made
  elsewhere. Items that need a database the member does not have yet stay "pending" and are retried.
- **Never synchronised:** the mirror configuration itself, journal, startup and memory settings, encryption keys, the licence, and
  HCMP's own database, namespace and node key.
- **Initial copy** (`%ZHCMP.Portal.MirrorCopy`). A database newly added to the mirror is copied to the other members with an online
  backup on the primary, streamed in chunks with a SHA-256 per file (or read from shared storage), then restored, activated and
  caught up on each member.

Every sync, copy, install and settings change is written to `%ZHCMP.Data.AuditLog`. Passwords and file contents are never logged.

## Secrets

Passwords of registered instances are encrypted with AES-256-CBC (random IV per value) under the node key `<mgr>/hcmp-node.key`
(mode 600). The key is not in the HCMP database, so a database backup alone does not reveal them, and it is never replicated.
No API response returns a stored secret: secret fields are write-only.

## Tests

- `frontend/scripts/*.test.mjs`: static checks on the SPA (authorization gate, licence gate, reference pickers). Run with
  `node --test frontend/scripts/`.
- `tests/api/*_test.py`: end-to-end tests against a running instance over the REST API (`python3 -I tests/api/crud_test.py`).
  Each file's header says which lab it needs. Labs are started with `scripts/lab-up.sh` (two-member mirror plus a spare),
  `scripts/mirror-lab-up.sh`, `scripts/ecp-lab-up.sh` and `scripts/tls/lab-up.sh`. They need Docker, access to
  `containers.intersystems.com` and an IRIS licence key in `.iriskey/iris.key` (git-ignored). Lab passwords are throwaway values.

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
| Misc.tsx | MFT connections: SSL/TLS configuration | sslConfig |
| Misc.tsx | ML configurations: Owner | user |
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
