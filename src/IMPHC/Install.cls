/// Idempotent local setup: web applications, IMPHC roles/resources, <mgr>/certs and the node key file.
/// Runs automatically when the single-XML installer (dist/IMPHC.xml, scripts/build-installer.sh) is loaded:
/// IMPHC.Install.Projection calls Setup after compile. Also callable by hand (do ##class(IMPHC.Install).Setup()),
/// and by IMPHC.Install.Remote on other nodes through Atelier (SQL procedure SetupProc) when the projection did not fire.
/// Uninstall removes what Setup created (not the data). See doc/install.md.
Class IMPHC.Install Extends %RegisteredObject
{

Parameter ApiWebAppPath = "/api/imphc";

Parameter FrontendWebAppPath = "/imphc";

/// Reported by /api/imphc/health; compared by IMPHC.Install.Remote.Probe.
Parameter Version = "0.5.0";

/// Role the unauthenticated /imphc app escalates to: %DB_IRISSYS:R only (see SetupFrontend).
Parameter StaticRole = "IMPHCStatic";

/// Application role of the API web app (MatchRoles), removed again by IMPHC.REST.Authz for user-context endpoints.
/// %All, not a dedicated role: the handlers use %SQL.Statement class queries on Security.*/Config.*/SYS.*, and IRIS checks SQL
/// EXECUTE/SELECT privileges for those against the caller's roles (SQLCODE -99 -> silently EMPTY lists, confirmed live with
/// %Manager as well); only %All passes without a grant per query.
Parameter EngineRole = "%All";

/// verbose=1 prints a summary of what was created/updated. Each run increments ^IMPHC.Install("runs") (see Runs).
ClassMethod Setup(verbose As %Boolean = 0) As %Status
{
    new $namespace
    set $namespace = "%SYS"
    set sc = ..SetupSecurity(.log)
    set:$$$ISOK(sc) sc = ..SetupApi(.log)
    set:$$$ISOK(sc) sc = ..SetupFrontend(.log)
    set:$$$ISOK(sc) sc = ..SetupFiles(.log)
    set:$$$ISOK(sc) sc = ##class(IMPHC.Data.Settings).Get().%Save()
    // auto-sync task follows the (kept) flag: created/resumed if on, suspended if off - no-op on a fresh install
    set:$$$ISOK(sc) sc = ##class(IMPHC.Portal.AutoSync).EnsureTask()
    if $$$ISOK(sc) {
        set ^IMPHC.Install("runs") = $increment(^IMPHC.Install("runs")), ^IMPHC.Install("version") = ..#Version
        do ..Note(.log, "settings and data globals kept as they were")
    }
    if verbose {
        write "IMPHC ", ..#Version, " setup ", $select($$$ISOK(sc): "OK", 1: "FAILED: " _ $system.Status.GetErrorText(sc)), !
        for i = 1:1:+$get(log) write "  ", log(i), !
    }
    quit sc
}

/// Number of completed Setup runs on this instance (IMPHC.Install.Remote uses it to run Setup exactly once).
ClassMethod Runs() As %Integer [ SqlProc ]
{
    quit +$get(^IMPHC.Install("runs"))
}

ClassMethod Note(ByRef log, text As %String) [ Private ]
{
    set log($increment(log)) = text
}

/// <mgr>/certs (certificate upload target) and the node key (IMPHC.Util.Secrets, never overwritten).
ClassMethod SetupFiles(ByRef log) As %Status
{
    set dir = ##class(%File).NormalizeDirectory("certs", $SYSTEM.Util.ManagerDirectory())
    if '##class(%File).DirectoryExists(dir) {
        if '##class(%File).CreateDirectoryChain(dir) quit $$$ERROR($$$GeneralError, "Cannot create " _ dir)
        do ..Note(.log, "created directory " _ dir)
    } else { do ..Note(.log, "directory " _ dir _ " present") }
    set created = ##class(IMPHC.Util.Secrets).EnsureKey()
    do ..Note(.log, $select(created: "created node key ", 1: "node key kept (unchanged) ") _ ##class(IMPHC.Util.Secrets).KeyFile())
    quit $$$OK
}

/// Removes the web applications and the IMPHC roles and resources (IMPHC has no sync task yet). Keeps the classes, the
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
    for n = ..#StaticRole, "IMPHC_Administrator", "IMPHC_Operator", "IMPHC_Viewer" {
        if ##class(Security.Roles).Exists(n) { do ##class(Security.Roles).Delete(n) write "role ", n, " removed", ! }
    }
    for n = "IMPHC_View", "IMPHC_Operate", "IMPHC_Security", "IMPHC_Config", "IMPHC_Mirror" {
        if ##class(Security.Resources).Exists(n) { do ##class(Security.Resources).Delete(n) write "resource ", n, " removed", ! }
    }
    kill ^IMPHC.Install
    if deleteData {
        do ##class(IMPHC.Data.Node).%KillExtent(), ##class(IMPHC.Data.AuditLog).%KillExtent(), ##class(IMPHC.Data.Settings).%KillExtent()
        set key = ##class(IMPHC.Util.Secrets).KeyFile()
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
    set properties("DispatchClass") = "IMPHC.REST.Dispatch"
    set properties("Enabled") = 1
    set properties("IsNameSpaceDefault") = 0
    set properties("AutheEnabled") = 32
    set properties("MatchRoles") = ":" _ ..#EngineRole
    set properties("Description") = "IMPHC REST API"

    do ..Note(.log, "web app " _ ..#ApiWebAppPath _ $select(##class(Security.Applications).Exists(..#ApiWebAppPath): " updated", 1: " created"))
    if ##class(Security.Applications).Exists(..#ApiWebAppPath) {
        quit ##class(Security.Applications).Modify(..#ApiWebAppPath, .properties)
    }
    quit ##class(Security.Applications).Create(..#ApiWebAppPath, .properties)
}

/// Serves the SPA from IRIS itself: DispatchClass IMPHC.REST.Static reads the assets out of the
/// generated class IMPHC.Web.Assets (scripts/deploy-frontend.sh). AutheEnabled=Unauthenticated -
/// the static shell has no sensitive content; the real boundary is the API (SetupApi) plus the
/// SPA's own login gate.
ClassMethod SetupFrontend(ByRef log) As %Status
{
    kill properties
    set properties("NameSpace") = "%SYS"
    set properties("Enabled") = 1
    set properties("IsNameSpaceDefault") = 0
    set properties("AutheEnabled") = 64
    set properties("DispatchClass") = "IMPHC.REST.Static"
    // the unauthenticated user must run code stored in the %SYS database: grant READ only
    // (a dedicated role), not the %DB_IRISSYS role, which would also give write access
    set roleProps("Description") = "IMPHC: read-only %SYS code for the static frontend app"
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
    set properties("Description") = "IMPHC frontend (served from IRIS)"

    do ..Note(.log, "web app " _ ..#FrontendWebAppPath _ $select(##class(Security.Applications).Exists(..#FrontendWebAppPath): " updated", 1: " created") _ ", role " _ ..#StaticRole)
    if ##class(Security.Applications).Exists(..#FrontendWebAppPath) {
        quit ##class(Security.Applications).Modify(..#FrontendWebAppPath, .properties)
    }
    quit ##class(Security.Applications).Create(..#FrontendWebAppPath, .properties)
}

/// IMPHC's authorization resources and roles (doc/authorization.md). Idempotent: existing ones are
/// modified back to the definition below, nothing else is touched. User-defined names starting with "%"
/// are accepted by IRIS (confirmed live) but IMPHC_* keeps them clearly apart from the system ones.
/// Roles carry the IMPHC resource AND the IRIS resources the underlying calls need (Security.*, Config.*,
/// SYS.* check the caller's own privileges), so a role can really do what its IMPHC resources allow.
ClassMethod SetupSecurity(ByRef log) As %Status
{
    set resources = $LISTBUILD("IMPHC_View|Read any IMPHC page", "IMPHC_Operate|IMPHC runtime operations: processes, locks, sessions, tasks, mount/dismount, SQL, globals", "IMPHC_Security|IMPHC security administration: users, roles, applications, SSL, encryption, licence", "IMPHC_Config|IMPHC system configuration: namespaces, databases, mappings, Config areas", "IMPHC_Mirror|IMPHC mirror topology, node registry, config sync, remote install, sharding")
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

    // The roles hold ONLY IMPHC resources: IMPHC.REST.Authz is the gate. The API web app adds an application role (%All,
    // see EngineRole) to every request so the handlers can use what IRIS protects; endpoints that run user-supplied
    // code/data access (Authz UserContext table) drop it again and run with the caller's own roles.
    set roles = $LISTBUILD("IMPHC_Viewer|Read-only IMPHC access|IMPHC_View:U", "IMPHC_Operator|IMPHC viewer plus runtime operations|IMPHC_View:U,IMPHC_Operate:U")
    set roles = roles _ $LISTBUILD("IMPHC_Administrator|All IMPHC permissions|IMPHC_View:U,IMPHC_Operate:U,IMPHC_Security:U,IMPHC_Config:U,IMPHC_Mirror:U")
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
    do ..Note(.log, "IMPHC resources and roles (IMPHC_View/Operate/Security/Config/Mirror, IMPHC_Viewer/Operator/Administrator) ensured")
    quit sc
}

/// Same as Setup, exposed as a SQL function so IMPHC.Install.Remote can invoke it through Atelier's
/// action/query (the only "run something" call Atelier offers): SELECT IMPHC.Install_SetupProc().
/// Returns "OK" or the error text.
ClassMethod SetupProc() As %String [ SqlProc ]
{
    set sc = ..Setup()
    quit $select($$$ISOK(sc): "OK", 1: $system.Status.GetErrorText(sc))
}

}
