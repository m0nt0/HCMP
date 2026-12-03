/// Idempotent local setup: web applications, HCMP roles/resources, <mgr>/certs and the node key file.
/// Runs automatically when the single-XML installer (dist/HCMP.xml, scripts/build-installer.sh) is loaded:
/// the bootstrap class HCMPBoot.Install creates the database/namespace/mappings, loads the %ZHCMP classes and calls Setup. Also
/// callable by hand (do ##class(%ZHCMP.Install).Setup()). Uninstall removes what Setup and the bootstrap created. See doc/install.md.
Class %ZHCMP.Install Extends %RegisteredObject
{

Parameter ApiWebAppPath = "/api/hcmp";

Parameter FrontendWebAppPath = "/hcmp";

/// Reported by /api/hcmp/health; compared by %ZHCMP.Install.Remote.Probe.
Parameter Version = "0.5.1";

/// Role the unauthenticated /hcmp app escalates to: %DB_HCMP:R only (see SetupFrontend).
Parameter StaticRole = "HCMPStatic";

/// Role kept by user-context API calls after the %All application role is dropped (%ZHCMP.REST.Authz:DropEngine): read access
/// to the HCMP code (%DB_HCMP) and to IRISSYS (the %SYS namespace the API runs in).
Parameter ContextRole = "HCMPContext";

/// Application role of the API web app (MatchRoles), removed again by %ZHCMP.REST.Authz for user-context endpoints.
/// %All, not a dedicated role: the handlers use %SQL.Statement class queries on Security.*/Config.*/SYS.*, and IRIS checks SQL
/// EXECUTE/SELECT privileges for those against the caller's roles (SQLCODE -99 -> silently EMPTY lists, confirmed live with
/// %Manager as well); only %All passes without a grant per query.
Parameter EngineRole = "%All";

/// verbose=1 prints a summary of what was created/updated. Each run increments ^%ZHCMP.Install("runs") (see Runs).
ClassMethod Setup(verbose As %Boolean = 0) As %Status
{
    new $namespace
    set $namespace = "%SYS"
    set sc = ..SetupSecurity(.log)
    set:$$$ISOK(sc) sc = ..SetupApi(.log)
    set:$$$ISOK(sc) sc = ..SetupFrontend(.log)
    set:$$$ISOK(sc) sc = ..SetupFiles(.log)
    set:$$$ISOK(sc) sc = ##class(%ZHCMP.Data.Settings).Get().%Save()
    // auto-sync task follows the (kept) flag: created/resumed if on, suspended if off - no-op on a fresh install
    set:$$$ISOK(sc) sc = ##class(%ZHCMP.Portal.AutoSync).EnsureTask()
    // registry is unique on host+port: rebuild the index so an upgraded install enforces it on existing rows
    kill:$$$ISOK(sc) ^%ZHCMP.Data.NodeI("HostnameIdx") // the old host-only index, no longer defined
    set:$$$ISOK(sc) sc = ##class(%ZHCMP.Data.Node).%BuildIndices()
    if $$$ISOK(sc) {
        set ^%ZHCMP.Install("runs") = $increment(^%ZHCMP.Install("runs")), ^%ZHCMP.Install("version") = ..#Version
        do ..Note(.log, "settings and data globals kept as they were")
    }
    if verbose {
        write "HCMP ", ..#Version, " setup ", $select($$$ISOK(sc): "OK", 1: "FAILED: " _ $system.Status.GetErrorText(sc)), !
        for i = 1:1:+$get(log) write "  ", log(i), !
    }
    quit sc
}

/// Number of completed Setup runs on this instance (the installer tests use it).
ClassMethod Runs() As %Integer [ SqlProc ]
{
    quit +$get(^%ZHCMP.Install("runs"))
}

ClassMethod Note(ByRef log, text As %String) [ Private ]
{
    set log($increment(log)) = text
}

/// <mgr>/certs (certificate upload target) and the node key (%ZHCMP.Util.Secrets, never overwritten).
ClassMethod SetupFiles(ByRef log) As %Status
{
    set dir = ##class(%File).NormalizeDirectory("certs", $SYSTEM.Util.ManagerDirectory())
    if '##class(%File).DirectoryExists(dir) {
        if '##class(%File).CreateDirectoryChain(dir) quit $$$ERROR($$$GeneralError, "Cannot create " _ dir)
        do ..Note(.log, "created directory " _ dir)
    } else { do ..Note(.log, "directory " _ dir _ " present") }
    set created = ##class(%ZHCMP.Util.Secrets).EnsureKey()
    do ..Note(.log, $select(created: "created node key ", 1: "node key kept (unchanged) ") _ ##class(%ZHCMP.Util.Secrets).KeyFile())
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
    for n = ..#StaticRole, ..#ContextRole, "HCMP_Administrator", "HCMP_Operator", "HCMP_Viewer" {
        if ##class(Security.Roles).Exists(n) { do ##class(Security.Roles).Delete(n) write "role ", n, " removed", ! }
    }
    for n = "HCMP_View", "HCMP_Operate", "HCMP_Security", "HCMP_Config", "HCMP_Mirror", "HCMP_Messages" {
        if ##class(Security.Resources).Exists(n) { do ##class(Security.Resources).Delete(n) write "resource ", n, " removed", ! }
    }
    set allCreated = +$get(^%ZHCMP.Install("allCreated"))
    kill ^%ZHCMP.Install, ^%ZHCMP.Boot
    set key = ##class(%ZHCMP.Util.Secrets).KeyFile()
    if deleteData {
        if ##class(%File).Exists(key) do ##class(%File).Delete(key)
        write "node key deleted", !
    } else { write "data globals and node key kept", ! }
    // the infrastructure of HCMPBoot.Install: %ALL mappings (and %ALL when HCMP created it and nothing else uses it), namespace, database
    for cls = "Config.MapGlobals", "Config.MapPackages", "Config.MapRoutines" {
        set name = $case(cls, "Config.MapPackages": "%ZHCMP", : "%ZHCMP*")
        if $classmethod(cls, "Exists", "%ALL", name) { do $classmethod(cls, "Delete", "%ALL", name) write "mapping ", name, " removed from %ALL", ! }
    }
    set others = 0
    for cls = "Config.MapGlobals", "Config.MapPackages", "Config.MapRoutines" {
        set rs = ##class(%ResultSet).%New(cls _ ":List")
        do rs.Execute("%ALL")
        while rs.Next() { set others = others + 1 }
    }
    if allCreated, 'others, ##class(Config.Namespaces).Exists("%ALL") { do ##class(Config.Namespaces).Delete("%ALL") write "namespace %ALL removed", ! }
    if ##class(Config.Namespaces).Exists("HCMP") { do ##class(Config.Namespaces).Delete("HCMP") write "namespace HCMP removed", ! }
    if ##class(Config.Databases).Exists("HCMP") {
        do ##class(Config.Databases).Get("HCMP", .dbp)
        set dir = $get(dbp("Directory"))
        set s1 = ##class(Config.Databases).Delete("HCMP")
        set:$$$ISERR(s1) sc = s1
        write "database HCMP removed from the configuration", !
        if deleteData, dir '= "" {
            do ##class(SYS.Database).DismountDatabase(dir)
            if ##class(%File).RemoveDirectoryTree(dir) { write "database files ", dir, " deleted", ! } else { write "database files ", dir, " NOT deleted (remove by hand)", ! }
        } else { write "database files kept in ", dir, ! }
    }
    if ##class(Security.Resources).Exists("%DB_HCMP") { do ##class(Security.Resources).Delete("%DB_HCMP") write "resource %DB_HCMP removed", ! }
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
    set properties("DispatchClass") = "%ZHCMP.REST.Dispatch"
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

/// Serves the SPA from IRIS itself: DispatchClass %ZHCMP.REST.Static reads the assets out of the
/// generated class %ZHCMP.Web.Assets (scripts/deploy-frontend.sh). AutheEnabled=Unauthenticated -
/// the static shell has no sensitive content; the real boundary is the API (SetupApi) plus the
/// SPA's own login gate.
ClassMethod SetupFrontend(ByRef log) As %Status
{
    kill properties
    // namespace HCMP, not %SYS: entering %SYS would need access to IRISSYS (confirmed live: 403 with %DB_HCMP:R alone)
    set properties("NameSpace") = "HCMP"
    set properties("Enabled") = 1
    set properties("IsNameSpaceDefault") = 0
    set properties("AutheEnabled") = 64
    set properties("DispatchClass") = "%ZHCMP.REST.Static"
    // the unauthenticated user must run code stored in the HCMP database: grant READ only (a dedicated role)
    set roleProps("Description") = "HCMP: read-only HCMP code for the static frontend app"
    set roleProps("Resources") = "%DB_HCMP:R"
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

    // The roles hold ONLY HCMP resources: %ZHCMP.REST.Authz is the gate. The API web app adds an application role (%All,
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
    kill props
    set props("Description") = "HCMP: read access to the HCMP code and IRISSYS for user-context API calls", props("Resources") = "%DB_HCMP:R,%DB_IRISSYS:R"
    set sc = $select(##class(Security.Roles).Exists(..#ContextRole): ##class(Security.Roles).Modify(..#ContextRole, .props), 1: ##class(Security.Roles).Create(..#ContextRole, props("Description"), props("Resources")))
    quit:$$$ISERR(sc) sc
    do ..Note(.log, "HCMP resources and roles (HCMP_View/Operate/Security/Config/Mirror, HCMP_Viewer/Operator/Administrator) ensured")
    quit sc
}

}
