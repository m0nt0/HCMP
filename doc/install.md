# Installing HCMP (single XML)

No migration from an existing IMPHC install is needed (renamed to HCMP; there are no installs besides the lab).

HCMP is installed by loading ONE file, `HCMP.xml`, into the `%SYS` namespace. No other step.

## Prerequisites
- InterSystems IRIS / IRIS for Health **2026.3** (what it is developed and tested on).
- A Web Gateway (or the built-in web server) whose `/api` and `/hcmp` paths point at the instance; the stock gateway config
  that forwards `/csp`, `/api` and `/` is enough (see `scripts/webgateway/CSP.ini`).
- Run the load as an OS user that can write the instance `mgr` directory (normally `irisowner`) and from an IRIS account with
  `%All` (or at least `%Manager` + `%Admin_Secure` + write access to the `%SYS` database): the setup creates web applications,
  roles and resources and writes files.

## Build the XML (developers)
`scripts/build-installer.sh` -> `dist/HCMP.xml` (git-ignored) and prints its sha256. It builds the frontend, generates
`HCMP.Web.Assets`, imports `src/HCMP` + the assets into a throwaway IRIS container, compiles, and exports every `HCMP.*` class
with `$SYSTEM.OBJ.Export` into one XML (IRIS writes the XML itself, so it is exactly loadable). Env: `HCMP_IMAGE`,
`HCMP_KEY_DIR` (folder with `iris.key`), `SKIP_FRONTEND=1`.

## Install
```
iris session <INSTANCE> -U %SYS
%SYS> do $SYSTEM.OBJ.Load("/path/HCMP.xml","ck")
```
That compiles everything and, at the end of the compile, `HCMP.Install.Projection` (a `%Projection.AbstractProjection` that
`DependsOn` the setup classes) runs `HCMP.Install.Setup` once and prints a summary. It creates:
- web apps `/api/hcmp` (REST, password auth) and `/hcmp` (the SPA, served from the class `HCMP.Web.Assets`);
- resources `HCMP_View/Operate/Security/Config/Mirror`, roles `HCMP_Viewer/Operator/Administrator` (see `authorization.md`) and
  the read-only role `HCMPStatic` used by the static app;
- on disk: `<mgr>/certs/` (certificate upload target) and the node key `<mgr>/hcmp-node.key` (mode 600; encrypts stored node
  passwords; created only if missing, never overwritten, never replicated - back it up with the instance);
- the settings object. HCMP has no scheduled task definition (nothing to create or suspend).

Then open `http://<host>/hcmp/` and sign in with an IRIS account that has an HCMP role (e.g. grant `HCMP_Administrator`).
Setup does not fire when an unrelated class is compiled; it fires when `HCMP.Install.Projection` is compiled (load of the XML,
or `scripts/load.sh`).

## Upgrade
Load the newer XML the same way. Setup is idempotent: web apps, roles and resources are brought back to the definition, the
key file, node registry, settings and audit log are kept. Remote upgrade from another node: Mirror > Install on node
(`HCMP.Install.Remote.Install`) pushes the same class set; the projection runs Setup during the target's compile, and Install
runs it explicitly if the compile did not (checked through `HCMP.Install.Runs()`), so it runs exactly once.

## Uninstall
```
%SYS> do ##class(HCMP.Install).Uninstall()          // web apps, roles, resources; keeps classes, data and the key file
%SYS> do ##class(HCMP.Install).Uninstall(1)         // also deletes node registry, settings, audit log and the key file
%SYS> do $SYSTEM.OBJ.DeletePackage("HCMP")          // optional: remove the classes
```

## Dev loop
`scripts/load.sh` (sources -> container) and `scripts/deploy-frontend.sh` (SPA -> `HCMP.Web.Assets`) still work and are what
`scripts/lab-up.sh` uses. Test: `python3 -I tests/api/installer_test.py` (needs a bare instance, see the file header).

## Nodes over https

A registered node (Mirror / Nodes) can use `useHttps` with the port of its HTTPS Web Gateway (443 in the TLS lab) and the name of an IRIS
client SSL/TLS configuration (Security / SSL, type client). Turn `VerifyPeer` on and give it the CA file that signed the gateway
certificate (its subject alt name must contain the host name you registered); a configuration without a usable CA fails "Test connection".
`POST /nodes/:id/install` then installs HCMP over https too. The lab for this is `scripts/tls/lab-up.sh` (doc/plan.md 15.19); certificates
come from `scripts/tls/gen-certs.sh` into `.tls/`, which is gitignored and must never be committed.

## Managing other instances

Install HCMP on one instance, register the others (instance rail "+", or Mirror / Nodes) and manage them from the first one. The user logged in must
exist on each instance with the same password; HCMP can be installed on a node from the first instance through Atelier (the "+" dialog asks for an
administrator login once). Use https nodes: with http the password is sent in clear text. See doc/authorization.md "Remote instances".
