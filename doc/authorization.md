# HCMP authorization

HCMP adds its own permission layer on top of IRIS login. Every `/api/hcmp` request is checked **once**, in
`%ZHCMP.REST.Dispatch:OnPreDispatch` -> `%ZHCMP.REST.Authz:Check`, before any handler runs. The single rules table is
the `Policy` XData of `src/%ZHCMP/REST/Authz.cls`.

## Resources and roles

Created idempotently by `%ZHCMP.Install.Setup` (`SetupSecurity`; re-run `Setup` after adding databases, see below).
IRIS accepts `%`-prefixed user names, HCMP uses `HCMP_*` to keep them apart from system ones.

| Resource | Covers |
|---|---|
| `HCMP_View` | every read (GET) not listed below (incl. `/ecp/status`, `/ecp/servers/*/databases`) |
| `HCMP_Operate` | processes (terminate), lock removal, journal reads and purges, background tasks (compact/defragment/truncate), web sessions, DB mount/dismount, SQL execution/explain/cancel/purge, globals edit/kill, class/routine delete, xDBC error purge, **Interoperability: production start/stop/update/recover, item enable/disable, message resend, suspended resubmit/discard, purge, test requests** |
| `HCMP_Security` | **Interoperability credentials (also reads)**, users, roles, resources, applications, SSL/TLS, services, security settings, auditing, phone providers, X.509, LDAP, OAuth2, certificate upload, **encryption (also reads)**, licence key validate/upload/activate |
| `HCMP_Config` | namespaces, databases (create/edit/delete), mappings, `config-singleton`/`config-list` areas (ECP, journal, WQM, NLS, startup, ...), servers, report servers, MFT, IntegratedML, **Interoperability production editing, system default settings, lookup tables** |
| `HCMP_Mirror` | mirror topology writes (`/mirror/*` POST/PUT), **node registry, config sync and remote install (all methods, also reads)** |

| Role | Holds |
|---|---|
| `HCMP_Viewer` | `HCMP_View` |
| `HCMP_Operator` | View + Operate |
| `HCMP_Administrator` | all five |

The roles hold **only HCMP resources**. `%All` passes every check (IRIS resource semantics). HCMP resources only have `USE`.
A user with no role at all is refused by IRIS before HCMP runs (bare 403).

## Application role and de-escalation

The `/api/hcmp` web application has `MatchRoles = ":%All"` (`%ZHCMP.Install.EngineRole`): every request runs with `%All` so the
handlers can do what they do. A dedicated role was tried first and does not work: the handlers use `%SQL.Statement` class queries on
`Security.*`/`Config.*`/`SYS.*`, IRIS checks SQL EXECUTE/SELECT privileges for those against the caller's roles and answers
SQLCODE -99, which the lists swallowed as **empty results** (confirmed live, also with `%Manager`). So the gate is HCMP's, not IRIS's:

1. `OnPreDispatch` -> `Authz.Check` evaluates the resource against the caller's **own** roles (`Authz.HasResource`: `NEW $ROLES`,
   roles = `Security.Users` roles + `HCMPContext`, `Security.Check`; the engine role is restored on exit). Verified live: a `%Manager` user
   without HCMP roles gets no permissions.
2. Endpoints that run user-supplied code or touch arbitrary data - the `UserContext` XData of `Authz`: `/sql`, `/sql/explain`,
   `/globals*`, `/classes*`, `/routines*` - call `Authz.DropEngine()`: `$ROLES` = the user's own roles + `HCMPContext` (`%DB_HCMP:R,%DB_IRISSYS:R`, needed to
   keep reading HCMP's own code). An `HCMP_Operator` is therefore **not** %All through SQL/globals: it needs its own IRIS rights
   (e.g. `%DB_USER:RW` + SQL SELECT on a table; `%Development_CodeModify` for global set/kill). Without them: 400/403 with the IRIS reason.
   Unhandled IRIS errors (`<PROTECT>`, "not privileged") are returned by `Dispatch.Http500` as 403 `{"error": ...}`, never a raw 500.
3. `/tasks` writes need `HCMP_Security` (a task runs arbitrary code as any user), not Operate.

Every other handler runs as %All and relies on the policy table, which is default-deny for writes. Anything reachable without
`HCMP_View` returns no data: only `/health`, `/me`, `/license/features` are open to any authenticated user. Caveat: a user's own
roles are read from `Security.Users` (directly granted roles; LDAP/delegated role assignment is not seen).

## Rules (first match wins)

Columns: method (`GET`, `W` = any non-GET, `*`), URL pattern (`*` = any characters), required resource (`-` = any
authenticated user). A GET with no rule needs `HCMP_View`. **A write with no rule is denied** (default-deny):
403 `{"error":"No HCMP authorization rule for POST /x (denied by default)"}`. A missing resource gives
403 `{"error":"Requires HCMP_Mirror:USE"}`. `OPTIONS` (CORS preflight) is not gated.

| Method | Pattern | Needs |
|---|---|---|
| GET | `/health`, `/me`, `/license/features` | any authenticated user |
| * | `/encryption*` | `HCMP_Security` |
| * | `/remote/*` (instance proxy, see below) | `HCMP_View` locally; the remote decides |
| * | `/nodes*`, `/sync/*`, `/install/*` | `HCMP_Mirror` |
| W | `/mirror/*` | `HCMP_Mirror` |
| W | `/databases/*/mount`, `/databases/*/dismount` | `HCMP_Operate` |
| W | `/databases/*/encrypt` (encrypt an existing database: dismounts it, then remounts) | `HCMP_Security` |
| W | `/licensing/key/*`, `/users*`, `/roles*`, `/resources*`, `/applications*`, `/certificates*`, `/ssl-configs*`, `/services*`, `/security-settings*`, `/audit/*`, `/phone-providers*`, `/x509-credentials*`, `/ldap-configs*`, `/oauth2-clients*` | `HCMP_Security` |
| W | `/namespaces*`, `/databases*`, `/mappings*`, `/config-singleton/*`, `/config-list/*`, `/servers*`, `/report-servers*`, `/mft-connections*`, `/ml-configs*`, `/ml-default` | `HCMP_Config` |
| W | `/interop/*` | `HCMP_Operate` |
| W | `/processes/*` (and GET `/processes/*/variables`), `/journals/*` (incl. GET `/journals/records`), `/background-tasks/*`, `/locks/*`, `/external-language-servers/*` and `/zen-report-servers/*` (start/stop), `/csp-sessions/*`, `/sql*`, `/globals/*`, `/classes/*`, `/routines/*`, `/xdbc-errors*` | `HCMP_Operate` |
| W | `/tasks*` | `HCMP_Security` |

Reads of the registry/sync/encryption need more than View because they expose node credentials' owners, password
hashes in the sync inventory, and key IDs.

## Node-to-node calls

The primary calls members' `/health` (open), `/sync/settings`, `/sync/inventory`, `/sync/import` and the install
endpoints with the credentials stored in the node registry. Those routes need **`HCMP_Mirror`** on the *member*, so
register nodes with an account holding `HCMP_Administrator` (or a custom role with `HCMP_Mirror` + what sync needs).
The installer path (`/api/atelier`) is IRIS's own and still needs `%Developer` + `%Admin_Secure` (plan 15.11).
"Test connection" reports `Connection OK, but the node's account lacks HCMP_Mirror` when `/health` works and
`/sync/settings` answers 403.

## `GET /me` and the UI

`{"username","roles":[...],"permissions":["HCMP_View",...]}`; `permissions` = HCMP resources the user holds.
The SPA fetches it once after login (`lib/authz.tsx`, next to `LicenseProvider`):
- nav leaves carry `needs?: Permission` (default `HCMP_View`; Nodes/Config Sync/Install -> `HCMP_Mirror`, Encryption ->
  `HCMP_Security`); missing = disabled with tooltip "Requires <resource>", and a direct URL shows the same message;
- `CrudListPage` takes `needs` (New/Edit/Delete) and `canDelete(row)`; other pages lock their write buttons with
  `useLock(permission)`. The UI fails open until `/me` has loaded; the API is the real boundary.

## Operating notes

- Existing users lose write access after upgrading until they get a role (`HCMP_Operator`/`HCMP_Administrator`) or one of
  the resources. `_SYSTEM`/`%All` are unaffected.
- Roles are node-local; sync them with the mirror security sync like any role.
- Tests: `tests/api/authz_test.py` (throwaway users per role; optional peer check with `HCMP_PEER`, `HCMP_PEER_HOST`),
  `frontend/scripts/authz-gate.test.mjs`.

## Browser protections

- **CSRF.** IRIS answers a 401 with `WWW-Authenticate: Basic`, so a browser may cache the login and attach it to requests that
  another site triggers. Every write (anything but GET/HEAD/OPTIONS) must therefore be `application/json` or carry the header
  `X-HCMP-Request`, otherwise it is answered 415 before authorization. An HTML form can send neither without a CORS preflight,
  and the API grants no cross-origin access (no `Access-Control-Allow-Origin`). The SPA's multipart uploads send the header.
- **SPA headers** (`%ZHCMP.REST.Static`):
  - `Content-Security-Policy`: own files only, `frame-ancestors 'none'`;
  - `X-Frame-Options: DENY`;
  - `X-Content-Type-Options: nosniff` (the API sends it too);
  - `Referrer-Policy: no-referrer`.
- **No side effects on GET.** Registering mirror members is `POST /instances/discover` (`HCMP_View`), never part of a GET, and
  HCMP is never installed on another instance without the user's confirmation (`POST /nodes/:id/install`).
- **Login storage.** The SPA keeps the login in `sessionStorage`: it is gone when the tab closes, and React escapes all output (no
  `innerHTML`). Use https: Basic authentication sends the password with every request.

## Interoperability (M18 phases 1 and 2)

Resource `HCMP_Messages` (in HCMP_Operator and HCMP_Administrator) guards message **bodies**, which in a health integration can hold
patient data. Rules (`%ZHCMP.REST.Authz` Policy, first match wins; `/interop/:ns/...`, executed in that namespace):

| Request | Needs |
|---|---|
| `GET` everything else (productions, items, settings metadata, message headers, trace, event log, queues, jobs, suspended list, default settings, lookup tables, test targets) | `HCMP_View` |
| `GET .../messages/:id` (header + body + session trace), `GET .../suspended/:id/body` | `HCMP_Messages` |
| any method `.../credentials*` (**reads too**: user names are security data; passwords are never returned by any call) | `HCMP_Security` |
| `POST/PUT/DELETE .../config/*` (add, clone, remove item; edit item; edit production settings; `.../config/:prod/classes/:type` and the GETs under it are reads) | `HCMP_Config` |
| `POST/PUT/DELETE .../default-settings*` and `.../lookup*` (entries, table delete, XML import) | `HCMP_Config` |
| `POST .../suspended/:id/edit-resubmit` | `HCMP_Messages` **and** `HCMP_Operate` (the second checked in the handler: one resource per rule) |
| `POST/PUT/DELETE .../rules*` and `.../dtls*` (new class, save + compile, delete; M18 phase 3) | `HCMP_Config` |
| `POST .../rules/:name/test` and `POST .../dtls/:name/test` (evaluate / transform; nothing is sent or stored) | `HCMP_Operate`; **plus `HCMP_Messages` when the input is an existing message (`messageId`), checked in the handler** because it reads a message body. Pasted text needs only Operate |
| `POST/PUT/DELETE .../bpls*`, `.../recmaps*` (new, save + compile, regenerate, delete; M18 phase 4) and `POST .../deploy/export`, `.../deploy/preview`, `.../deploy/apply` | `HCMP_Config` |
| `POST .../recmaps/:name/test` (parse pasted sample data; nothing stored) | `HCMP_Operate` |
| `GET .../bpls*`, `.../recmaps*` | `HCMP_View` |
| **Audit of Interoperability writes** | every successful non-GET `/interop/*` call writes one `%ZHCMP.Data.AuditLog` row (category `interop`, actor = user, target = namespace, message `METHOD <path after the namespace>`), centrally in `Dispatch:InteropReply`. The request body is never logged. Shown in the audit list of Mirror > Config Sync (`GET /sync/audit`, HCMP_Mirror) |
| `GET .../rules/:name`, `.../dtls/:name`, `.../props`, `.../classes` (definitions, property trees, class search) | `HCMP_View` (class metadata only, no message data) |
| every other write: start/stop/update/recover, item enable/disable, message resend, suspended resubmit/discard, purge (also the dry run), test request | `HCMP_Operate` |

Handlers run as the engine role like every other handler; the gate is HCMP's. "Update production" (applying saved editing to a running
production) is `.../productions/:name/update` = `HCMP_Operate`, so an operator can apply, but only HCMP_Config can change.

## Health / FHIR (M18 phase 6, `/fhir/*`)

FHIR administration of the foundation namespaces (`%ZHCMP.Portal.Health`, detail in doc/health-fhir.md). The gate on the menu is license feature
`fhir` **and** the `HSLIB` namespace (`GET /license/features` -> `features.fhir` + `hslib`), never `healthShare`. Rules (first match wins):

| Request | Needs |
|---|---|
| `GET .../endpoints/:id/search` (the search tester: a GET through the server's own API, returns **patient data**) | `HCMP_Messages` (reused as "clinical data"; same resource as Interoperability message bodies) |
| `POST/DELETE .../endpoints/:id/reindex` (start / stop a reindex job) | `HCMP_Operate` |
| every other write: `POST /fhir/namespaces` (new foundation namespace), `POST/PUT/DELETE .../endpoints*` (create, edit/enable/disable, add packages, delete/reset/decommission), `POST .../packages/import`, `POST .../packages/upload`, `DELETE .../packages/:id`, bulk `POST .../export`, `POST .../import`, `POST .../import/upload`, `DELETE .../transfers/:key` (cancel), custom search parameters `POST/DELETE .../searchparams*` | `HCMP_Config` |
| every GET else (info, namespaces, setup, endpoints, detail with counts, counts, jobs, packages, `.../searchparams`, `.../transfers[/:key]`) | `HCMP_View` |
| **Audit of Health writes** | every successful non-GET `/fhir/*` call writes one `%ZHCMP.Data.AuditLog` row (category `health`, actor = user, target = namespace, message `METHOD <path after /fhir/>` plus `url=` of a created endpoint, `path=` of an export/import and `action=`), centrally in `Dispatch:HealthReply`. No request body, no patient data. Shown in `GET /sync/audit` like the interop lines |

`GET /me` is unchanged (no new resource).
## Interoperability phase 5 (EDI schemas, DICOM, PubSub, workflow, service registry) and the HCMP audit log

| Request | Needs |
|---|---|
| `GET .../schemas*`, `.../dicom/associations`, `.../pubsub/domains*`, `.../workflow/roles`, `.../workflow/users`, `.../registry/services*` (browse, list, view) | `HCMP_View` |
| `POST .../schemas/render` (HL7 text rendered against a DocType; read-only, nothing stored, **not audited**) | `HCMP_View` |
| `POST/DELETE .../schemas/:std/...` (import a custom schema, delete a custom category), `POST/PUT/DELETE .../dicom/*`, `.../pubsub/*`, `.../workflow/*` (roles, members, users, tasks), `.../registry/*` | `HCMP_Config` |
| `GET .../workflow/tasks` (task subjects and messages) | `HCMP_Config` |
| `GET .../workflow/worklist` and `POST .../workflow/worklist/:id/take|release|complete` (a workflow user's tasks) | `HCMP_Operate` |
| `GET .../messages/:id` (now also carries the HL7 segment view `body.hl7` and the DICOM dataset `body.dicom`) | `HCMP_Messages` (unchanged) |
| `GET /audit-log` (**HCMP audit log**: filters category, user, target, text, from, to; paged) | `HCMP_Security` |

All phase 5 writes are audited like every other `/interop/*` write (category `interop`); they show in `GET /audit-log` and in the
mirror page's `GET /sync/audit` (HCMP_Mirror). No new resource, so `GET /me` is unchanged.

## Remote instances (the instance rail)

HCMP installed on one instance can manage others: register them (Mirror > Nodes, or "+" in the instance rail) and select one in the
rail. The whole UI then sends every call to `/api/hcmp/remote/:id/<path>` on the first instance, which forwards it to
`<node base URL>/api/hcmp/<path>` (`%ZHCMP.Portal.Remote`, route `/remote/:id/(.*)` for GET/POST/PUT/DELETE).

**Identity is propagated, not replaced.** The proxy forwards the caller's own `Authorization` header (the SPA sends Basic with
the login it holds in sessionStorage) and nothing else of the browser request except the query string, body and content type.
The node's stored service credentials are never used by the proxy.

**Per-instance login.** When the account differs there (or exists only there), the SPA asks for that instance's login and sends
it as `X-HCMP-Remote-Authorization`; the proxy forwards THAT as `Authorization` to the instance, instead of the local login. The
request itself is still authenticated locally with the local `Authorization` (a valid remote login never replaces the local one:
tested in remote_test). The per-instance login lives in sessionStorage like the main login and is cleared on sign out.

So on the remote instance:

- the same username must exist there with the same password (otherwise the remote answers **401**, passed through; the SPA shows it
  as an error and does not log you out of the first instance);
- the remote's own `Authz` decides: a `HCMP_Viewer` gets 403 for a write there, whatever he may do locally;
- the remote's own audit records the user (IRIS audit and HCMP's audit log), the first instance records a summary line.

**Local gate:** `*  /remote/*  HCMP_View` (any method): without `HCMP_View` locally the proxy answers 403. Nothing else is decided
locally. Registering/editing/removing instances stays `HCMP_Mirror` (`/nodes*`); the rail reads `GET /instances` (id, host, port, https,
display name only, `HCMP_View`).

**Checks in the proxy:** unknown node id -> 404; the path is accepted only if it is made of `A-Za-z0-9_./:%~+,=@ -`, does not start
with `/`, contains no `..`, `\`, `//`, `://`, `?`, `#` or control character - raw and after URL-decoding (3 rounds) - and is not
`remote/...` (no chaining); the request always goes to `/api/hcmp/` + path of the registered host/port/https/SSL config (no redirect
following, so no SSRF); 30 s timeout (504), transport error 502; responses over 16 MB are refused (502); no client headers other than
`Authorization` and `Content-Type` are forwarded and only status + content type come back (no hop-by-hop headers); credentials are
never logged. Writes get a local audit line: category `remote`, actor = the user, target = node host, message `METHOD /path -> status`
(query string left out).

**Registry:** a node needs only host, port, https/SSL config (and an optional display name). Service credentials are optional and
needed only for remote install and mirror config sync (those calls still use them). `POST /nodes/:id/test` on a node without
credentials tests with the caller's own identity. Entering `username:""` and `password:""` in a `PUT /nodes/:id` forgets stored
credentials. The "+" dialog asks for administrator credentials only to install HCMP on a node that has none, uses them once and
forgets them.

**http warning:** with `http` the user's password crosses the network in clear text on every proxied call (Basic auth). The dialog,
the "Managing ..." banner and the rail tooltips say so; use https (SSL config of the first instance) outside trusted networks.

**Limits:** multipart uploads (certificate upload) are not proxied; the remote must run a compatible HCMP; the proxy needs the
`Authorization` header, so it works with the SPA's Basic login, not with cookie-only sessions.
