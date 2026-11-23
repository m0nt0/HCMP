# Health / FHIR server administration (M18 phase 6)

IRIS for Health 2026.3 has no ZEN page for FHIR administration: the FHIR Server Configuration SPA sits on the REST handlers
`HS.FHIRServer.Management.REST.v1.*` (`Utils` = the logic, `impl` = the HTTP shell), `HS.FHIRServer.Installer`, `ServiceAdmin` and
`HS.FHIRServer.Config.REST.v1` (reindex). HCMP calls the same `Utils`/`Installer` methods from `HCMP.Portal.Health`, so validation, the
background jobs (`HSMOD.REST.Async`, polled by job key) and the stored configuration are the product's own. Nothing here is a copy of product logic.

## Gating

Menu and routes: license feature `fhir` (%LMF bit 24) **and** the `HSLIB` namespace (`HCMP.Portal.Health:Licensed`; `GET /license/features` returns
`features.fhir` and a top-level `hslib`; the SPA's `isEnabled(license, 'fhir')` checks both and the sidebar hides the whole Health section otherwise).
**Never `healthShare`** (bit 5): it is false on the IRIS for Health Enterprise key and true on Community. Backend refusal text contains "not licensed" -> 403.

## Where the code runs

A FHIR server lives in a *foundation namespace* (`HS.Util.Installer.Foundation:Install`, a row in HSLIB's `HS_Util_Installer.ConfigItem`).
Handlers do `new $NAMESPACE` + `HCMP.Portal.Health:Enter` (licence, namespace is a foundation namespace -> else "not found"/404, then
`HCMP.Portal.Interop.Util:EnsureMapped`, which maps package `HCMP` and routines `HCMP.*` from IRISSYS into it) and call only `HS.*` classes inside.
Mappings: at install for existing foundation namespaces (`HCMP.Install:Setup` -> `Health:MapAll`), on first use for new ones, removed from every namespace by Uninstall.

## API (`/fhir/...`)

| Route | What |
|---|---|
| `GET /fhir/info` | gating facts (`licensed`, `fhir`, `hslib`, `healthShare`) |
| `GET/POST /fhir/namespaces` | foundation namespaces with endpoint count + creation job; POST `{name}` creates one (about 20 s, background `JOB`, state in `^IRIS.Temp.HCMPHealth`, 202, poll the GET) |
| `GET /fhir/:ns/setup` | the create/edit form options (product `GetSetup`: packages, default URLs, strategies, which settings are editable) + OAuth clients |
| `GET/POST /fhir/:ns/endpoints` | list (+ jobs) / create `{name, url, strategy, metadataSet[], oauthClientName}` -> validated like the product, then job (202) |
| `GET/PUT/DELETE /fhir/:ns/endpoints/:id` | detail (config, metrics, jobs, reindex state) / edit `{name, enabled, oauthClientName, serviceConfig{}, strategyConfig{}}` (200 when immediate, 202 + job when the metadata set changes) / delete `?action=delete\|reset\|decommission` (job, 202) |
| `POST .../endpoints/:id/packages` | `{add: [packageId]}` adds packages to the endpoint's metadata set (job) |
| `GET .../endpoints/:id/counts` | resources per type (`rsrc_count`, `table_stats`) |
| `GET .../endpoints/:id/search?type=&query=` | search tester: one GET through `HS.FHIRServer.Service:DispatchRequest` (server side, no HTTP); `{status, resource}` |
| `POST/DELETE .../endpoints/:id/reindex` | start (`{types:[]}` or empty = changed tables) / stop a reindex (`^HS.Reindex`, `Index:upgradeRepoMDVersionEx` in a job) |
| `GET .../jobs[/:key]` | endpoint jobs / one job (`status` pending, running, complete, error) |
| `GET/DELETE .../packages[/:id]`, `POST .../packages/import`, `POST .../packages/upload` | installed packages; delete (refused while in use / depended on); import `{path}` of a server `.tgz` or unpacked folder; multipart upload of a `.tgz` (unpacked with `tar`, copied to `<globals db>/fhir_packages/<id>/` like the product's own upload, then `NpmLoader:importPackages`) |

Authorization and audit: doc/authorization.md ("Health / FHIR").

## What delete removes

- `delete` (`Utils:DeleteEndpoint` -> `Installer:UninstallInstance(url, deleteData=1)`, the product's own semantics; health_test checks the job completes and the endpoint and its URL are gone): the endpoint, its web application and **all its data** (resource, version and search tables, the repo's databases when it had its own); installed FHIR packages stay. Irreversible, the SPA makes you type the URL.
- `reset` (`Installer:Reset`; health_test checks 0 resources afterwards): data deleted, endpoint and configuration kept.
- `decommission`: data kept, endpoint answers 503 and cannot be enabled again.

## Not built / limits

- Package download from a registry (Simplifier.net etc.) needs internet: not offered (the product route exists: `Utils:InstallPackagesAndDependencies`). Import is `.tgz` upload or a server path.
- Bulk FHIR export/import (`HS.FHIRServer.Tools.DataLoader`) and the endpoint-level search-parameter editor are not covered; only reindex (maintenance) is.
- Own databases for an endpoint (`rsrc_db_location`/`ver_db_location`) are not offered in the create form: data go to the namespace's default database.
- Product error texts from the message domain `HSFHIRErr` come out as "Unknown status code: <HSFHIRErr>Name (args)" (the domain is not loaded in %SYS).
- The default endpoint URL the form proposes gets a suffix (`r4a`, `r4b`) when the product still holds a finished job record for the plain URL.
- Resource memory: a fresh FHIR namespace plus endpoint grows a database by about 650 MB in seconds; on a Docker host with little memory use a small global buffer (the lab instance had `globals=0,0,300,0,0,0`).

## Phase 7 (HealthShare Hub / registries): not built

The `HS.UI.Hub.*`, `HS.UI.Registry.*`, `HS.UI.OIDRegistry*` pages belong to the HealthShare product and need license feature `healthShare` (bit 5).
On the IRIS for Health **Enterprise** key used for development bit 5 = 0 (`$SYSTEM.License.GetFeature(5)`), so the instance would not allow them, although
the HSLIB classes are installed (13 UI classes under these prefixes, plus `HS.Registry.*`); on Community the bit is 1 (not tried). Decision: not built; revisit only for a customer with a HealthShare key.
