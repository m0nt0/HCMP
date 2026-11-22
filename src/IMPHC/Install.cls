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

/// Same as Setup, exposed as a SQL function so IMPHC.Install.Remote can invoke it through Atelier's
/// action/query (the only "run something" call Atelier offers): SELECT IMPHC.Install_SetupProc().
/// Returns "OK" or the error text.
ClassMethod SetupProc() As %String [ SqlProc ]
{
    set sc = ..Setup()
    quit $select($$$ISOK(sc): "OK", 1: $system.Status.GetErrorText(sc))
}

}
