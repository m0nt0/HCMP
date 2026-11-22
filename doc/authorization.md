# IMPHC authorization

IMPHC adds its own permission layer on top of IRIS login. Every `/api/imphc` request is checked **once**, in
`IMPHC.REST.Dispatch:OnPreDispatch` -> `IMPHC.REST.Authz:Check`, before any handler runs. The single rules table is
the `Policy` XData of `src/IMPHC/REST/Authz.cls`.

## Resources and roles

Created idempotently by `IMPHC.Install.Setup` (`SetupSecurity`; re-run `Setup` after adding databases, see below).
IRIS accepts `%`-prefixed user names, IMPHC uses `IMPHC_*` to keep them apart from system ones.

| Resource | Covers |
|---|---|
| `IMPHC_View` | every read (GET) not listed below |
| `IMPHC_Operate` | processes (terminate), background tasks (compact/defragment/truncate), web sessions, DB mount/dismount, SQL execution/explain/cancel/purge, globals edit/kill, class/routine delete, xDBC error purge |
| `IMPHC_Security` | users, roles, resources, applications, SSL/TLS, services, security settings, auditing, phone providers, X.509, LDAP, OAuth2, certificate upload, **encryption (also reads)**, licence key validate/upload/activate |
| `IMPHC_Config` | namespaces, databases (create/edit/delete), mappings, `config-singleton`/`config-list` areas (ECP, journal, WQM, NLS, startup, ...), servers, report servers, MFT, IntegratedML |
| `IMPHC_Mirror` | mirror topology writes (`/mirror/*` POST/PUT), **node registry, config sync and remote install (all methods, also reads)** |

| Role | Holds |
|---|---|
| `IMPHC_Viewer` | `IMPHC_View` |
| `IMPHC_Operator` | View + Operate |
| `IMPHC_Administrator` | all five |

The roles hold **only IMPHC resources**. `%All` passes every check (IRIS resource semantics). IMPHC resources only have `USE`.
A user with no role at all is refused by IRIS before IMPHC runs (bare 403).

## Application role and de-escalation

The `/api/imphc` web application has `MatchRoles = ":%All"` (`IMPHC.Install.EngineRole`): every request runs with `%All` so the
handlers can do what they do. A dedicated role was tried first and does not work: the handlers use `%SQL.Statement` class queries on
`Security.*`/`Config.*`/`SYS.*`, IRIS checks SQL EXECUTE/SELECT privileges for those against the caller's roles and answers
SQLCODE -99, which the lists swallowed as **empty results** (confirmed live, also with `%Manager`). So the gate is IMPHC's, not IRIS's:

1. `OnPreDispatch` -> `Authz.Check` evaluates the resource against the caller's **own** roles (`Authz.HasResource`: `NEW $ROLES`,
   roles = `Security.Users` roles + `IMPHCStatic`, `Security.Check`; the engine role is restored on exit). Verified live: a `%Manager` user
   without IMPHC roles gets no permissions.
2. Endpoints that run user-supplied code or touch arbitrary data - the `UserContext` XData of `Authz`: `/sql`, `/sql/explain`,
   `/globals*`, `/classes*`, `/routines*` - call `Authz.DropEngine()`: `$ROLES` = the user's own roles + `IMPHCStatic` (`%DB_IRISSYS:R`, needed to
   keep reading IMPHC's own code). An `IMPHC_Operator` is therefore **not** %All through SQL/globals: it needs its own IRIS rights
   (e.g. `%DB_USER:RW` + SQL SELECT on a table; `%Development_CodeModify` for global set/kill). Without them: 400/403 with the IRIS reason.
   Unhandled IRIS errors (`<PROTECT>`, "not privileged") are returned by `Dispatch.Http500` as 403 `{"error": ...}`, never a raw 500.
3. `/tasks` writes need `IMPHC_Security` (a task runs arbitrary code as any user), not Operate.

Every other handler runs as %All and relies on the policy table, which is default-deny for writes. Anything reachable without
`IMPHC_View` returns no data: only `/health`, `/me`, `/license/features` are open to any authenticated user. Caveat: a user's own
roles are read from `Security.Users` (directly granted roles; LDAP/delegated role assignment is not seen).

## Rules (first match wins)

Columns: method (`GET`, `W` = any non-GET, `*`), URL pattern (`*` = any characters), required resource (`-` = any
authenticated user). A GET with no rule needs `IMPHC_View`. **A write with no rule is denied** (default-deny):
403 `{"error":"No IMPHC authorization rule for POST /x (denied by default)"}`. A missing resource gives
403 `{"error":"Requires IMPHC_Mirror:USE"}`. `OPTIONS` (CORS preflight) is not gated.

| Method | Pattern | Needs |
|---|---|---|
| GET | `/health`, `/me`, `/license/features` | any authenticated user |
| * | `/encryption*` | `IMPHC_Security` |
| * | `/nodes*`, `/sync/*`, `/install/*` | `IMPHC_Mirror` |
| W | `/mirror/*` | `IMPHC_Mirror` |
| W | `/databases/*/mount`, `/databases/*/dismount` | `IMPHC_Operate` |
| W | `/licensing/key/*`, `/users*`, `/roles*`, `/resources*`, `/applications*`, `/certificates*`, `/ssl-configs*`, `/services*`, `/security-settings*`, `/audit/*`, `/phone-providers*`, `/x509-credentials*`, `/ldap-configs*`, `/oauth2-clients*` | `IMPHC_Security` |
| W | `/namespaces*`, `/databases*`, `/mappings*`, `/config-singleton/*`, `/config-list/*`, `/servers*`, `/report-servers*`, `/mft-connections*`, `/ml-configs*`, `/ml-default` | `IMPHC_Config` |
| W | `/processes/*`, `/background-tasks/*`, `/csp-sessions/*`, `/sql*`, `/globals/*`, `/classes/*`, `/routines/*`, `/xdbc-errors*` | `IMPHC_Operate` |
| W | `/tasks*` | `IMPHC_Security` |

Reads of the registry/sync/encryption need more than View because they expose node credentials' owners, password
hashes in the sync inventory, and key IDs.

## Node-to-node calls

The primary calls members' `/health` (open), `/sync/settings`, `/sync/inventory`, `/sync/import` and the install
endpoints with the credentials stored in the node registry. Those routes need **`IMPHC_Mirror`** on the *member*, so
register nodes with an account holding `IMPHC_Administrator` (or a custom role with `IMPHC_Mirror` + what sync needs).
The installer path (`/api/atelier`) is IRIS's own and still needs `%Developer` + `%Admin_Secure` (plan 15.11).
"Test connection" reports `Connection OK, but the node's account lacks IMPHC_Mirror` when `/health` works and
`/sync/settings` answers 403.

## `GET /me` and the UI

`{"username","roles":[...],"permissions":["IMPHC_View",...]}`; `permissions` = IMPHC resources the user holds.
The SPA fetches it once after login (`lib/authz.tsx`, next to `LicenseProvider`):
- nav leaves carry `needs?: Permission` (default `IMPHC_View`; Nodes/Config Sync/Install -> `IMPHC_Mirror`, Encryption ->
  `IMPHC_Security`); missing = disabled with tooltip "Requires <resource>", and a direct URL shows the same message;
- `CrudListPage` takes `needs` (New/Edit/Delete) and `canDelete(row)`; other pages lock their write buttons with
  `useLock(permission)`. The UI fails open until `/me` has loaded; the API is the real boundary.

## Operating notes

- Existing users lose write access after upgrading until they get a role (`IMPHC_Operator`/`IMPHC_Administrator`) or one of
  the resources. `_SYSTEM`/`%All` are unaffected.
- Roles are node-local; sync them with the mirror security sync like any role.
- Tests: `tests/api/authz_test.py` (throwaway users per role; optional peer check with `IMPHC_PEER`, `IMPHC_PEER_HOST`),
  `frontend/scripts/authz-gate.test.mjs`.
