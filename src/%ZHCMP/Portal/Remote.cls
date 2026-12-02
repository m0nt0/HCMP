/// Instance proxy: /remote/:id/<path> forwards the request to /api/hcmp/<path> of a registered node AS THE LOGGED-IN USER
/// (the caller's own Authorization header is forwarded, the node's stored service credentials are never used here).
/// The remote instance authenticates and authorizes that user itself and audits who did what. doc/authorization.md.
Class %ZHCMP.Portal.Remote Extends %RegisteredObject
{

/// Response size cap (bytes) and per-call timeout (seconds).
Parameter MaxResponse = 16777216;

Parameter Timeout = 30;

/// 1 when the value holds traversal, absolute-URL or control-character material.
ClassMethod Bad(value As %String) As %Boolean [ Private ]
{
    quit (value [ "..") || (value [ "\") || (value [ "//") || (value [ "://") || (value [ "?") || (value [ "#") || $MATCH(value, ".*[\x00-\x1F\x7F].*")
}

/// The path (relative to /api/hcmp/) when acceptable, else "": no traversal, absolute URL, odd characters or another
/// /remote hop. Checked raw and after URL-decoding (up to 3 rounds, for double encoding).
ClassMethod CleanPath(path As %String) As %String
{
    quit:'$MATCH(path, "[A-Za-z0-9_./:%~+,=@ -]*") ""
    quit:(($EXTRACT(path) = "/") || ($ZCONVERT($PIECE(path, "/"), "L") = "remote")) ""
    set value = path
    for i = 1:1:3 {
        quit:..Bad(value)
        set decoded = $ZCONVERT(value, "I", "URL")
        quit:(decoded = value)
        set value = decoded
    }
    quit:..Bad(value) ""
    quit path
}

/// Writes the remote's status, content type and body to %response; errors are {"error": ...} with 4xx/5xx.
ClassMethod Proxy(id As %String, path As %String) As %Status
{
    set method = %request.Method
    set node = ##class(%ZHCMP.Data.Node).%OpenId(id)
    if '$ISOBJECT(node) quit ..Fail("404 Not Found", "Unknown instance " _ id)
    set clean = ..CleanPath(path)
    if (clean = "") && (path '= "") quit ..Fail("400 Bad Request", "Path not allowed")
    // a per-instance login (the user's account on THAT instance) travels in its own header, because Authorization is
    // the local login this request was authenticated with; without it the local login itself is forwarded
    set auth = %request.GetCgiEnv("HTTP_X_HCMP_REMOTE_AUTHORIZATION")
    set:(auth = "") auth = %request.GetCgiEnv("HTTP_AUTHORIZATION")
    if auth = "" quit ..Fail("401 Unauthorized", "No credentials to forward")
    set query = %request.GetCgiEnv("QUERY_STRING")
    if (query [ $C(13)) || (query [ $C(10)) quit ..Fail("400 Bad Request", "Query not allowed")

    set req = ##class(%Net.HttpRequest).%New()
    // OpenTimeout: an unreachable node fails in 5 s per call instead of ~20 s
    set req.Server = node.Hostname, req.Port = node.WebServerPort, req.Timeout = ..#Timeout, req.OpenTimeout = 5
    if node.UseHTTPS set req.Https = 1, req.SSLConfiguration = node.SSLConfig
    do req.SetHeader("Authorization", auth)
    if $ISOBJECT(%request.Content), %request.Content.Size {
        set req.ContentType = $SELECT(%request.ContentType '= "": %request.ContentType, 1: "application/json")
        do req.EntityBody.CopyFrom(%request.Content)
    }
    set write = (method '= "GET") && (method '= "HEAD")
    set sc = req.Send(method, "/api/hcmp/" _ clean _ $SELECT(query '= "": "?" _ query, 1: ""))
    if $$$ISERR(sc) {
        set text = $SYSTEM.Status.GetErrorText(sc)
        do:write ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "remote", method _ " /" _ clean _ " -> failed", node.Hostname)
        quit ..Fail($SELECT(text [ "imed out": "504 Gateway Timeout", 1: "502 Bad Gateway"), "Instance " _ node.Hostname _ " unreachable: " _ text)
    }
    set resp = req.HttpResponse
    set code = resp.StatusCode
    do:write ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "remote", method _ " /" _ clean _ " -> " _ code, node.Hostname)
    if $ISOBJECT(resp.Data), resp.Data.Size > ..#MaxResponse quit ..Fail("502 Bad Gateway", "Response from " _ node.Hostname _ " is too large")
    set %response.Status = code _ " " _ $PIECE(resp.StatusLine, " ", 3, *)
    set %response.ContentType = $PIECE(resp.ContentType, ";")
    if $ISOBJECT(resp.Data) {
        do resp.Data.Rewind()
        while 'resp.Data.AtEnd { write resp.Data.Read(32000) }
    } else {
        write resp.Data
    }
    quit $$$OK
}

ClassMethod Fail(status As %String, message As %String) As %Status [ Private ]
{
    set %response.Status = status
    set %response.ContentType = "application/json"
    write {"error": (message)}.%ToJSON()
    quit $$$OK
}

}
