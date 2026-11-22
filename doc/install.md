# Installing IMPHC (single XML)

IMPHC is installed by loading ONE file, `IMPHC.xml`, into the `%SYS` namespace. No other step.

## Prerequisites
- InterSystems IRIS / IRIS for Health **2026.3** (what it is developed and tested on).
- A Web Gateway (or the built-in web server) whose `/api` and `/imphc` paths point at the instance; the stock gateway config
  that forwards `/csp`, `/api` and `/` is enough (see `scripts/webgateway/CSP.ini`).
- Run the load as an OS user that can write the instance `mgr` directory (normally `irisowner`) and from an IRIS account with
  `%All` (or at least `%Manager` + `%Admin_Secure` + write access to the `%SYS` database): the setup creates web applications,
  roles and resources and writes files.

## Build the XML (developers)
`scripts/build-installer.sh` -> `dist/IMPHC.xml` (git-ignored) and prints its sha256. It builds the frontend, generates
`IMPHC.Web.Assets`, imports `src/IMPHC` + the assets into a throwaway IRIS container, compiles, and exports every `IMPHC.*` class
with `$SYSTEM.OBJ.Export` into one XML (IRIS writes the XML itself, so it is exactly loadable). Env: `IMPHC_IMAGE`,
`IMPHC_KEY_DIR` (folder with `iris.key`), `SKIP_FRONTEND=1`.

## Install
```
iris session <INSTANCE> -U %SYS
%SYS> do $SYSTEM.OBJ.Load("/path/IMPHC.xml","ck")
```
That compiles everything and, at the end of the compile, `IMPHC.Install.Projection` (a `%Projection.AbstractProjection` that
`DependsOn` the setup classes) runs `IMPHC.Install.Setup` once and prints a summary. It creates:
- web apps `/api/imphc` (REST, password auth) and `/imphc` (the SPA, served from the class `IMPHC.Web.Assets`);
- resources `IMPHC_View/Operate/Security/Config/Mirror`, roles `IMPHC_Viewer/Operator/Administrator` (see `authorization.md`) and
  the read-only role `IMPHCStatic` used by the static app;
- on disk: `<mgr>/certs/` (certificate upload target) and the node key `<mgr>/imphc-node.key` (mode 600; encrypts stored node
  passwords; created only if missing, never overwritten, never replicated - back it up with the instance);
- the settings object. IMPHC has no scheduled task definition (nothing to create or suspend).

Then open `http://<host>/imphc/` and sign in with an IRIS account that has an IMPHC role (e.g. grant `IMPHC_Administrator`).
Setup does not fire when an unrelated class is compiled; it fires when `IMPHC.Install.Projection` is compiled (load of the XML,
or `scripts/load.sh`).

## Upgrade
Load the newer XML the same way. Setup is idempotent: web apps, roles and resources are brought back to the definition, the
key file, node registry, settings and audit log are kept. Remote upgrade from another node: Mirror > Install on node
(`IMPHC.Install.Remote.Install`) pushes the same class set; the projection runs Setup during the target's compile, and Install
runs it explicitly if the compile did not (checked through `IMPHC.Install.Runs()`), so it runs exactly once.

## Uninstall
```
%SYS> do ##class(IMPHC.Install).Uninstall()          // web apps, roles, resources; keeps classes, data and the key file
%SYS> do ##class(IMPHC.Install).Uninstall(1)         // also deletes node registry, settings, audit log and the key file
%SYS> do $SYSTEM.OBJ.DeletePackage("IMPHC")          // optional: remove the classes
```

## Dev loop
`scripts/load.sh` (sources -> container) and `scripts/deploy-frontend.sh` (SPA -> `IMPHC.Web.Assets`) still work and are what
`scripts/lab-up.sh` uses. Test: `python3 -I tests/api/installer_test.py` (needs a bare instance, see the file header).

## Nodes over https

A registered node (Mirror / Nodes) can use `useHttps` with the port of its HTTPS Web Gateway (443 in the TLS lab) and the name of an IRIS
client SSL/TLS configuration (Security / SSL, type client). Turn `VerifyPeer` on and give it the CA file that signed the gateway
certificate (its subject alt name must contain the host name you registered); a configuration without a usable CA fails "Test connection".
`POST /nodes/:id/install` then installs IMPHC over https too. The lab for this is `scripts/tls/lab-up.sh` (doc/plan.md 15.19); certificates
come from `scripts/tls/gen-certs.sh` into `.tls/`, which is gitignored and must never be committed.
