# HCMP authorization

HCMP adds its own permission layer on top of IRIS login. Every `/api/hcmp` request is checked **once**, in
`HCMP.REST.Dispatch:OnPreDispatch` -> `HCMP.REST.Authz:Check`, before any handler runs. The single rules table is
the `Policy` XData of `src/HCMP/REST/Authz.cls`.

## Resources and roles

Created idempotently by `HCMP.Install.Setup` (`SetupSecurity`; re-run `Setup` after adding databases, see below).
IRIS accepts `%`-prefixed user names, HCMP uses `HCMP_*` to keep them apart from system ones.

| Resource | Covers |
|---|---|
| `HCMP_View` | every read (GET) not listed below |
| `HCMP_Operate` | processes (terminate), background tasks (compact/defragment/truncate), web sessions, DB mount/dismount, SQL execution/explain/cancel/purge, globals edit/kill, class/routine delete, xDBC error purge, **Interoperability: production start/stop/update/recover, item enable/disable, message resend** (`/interop/*`; production editing will need `HCMP_Config`) |
| `HCMP_Security` | users, roles, resources, applications, SSL/TLS, services, security settings, auditing, phone providers, X.509, LDAP, OAuth2, certificate upload, **encryption (also reads)**, licence key validate/upload/activate |
| `HCMP_Config` | namespaces, databases (create/edit/delete), mappings, `config-singleton`/`config-list` areas (ECP, journal, WQM, NLS, startup, ...), servers, report servers, MFT, IntegratedML |
| `HCMP_Mirror` | mirror topology writes (`/mirror/*` POST/PUT), **node registry, config sync and remote install (all methods, also reads)** |

| Role | Holds |
|---|---|
| `HCMP_Viewer` | `HCMP_View` |
| `HCMP_Operator` | View + Operate |
| `HCMP_Administrator` | all five |

The roles hold **only HCMP resources**. `%All` passes every check (IRIS resource semantics). HCMP resources only have `USE`.
A user with no role at all is refused by IRIS before HCMP runs (bare 403).

## Application role and de-escalation

The `/api/hcmp` web application has `MatchRoles = ":%All"` (`HCMP.Install.EngineRole`): every request runs with `%All` so the
handlers can do what they do. A dedicated role was tried first and does not work: the handlers use `%SQL.Statement` class queries on
`Security.*`/`Config.*`/`SYS.*`, IRIS checks SQL EXECUTE/SELECT privileges for those against the caller's roles and answers
SQLCODE -99, which the lists swallowed as **empty results** (confirmed live, also with `%Manager`). So the gate is HCMP's, not IRIS's:

1. `OnPreDispatch` -> `Authz.Check` evaluates the resource against the caller's **own** roles (`Authz.HasResource`: `NEW $ROLES`,
   roles = `Security.Users` roles + `HCMPStatic`, `Security.Check`; the engine role is restored on exit). Verified live: a `%Manager` user
   without HCMP roles gets no permissions.
2. Endpoints that run user-supplied code or touch arbitrary data - the `UserContext` XData of `Authz`: `/sql`, `/sql/explain`,
   `/globals*`, `/classes*`, `/routines*` - call `Authz.DropEngine()`: `$ROLES` = the user's own roles + `HCMPStatic` (`%DB_IRISSYS:R`, needed to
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
| * | `/nodes*`, `/sync/*`, `/install/*` | `HCMP_Mirror` |
| W | `/mirror/*` | `HCMP_Mirror` |
| W | `/databases/*/mount`, `/databases/*/dismount` | `HCMP_Operate` |
| W | `/licensing/key/*`, `/users*`, `/roles*`, `/resources*`, `/applications*`, `/certificates*`, `/ssl-configs*`, `/services*`, `/security-settings*`, `/audit/*`, `/phone-providers*`, `/x509-credentials*`, `/ldap-configs*`, `/oauth2-clients*` | `HCMP_Security` |
| W | `/namespaces*`, `/databases*`, `/mappings*`, `/config-singleton/*`, `/config-list/*`, `/servers*`, `/report-servers*`, `/mft-connections*`, `/ml-configs*`, `/ml-default` | `HCMP_Config` |
| W | `/interop/*` | `HCMP_Operate` |
| W | `/processes/*`, `/background-tasks/*`, `/csp-sessions/*`, `/sql*`, `/globals/*`, `/classes/*`, `/routines/*`, `/xdbc-errors*` | `HCMP_Operate` |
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

## Interoperability (M18 phase 1)

`GET /interop/*` needs only `HCMP_View`, and that includes **message bodies** (Message Viewer detail), which in a health integration
can hold patient data. There is no narrower read permission yet:
treat `HCMP_Viewer` as "may read interoperability messages". A dedicated
`HCMP_Messages` resource is a candidate for phase 2. Writes (`POST /interop/...`: start, stop, update, recover, item enable/disable,
resend) need `HCMP_Operate`; they run as the engine role like every other handler, the gate is HCMP's.
