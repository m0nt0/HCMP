/// One-time (and idempotent) local setup: registers the IMPHC REST API and the IMPHC frontend
/// as real IRIS web applications (doc/plan.md section 4 - the SPA is served from IRIS itself).
/// Run manually (do ##class(IMPHC.Install).Setup()); IMPHC.Install.Remote runs it on other nodes
/// through the Atelier REST API (via the SQL procedure SetupProc).
Class IMPHC.Install Extends %RegisteredObject
{

Parameter ApiWebAppPath = "/api/imphc";

Parameter FrontendWebAppPath = "/imphc";

/// Reported by /api/imphc/health; compared by IMPHC.Install.Remote.Probe.
Parameter Version = "0.5.0";

/// Role the unauthenticated /imphc app escalates to: %DB_IRISSYS:R only (see SetupFrontend).
Parameter StaticRole = "IMPHCStatic";

ClassMethod Setup() As %Status
{
    set sc = ..SetupApi()
    quit:$$$ISERR(sc) sc

    set sc = ..SetupFrontend()
    quit:$$$ISERR(sc) sc

    set sc = ..SetupSecurity()
    quit:$$$ISERR(sc) sc

    quit ##class(IMPHC.Data.Settings).Get().%Save()
}

/// AutheEnabled=Password: unauthenticated calls get a clean 401 (no WWW-Authenticate — confirmed
/// live this IRIS/environment doesn't emit that header for either %CSP.Page or %CSP.REST apps,
/// so no native browser Basic-Auth popup ever appears here). The frontend handles login itself
/// (see frontend/src/lib/auth.tsx) by collecting credentials and sending an explicit
/// Authorization: Basic header on every API call, rather than depending on browser-native
/// challenge/response, which isn't reliable in this setup.
ClassMethod SetupApi() As %Status
{
    kill properties
    set properties("NameSpace") = "%SYS"
    set properties("DispatchClass") = "IMPHC.REST.Dispatch"
    set properties("Enabled") = 1
    set properties("IsNameSpaceDefault") = 0
    set properties("AutheEnabled") = 32
    set properties("Description") = "IMPHC REST API"

    if ##class(Security.Applications).Exists(..#ApiWebAppPath) {
        quit ##class(Security.Applications).Modify(..#ApiWebAppPath, .properties)
    }
    quit ##class(Security.Applications).Create(..#ApiWebAppPath, .properties)
}

/// Serves the SPA from IRIS itself: DispatchClass IMPHC.REST.Static reads the assets out of the
/// generated class IMPHC.Web.Assets (scripts/deploy-frontend.sh). AutheEnabled=Unauthenticated -
/// the static shell has no sensitive content; the real boundary is the API (SetupApi) plus the
/// SPA's own login gate.
ClassMethod SetupFrontend() As %Status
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
ClassMethod SetupSecurity() As %Status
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

    set roles = $LISTBUILD("IMPHC_Viewer|Read-only IMPHC access|IMPHC_View:U,%DB_IRISSYS:R", "IMPHC_Operator|IMPHC viewer plus runtime operations|IMPHC_View:U,IMPHC_Operate:U,%DB_IRISSYS:RW,%Admin_Operate:U")
    // the administrator also reads/writes the code+data databases of every namespace (config sync reads e.g.
    // HSCUSTOM): one %DB_<name>:RW per database resource that exists now (shortcut: re-run Setup after adding databases)
    set dbRes = "%DB_%DEFAULT:RW"
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM Security.Resources WHERE Name %STARTSWITH '%DB_' AND Name NOT IN ('%DB_IRISSECURITY','%DB_IRISAUDIT','%DB_IRISMETRICS','%DB_%DEFAULT')")
    while rs.%Next() { set dbRes = dbRes _ "," _ rs.%Get("Name") _ ":RW" }
    set roles = roles _ $LISTBUILD("IMPHC_Administrator|All IMPHC permissions|IMPHC_View:U,IMPHC_Operate:U,IMPHC_Security:U,IMPHC_Config:U,IMPHC_Mirror:U,%Admin_Operate:U,%Admin_Manage:U,%Admin_Secure:U,%Development:U," _ dbRes)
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
