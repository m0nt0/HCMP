/// One-time (and idempotent) local setup: registers the IMPHC REST API and the IMPHC frontend
/// as real IRIS web applications (doc/plan.md §4 — the SPA is served as static assets from IRIS
/// itself, not from a separate dev server). Run manually for now
/// (`do ##class(IMPHC.Install).Setup()`); the self-install flow onto other mirror nodes
/// (doc/plan.md §9) will call the equivalent of this remotely once M5 starts.
Class IMPHC.Install Extends %RegisteredObject
{

Parameter ApiWebAppPath = "/api/imphc";

Parameter FrontendWebAppPath = "/imphc";

/// Physical directory the frontend's production build (`frontend/dist`) is copied into —
/// see scripts/deploy-frontend.sh. Follows the same convention as IRIS's own CSP apps
/// (csp/sys, csp/broker, ...).
Parameter FrontendPhysicalPath = "/usr/irissys/csp/imphc/";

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

/// Serves frontend/dist as plain static files. Deliberately NO DispatchClass and
/// AutheEnabled=Unauthenticated — the static shell (HTML/JS/CSS) has no sensitive content, and
/// the real security boundary is the API (SetupApi, Password auth + the SPA's own login gate).
///
/// This is the end of a long investigation (full postmortem: git history / project memory) —
/// short version: every combination involving a DispatchClass (whether %CSP.Page or %CSP.REST)
/// broke unauthenticated access in a different way — a login-page crash, a bare 403, or a
/// <PROTECT> error tied to whatever database the class's compiled code lives in, regardless of
/// which namespace or permissions were granted. The one config that actually works cleanly,
/// confirmed live: ServeFiles=1 with NO DispatchClass at all — IRIS's documented "ignore CSP
/// security setting for this path for static files" behavior for ServeFiles=1 only holds when
/// there's no class in the picture. The cost is losing the DispatchClass fallback for the empty
/// path ("/imphc/" 404s; the canonical URL is "/imphc/index.html"), which is a minor, acceptable
/// rough edge next to everything that was broken before.
ClassMethod SetupFrontend() As %Status
{
    kill properties
    set properties("NameSpace") = "%SYS"
    set properties("Enabled") = 1
    set properties("IsNameSpaceDefault") = 0
    set properties("AutheEnabled") = 64
    set properties("ServeFiles") = 1
    set properties("Path") = ..#FrontendPhysicalPath
    set properties("Description") = "IMPHC frontend (static)"

    if ##class(Security.Applications).Exists(..#FrontendWebAppPath) {
        quit ##class(Security.Applications).Modify(..#FrontendWebAppPath, .properties)
    }
    quit ##class(Security.Applications).Create(..#FrontendWebAppPath, .properties)
}

}
