/// Mirror → Nodes: registry of the other mirror members HCMP talks to (doc/plan.md §5, §9, §15.10).
/// The password is write-only: stored AES-encrypted (%ZHCMP.Util.Secrets), never in any projection,
/// error text or audit message. A node counts as "installed" iff its /api/hcmp/health answers.
Class %ZHCMP.Portal.Nodes Extends %RegisteredObject
{

ClassMethod Project(node As %ZHCMP.Data.Node) As %DynamicObject
{
    quit {
        "id": (node.%Id()),
        "hostname": (node.Hostname),
        "displayName": (node.DisplayName),
        "webServerPort": (node.WebServerPort),
        "useHttps": (node.UseHTTPS = 1),
        "sslConfig": (node.SSLConfig),
        "username": (node.IRISUsername),
        "hasPassword": (node.IRISPasswordEncrypted '= ""),
        "mirrorMemberName": (node.MirrorMemberName),
        "mirrorRole": (node.MirrorRole),
        "installed": (node.HCMPInstalled = 1),
        "state": (..State(node)),
        "lastSeenUTC": (node.LastSeenUTC),
        "lastSyncStatus": (node.LastSyncStatus)
    }
}

/// Ready = HCMP answered the last test; NeedsInstall = the node answered but has no HCMP
/// (M5 installs it via InstallHook); Unknown until the first test.
ClassMethod State(node As %ZHCMP.Data.Node) As %String
{
    quit $SELECT(node.HCMPInstalled: "Ready", node.LastSeenUTC '= "": "NeedsInstall", 1: "Unknown")
}

/// Installs (or upgrades) HCMP on a registered node through its Atelier API (%ZHCMP.Install.Remote, M5),
/// with the node's stored credentials, then re-tests it so its state/role are refreshed.
ClassMethod Install(id As %String, Output sc As %Status) As %DynamicObject
{
    set node = ##class(%ZHCMP.Data.Node).%OpenId(id)
    if '$ISOBJECT(node) {
        set sc = $$$ERROR($$$GeneralError, "Node " _ id _ " not found")
        quit {"ok": 0}
    }
    if node.IRISUsername = "" {
        set sc = $$$ERROR($$$GeneralError, "Remote install needs administrator credentials for this instance")
        quit {"ok": 0}
    }
    set baseUrl = $SELECT(node.UseHTTPS: "https", 1: "http") _ "://" _ node.Hostname _ ":" _ node.WebServerPort
    set sc = ##class(%ZHCMP.Install.Remote).Install(baseUrl, node.IRISUsername, ##class(%ZHCMP.Util.Secrets).Decrypt(node.IRISPasswordEncrypted), .log)
    set steps = []
    for i = 1:1:+$GET(log) { do steps.%Push(log(i)) }
    do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "install", "Install HCMP: " _ $SELECT($$$ISOK(sc): "OK", 1: $SYSTEM.Status.GetErrorText(sc)), node.Hostname)
    set result = {"ok": ($$$ISOK(sc)), "log": (steps)}
    if $$$ISOK(sc) set result.node = ..Test(id, .testSC)
    quit result
}

/// The instance rail (any HCMP_View user): only what is needed to address a node through /remote/:id - no username, no state.
ClassMethod Instances() As %DynamicArray
{
    set result = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM %ZHCMP_Data.Node ORDER BY DisplayName, Hostname")
    while rs.%Next() {
        set node = ##class(%ZHCMP.Data.Node).%OpenId(rs.%Get("ID"))
        do result.%Push({"id": (node.%Id()), "hostname": (node.Hostname), "displayName": (node.DisplayName), "webServerPort": (node.WebServerPort), "useHttps": (node.UseHTTPS = 1)})
    }
    quit result
}

ClassMethod List() As %DynamicArray
{
    set result = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM %ZHCMP_Data.Node ORDER BY Hostname")
    while rs.%Next() { do result.%Push(..Project(##class(%ZHCMP.Data.Node).%OpenId(rs.%Get("ID")))) }
    quit result
}

ClassMethod Get(id As %String, Output sc As %Status) As %DynamicObject
{
    set node = ##class(%ZHCMP.Data.Node).%OpenId(id)
    if '$ISOBJECT(node) { set sc = $$$ERROR($$$GeneralError, "Node not found") quit {} }
    set sc = $$$OK
    quit ..Project(node)
}

/// payload: hostname, webServerPort, useHttps, sslConfig, username, password (omit/empty on edit = keep).
ClassMethod Save(node As %ZHCMP.Data.Node, payload As %DynamicObject) As %Status [ Private ]
{
    set:payload.%IsDefined("hostname") node.Hostname = $ZSTRIP(payload.hostname, "<>W")
    set:payload.%IsDefined("webServerPort") node.WebServerPort = payload.webServerPort
    set:payload.%IsDefined("useHttps") node.UseHTTPS = payload.useHttps
    set:payload.%IsDefined("sslConfig") node.SSLConfig = payload.sslConfig
    set:payload.%IsDefined("displayName") node.DisplayName = $EXTRACT($ZSTRIP(payload.displayName, "<>W"), 1, 64)
    set:payload.%IsDefined("username") node.IRISUsername = payload.username
    set:payload.%IsDefined("mirrorMemberName") node.MirrorMemberName = payload.mirrorMemberName
    // an explicit empty username + password forgets the stored service account (the proxy never needs one)
    set:(payload.%IsDefined("username") && (payload.username = "") && payload.%IsDefined("password") && (payload.password = "")) node.IRISPasswordEncrypted = ""
    set:(payload.password '= "") node.IRISPasswordEncrypted = ##class(%ZHCMP.Util.Secrets).Encrypt(payload.password)
    if (node.Hostname = "") || (+node.WebServerPort < 1) || (+node.WebServerPort > 65535) {
        quit $$$ERROR($$$GeneralError, "hostname and a web port (1-65535) are required")
    }
    set other = ##class(%ZHCMP.Data.Node).HostPortIdxOpen(node.Hostname, node.WebServerPort)
    if $ISOBJECT(other), (other.%Id() '= node.%Id()) {
        quit $$$ERROR($$$GeneralError, node.Hostname _ ":" _ node.WebServerPort _ " is already registered")
    }
    quit node.%Save()
}

ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set node = ##class(%ZHCMP.Data.Node).%New()
    set sc = ..Save(node, payload)
    do:$$$ISOK(sc) ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "nodes", "registered node " _ node.Hostname _ ":" _ node.WebServerPort, node.Hostname)
    quit $SELECT($$$ISOK(sc): ..Project(node), 1: {})
}

ClassMethod Modify(id As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set node = ##class(%ZHCMP.Data.Node).%OpenId(id)
    if '$ISOBJECT(node) { set sc = $$$ERROR($$$GeneralError, "Node not found") quit {} }
    // credentials/address changed: what we knew about it is stale until the next test
    set sc = ..Save(node, payload)
    do:$$$ISOK(sc) ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "nodes", "edited node " _ node.Hostname _ $SELECT(payload.password '= "": " (password replaced)", 1: ""), node.Hostname)
    quit $SELECT($$$ISOK(sc): ..Project(node), 1: {})
}

ClassMethod Delete(id As %String, Output sc As %Status) As %DynamicObject
{
    set node = ##class(%ZHCMP.Data.Node).%OpenId(id)
    if '$ISOBJECT(node) { set sc = $$$ERROR($$$GeneralError, "Node not found") quit {} }
    set host = node.Hostname, node = ""
    set sc = ##class(%ZHCMP.Data.Node).%DeleteId(id)
    kill:$$$ISOK(sc) ^%ZHCMP.Sync("synced", id) // what was synced to that node is forgotten with it
    do:$$$ISOK(sc) ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "nodes", "removed node " _ host, host)
    quit {"ok": ($$$ISOK(sc))}
}

/// Calls the node's HCMP REST API with its stored credentials (node-to-node channel used by Test, preview, apply).
/// Returns the parsed JSON body; sc is an error for transport failures and HTTP >= 400 (code says which).
ClassMethod Call(node As %ZHCMP.Data.Node, method As %String, path As %String, body As %DynamicObject = "", Output sc As %Status, Output code As %Integer, timeout As %Integer = 120) As %DynamicObject
{
    set sc = $$$OK, code = 0
    set req = ##class(%Net.HttpRequest).%New()
    // connecting fails fast (unreachable host: 5 s, not IRIS's ~20 s); the response timeout stays as asked (installs compile for minutes)
    set req.Server = node.Hostname, req.Port = node.WebServerPort, req.Timeout = timeout, req.OpenTimeout = 5
    if node.UseHTTPS set req.Https = 1, req.SSLConfiguration = node.SSLConfig
    // no stored service account: the call (Test) carries the caller's own credentials
    if node.IRISUsername '= "" {
        do req.SetHeader("Authorization", "Basic " _ $SYSTEM.Encryption.Base64Encode(node.IRISUsername _ ":" _ ##class(%ZHCMP.Util.Secrets).Decrypt(node.IRISPasswordEncrypted), 1))
    } elseif $ISOBJECT($GET(%request)) {
        do req.SetHeader("Authorization", %request.GetCgiEnv("HTTP_AUTHORIZATION"))
    } elseif $GET(%HCMPCallerAuth) '= "" {
        // a background job (mirror copy) started by a user: it carries that user's login, handed over by the starter
        do req.SetHeader("Authorization", %HCMPCallerAuth)
    }
    if $ISOBJECT(body) {
        set req.ContentType = "application/json"
        do body.%ToJSON(req.EntityBody)
    }
    set sc = req.Send(method, "/api/hcmp" _ path)
    quit:$$$ISERR(sc) {}
    set code = req.HttpResponse.StatusCode
    set obj = {}
    try { set obj = {}.%FromJSON(req.HttpResponse.Data) } catch {}
    if code >= 400 {
        set sc = $$$ERROR($$$GeneralError, "HTTP " _ code _ $SELECT(code = 401: " (credentials rejected by " _ node.Hostname _ $SELECT(node.IRISUsername = "": ": no service account is stored, so your login was used; use an account valid there or store one in Mirror > Nodes)", 1: ": check the service account in Mirror > Nodes)"), obj.error '= "": ": " _ obj.error, 1: ""))
    }
    quit obj
}

/// Test connection: GET /health with the node's credentials, then /sync/settings for its mirror role
/// (a node whose HCMP predates M4 still counts as installed, role stays Unknown).
ClassMethod Test(id As %String, Output sc As %Status, quiet As %Boolean = 0) As %DynamicObject
{
    set node = ##class(%ZHCMP.Data.Node).%OpenId(id)
    if '$ISOBJECT(node) { set sc = $$$ERROR($$$GeneralError, "Node not found") quit {} }
    set sc = $$$OK
    set health = ..Call(node, "GET", "/health", , .hsc, .code, 20)
    if $$$ISOK(hsc), health.status = "ok" {
        set node.HCMPInstalled = 1, node.LastSeenUTC = $ZDATETIME($ZTIMESTAMP, 3, 1, 3)
        set info = ..Call(node, "GET", "/sync/settings", , .isc, .icode)
        if $$$ISOK(isc) {
            set node.MirrorRole = $SELECT(info.role = "": "Unknown", 1: info.role)
            set:(info.memberName '= "") node.MirrorMemberName = info.memberName
        }
        // node-to-node calls (/sync/*, /install/*) need HCMP_Mirror on the node's account (doc/authorization.md)
        set node.LastSyncStatus = $SELECT($GET(icode) = 403: "Connection OK, but the node's account lacks HCMP_Mirror (needed for sync)", 1: "Connection OK")
    } else {
        set node.HCMPInstalled = 0
        // gateway answered but no HCMP app (404) = needs install; transport error/401 = nothing learned
        set:((code > 0) && (code '= 401)) node.LastSeenUTC = $ZDATETIME($ZTIMESTAMP, 3, 1, 3)
        set node.LastSyncStatus = "Connection failed"
    }
    do node.%Save()
    do:'quiet ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "nodes", "test connection " _ node.Hostname _ ": " _ $SELECT(node.HCMPInstalled: "ok, role " _ node.MirrorRole, 1: "failed " _ $SYSTEM.Status.GetOneErrorText($GET(hsc), 1)), node.Hostname)
    set result = ..Project(node)
    do result.%Set("ok", node.HCMPInstalled = 1, "boolean")
    if 'node.HCMPInstalled do result.%Set("error", $SYSTEM.Status.GetErrorText($GET(hsc)))
    quit result
}

/// Other mirror members from the local mirror (Monitor data + Config.MapMirrors addresses) so the admin
/// only has to add web port + credentials. MirrorAddress is the member's mirror/private address, which
/// is usually NOT its Web Gateway: shown as a starting point, editable.
ClassMethod Suggestions() As %DynamicArray
{
    set result = []
    set mon = ##class(%ZHCMP.Portal.Mirror).Monitor()
    quit:'mon.isMember result
    set local = ##class(%ZHCMP.Portal.Sync).LocalMemberName()
    kill addr
    set rs = ##class(%ResultSet).%New("Config.MapMirrors:List")
    if $$$ISOK(rs.Execute(mon.mirrorName)) {
        while rs.Next() { set addr(rs.Get("Name")) = rs.Get("MirrorAddress") }
    }
    set iter = mon.members.%GetIterator()
    while iter.%GetNext(, .m) {
        continue:(m.MemberName = local)
        set member = m.MemberName
        &sql(SELECT COUNT(*) INTO :count FROM %ZHCMP_Data.Node WHERE MirrorMemberName = :member)
        do result.%Push({
            "memberName": (m.MemberName),
            "role": (m.CurrentRole),
            "type": (m.DisplayType),
            "address": ($GET(addr(m.MemberName))),
            "registered": (+$GET(count) > 0)
        })
    }
    quit result
}

/// Mirror members are added to the instance registry automatically, but ONLY at an address where HCMP answers (the
/// registry is about HCMP instances): for each member not registered yet, try its mirror address on 443/https, 80 and
/// 52773; the first where /api/hcmp/health answers (200, or 401 = HCMP is there and wants a login) is registered,
/// named after the member. Nothing is added when no candidate answers. Primary only; once per member per 10 minutes.
ClassMethod AutoRegister() As %Integer
{
    set added = 0
    quit:'$SYSTEM.Mirror.IsPrimary() added
    set now = $ZDATETIME($HOROLOG, -2), it = ..Suggestions().%GetIterator()
    while it.%GetNext(, .s) {
        continue:(s.registered || (s.address = ""))
        continue:((now - $GET(^%ZHCMP.AutoReg(s.memberName))) < 600)
        set ^%ZHCMP.AutoReg(s.memberName) = now
        for cand = $LISTBUILD(443, 1), $LISTBUILD(80, 0), $LISTBUILD(52773, 0) {
            set port = $LIST(cand, 1), https = $LIST(cand, 2)
            continue:'..Answers(s.address, port, https)
            set r = ..Create({"hostname": (s.address), "webServerPort": (port), "useHttps": (https), "sslConfig": ($SELECT(https: ##class(%ZHCMP.Install.Remote).ClientSSL(), 1: "")),
                "displayName": (s.memberName), "mirrorMemberName": (s.memberName)}, .sc)
            if $$$ISOK(sc) {
                set added = added + 1
                do ##class(%ZHCMP.Data.AuditLog).Record("system", "nodes", "mirror member " _ s.memberName _ " added automatically at " _ s.address _ ":" _ port, s.address)
            }
            quit
        }
    }
    quit added
}

/// 1 when HCMP answers at host:port (its health endpoint exists: 200, or 401 = it needs a login).
ClassMethod Answers(host As %String, port As %Integer, https As %Boolean) As %Boolean
{
    set ok = 0
    try {
        set req = ##class(%Net.HttpRequest).%New(), req.Server = host, req.Port = port, req.OpenTimeout = 3, req.Timeout = 5
        if https set req.Https = 1, req.SSLConfiguration = ##class(%ZHCMP.Install.Remote).ClientSSL()
        set:$$$ISOK(req.Get("/api/hcmp/health")) ok = ($LISTFIND($LISTBUILD(200, 401), req.HttpResponse.StatusCode) > 0)
    } catch {}
    quit ok
}

/// Service account for one node: creates (or, when it exists, resets) the user HCMP_Service with role %All and a random
/// 64-character password on that node - through the node's own HCMP API, with the CALLER's login there - then stores it,
/// encrypted, as the node's service account (background work: config sync, mirror copy). Nobody ever sees the password;
/// running it again rotates it. The name is excluded from config sync so the primary never overwrites it on a member.
ClassMethod ServiceAccount(id As %String, Output sc As %Status) As %DynamicObject
{
    set node = ##class(%ZHCMP.Data.Node).%OpenId(id)
    if '$ISOBJECT(node) { set sc = $$$ERROR($$$GeneralError, "Node not found") quit {} }
    set user = "HCMP_Service"
    // letters, digits and punctuation, no ':' (Basic auth) - fits the default 3.255ANP policy
    set pw = $TRANSLATE($SYSTEM.Encryption.Base64Encode($SYSTEM.Encryption.GenCryptRand(48), 1), "=")
    set pw = $EXTRACT(pw, 1, 60) _ "#a7Q"
    set keepUser = node.IRISUsername, keepPw = node.IRISPasswordEncrypted
    set node.IRISUsername = "", node.IRISPasswordEncrypted = "" // in memory only: the calls below go with the caller's login
    set body = {"Password": (pw), "Roles": "%All", "Enabled": 1, "PasswordNeverExpires": 1, "ChangePassword": 0,
        "FullName": "HCMP service account", "Comment": "Used by HCMP on the primary for config sync and mirror copy. Managed by HCMP: do not edit."}
    set got = ..Call(node, "GET", "/users/" _ user, , .gsc, .code, 30)
    if code = 200 {
        set r = ..Call(node, "PUT", "/users/" _ user, body, .sc, , 30)
    } else {
        do body.%Set("Name", user)
        set r = ..Call(node, "POST", "/users", body, .sc, , 30)
    }
    if $$$ISERR(sc) {
        set node.IRISUsername = keepUser, node.IRISPasswordEncrypted = keepPw
        quit {"ok": false}
    }
    set node.IRISUsername = user, node.IRISPasswordEncrypted = ##class(%ZHCMP.Util.Secrets).Encrypt(pw)
    set sc = node.%Save()
    quit:$$$ISERR(sc) {"ok": false}
    do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "nodes", "service account " _ user _ " set up on " _ node.Hostname _ ":" _ node.WebServerPort _ $SELECT(code = 200: " (password rotated)", 1: " (created)"), node.Hostname)
    set t = ..Test(id, .tsc, 1)
    quit {"ok": true, "user": (user), "created": (code '= 200), "connected": (+t.ok)}
}

/// Fire-and-forget AutoRegister in the background (probing can take seconds); never fails the caller.
ClassMethod KickAutoRegister()
{
    try {
        quit:'$SYSTEM.Mirror.IsPrimary()
        job ##class(%ZHCMP.Portal.Nodes).AutoRegister()
    } catch {}
}

}
