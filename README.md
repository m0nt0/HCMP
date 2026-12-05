<p align="center">
  <img src="frontend/public/logo-mark.png" alt="HCMP" width="88">
</p>

<h1 align="center">HCMP</h1>

<p align="center">
  <strong>HardCore Management Portal for InterSystems IRIS</strong><br>
  A modern, fast replacement for the IRIS Management Portal that also keeps your mirror members in step.
</p>

<p align="center">
  <img src="doc/screenshots/home.png" alt="HCMP home page" width="900">
</p>

---

HCMP covers what administrators use every day in the stock Management Portal (system operations, configuration, security,
SQL and the code explorer, Interoperability, FHIR and HealthShare) in a single-page application. It also does what the stock
portal does not: it manages many instances from one window and keeps the configuration of every mirror member identical.

It installs from **one XML file**, runs **inside IRIS** (no extra server, no container, no Node.js in production) and loads
**nothing from the internet**.

## Why HCMP

**One portal for the whole estate.** Register your instances once and switch between them from the rail on the left. Every
call is forwarded as *you*, so each instance still authenticates, authorizes and audits you itself. HCMP can install itself
on a new instance through the Atelier API, after you confirm.

**Mirrors whose configuration matches.** An IRIS mirror replicates databases, not configuration. HCMP compares users, roles,
resources, SSL/TLS configurations (with their certificate files), X.509 credentials, databases, namespaces, mappings, web
applications, tasks and Interoperability settings across members, shows you the differences and applies the ones you pick.
Turn on auto-sync and the primary keeps every member up to date by itself, deletions included, with a full audit trail.

**Mirror management without the terminal.** Create a mirror, join failover and async members, authorize, promote, add
databases, and copy a newly mirrored database to the other members with an online backup that HCMP streams and verifies for
you. Shared storage (NFS) is supported, and HCMP checks free space before it starts.

**Interoperability editors that run in the browser.** Business rules, data transformations, BPL processes (drawn as a flow
diagram) and record maps are edited, compiled and tested in place. Productions, messages, visual trace, queues, jobs,
suspended messages, credentials, lookup tables, EDI schemas, DICOM, Publish/Subscribe, workflow and the service registry
are all there.

**Health and FHIR.** FHIR server endpoints (create, configure, enable, bulk export and import, search parameters, reindex),
FHIR packages, repository data and the HealthShare registries.

**Security you can reason about.** Three roles (`HCMP_Viewer`, `HCMP_Operator`, `HCMP_Administrator`) on top of IRIS login,
enforced by one policy table on the server for every request. Message bodies, which can hold patient data, need a separate
resource. Writes are protected against CSRF, stored passwords are encrypted with a node-local key and never returned, and
every change is audited.

**Built for daily use.** Keyboard command palette (`Cmd+K`) to jump to any page, class or setting; filters on every
column; light and dark themes; works on a phone. The menu adapts to the licence: features your key does not include are
hidden, and the API refuses them too.

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="doc/screenshots/productions.png" alt="Interoperability productions"><br><sub>Productions: status, control and live configuration</sub></td>
    <td width="50%"><img src="doc/screenshots/trace.png" alt="Visual trace"><br><sub>Visual trace of a message session</sub></td>
  </tr>
  <tr>
    <td><img src="doc/screenshots/bpl-editor.png" alt="BPL editor"><br><sub>Business process editor with flow diagram</sub></td>
    <td><img src="doc/screenshots/dtl-editor.png" alt="DTL editor"><br><sub>Data transformation editor</sub></td>
  </tr>
  <tr>
    <td><img src="doc/screenshots/databases.png" alt="Databases"><br><sub>Local databases</sub></td>
    <td><img src="doc/screenshots/users-dark.png" alt="Users in dark theme"><br><sub>Security / Users, dark theme</sub></td>
  </tr>
</table>

## Features

| Area | What you get |
|---|---|
| **Monitoring** | Dashboard, processes (with variables and terminate), locks, journals and journal records, background tasks, task manager, web sessions, licensing (with key activation), system monitor, system logs, SQL activity |
| **Configuration** | Databases (create, mount, compact, defragment, truncate, delete with file), namespaces, global/routine/package mappings, startup, memory, journal, ECP (data and application servers), work queues, gateways, devices, NLS locales, external language servers, sharding |
| **Security** | Users, roles, resources, web applications, services, system security settings, auditing and audit events, SSL/TLS configurations, X.509 credentials, LDAP, OAuth 2.0 / OpenID Connect clients, two-factor phone providers, database encryption |
| **Explorer** | SQL editor with query plans, classes, routines, globals; SQL administration, IntegratedML configurations, MFT connections, xDBC error log |
| **Interoperability** | Productions, message viewer, visual trace, event log, queues, jobs, suspended messages, worklist, business rule / DTL / BPL / record map editors with tests, EDI schemas, deployment packages, credentials, default settings, lookup tables, DICOM, Publish/Subscribe, workflow, service registry, purge, testing service |
| **Health** | FHIR server endpoints, FHIR packages, repository data and maintenance, HealthShare registries (facilities, OIDs, assigning authorities, coded entries, services, XUA and more) |
| **Mirror** | Status and monitor, mirror setup (create, join, authorize, promote, remove), databases in the mirror, initial copy, configuration sync with preview and auto-sync, node registry |
| **HCMP** | Instance rail, self-install on other instances, HCMP audit log |

## Requirements

- InterSystems IRIS or IRIS for Health **2024.1 or later** (tested on 2024.1, 2025.1, 2025.3 and 2026.3). Community Edition works;
  pages that need a licence feature (mirror, sharding, ...) are hidden when the key does not include it.
- A Web Gateway (or the built-in web server) that forwards `/api` and `/` to the instance.
- An IRIS account with `%All` for the install.

## Quick start

```
iris session <INSTANCE> -U %SYS
%SYS> do $SYSTEM.OBJ.Load("/tmp/HCMP.xml","ck")
%SYS> do ##class(Security.Users).AddRoles("<username>","HCMP_Administrator")
```

Or with the [InterSystems Package Manager](https://github.com/intersystems/ipm) (0.10.10 or later), from `%SYS` or any other namespace:

```
%SYS> zpm "load /path/to/HCMP"        // a clone of this repository
%SYS> zpm "uninstall hcmp"            // later: removes it again (-purge also deletes its data)
```

Open `http://<host>:<port>/hcmp/` and sign in. The full guide, including upgrade, uninstall and mirrors, is in
[doc/install-guide.md](doc/install-guide.md).

HCMP lives in its own database and namespace (`HCMP`), reached through three `%ALL` mappings. It writes nothing into a system
database and adds no mapping to any namespace you own. `Uninstall()` removes it completely.

## Build from source

```
scripts/build-installer.sh        # -> dist/HCMP.xml and its SHA-256
```

The script builds the frontend, compiles everything in a throwaway IRIS container and exports the single installer class.
It needs Docker, access to `containers.intersystems.com` and an IRIS licence key in `.iriskey/iris.key`.
Day-to-day development (lab containers, loading the sources, deploying the frontend) is described in
[doc/install.md](doc/install.md).

## Documentation

| Document | For |
|---|---|
| [doc/install-guide.md](doc/install-guide.md) | Installing, upgrading and removing HCMP |
| [doc/install.md](doc/install.md) | How the single-XML installer works, the development loop, nodes over https |
| [doc/architecture.md](doc/architecture.md) | Layers, request flow, mirror configuration sync, secrets, tests |
| [doc/authorization.md](doc/authorization.md) | Roles, resources and the full policy table |
| [doc/health-fhir.md](doc/health-fhir.md) | FHIR server administration and HealthShare registries |

## Repository layout

```
src/%ZHCMP/       ObjectScript: REST API, portal logic, data, install
preload/HCMPBoot/ Bootstrap class of the installer (XML and IPM)
frontend/         React + TypeScript single-page application
scripts/          Build, load, deploy and lab scripts
tests/api/        End-to-end API tests against running instances
doc/              Documentation
module.xml        IPM module definition
```

## License

GPL-3.0, see [LICENSE](LICENSE).

## Status

Version 0.5.2. HCMP is an independent project and is not affiliated with or endorsed by InterSystems Corporation.
InterSystems IRIS and HealthShare are trademarks of InterSystems Corporation.
