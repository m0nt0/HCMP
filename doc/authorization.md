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
| `IMPHC_Operate` | processes (terminate), background tasks (compact/defragment/truncate), web sessions, task manager, DB mount/dismount, SQL execution/explain/cancel/purge, globals edit/kill, class/routine delete, xDBC error purge |
| `IMPHC_Security` | users, roles, resources, applications, SSL/TLS, services, security settings, auditing, phone providers, X.509, LDAP, OAuth2, certificate upload, **encryption (also reads)**, licence key validate/upload/activate |
| `IMPHC_Config` | namespaces, databases (create/edit/delete), mappings, `config-singleton`/`config-list` areas (ECP, journal, WQM, NLS, startup, ...), servers, report servers, MFT, IntegratedML |
| `IMPHC_Mirror` | mirror topology writes (`/mirror/*` POST/PUT), **node registry, config sync and remote install (all methods, also reads)** |

| Role | Holds | Also carries (IRIS resources the underlying calls need) |
|---|---|---|
| `IMPHC_Viewer` | `IMPHC_View` | `%DB_IRISSYS:R` |
| `IMPHC_Operator` | View + Operate | `%DB_IRISSYS:RW`, `%Admin_Operate` |
| `IMPHC_Administrator` | all five | `%Admin_Operate/Manage/Secure`, `%Development`, `%DB_*:RW` for every database resource existing at install time (except IRISSECURITY/IRISAUDIT/IRISMETRICS) |

`%All` passes every check (IRIS resource semantics). IMPHC resources only have the `USE` permission.
Why the roles carry IRIS resources too: `Security.*`, `Config.*`, `SYS.*` check the *caller's* own privileges; an
IMPHC resource alone would pass the gate and then fail inside IRIS. A user with no role at all is refused by IRIS before
IMPHC runs (403 without body).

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
| W | `/processes/*`, `/background-tasks/*`, `/csp-sessions/*`, `/tasks*`, `/sql*`, `/globals/*`, `/classes/*`, `/routines/*`, `/xdbc-errors*` | `IMPHC_Operate` |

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
- Database resources created after `Setup` are not in `IMPHC_Administrator`; re-run `IMPHC.Install.Setup`.
- Tests: `tests/api/authz_test.py` (throwaway users per role; optional peer check with `IMPHC_PEER`, `IMPHC_PEER_HOST`),
  `frontend/scripts/authz-gate.test.mjs`.
