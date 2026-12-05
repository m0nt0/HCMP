# HCMP installation guide

HCMP is a management portal for InterSystems IRIS. It ships as one file, `HCMP.xml`, which you load into the `%SYS` namespace of each
instance. This guide is for the person who installs it. Developer details (how the XML bootstraps, the dev loop) are in `install.md`.

## 1. Before you start

| Requirement | Detail |
|---|---|
| IRIS version | InterSystems IRIS or IRIS for Health **2024.1 or later** (tested on IRIS for Health 2024.1.7.1007.0, 2025.1.6.814.0, 2025.3.0.226.0 and 2026.3.0.212.0). On 2024.1 the FHIR server pages (Health) are not available. |
| Web access | A Web Gateway (or the built-in web server) that forwards `/api` and `/` to the instance. The stock gateway configuration that forwards `/csp`, `/api` and `/` is enough. |
| OS user | Run the load as an OS user that can write the instance `mgr` directory, normally `irisowner`. |
| IRIS account | An account with `%All`, or at least `%Manager` + `%Admin_Secure` + `%Admin_Manage` and write access to the `%SYS` database. |
| Disk | About 20 MB in `<mgr>/hcmp/` for the HCMP database (more as the audit log grows). |

Check the file you received against the checksum published with it:

```
shasum -a 256 HCMP.xml        # Linux: sha256sum HCMP.xml
```

## 2. Install

1. Copy `HCMP.xml` to a folder the instance can read, for example `/tmp/HCMP.xml`.
   In a container: `docker cp HCMP.xml <container>:/tmp/HCMP.xml`.
2. Open a terminal session in `%SYS` and load the file:

   ```
   iris session <INSTANCE> -U %SYS
   %SYS> do $SYSTEM.OBJ.Load("/tmp/HCMP.xml","ck")
   ```

   The load takes a few seconds and ends with `Load finished successfully.` Any error is printed in the same session.

   **Or with IPM (InterSystems Package Manager) 0.10.10 or later**, instead of steps 1 and 2, in `%SYS`:

   ```
   %SYS> zpm "load /path/to/HCMP-checkout"       // from a clone of the repository
   %SYS> zpm "install hcmp"                      // from the package registry, once HCMP is published there
   ```

   `%SYS` is recommended, but any namespace works (e.g. `USER`): HCMP always lands in its own database and namespace `HCMP`. The result is the same as with the XML.
3. Give the people who will use HCMP one of its roles (they keep their own IRIS password):

   ```
   %SYS> do ##class(Security.Users).AddRoles("<username>","HCMP_Administrator")
   ```

   | Role | Can |
   |---|---|
   | `HCMP_Viewer` | read every page |
   | `HCMP_Operator` | also operate: processes, locks, productions, messages, journals |
   | `HCMP_Administrator` | everything, including security, configuration and mirror |

   An account with `%All` (for example `_SYSTEM`) can always sign in. Details are in `authorization.md`.
4. Open `http://<host>[:<port>]/hcmp/` and sign in with that account.

### What the install creates

- Database `HCMP` in `<mgr>/hcmp/` and namespace `HCMP`. HCMP never writes into a system database.
- Three mappings in `%ALL` (global `%ZHCMP*`, package `%ZHCMP`, routines `%ZHCMP*`), all pointing to database `HCMP`.
- Web applications `/hcmp` (the portal) and `/api/hcmp` (its REST API, password authentication).
- Resources `HCMP_*`, roles `HCMP_Viewer`, `HCMP_Operator`, `HCMP_Administrator` and two internal roles (`HCMPStatic`, `HCMPContext`).
- The node key `<mgr>/hcmp-node.key`. It encrypts the passwords of registered instances. **Back it up with the instance.**

HCMP creates no scheduled task.

## 3. Check the install

```
curl -u <username> http://<host>[:<port>]/api/hcmp/health
```

The answer is JSON with `"status":"ok"` and `"hcmpVersion":"0.5.1"`. A 404 means the gateway does not forward `/api` to this instance;
a 401 means the user or password is wrong.

## 4. Several instances and mirrors

- Every instance has its own HCMP. Install it on one, then add the others from the portal: instance column "+" or the Instances page.
  If HCMP is missing there, the portal installs it through that instance's Atelier API (`/api/atelier` must be enabled; the login
  needs `%Development` and `%Admin_Secure`).
- In a mirror, install HCMP on the primary. Members whose gateway answers are added to the instance rail by themselves; where HCMP is
  missing, the rail offers "Install HCMP..." and installs it only after you confirm. The HCMP database is never mirrored.
- The initial copy of a newly mirrored database uses an online backup. Set its paths on every member under Mirror / Monitor, "Initial
  copy storage". The backup path is used when the member is primary, the restore path when it receives a copy. Both default to
  `<mgr>/hcmp-copy/`. If the backup path is a share (for example NFS) mounted on every member, tick "shared storage". The files are
  then not sent between members: each member checks that it sees the whole backup on its restore path before it restores. HCMP refuses
  to start a backup when the backup path has less free space than the database.
- Use https between instances: over http the passwords travel in clear text.

## 5. Upgrade

Load the newer `HCMP.xml` the same way. Web applications, roles and resources are brought back to their definition; the node key,
registered instances, settings and audit log are kept. With IPM: `zpm "install hcmp"` (or `zpm "load ..."`) of the newer version.

## 6. Uninstall

```
%SYS> do ##class(%ZHCMP.Install).Uninstall()      // removes web apps, roles, resources, mappings, namespace and database HCMP; files kept
%SYS> do ##class(%ZHCMP.Install).Uninstall(1)     // also deletes <mgr>/hcmp/ and the node key file
```

Without the `1`, the files in `<mgr>/hcmp/` stay and a later install reuses them.

Installed with IPM, use IPM instead: it runs the same `Uninstall` and then removes the module.

```
%SYS> zpm "uninstall hcmp"            // files kept, like Uninstall()
%SYS> zpm "uninstall hcmp -purge"     // also deletes <mgr>/hcmp/ and the node key, like Uninstall(1)
```

## 7. Troubleshooting

| Symptom | Cause and fix |
|---|---|
| The load prints a privilege error | The IRIS account lacks the privileges in section 1. Load again with `_SYSTEM` or another `%All` account. |
| The load cannot create `<mgr>/hcmp/` | The OS user cannot write `mgr`. Run the session as `irisowner`. |
| `/hcmp/` answers 404 | The gateway does not forward `/` to this instance. Add the path to the gateway configuration. |
| Sign-in is refused for a valid user | The user has no HCMP role. Add one (section 2, step 3). |
| An added instance says "HCMP not installed" | Its `/api/atelier` is disabled or the login lacks the privileges in section 4. Install the XML there by hand. |
