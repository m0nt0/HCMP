# Installing HCMP (single XML)

HCMP is installed by loading ONE file, `HCMP.xml`, into the `%SYS` namespace. No other step.

## Where HCMP lives
HCMP never writes into a system database and adds no mapping to any namespace you own:
- database `HCMP` (directory `<mgr>/hcmp/`, resource `%DB_HCMP`, public permission none) and namespace `HCMP` (globals + routines = `HCMP`);
- package `%ZHCMP` (classes, routines `%ZHCMP*`, globals `^%ZHCMP*` incl. the node registry, settings, audit log) is stored in database
  `HCMP`; it is visible from every namespace through exactly three mappings, all to database `HCMP`, in the pseudo-namespace `%ALL`:
  global `%ZHCMP*`, package `%ZHCMP`, routines `%ZHCMP*`. `%ALL` is created only if missing (HCMP records that it did).
- `IRISSYS` holds nothing of HCMP after the install. The web apps keep namespace `%SYS` (the code needs `Security.*`, `Config.*`,
  `SYS.*`), except `/hcmp` (static SPA), which runs in namespace `HCMP` so that its unauthenticated role needs `%DB_HCMP:R` only.
- Every mirror member / node has its own HCMP install: database `HCMP`, namespace `HCMP`, resource `%DB_HCMP` and `%ALL` are never
  synchronised by Mirror config sync, and the HCMP database is never mirrored.

## How the single XML bootstraps
A `%ZHCMP` class loaded before the `%ALL` mappings exist would be saved into IRISSYS, so `HCMP.xml` contains ONE class in an unmapped
package, `HCMPBoot.Install` (source: `preload/HCMPBoot/Install.cls`), whose `XData Payload` carries the real export of all `%ZHCMP`
classes (base64). Compiling it (the `Load`, or Atelier `action/compile`) runs its projection: (1) creates database/resource/namespace/
`%ALL` + 3 mappings if missing (idempotent), (2) a helper process loads + compiles the payload (it lands in database `HCMP`) and runs
`%ZHCMP.Install:Setup`, while the load waits for it and reports its errors, (3) a background job deletes `HCMPBoot.Install` from
IRISSYS a few seconds after the load returns. `%ZHCMP.Install.Boot` rebuilds that class (template kept in `^%ZHCMP.Boot`) for the
remote install and for `scripts/build-installer.sh`.

## The IPM module
`module.xml` (repository root) packages the same pieces for IPM 0.10.10+, installable from any namespace (`%SYS` recommended; the bootstrap works in the namespace it was compiled in and switches to `%SYS` itself):
- `preload/HCMPBoot/Install.cls` is a `Preload` resource: IPM imports and compiles `preload/` in the Initialize phase, before it loads
  anything else, so the projection creates database, namespace and `%ALL` mappings first and `%ZHCMP.PKG` (from `src/`) then lands in
  database `HCMP`. Its payload is empty, so the projection only does the infrastructure.
- Under IPM the bootstrap class is also the module's `InstallerClass` and does **not** delete itself (`UnderIPM()` looks for an
  `%IPM.*` frame on the stack). IPM calls `OnConfigureComponent` in the Activate phase (install and upgrade: `%ZHCMP.Install:Setup`)
  and `OnUnconfigureComponent` on uninstall (`%ZHCMP.Install:Uninstall`; `-purge` -> `Uninstall(1)`). IPM then deletes the classes
  it still finds, including `HCMPBoot.Install`.
- IPM cannot run npm, so the built frontend is committed as `src/%ZHCMP/Web/Assets.cls`. The GitHub workflow
  `.github/workflows/frontend-assets.yml` rebuilds it on every push to `main` that touches `frontend/` and commits it when it changed.
  On other branches the class may be missing or stale: `scripts/deploy-frontend.sh` loads a fresh one into a lab container.
- Publishing: bump `<Version>` in `module.xml` together with `%ZHCMP.Install` `Version`, tag the release, and publish it on Open Exchange
  with "Publish in Package manager".

Tested with IPM 0.10.10 on IRIS for Health Community 2026.3: install, upgrade over an existing install (node key and audit log kept),
uninstall, reinstall on the kept files, uninstall with `-purge`; the API tests crud, authz and lang pass on the IPM install.

## Prerequisites
- InterSystems IRIS / IRIS for Health **2024.1 or later** (tested on IRIS for Health 2024.1.7.1007.0, 2025.1.6.814.0, 2025.3.0.226.0 and 2026.3.0.212.0). Where the product API differs between them, HCMP adapts to what the instance offers (`%ZHCMP.Util.Compat` for columns/properties a version lacks; paging by `TOP` + `%VID`, since `LIMIT/OFFSET` exists only from 2025.1). Version limits: on 2024.1 the FHIR server administration (Health) answers "needs 2025.1 or later" (that version has only the older `HS.FHIRServer.Config.REST.v1` API), and before 2025.1 a backup cannot create an empty copy of a database that was made mirrored after creation (use the initial copy); before 2025.3 there is no IRISSECURITY encryption option; a few details exist only on 2026.x (e.g. field descriptions of the standard HL7 schemas, the `search_filtering` FHIR setting, per-namespace `%EnsRole_*` roles, the `%Development_CodeModify` resource).
- A Web Gateway (or the built-in web server) whose `/api` and `/hcmp` paths point at the instance; the stock gateway config
  that forwards `/csp`, `/api` and `/` is enough (see `scripts/webgateway/CSP.ini`).
- Run the load as an OS user that can write the instance `mgr` directory (normally `irisowner`) and from an IRIS account with
  `%All` (or at least `%Manager` + `%Admin_Secure` + `%Admin_Manage` + write access to the `%SYS` database): the setup creates the
  database, namespace, mappings, web applications, roles and resources and writes files.

## Build the XML (developers)
`scripts/build-installer.sh` -> `dist/HCMP.xml` (git-ignored) and prints its sha256. It builds the frontend, generates
`%ZHCMP.Web.Assets`, imports `preload/HCMPBoot` (infrastructure only) and `src/%ZHCMP` + the assets into a throwaway IRIS container,
compiles, lets `%ZHCMP.Install.Boot` embed an `ExportPackage("%ZHCMP")` in the bootstrap class and exports that ONE class
(IRIS writes the XML itself, so it is exactly loadable). Env: `HCMP_IMAGE`,
`HCMP_KEY_DIR` (folder with `iris.key`), `SKIP_FRONTEND=1`.
Needs bash, Docker, Node.js and Python 3. On Windows run it from Git Bash (installed with Git for Windows) or WSL, with Docker
Desktop running; `cmd` and PowerShell cannot run it.

## Install
```
iris session <INSTANCE> -U %SYS
%SYS> do $SYSTEM.OBJ.Load("/path/HCMP.xml","ck")
```
That creates the infrastructure (above), compiles everything in database `HCMP` and runs `%ZHCMP.Install.Setup` once. Setup creates:
- web apps `/api/hcmp` (REST, password auth) and `/hcmp` (the SPA, served from the class `%ZHCMP.Web.Assets`);
- resources `HCMP_View/Operate/Security/Config/Mirror/Messages`, roles `HCMP_Viewer/Operator/Administrator` (see `authorization.md`),
  the read-only role `HCMPStatic` (`%DB_HCMP:R`) used by the static app and `HCMPContext` (`%DB_HCMP:R,%DB_IRISSYS:R`) kept by user-context API calls;
- on disk: `<mgr>/certs/` (certificate upload target) and the node key `<mgr>/hcmp-node.key` (mode 600; encrypts stored node
  passwords; created only if missing, never overwritten, never replicated - back it up with the instance);
- the settings object. HCMP has no scheduled task definition (nothing to create or suspend).

Then open `http://<host>/hcmp/` and sign in with an IRIS account that has an HCMP role (e.g. grant `HCMP_Administrator`).
Setup does not fire when an unrelated class is compiled; it fires when `HCMPBoot.Install` is compiled (load of the XML).

## Upgrade
Load the newer XML the same way. Setup is idempotent: web apps, roles and resources are brought back to the definition, the
key file, node registry, settings and audit log are kept. Remote install/upgrade from another node (`%ZHCMP.Install.Remote.Install`, the same call
the Instances page makes) uploads just the bootstrap class (`HCMPBoot.Install`, built from this node's classes by
`%ZHCMP.Install.Boot`) with `PUT /api/atelier/v1/%25SYS/doc/...` and compiles it with `action/compile`; its projection does the rest,
as for the XML. The Atelier account needs `%Developer`, `%Admin_Secure`, `%Admin_Manage` and write access to `%DB_IRISSYS`.
There is no migration of installs made before this layout: delete the instance's HCMP (old `HCMP.*` classes, mappings) or recreate it.

## Uninstall
```
%SYS> do ##class(%ZHCMP.Install).Uninstall()          // web apps, roles, resources, %ALL mappings, namespace + database HCMP (files kept)
%SYS> do ##class(%ZHCMP.Install).Uninstall(1)         // also deletes the database files <mgr>/hcmp/ and the node key file
```
Uninstall removes the three `%ALL` mappings, `%ALL` itself only if HCMP created it and nothing else is mapped there, namespace
`HCMP` and database `HCMP` from the configuration. Without `deleteData` the files in `<mgr>/hcmp/` (node registry, settings, audit
log) stay, and a later install finds and reuses them.

## Dev loop
`scripts/load.sh` (sources `src/%ZHCMP` -> container; first loads `preload/HCMPBoot/Install.cls`, whose empty payload only ensures the
infrastructure, then imports the classes into database `HCMP`) and `scripts/deploy-frontend.sh` (SPA -> `%ZHCMP.Web.Assets`) still work and are what
`scripts/lab-up.sh` uses. Test: `python3 -I tests/api/installer_test.py` (needs a bare instance, see the file header).

## Nodes over https

A registered node (Mirror / Nodes) can use `useHttps` with the port of its HTTPS Web Gateway (443 in the TLS lab) and the name of an IRIS
client SSL/TLS configuration (Security / SSL, type client). Turn `VerifyPeer` on and give it the CA file that signed the gateway
certificate (its subject alt name must contain the host name you registered); a configuration without a usable CA fails "Test connection".
`POST /nodes/:id/install` then installs HCMP over https too. The lab for this is `scripts/tls/lab-up.sh`; certificates
come from `scripts/tls/gen-certs.sh` into `.tls/`, which is gitignored and must never be committed.

## Managing other instances

Install HCMP on one instance, register the others (instance rail "+", Instances page, or Mirror / Nodes) and manage them from the first one.
The user logged in must exist on each instance with the same password (or sign in to that instance with its own account).

**HCMP installs itself on an added instance.** In "Add an instance", when the gateway answers but HCMP is missing, HCMP is installed
right away through the instance's Atelier API with the login already used for it (the per-instance login if one is set, else your own),
with progress shown; afterwards the instance is tested and kept only if HCMP answers. Atelier needs `%Development` and `%Admin_Secure` on
the target. If that login is rejected or lacks them, the dialog asks for an administrator login (used once, never stored). There is no
separate "Install on node" page any more (`POST /install/remote` stays as the API behind scripts and tests).

**Mirror members join the instance rail; HCMP is installed there only on confirmation.** On the primary, a background job
(`POST /instances/discover`, sent by the SPA when the rail loads, and started when a member is authorized) registers every mirror
member whose web gateway answers (member address on 443/https, 80 or 52773). A member without HCMP (`/api/hcmp/health` 404 while
`/api/atelier/` answers) is listed as "HCMP not installed" and nothing is installed: its menu offers "Install HCMP...", which asks
for confirmation and installs with the user's login or with an administrator login (used once, never stored). When a mirror member
is installed that way by a user holding `HCMP_Security`, its service account (`HCMP_Service`, for config sync and mirror copy) is set
up too. For members that already have HCMP, the job sets up the service account with the login of the user who started it (needs
`HCMP_Mirror` and `HCMP_Security`, handed over encrypted like the initial copy and never stored). Every step is in the audit log (categories `nodes`, `install`).
Use https instances: with http the password is sent in clear text. See doc/authorization.md "Remote instances".
