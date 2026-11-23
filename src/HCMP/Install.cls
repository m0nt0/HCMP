/// Idempotent local setup: web applications, HCMP roles/resources, <mgr>/certs and the node key file.
/// Runs automatically when the single-XML installer (dist/HCMP.xml, scripts/build-installer.sh) is loaded:
/// HCMP.Install.Projection calls Setup after compile. Also callable by hand (do ##class(HCMP.Install).Setup()),
/// and by HCMP.Install.Remote on other nodes through Atelier (SQL procedure SetupProc) when the projection did not fire.
/// Uninstall removes what Setup created (not the data). See doc/install.md.
Class HCMP.Install Extends %RegisteredObject
{

Parameter ApiWebAppPath = "/api/hcmp";

Parameter FrontendWebAppPath = "/hcmp";

/// Reported by /api/hcmp/health; compared by HCMP.Install.Remote.Probe.
Parameter Version = "0.5.0";

/// Role the unauthenticated /hcmp app escalates to: %DB_IRISSYS:R only (see SetupFrontend).
Parameter StaticRole = "HCMPStatic";

/// Application role of the API web app (MatchRoles), removed again by HCMP.REST.Authz for user-context endpoints.
/// %All, not a dedicated role: the handlers use %SQL.Statement class queries on Security.*/Config.*/SYS.*, and IRIS checks SQL
/// EXECUTE/SELECT privileges for those against the caller's roles (SQLCODE -99 -> silently EMPTY lists, confirmed live with
/// %Manager as well); only %All passes without a grant per query.
Parameter EngineRole = "%All";

/// verbose=1 prints a summary of what was created/updated. Each run increments ^HCMP.Install("runs") (see Runs).
ClassMethod Setup(verbose As %Boolean = 0) As %Status
{
    new $namespace
    set $namespace = "%SYS"
    set sc = ..SetupSecurity(.log)
    set:$$$ISOK(sc) sc = ..SetupApi(.log)
    set:$$$ISOK(sc) sc = ..SetupFrontend(.log)
    set:$$$ISOK(sc) sc = ..SetupFiles(.log)
    set:$$$ISOK(sc) sc = ##class(HCMP.Data.Settings).Get().%Save()
    // auto-sync task follows the (kept) flag: created/resumed if on, suspended if off - no-op on a fresh install
    set:$$$ISOK(sc) sc = ##class(HCMP.Portal.AutoSync).EnsureTask()
    // registry is unique on host+port: rebuild the index so an upgraded install enforces it on existing rows
    kill:$$$ISOK(sc) ^HCMP.Data.NodeI("HostnameIdx") // the old host-only index, no longer defined
    set:$$$ISOK(sc) sc = ##class(HCMP.Data.Node).%BuildIndices()
    // Interoperability pages run HCMP code inside each interop namespace: map it now, at install time, so a read never has to
    // change the namespace configuration (namespaces enabled later are still mapped on first use)
    // only namespaces that actually hold a production: HealthShare system namespaces (HSLIB, HSSYS, ...) are left alone
    if $$$ISOK(sc) && ##class(HCMP.Portal.Interop.Util).Licensed() {
        set it = ##class(HCMP.Portal.Interop.Util).Namespaces(.nsc).%GetIterator()
        while $$$ISOK(sc) && it.%GetNext(, .n) {
            // read with an extended reference: HCMP code cannot run in that namespace until it is mapped (Namespaces' own
            // production lookup would come back empty); a protected/library namespace just counts as "no production"
            set prod = ""
            try { set prod = $GET(^|n.name|Ens.Configuration("csp", "LastProduction")) } catch { }
            continue:(prod = "")
            set sc = ##class(HCMP.Portal.Interop.Util).EnsureMapped(n.name)
            do:$$$ISOK(sc) ..Note(.log, "HCMP mapped into interoperability namespace " _ n.name)
        }
    }
    // the Health/FHIR pages run HCMP code inside each foundation namespace too (uninstall removes these mappings with the Interop ones)
    if $$$ISOK(sc) && ##class(HCMP.Portal.Health).Licensed() {
        set sc = ##class(HCMP.Portal.Health).MapAll()
        do:$$$ISOK(sc) ..Note(.log, "HCMP mapped into the foundation namespaces")
    }
    if $$$ISOK(sc) {
        set ^HCMP.Install("runs") = $increment(^HCMP.Install("runs")), ^HCMP.Install("version") = ..#Version
        do ..Note(.log, "settings and data globals kept as they were")
    }
    if verbose {
        write "HCMP ", ..#Version, " setup ", $select($$$ISOK(sc): "OK", 1: "FAILED: " _ $system.Status.GetErrorText(sc)), !
        for i = 1:1:+$get(log) write "  ", log(i), !
    }
    quit sc
}

/// Number of completed Setup runs on this instance (HCMP.Install.Remote uses it to run Setup exactly once).
ClassMethod Runs() As %Integer [ SqlProc ]
{
    quit +$get(^HCMP.Install("runs"))
}

ClassMethod Note(ByRef log, text As %String) [ Private ]
{
    set log($increment(log)) = text
}

/// <mgr>/certs (certificate upload target) and the node key (HCMP.Util.Secrets, never overwritten).
ClassMethod SetupFiles(ByRef log) As %Status
{
    set dir = ##class(%File).NormalizeDirectory("certs", $SYSTEM.Util.ManagerDirectory())
    if '##class(%File).DirectoryExists(dir) {
        if '##class(%File).CreateDirectoryChain(dir) quit $$$ERROR($$$GeneralError, "Cannot create " _ dir)
        do ..Note(.log, "created directory " _ dir)
    } else { do ..Note(.log, "directory " _ dir _ " present") }
    set created = ##class(HCMP.Util.Secrets).EnsureKey()
    do ..Note(.log, $select(created: "created node key ", 1: "node key kept (unchanged) ") _ ##class(HCMP.Util.Secrets).KeyFile())
    quit $$$OK
}

/// Removes the web applications and the HCMP roles and resources (HCMP has no sync task yet). Keeps the classes, the
/// data globals (node registry, settings, audit log) and the node key file, unless deleteData=1, which also deletes
/// the data and the key file. Prints a summary.
ClassMethod Uninstall(deleteData As %Boolean = 0) As %Status
{
    new $namespace
    set $namespace = "%SYS"
    set sc = $$$OK
    for app = ..#ApiWebAppPath, ..#FrontendWebAppPath {
        if ##class(Security.Applications).Exists(app) {
            set s1 = ##class(Security.Applications).Delete(app)
            set:$$$ISERR(s1) sc = s1
            write "web app ", app, " removed", !
        }
    }
    for n = ..#StaticRole, "HCMP_Administrator", "HCMP_Operator", "HCMP_Viewer" {
        if ##class(Security.Roles).Exists(n) { do ##class(Security.Roles).Delete(n) write "role ", n, " removed", ! }
    }
    for n = "HCMP_View", "HCMP_Operate", "HCMP_Security", "HCMP_Config", "HCMP_Mirror", "HCMP_Messages" {
        if ##class(Security.Resources).Exists(n) { do ##class(Security.Resources).Delete(n) write "resource ", n, " removed", ! }
    }
    // the Interoperability pages map package HCMP + routines HCMP.* into each interop namespace on first use: remove them
    do ##class(%SYS.Namespace).ListAll(.all)
    set ns = ""
    for {
        set ns = $ORDER(all(ns))
        quit:ns=""
        if ##class(Config.MapPackages).Exists(ns, "HCMP") { do ##class(Config.MapPackages).Delete(ns, "HCMP") write "package mapping HCMP removed from ", ns, ! }
        if ##class(Config.MapRoutines).Exists(ns, "HCMP.*") { do ##class(Config.MapRoutines).Delete(ns, "HCMP.*") write "routine mapping HCMP.* removed from ", ns, ! }
    }
    kill ^HCMP.Install
    if deleteData {
        do ##class(HCMP.Data.Node).%KillExtent(), ##class(HCMP.Data.AuditLog).%KillExtent(), ##class(HCMP.Data.Settings).%KillExtent()
        set key = ##class(HCMP.Util.Secrets).KeyFile()
        if ##class(%File).Exists(key) do ##class(%File).Delete(key)
        write "data globals and node key deleted", !
    } else { write "data globals and node key kept", ! }
    quit sc
}

/// AutheEnabled=Password: unauthenticated calls get a clean 401 (no WWW-Authenticate — confirmed
/// live this IRIS/environment doesn't emit that header for either %CSP.Page or %CSP.REST apps,
/// so no native browser Basic-Auth popup ever appears here). The frontend handles login itself
/// (see frontend/src/lib/auth.tsx) by collecting credentials and sending an explicit
/// Authorization: Basic header on every API call, rather than depending on browser-native
/// challenge/response, which isn't reliable in this setup.
ClassMethod SetupApi(ByRef log) As %Status
{
    kill properties
    set properties("NameSpace") = "%SYS"
    set properties("DispatchClass") = "HCMP.REST.Dispatch"
    set properties("Enabled") = 1
    set properties("IsNameSpaceDefault") = 0
    set properties("AutheEnabled") = 32
    set properties("MatchRoles") = ":" _ ..#EngineRole
    set properties("Description") = "HCMP REST API"

    do ..Note(.log, "web app " _ ..#ApiWebAppPath _ $select(##class(Security.Applications).Exists(..#ApiWebAppPath): " updated", 1: " created"))
    if ##class(Security.Applications).Exists(..#ApiWebAppPath) {
        quit ##class(Security.Applications).Modify(..#ApiWebAppPath, .properties)
    }
    quit ##class(Security.Applications).Create(..#ApiWebAppPath, .properties)
}

/// Serves the SPA from IRIS itself: DispatchClass HCMP.REST.Static reads the assets out of the
/// generated class HCMP.Web.Assets (scripts/deploy-frontend.sh). AutheEnabled=Unauthenticated -
/// the static shell has no sensitive content; the real boundary is the API (SetupApi) plus the
/// SPA's own login gate.
ClassMethod SetupFrontend(ByRef log) As %Status
{
    kill properties
    set properties("NameSpace") = "%SYS"
    set properties("Enabled") = 1
    set properties("IsNameSpaceDefault") = 0
    set properties("AutheEnabled") = 64
    set properties("DispatchClass") = "HCMP.REST.Static"
    // the unauthenticated user must run code stored in the %SYS database: grant READ only
    // (a dedicated role), not the %DB_IRISSYS role, which would also give write access
    set roleProps("Description") = "HCMP: read-only %SYS code for the static frontend app"
    set roleProps("Resources") = "%DB_IRISSYS:R"
    if ##class(Security.Roles).Exists(..#StaticRole) {
        set roleSC = ##class(Security.Roles).Modify(..#StaticRole, .roleProps)
    } else {
        set roleSC = ##class(Security.Roles).Create(..#StaticRole, roleProps("Description"), roleProps("Resources"))
    }
    quit:$$$ISERR(roleSC) roleSC
    set properties("MatchRoles") = ":" _ ..#StaticRole
    set properties("ServeFiles") = 0
    set properties("Path") = ""
    set properties("Description") = "HCMP frontend (served from IRIS)"

    do ..Note(.log, "web app " _ ..#FrontendWebAppPath _ $select(##class(Security.Applications).Exists(..#FrontendWebAppPath): " updated", 1: " created") _ ", role " _ ..#StaticRole)
    if ##class(Security.Applications).Exists(..#FrontendWebAppPath) {
        quit ##class(Security.Applications).Modify(..#FrontendWebAppPath, .properties)
    }
    quit ##class(Security.Applications).Create(..#FrontendWebAppPath, .properties)
}

/// HCMP's authorization resources and roles (doc/authorization.md). Idempotent: existing ones are
/// modified back to the definition below, nothing else is touched. User-defined names starting with "%"
/// are accepted by IRIS (confirmed live) but HCMP_* keeps them clearly apart from the system ones.
/// Roles carry the HCMP resource AND the IRIS resources the underlying calls need (Security.*, Config.*,
/// SYS.* check the caller's own privileges), so a role can really do what its HCMP resources allow.
ClassMethod SetupSecurity(ByRef log) As %Status
{
    set resources = $LISTBUILD("HCMP_View|Read any HCMP page", "HCMP_Operate|HCMP runtime operations: processes, locks, sessions, tasks, mount/dismount, SQL, globals", "HCMP_Security|HCMP security administration: users, roles, applications, SSL, encryption, licence", "HCMP_Config|HCMP system configuration: namespaces, databases, mappings, Config areas", "HCMP_Mirror|HCMP mirror topology, node registry, config sync, remote install, sharding", "HCMP_Messages|HCMP interoperability message contents (bodies may hold patient data)")
    for i = 1:1:$LISTLENGTH(resources) {
        set name = $PIECE($LIST(resources, i), "|"), desc = $PIECE($LIST(resources, i), "|", 2)
        if ##class(Security.Resources).Exists(name) {
            kill props
            set props("Description") = desc
            set sc = ##class(Security.Resources).Modify(name, .props)
        } else {
            set sc = ##class(Security.Resources).Create(name, desc, "")
        }
        quit:$$$ISERR(sc)
    }
    quit:$$$ISERR(sc) sc

    // The roles hold ONLY HCMP resources: HCMP.REST.Authz is the gate. The API web app adds an application role (%All,
    // see EngineRole) to every request so the handlers can use what IRIS protects; endpoints that run user-supplied
    // code/data access (Authz UserContext table) drop it again and run with the caller's own roles.
    set roles = $LISTBUILD("HCMP_Viewer|Read-only HCMP access|HCMP_View:U", "HCMP_Operator|HCMP viewer plus runtime operations|HCMP_View:U,HCMP_Operate:U,HCMP_Messages:U")
    set roles = roles _ $LISTBUILD("HCMP_Administrator|All HCMP permissions|HCMP_View:U,HCMP_Operate:U,HCMP_Security:U,HCMP_Config:U,HCMP_Mirror:U,HCMP_Messages:U")
    for i = 1:1:$LISTLENGTH(roles) {
        set name = $PIECE($LIST(roles, i), "|"), desc = $PIECE($LIST(roles, i), "|", 2), res = $PIECE($LIST(roles, i), "|", 3)
        if ##class(Security.Roles).Exists(name) {
            kill props
            set props("Description") = desc, props("Resources") = res
            set sc = ##class(Security.Roles).Modify(name, .props)
        } else {
            set sc = ##class(Security.Roles).Create(name, desc, res)
        }
        quit:$$$ISERR(sc)
    }
    do ..Note(.log, "HCMP resources and roles (HCMP_View/Operate/Security/Config/Mirror, HCMP_Viewer/Operator/Administrator) ensured")
    quit sc
}

/// Same as Setup, exposed as a SQL function so HCMP.Install.Remote can invoke it through Atelier's
/// action/query (the only "run something" call Atelier offers): SELECT HCMP.Install_SetupProc().
/// Returns "OK" or the error text.
ClassMethod SetupProc() As %String [ SqlProc ]
{
    set sc = ..Setup()
    quit $select($$$ISOK(sc): "OK", 1: $system.Status.GetErrorText(sc))
}

}
