# Health / FHIR server administration (M18 phase 6)

IRIS for Health 2026.3 has no ZEN page for FHIR administration: the FHIR Server Configuration SPA sits on the REST handlers
`HS.FHIRServer.Management.REST.v1.*` (`Utils` = the logic, `impl` = the HTTP shell), `HS.FHIRServer.Installer`, `ServiceAdmin` and
`HS.FHIRServer.Config.REST.v1` (reindex). HCMP calls the same `Utils`/`Installer` methods from `%ZHCMP.Portal.Health`, so validation, the
background jobs (`HSMOD.REST.Async`, polled by job key) and the stored configuration are the product's own. Nothing here is a copy of product logic.

## Gating

Menu and routes: license feature `fhir` (%LMF bit 24) **and** the `HSLIB` namespace (`%ZHCMP.Portal.Health:Licensed`; `GET /license/features` returns
`features.fhir` and a top-level `hslib`; the SPA's `isEnabled(license, 'fhir')` checks both and the sidebar hides the whole Health section otherwise).
**Never `healthShare`** (bit 5): it is false on the IRIS for Health Enterprise key and true on Community. Backend refusal text contains "not licensed" -> 403.

## Where the code runs

A FHIR server lives in a *foundation namespace* (`HS.Util.Installer.Foundation:Install`, a row in HSLIB's `HS_Util_Installer.ConfigItem`).
Handlers do `new $NAMESPACE` + `%ZHCMP.Portal.Health:Enter` (licence, namespace is a foundation namespace -> else "not found"/404) and call only `HS.*` classes inside. No per-namespace mapping is needed: `%ZHCMP` is visible everywhere through `%ALL` (doc/install.md).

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
| `GET .../endpoints/:id/searchparams?type=` | resource types of the endpoint, the search parameters of `type` and all custom ones (`custom: true`, `package`), from the endpoint's own schema (`HS.FHIRServer.Service:EnsureInstance(id).Schema`, `HS.FHIRMeta.API:NextSearchParam*`) |
| `POST .../endpoints/:id/searchparams`, `DELETE .../searchparams/:id` | add `{code, resourceType, type, expression, description}` / remove a custom search parameter (job, 202; see "Search parameters") |
| `POST .../endpoints/:id/export` `{types[], path}` | bulk export to NDJSON files in a server folder (background job, 202, `{key, path}`) |
| `POST .../endpoints/:id/import` `{path}`, `POST .../import/upload` (multipart `file`) | bulk import from a server file/folder or an uploaded file (background job, 202) |
| `GET .../endpoints/:id/transfers[/:key]`, `DELETE .../transfers/:key` | export/import state and progress (poll) / cancel |
| `GET .../jobs[/:key]` | endpoint jobs / one job (`status` pending, running, complete, error) |
| `GET/DELETE .../packages[/:id]`, `POST .../packages/import`, `POST .../packages/upload` | installed packages; delete (refused while in use / depended on); import `{path}` of a server `.tgz` or unpacked folder; multipart upload of a `.tgz` (unpacked with `tar`, copied to `<globals db>/fhir_packages/<id>/` like the product's own upload, then `NpmLoader:importPackages`) |

Authorization and audit: doc/authorization.md ("Health / FHIR").

## Bulk export and import

Both are background jobs (never a blocked request); their records live in `^IRIS.Temp.HCMPHealth("xfer", ns, serviceId, key)` (cleared at restart, newest 30 kept per endpoint), the SPA (Repository Data) polls every 2 s. One transfer at a time per endpoint.

- **Export** reads the endpoint through the server's own API (`HS.FHIRServer.Service:DispatchRequest`, `_count=500` and the bundle's `next` links, exactly what the search tester does) and writes one `<ResourceType>.ndjson` per type (default: every type holding data, from the product's `EndpointMetrics`) to a server folder (`path`, default `<mgr>/export/hcmp-fhir/<ns>-<id>-<key>/`). Current versions only, no history. **The product's Bulk FHIR Coordinator (`HS.BulkFHIR.*`, `$export`) was investigated and not used**: the FHIR endpoint itself answers `$export` with "operation not supported"; the coordinator is a separate service with its own web applications, which fetches from the endpoint over HTTP (`PureFHIR` adapter -> `HS.BulkFHIR.Fetch.Util.RestClient`) with its own credentials, so it needs an HTTP route from the server to itself that a locked-down instance does not have. Cancel sets a flag the worker checks after each page.
- **Import** is `HS.FHIRServer.Tools.DataLoader:Job` (resources, Bundles, NDJSON, XML from a folder; status/cancel through `DataLoader:Status`/`Cancel`; resources with an id are created or replaced). A single file (upload or server path) is copied to a temp folder `<mgr>/temp/hcmpfhir-in<guid>` that the loader deletes itself (`pCleanUp`). The loader's per-file errors (`<file>||<line>`, message with the `<HSFHIRErr>` tag stripped) are listed in the transfer; the job is `complete` with `errorCount` > 0 when only some resources failed.
- Server paths: absolute, no `..`, no control characters or `"<>|?*;` (`Health:ServerPath`); the same trust as the package import by path, i.e. HCMP_Config. Audit lines carry `path=`.

## Search parameters

A custom search parameter is a `SearchParameter` resource in a one-file NPM package `hcmp.sp.<id>@1.0.0` (`id` = `hcmp-<resourcetype>-<code>`, canonical url `http://hcmp.local/SearchParameter/<id>`, which is how the list tells custom ones from package ones), the product's own extension mechanism: HCMP builds the folder, imports it with `NpmLoader:importPackages` (the package import code) and adds it to the endpoint's metadata set (`AddPackages` -> `Utils:UpdateEndpoint` job). Then the resource type must be reindexed (`POST .../reindex {types:[type]}`, HCMP_Operate; the SPA does it when the job is done). Remove = metadata set without the package (job), then `DELETE /fhir/:ns/packages/hcmp.sp.<id>@1.0.0` (refused while the job runs; the SPA chains both). Checks: code `[a-z][a-z0-9-]{0,39}`, type string/token/date/number/reference/quantity/uri, resource type known to the endpoint, code not yet used on that type, FHIRPath expression starts with `<ResourceType>.`. Not covered: reference targets, composite parameters, validating the FHIRPath expression (the product indexes what it can evaluate).

## Own databases for an endpoint

The create form's resource and version database fields (`rsrcDb`, `verDb`) take a **local database name** (the new databases are created in that database's parent directory) or a **full directory path**; they are passed as `rsrc_db_location` / `ver_db_location` of `Utils:AddEndpoint`. The product (`HS.FHIRServer.API.RepoManager:CreateRepo` -> `createFHIRDatabase`) always creates NEW databases `<NS><key>R` / `<NS><key>V` in a folder of that name inside the given directory, maps the repo's search/resource globals to the first and the version globals to the second, and creates them mirrored when the namespace's globals database is. Empty = the namespace's default database. The detail page and `GET .../endpoints/:id` (`databases`) show the names. **Deleting the endpoint removes the databases from the configuration, but the database files and folder stay on disk** (product behaviour) - remove them by hand.

## Readable product errors

The product's messages use the message domain `HSFHIRErr`, which is loaded in HSLIB and the foundation namespaces but not in `%SYS`, where HCMP runs: `GetErrorText` there gives "Unknown status code: <HSFHIRErr>Name (args)". `Health:ErrorText(sc)` formats the status in HSLIB and strips the `<HSFHIRErr>` tag, and `Dispatch:HealthReply` uses it for every error of `/fhir/*`.

## What delete removes

- `delete` (`Utils:DeleteEndpoint` -> `Installer:UninstallInstance(url, deleteData=1)`, the product's own semantics; health_test checks the job completes and the endpoint and its URL are gone): the endpoint, its web application and **all its data** (resource, version and search tables, the repo's databases when it had its own); installed FHIR packages stay. Irreversible, the SPA makes you type the URL.
- `reset` (`Installer:Reset`; health_test checks 0 resources afterwards): data deleted, endpoint and configuration kept.
- `decommission`: data kept, endpoint answers 503 and cannot be enabled again.

## Not built / limits

- Package download from a registry (Simplifier.net etc.) needs internet: not offered (the product route exists: `Utils:InstallPackagesAndDependencies`). Import is `.tgz` upload or a server path.
- Bulk export is HCMP's own reader over the endpoint's server API (current versions as NDJSON), not the product's Bulk FHIR Coordinator (see "Bulk export and import"); no `$export` filters (`_since`, `_typeFilter`), no history, no Binary/attachment handling. A transfer record does not survive an instance restart (the files do).
- Custom search parameters: no reference targets / composites, no editing in place (remove and add again), the removed parameter's columns stay in the search tables until the next full reindex.
- Own databases: files stay on disk after the endpoint is deleted; no choice of an existing database (the product only creates new ones).
- Job records of the product (`Jobs`, the `error` of a failed job) are shown as the product stored them (the job runs in the foundation namespace, where the message domain is loaded; not verified with an `HSFHIRErr` failure); only the direct REST errors are re-formatted by HCMP.
- Resource and version databases need different locations (same directory: the product's AddEndpoint job failed with "No such directory" in the lab).
- The default endpoint URL the form proposes gets a suffix (`r4a`, `r4b`) when the product still holds a finished job record for the plain URL.
- Resource memory: a fresh FHIR namespace plus endpoint grows a database by about 650 MB in seconds; on a Docker host with little memory use a small global buffer (the lab instance had `globals=0,0,300,0,0,0`).

## Phase 7: HealthShare registries (`HS.UI.Hub.*`, `HS.UI.Registry.*`, `HS.UI.OIDRegistry*`)

Licence feature `healthShare` (bit 5) and the HSLIB namespace (`%ZHCMP.Portal.HS:Licensed`; `GET /hs/info`; SPA `isEnabled(license, 'healthShare')`). The bit is 0 on the lab's Enterprise key (routes answer 403 "not licensed", the menu entries are hidden) and 1 on IRIS for Health **Community**, where `fhir` (bit 24) is 0 instead: each set of pages has its own gate, neither implies the other. Built and tested on a throwaway Community 2026.3 instance.

### Inventory (read from the 2026.3 class source)

The 12 page classes are ZEN pages whose server methods are *instance* methods with `&js<>` output, so they cannot be called from REST. Every one of them works on persistent product classes in the **foundation namespace** (HSLIB `HS_Util_Installer.ConfigItem`, the same namespaces as the FHIR servers); HCMP does what the page does underneath (same classes, same list queries, same helpers). No Hub namespace is needed for these registries: the product's Hub/Registry installer kits (`HS.Util.Installer.Kit.*`) are not part of IRIS for Health, only `HS.Util.Installer.Foundation` is, and HCMP offers its creation like Health -> Foundation (background job).

| Page class | Functions | Product API used |
|---|---|---|
| `HS.UI.Hub.Facilities` | list, create, edit (code is the key), delete, time zone / edge gateway / IP list / OID | `HS.Facility.Config`, `HS.Data.OIDMap:CreateOrUpdateOID`, `HS.UI.BaseUtil:CheckFormatting`, `HS.Timezone.API.Service`, `HS_Gateway.Config` (type E) |
| `HS.UI.Hub.AssigningAuthorities` (extends `HS.HC.UI.AssigningAuthorities`) | per identifier type: list, create, edit, delete | local variant: `HS.AssignAuth.Config`, query `ListAssigningAuthorities`, `HS.AssignAuth.IdentifierType:ListIdentifierTypes`. **The Hub variant** (`UpdateDetails`/`SaveData` through `HS.Util.HubServices:InvokeHubService` -> `HS.Hub.HSWS.WebServices`) needs a HealthShare Hub: that service class is not in IRIS for Health, so HCMP uses the local variant the base page has |
| `HS.UI.Hub.AuditExclusion` | list, add, delete excluded audit event types | `HS.IHE.ATNA.Repository.Exclusion`; event-type suggestions from `HS.Util.AuditServices:InvokeAuditService` (a Hub/Audit web service: empty list without one, any text can be typed) |
| `HS.UI.OIDRegistry` | filter by type + search, list, create, edit, delete (refused while an XUA configuration uses it) | `HS.Data.OIDMap` (query `OIDItems`), `HS.Data.OIDType` (`DistinctTypes`), `HS.IHE.XUA.Config:OrganizationOIDIndexExists` |
| `HS.UI.OIDRegistry.Export` / `.Import` | export all/selected to an XML file; import a file (background) | `HS.Data.OIDMap:ExportToFile`, `:ImportFromFile` (counts in `^ISC.HS.OIDRegistry(<user>)`) |
| `HS.UI.Registry.CodedEntry` | filter by code type + search, list, create (unique code/scheme/type), edit, delete | `HS.IHE.CodedEntry` (query `Items`) |
| `HS.UI.Registry.Configuration` | list, create, edit, delete key/value | `HS.Registry.Config` (query `ConfigItems`) |
| `HS.UI.Registry.FHIRCSPConfig` (deprecated by the product) | list, create, edit, delete | `HS.Registry.FHIRCSPConfig` |
| `HS.UI.Registry.RSAConfig` | list, create, edit, delete trusted RSA keys (Base64) | `HS.Registry.RSAKey` |
| `HS.UI.Registry.Services` | list by type + search, create/edit/delete/copy File, FTP, HTTP, SOAP, TCP, UDP services, parse a web service URL, OID-registry codes, device function | `HS.Registry.Service.<type>` (query `Services`), `IDForNameType`, `HS.Registry.Service.SOAP:ParseURL`, `HS.UI.Registry.Services:GetSSL/GetUsernameTokenProfile/GetX509Configs/GetDeviceFunction` |
| `HS.UI.Registry.XUAConfig` | list, create, edit, delete (refused while a SOAP service uses it) | `HS.IHE.XUA.Config` (query `Items`, `HS.Data.OIDMap:OrganizationItems`) |

### API (`/hs/...`, reads HCMP_View, writes HCMP_Config, one audit line per write: category `healthshare`, `METHOD <path> id=<id>`, no body)

| Route | What |
|---|---|
| `GET /hs/info` | gating facts |
| `GET/POST /hs/namespaces` | foundation namespaces / create `{name}` (background job, 202) |
| `GET /hs/:ns/:kind[?type=&q=]`, `POST` | list / create; kinds: `facilities`, `oids`, `coded-entries`, `configuration`, `rsa-keys`, `xua`, `services`, `fhir-csp`, `assigning-authorities` (`type` = identifier type), `audit-exclusions` |
| `GET/PUT/DELETE /hs/:ns/:kind/:id` | one record (the page's UpdateDetails fields) / partial edit / delete |
| `GET /hs/:ns/options/:what` | the pages' combo lists: `oid-types`, `identifier-types`, `number-types`, `code-types`, `gateways`, `timezone-regions`, `timezones?q=<region>`, `roles`, `device-functions`, `ssl-configs`, `credentials`, `x509`, `xua-configs`, `organization-oids`, `audit-event-types` |
| `POST /hs/:ns/services/parse-url` | `{url}` -> host, port, path |
| `POST /hs/:ns/oids/export` | `{path?, ids[]}` -> XML file on the server (never overwrites; default `<mgr>/export/hcmp-hs/`) |
| `POST /hs/:ns/oids/import` `{path}`, `.../import/upload` (multipart), `GET .../import` | import job (202) and its state (`total`, `errors`) |

Notes: facility code and assigning-authority code are keys (add a new record instead of renaming); a facility create with an existing code needs `overwrite: true`; the facility "assigning authority" box creates an `HS.AssignAuth.Config` row (product behaviour, it stays when the facility is deleted). Lists return the product query's columns in camelCase.

### Not built / limits

- Hub web-service variants (`HS.UI.Hub.AssigningAuthorities` through `HS.Hub.HSWS.WebServices`, the audit event-type list): need a HealthShare Hub / audit service, absent on IRIS for Health.
- The Facility "Roles" tab is hidden in the product page ("until facility based roles become supported"): accepted by the API (`roles`), no UI.
- Editing a key (facility code, assigning authority code) in place; coded entries / services keep the product's own checks only.
