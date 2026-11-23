/// Self-install of HCMP onto another IRIS node through the target's Atelier REST API
/// (doc/plan.md section 15.4 / 15.11; Atelier only, no SSH). Call from the node that already has HCMP.
///
/// Stable API (used by the node registry):
///   Probe(baseUrl, user, password, .info) As %Status
///   Install(baseUrl, user, password, .log) As %Status
/// baseUrl is the target's web server root as seen from THIS node, e.g. "http://host:52773" or
/// "http://gateway" (an optional path prefix is kept; https needs nothing extra - a default client SSL
/// configuration "HCMP.Client" is created on first use). user/password: an IRIS account on the target
/// with %Development (Atelier / %Developer) AND %Admin_Secure (to create the web applications), see 15.11.
/// Secrets are never logged or returned.
Class %ZHCMP.Install.Remote Extends %RegisteredObject
{

/// Seconds to wait for /api/hcmp/health after install.
Parameter HealthTimeout = 60;

/// info("reachable"|"authenticated"|"atelier"|"installed") = 0/1, info("version") = HCMP version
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
    // 200 + app=HCMP means installed (the health route itself needs a valid login too)
    set sc = ..Call(baseUrl, user, password, "GET", "/api/hcmp/health", "", .code, .resp)
    quit:$$$ISERR(sc) sc
    if (code = 200) && $isobject(resp) && (resp.app = "HCMP") {
        set info("installed") = 1, info("version") = resp.hcmpVersion, info("instance") = resp.instanceName
    }
    quit $$$OK
}

/// Uploads the bootstrap class HCMPBoot.Install, compiles it (which installs HCMP, see there) and waits for
/// /api/hcmp/health. Idempotent: re-running upgrades. log(n) = step text, log = count.
ClassMethod Install(baseUrl As %String, user As %String, password As %String, Output log) As %Status
{
    kill log
    set log = 0
    do ..Log(.log, "Probing " _ baseUrl)
    set sc = ..Probe(baseUrl, user, password, .info)
    quit:$$$ISERR(sc) ..Fail(.log, sc)
    if 'info("atelier") {
        quit ..FailText(.log, "The Atelier REST API (/api/atelier) is not available on the target (disabled or blocked). Enable it or install HCMP manually.")
    }
    do ..Log(.log, "Target: " _ info("iris") _ $select(info("installed"): "; HCMP " _ info("version") _ " present, upgrading", 1: "; HCMP not installed"))

    // 1. ONE class: the bootstrap HCMPBoot.Install carrying a fresh export of every %ZHCMP class (the %ZHCMP package cannot be
    // uploaded directly: it would land in IRISSYS before the target has the database HCMP and the %ALL mappings)
    set file = ##class(%File).TempFilename("cls")
    set sc = ##class(%ZHCMP.Install.Boot).Write(file)
    if $$$ISOK(sc) {
        set in = ##class(%Stream.FileCharacter).%New()
        set sc = in.LinkToFile(file)
    }
    quit:$$$ISERR(sc) ..Fail(.log, sc)
    set lines = []
    while 'in.AtEnd { do lines.%Push(in.ReadLine()) }
    kill in
    do ##class(%File).Delete(file)
    set sc = ..Call(baseUrl, user, password, "PUT", "/api/atelier/v1/%25SYS/doc/HCMPBoot.Install.cls?ignoreConflict=1", {"enc": false, "content": (lines)}, .code, .resp, 300)
    set:$$$ISOK(sc) sc = ..CheckAtelier(code, resp, "upload HCMPBoot.Install")
    quit:$$$ISERR(sc) ..Fail(.log, sc)
    do ..Log(.log, "Uploaded HCMPBoot.Install (" _ lines.%Size() _ " lines)")

    // 2. compiling it does everything: database HCMP, namespace, %ALL mappings, the %ZHCMP classes, Setup (web applications); the
    // class then deletes itself from the target's IRISSYS
    do ..Log(.log, "Compiling on the target (creates the database HCMP, loads and compiles HCMP, registers the web applications)")
    set sc = ..Call(baseUrl, user, password, "POST", "/api/atelier/v1/%25SYS/action/compile", ["HCMPBoot.Install.cls"], .code, .resp, 1800)
    set:$$$ISOK(sc) sc = ..CheckAtelier(code, resp, "compile")
    quit:$$$ISERR(sc) ..Fail(.log, sc)
    do ..Log(.log, "Compiled OK")

    // 3. wait for the health endpoint
    do ..Log(.log, "Waiting for /api/hcmp/health")
    for i = 1:1:..#HealthTimeout {
        set sc = ..Probe(baseUrl, user, password, .info)
        if $$$ISOK(sc), info("installed") {
            do ..Log(.log, "HCMP " _ info("version") _ " is up on " _ info("instance"))
            quit
        }
        hang 1
    }
    quit:'$get(info("installed")) ..FailText(.log, "HCMP did not answer on /api/hcmp/health within " _ ..#HealthTimeout _ "s")
    quit $$$OK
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
        do req.SetHeader("Authorization", "Basic " _ $system.Encryption.Base64Encode(user _ ":" _ password, 1))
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
    quit:(code = 403) $$$ERROR($$$GeneralError, "Access denied on the target while trying to " _ what _ ": the account needs %Developer, %Admin_Secure, %Admin_Manage (creates the database HCMP) and write access to the %SYS database (%DB_IRISSYS). " _ msg)
    quit:(msg [ "permission") $$$ERROR($$$GeneralError, "Missing privileges on the target while trying to " _ what _ ": the account needs %Developer, %Admin_Secure, %Admin_Manage (creates the database HCMP) and write access to the %SYS database (%DB_IRISSYS). " _ msg)
    quit:(code = 404) $$$ERROR($$$GeneralError, "Atelier REST API not available on the target (disabled?) - install HCMP manually")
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
ClassMethod ClientSSL() As %String
{
    new $namespace
    set $namespace = "%SYS"
    if '##class(Security.SSLConfigs).Exists("HCMP.Client") {
        kill p
        set p("Type") = 0, p("VerifyPeer") = 0
        do ##class(Security.SSLConfigs).Create("HCMP.Client", .p)
    }
    quit "HCMP.Client"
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
