/// Self-install of IMPHC onto another IRIS node through the target's Atelier REST API
/// (doc/plan.md section 15.4 / 15.11; Atelier only, no SSH). Call from the node that already has IMPHC.
///
/// Stable API (used by the node registry):
///   Probe(baseUrl, user, password, .info) As %Status
///   Install(baseUrl, user, password, .log) As %Status
/// baseUrl is the target's web server root as seen from THIS node, e.g. "http://host:52773" or
/// "http://gateway" (an optional path prefix is kept; https needs nothing extra - a default client SSL
/// configuration "IMPHC.Client" is created on first use). user/password: an IRIS account on the target
/// with %Development (Atelier / %Developer) AND %Admin_Secure (to create the web applications), see 15.11.
/// Secrets are never logged or returned.
Class IMPHC.Install.Remote Extends %RegisteredObject
{

/// Install: only classes with this prefix are pushed (IMPHC.* incl. IMPHC.Web.Assets when generated).
Parameter ClassPrefix = "IMPHC.";

/// Seconds to wait for /api/imphc/health after install.
Parameter HealthTimeout = 60;

/// info("reachable"|"authenticated"|"atelier"|"installed") = 0/1, info("version") = IMPHC version
/// (installed only), info("instance"), info("iris") = IRIS version. Returns an error Status when the
/// node cannot be reached or the credentials are rejected; an uninstalled node is NOT an error.
ClassMethod Probe(baseUrl As %String, user As %String, password As %String, Output info) As %Status
{
    kill info
    set info("reachable") = 0, info("authenticated") = 0, info("atelier") = 0, info("installed") = 0
    set info("version") = "", info("instance") = "", info("iris") = ""
    set sc = ..Call(baseUrl, user, password, "GET", "/api/atelier/", "", .code, .resp)
    quit:$$$ISERR(sc) sc
    set info("reachable") = 1
    if code = 401 quit $$$ERROR($$$GeneralError, "Authentication failed: wrong user name or password, or the account may not use the Atelier API (needs %Developer)")
    set info("authenticated") = (code '= 401)
    set info("atelier") = (code = 200)
    set:code=200 info("iris") = resp.result.content.version
    // 200 + app=IMPHC means installed (the health route itself needs a valid login too)
    set sc = ..Call(baseUrl, user, password, "GET", "/api/imphc/health", "", .code, .resp)
    quit:$$$ISERR(sc) sc
    if (code = 200) && $isobject(resp) && (resp.app = "IMPHC") {
        set info("installed") = 1, info("version") = resp.imphcVersion, info("instance") = resp.instanceName
    }
    quit $$$OK
}

/// Pushes all IMPHC classes, compiles them, runs IMPHC.Install.Setup on the target and waits for
/// /api/imphc/health. Idempotent: re-running upgrades. log(n) = step text, log = count.
ClassMethod Install(baseUrl As %String, user As %String, password As %String, Output log) As %Status
{
    kill log
    set log = 0
    do ..Log(.log, "Probing " _ baseUrl)
    set sc = ..Probe(baseUrl, user, password, .info)
    quit:$$$ISERR(sc) ..Fail(.log, sc)
    if 'info("atelier") {
        quit ..FailText(.log, "The Atelier REST API (/api/atelier) is not available on the target (disabled or blocked). Enable it or install IMPHC manually.")
    }
    do ..Log(.log, "Target: " _ info("iris") _ $select(info("installed"): "; IMPHC " _ info("version") _ " present, upgrading", 1: "; IMPHC not installed"))

    // IMPHC.Install.Projection runs Setup when it is compiled (same as loading dist/IMPHC.xml); remember the run counter so
    // step 3 only runs Setup when the compile did not (e.g. an upgrade where the projection class itself is unchanged).
    set runs0 = ..Runs(baseUrl, user, password)

    // 1. source of every IMPHC class from the local instance (no repo needed)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM %Dictionary.ClassDefinition WHERE Name %STARTSWITH ? ORDER BY Name", ..#ClassPrefix)
    set names = [], n = 0
    while rs.%Next() {
        set name = rs.%Get("Name")
        set sc = ##class(%Compiler.UDL.TextServices).GetTextAsStream("%SYS", name, .stream)
        quit:$$$ISERR(sc)
        set lines = []
        do stream.Rewind()
        while 'stream.AtEnd { do lines.%Push(stream.ReadLine()) }
        // PUT as a class document
        set sc = ..Call(baseUrl, user, password, "PUT", "/api/atelier/v1/%25SYS/doc/" _ name _ ".cls?ignoreConflict=1", {"enc": false, "content": (lines)}, .code, .resp)
        quit:$$$ISERR(sc)
        set sc = ..CheckAtelier(code, resp, "upload " _ name)
        quit:$$$ISERR(sc)
        do names.%Push(name _ ".cls"), ..Log(.log, "Uploaded " _ name)
        set n = n + 1
    }
    quit:$$$ISERR(sc) ..Fail(.log, sc)
    quit:'n ..FailText(.log, "No " _ ..#ClassPrefix _ "* classes found locally")

    // 2. compile everything in one call (dependencies resolved together)
    do ..Log(.log, "Compiling " _ n _ " classes on the target")
    set sc = ..Call(baseUrl, user, password, "POST", "/api/atelier/v1/%25SYS/action/compile", names, .code, .resp, 900)
    set:$$$ISOK(sc) sc = ..CheckAtelier(code, resp, "compile")
    quit:$$$ISERR(sc) ..Fail(.log, sc)
    do ..Log(.log, "Compiled OK")

    // 3. Setup runs from the projection during compile; if it did not (run counter unchanged), run it now. Atelier has no
    // "execute" call; action/query runs SQL, and IMPHC.Install.SetupProc is a SQL procedure wrapping Setup().
    if ..Runs(baseUrl, user, password) > runs0 {
        do ..Log(.log, "IMPHC.Install.Setup ran during compile (projection)")
        set sc = $$$OK
    } else {
    do ..Log(.log, "Registering web applications (IMPHC.Install.Setup)")
    set sc = ..Call(baseUrl, user, password, "POST", "/api/atelier/v1/%25SYS/action/query", {"query": "SELECT IMPHC.Install_SetupProc()"}, .code, .resp)
    set:$$$ISOK(sc) sc = ..CheckAtelier(code, resp, "run Setup")
    if $$$ISOK(sc) {
        set val = ""
        if resp.result.content.%Size() { set it = resp.result.content.%Get(0).%GetIterator() do it.%GetNext(.k, .val) }
        set:val'="OK" sc = $$$ERROR($$$GeneralError, "IMPHC.Install.Setup failed on the target: " _ val)
        set:(val [ "Access Denied") sc = $$$ERROR($$$GeneralError, "Missing privileges on the target while registering the web applications: the account also needs %Admin_Secure (" _ val _ ")")
    }
    }
    quit:$$$ISERR(sc) ..Fail(.log, sc)

    // 4. wait for the health endpoint
    do ..Log(.log, "Waiting for /api/imphc/health")
    for i = 1:1:..#HealthTimeout {
        set sc = ..Probe(baseUrl, user, password, .info)
        if $$$ISOK(sc), info("installed") {
            do ..Log(.log, "IMPHC " _ info("version") _ " is up on " _ info("instance"))
            quit
        }
        hang 1
    }
    quit:'$get(info("installed")) ..FailText(.log, "IMPHC did not answer on /api/imphc/health within " _ ..#HealthTimeout _ "s")
    quit $$$OK
}

/// IMPHC.Install.Runs() on the target through Atelier's SQL call; 0 when IMPHC is not installed there (or on any error).
ClassMethod Runs(baseUrl As %String, user As %String, password As %String) As %Integer [ Private ]
{
    set sc = ..Call(baseUrl, user, password, "POST", "/api/atelier/v1/%25SYS/action/query", {"query": "SELECT IMPHC.Install_Runs()"}, .code, .resp)
    quit:($$$ISERR(sc) || (code '= 200) || '$isobject(resp.result) || '$isobject(resp.result.content) || 'resp.result.content.%Size()) 0
    set it = resp.result.content.%Get(0).%GetIterator(), val = ""
    do it.%GetNext(.k, .val)
    quit +val
}

/// Low-level Atelier/REST call. resp = parsed JSON body (or an empty object). Only transport problems
/// give an error Status; HTTP status codes are returned in code. Credentials go only in the header.
ClassMethod Call(baseUrl As %String, user As %String, password As %String, method As %String, path As %String, body As %DynamicAbstractObject = "", Output code As %Integer, Output resp As %DynamicObject, timeout As %Integer = 60) As %Status
{
    set code = 0, resp = {}
    try {
        do ##class(%Net.URLParser).Parse(baseUrl, .c)
        quit:($get(c("host")) = "")
        set https = ($zconvert($get(c("scheme")), "L") = "https")
        set req = ##class(%Net.HttpRequest).%New()
        set req.Server = c("host")
        set req.Port = $select($get(c("port")) '= "": c("port"), https: 443, 1: 80)
        if https {
            set req.Https = 1, req.SSLConfiguration = ..ClientSSL()
        }
        set req.Timeout = timeout
        do req.SetHeader("Authorization", "Basic " _ $system.Encryption.Base64Encode(user _ ":" _ password))
        if $isobject(body) {
            set req.ContentType = "application/json"
            do body.%ToJSON(req.EntityBody)
        }
        set prefix = $zstrip($get(c("path")), ">", "/")
        set sc = req.Send(method, prefix _ path)
        quit:$$$ISERR(sc)
        set code = req.HttpResponse.StatusCode
        set text = req.HttpResponse.Data.Read(10000000)
        try { set resp = {}.%FromJSON(text) } catch { set resp = {} }
        set:'$isobject(resp) resp = {}
    } catch ex {
        set sc = ex.AsStatus()
    }
    if '$data(sc) set sc = $$$ERROR($$$GeneralError, "Invalid base URL (expected e.g. http://host:52773)")
    if $$$ISERR(sc) set sc = $$$ERROR($$$GeneralError, "Cannot reach " _ baseUrl _ ": " _ $system.Status.GetErrorText(sc))
    quit sc
}

/// Maps Atelier failures to admin-readable errors.
ClassMethod CheckAtelier(code As %Integer, resp As %DynamicObject, what As %String) As %Status [ Private ]
{
    set errs = $select($isobject(resp.status): resp.status.errors, 1: "")
    set msg = $select($isobject(errs) && errs.%Size(): errs.%Get(0), 1: "")
    set:$isobject(msg) msg = msg.%ToJSON()
    // per-document failures (e.g. no write access to the %SYS database) come back as result.status text
    set:((msg = "") && $isobject(resp.result) && (resp.result.status '= "")) msg = resp.result.status
    quit:(code = 401) $$$ERROR($$$GeneralError, "Authentication failed: wrong user name or password, or the account may not use the Atelier API (needs %Developer)")
    quit:(code = 403) $$$ERROR($$$GeneralError, "Access denied on the target while trying to " _ what _ ": the account needs %Developer, %Admin_Secure and write access to the %SYS database (%DB_IRISSYS). " _ msg)
    quit:(msg [ "permission") $$$ERROR($$$GeneralError, "Missing privileges on the target while trying to " _ what _ ": the account needs %Developer, %Admin_Secure and write access to the %SYS database (%DB_IRISSYS). " _ msg)
    quit:(code = 404) $$$ERROR($$$GeneralError, "Atelier REST API not available on the target (disabled?) - install IMPHC manually")
    quit:(code >= 300) $$$ERROR($$$GeneralError, "Failed to " _ what _ " (HTTP " _ code _ "): " _ msg)
    // compile problems come back with HTTP 200 and status.errors / console
    quit:(msg '= "") $$$ERROR($$$GeneralError, "Failed to " _ what _ ": " _ msg)
    if (what = "compile") && $isobject(resp.console) {
        set it = resp.console.%GetIterator(), line = ""
        while it.%GetNext(.k, .line) { quit:(line [ "ERROR #") }
        quit:(line [ "ERROR #") $$$ERROR($$$GeneralError, "Compile errors on the target: " _ line)
    }
    quit $$$OK
}

/// Default (unverified-server) client SSL configuration for https targets.
ClassMethod ClientSSL() As %String [ Private ]
{
    new $namespace
    set $namespace = "%SYS"
    if '##class(Security.SSLConfigs).Exists("IMPHC.Client") {
        kill p
        set p("Type") = 0, p("VerifyPeer") = 0
        do ##class(Security.SSLConfigs).Create("IMPHC.Client", .p)
    }
    quit "IMPHC.Client"
}

ClassMethod Log(ByRef log, text As %String) [ Private ]
{
    set log = log + 1, log(log) = text
}

ClassMethod Fail(ByRef log, sc As %Status) As %Status [ Private ]
{
    do ..Log(.log, "FAILED: " _ $system.Status.GetErrorText(sc))
    quit sc
}

ClassMethod FailText(ByRef log, text As %String) As %Status [ Private ]
{
    quit ..Fail(.log, $$$ERROR($$$GeneralError, text))
}

}
