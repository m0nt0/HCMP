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

/// Installs (or upgrades) HCMP on a registered node through its Atelier API (%ZHCMP.Install.Remote), then re-tests it so its
/// state/role are refreshed. The login it uses, first match: payload.username/password (an administrator login typed once, never
/// stored); the node's stored service account; the caller's per-instance login (X-HCMP-Remote-Authorization); the caller's own
/// login; in a background job the login handed over by the starter (%HCMPCallerAuth). Always sc OK for a known node: a failure
/// is {ok:false, error, needsAdmin} (needsAdmin = the login was rejected or lacks %Development/%Admin_Secure).
ClassMethod Install(id As %String, Output sc As %Status, payload As %DynamicObject = "") As %DynamicObject
{
    set node = ##class(%ZHCMP.Data.Node).%OpenId(id)
    if '$ISOBJECT(node) {
        set sc = $$$ERROR($$$GeneralError, "Node " _ id _ " not found")
        quit {"ok": 0}
    }
    set sc = $$$OK, user = "", pw = ""
    if $ISOBJECT(payload), payload.username '= "" {
        set user = payload.username, pw = payload.password
    } elseif node.IRISUsername '= "" {
        set user = node.IRISUsername, pw = ##class(%ZHCMP.Util.Secrets).Decrypt(node.IRISPasswordEncrypted)
    } else {
        set auth = $GET(%HCMPCallerAuth)
        if $ISOBJECT($GET(%request)) {
            set auth = %request.GetCgiEnv("HTTP_X_HCMP_REMOTE_AUTHORIZATION")
            set:(auth = "") auth = %request.GetCgiEnv("HTTP_AUTHORIZATION")
        }
        do ..Login(auth, .user, .pw)
    }
    if user = "" quit {"ok": 0, "needsAdmin": 1, "error": "No login to install with: enter an administrator login for this instance", "log": []}
    set baseUrl = $SELECT(node.UseHTTPS: "https", 1: "http") _ "://" _ node.Hostname _ ":" _ node.WebServerPort
    set isc = ##class(%ZHCMP.Install.Remote).Install(baseUrl, user, pw, .log)
    set steps = []
    for i = 1:1:+$GET(log) { do steps.%Push(log(i)) }
    set text = $SELECT($$$ISOK(isc): "OK", 1: $SYSTEM.Status.GetErrorText(isc))
    do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "install", "Install HCMP as " _ user _ ": " _ text, node.Hostname)
    set result = {"ok": ($$$ISOK(isc)), "log": (steps)}
    if $$$ISERR(isc) {
        set result.error = text
        set result.needsAdmin = ((text [ "Authentication failed") || (text [ "Access denied") || (text [ "Missing privileges"))
    }
    set result.node = ..Test(id, .testSC, 1)
    quit result
}

/// "Basic base64(user:password)" -> user, pw (empty when it is not a Basic header).
ClassMethod Login(auth As %String, Output user As %String, Output pw As %String) [ Private ]
{
    set user = "", pw = ""
    quit:($PIECE(auth, " ") '= "Basic")
    set up = $SYSTEM.Encryption.Base64Decode($PIECE(auth, " ", 2))
    set user = $PIECE(up, ":"), pw = $PIECE(up, ":", 2, *)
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
            if info.memberName '= "" {
                // a mirror member is registered once: another row (e.g. a gateway alias of the same instance) already carries this name
                set member = info.memberName, other = ""
                &sql(SELECT TOP 1 Hostname || ':' || WebServerPort INTO :other FROM %ZHCMP_Data.Node WHERE MirrorMemberName = :member AND ID <> :id)
                if $GET(other) '= "" {
                    set hsc = $$$ERROR($$$GeneralError, "this is mirror member " _ member _ ", already registered as " _ other)
                } else {
                    set node.MirrorMemberName = member
                }
            }
        }
        // node-to-node calls (/sync/*, /install/*) need HCMP_Mirror on the node's account (doc/authorization.md)
        if $$$ISERR($GET(hsc, $$$OK)) {
            set node.HCMPInstalled = 0, node.LastSyncStatus = "Connection failed"
        } else {
            set node.LastSyncStatus = $SELECT($GET(icode) = 403: "Connection OK, but the node's account lacks HCMP_Mirror (needed for sync)", 1: "Connection OK")
        }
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

/// Mirror members are added to the instance registry automatically, and receive HCMP when they have none: for each member not
/// registered yet, try its mirror address on 443/https, 80 and 52773. Where /api/hcmp/health answers (200, or 401) the member is
/// registered. Where only the gateway and the Atelier API answer (no HCMP: health 404) the member is registered too and, with
/// the caller's login (enc, handed over by KickAutoRegister, never stored), HCMP is installed there through Atelier; with
/// service = 1 (the caller holds HCMP_Security) its service account is set up as well. A rejected login leaves the member
/// registered as NeedsInstall (the Instances page offers "Install HCMP..."): it is not tried again, as registered members are
/// skipped. Primary only; once per member per 10 minutes; one run at a time.
ClassMethod AutoRegister(enc As %String = "", service As %Boolean = 0, actor As %String = "system") As %Integer
{
    new %HCMPCallerAuth
    set added = 0
    set:(enc '= "") %HCMPCallerAuth = ##class(%ZHCMP.Util.Secrets).Decrypt(enc)
    quit:'$SYSTEM.Mirror.IsPrimary() added
    lock +^%ZHCMP.AutoReg("run"):0
    quit:'$TEST added
    try {
        // registered nodes without a member name yet: learn it first, so a member is never registered again under another host name
        &sql(DECLARE c CURSOR FOR SELECT ID INTO :nid FROM %ZHCMP_Data.Node WHERE MirrorMemberName IS NULL OR MirrorMemberName = '')
        &sql(OPEN c)
        for { &sql(FETCH c) quit:SQLCODE  do ..Test(nid, .tsc, 1) }
        &sql(CLOSE c)
        set now = $ZDATETIME($HOROLOG, -2), it =..Suggestions().%GetIterator()
        while it.%GetNext(, .s) {
            continue:(s.registered || (s.address = ""))
            continue:((now - $GET(^%ZHCMP.AutoReg(s.memberName))) < 600)
            set ^%ZHCMP.AutoReg(s.memberName) = now
            for cand = $LISTBUILD(443, 1), $LISTBUILD(80, 0), $LISTBUILD(52773, 0) {
                set port = $LIST(cand, 1), https = $LIST(cand, 2)
                set found = ..Gateway(s.address, port, https)
                continue:(found = "")
                set node = ..Create({"hostname": (s.address), "webServerPort": (port), "useHttps": (https), "sslConfig": ($SELECT(https: ##class(%ZHCMP.Install.Remote).ClientSSL(), 1: "")),
                    "displayName": (s.memberName), "mirrorMemberName": (s.memberName)}, .sc)
                if $$$ISERR(sc) quit
                set added = added + 1
                do ##class(%ZHCMP.Data.AuditLog).Record(actor, "nodes", "mirror member " _ s.memberName _ " added automatically at " _ s.address _ ":" _ port _ $SELECT(found = "atelier": ", HCMP not installed there", 1: ""), s.address)
                if found = "atelier" {
                    do ..InstallMember(node.id, s.memberName, enc '= "", service, actor)
                } elseif service && (enc '= "") {
                    // HCMP already there: its service account (config sync and mirror copy run in the background), then tested
                    set sa = ..ServiceAccount(node.id, .ssc)
                    do:$$$ISERR(ssc) ##class(%ZHCMP.Data.AuditLog).Record(actor, "nodes", "service account not set up on mirror member " _ s.memberName _ ": " _ $SYSTEM.Status.GetErrorText(ssc), s.address)
                    do:$$$ISERR(ssc) ..Test(node.id, .tsc, 1)
                } else {
                    do ..Test(node.id, .tsc, 1)
                }
                quit
            }
        }
    } catch ex {
        do ##class(%ZHCMP.Data.AuditLog).Record(actor, "nodes", "automatic mirror member registration failed: " _ ex.DisplayString())
    }
    lock -^%ZHCMP.AutoReg("run")
    quit added
}

/// One member without HCMP: install with the caller's login (only when one was handed over), then its service account.
ClassMethod InstallMember(id As %String, member As %String, haveLogin As %Boolean, service As %Boolean, actor As %String) [ Private ]
{
    if 'haveLogin {
        do ##class(%ZHCMP.Data.AuditLog).Record(actor, "install", "HCMP not installed on mirror member " _ member _ ": waiting for an administrator (Instances > Install HCMP...)")
        quit
    }
    set r = ..Install(id, .sc)
    if r.ok {
        do ##class(%ZHCMP.Data.AuditLog).Record(actor, "install", "HCMP installed automatically on mirror member " _ member)
        if service { set sa = ..ServiceAccount(id, .ssc) }
    } else {
        do ##class(%ZHCMP.Data.AuditLog).Record(actor, "install", "HCMP not installed on mirror member " _ member _ ": " _ r.error _ $SELECT(r.needsAdmin: " (an administrator login is needed: Instances > Install HCMP...)", 1: ""))
    }
}

/// "hcmp" when HCMP answers at host:port (its health endpoint exists: 200, or 401 = it needs a login), "atelier" when the
/// gateway answers there without HCMP (health 404, /api/atelier/ answers), else "".
ClassMethod Gateway(host As %String, port As %Integer, https As %Boolean) As %String
{
    set found = ""
    try {
        set req = ##class(%Net.HttpRequest).%New(), req.Server = host, req.Port = port, req.OpenTimeout = 3, req.Timeout = 5
        if https set req.Https = 1, req.SSLConfiguration = ##class(%ZHCMP.Install.Remote).ClientSSL()
        if $$$ISOK(req.Get("/api/hcmp/health")) {
            set code = req.HttpResponse.StatusCode
            if $LISTFIND($LISTBUILD(200, 401), code) {
                set found = "hcmp"
            } elseif code = 404, $$$ISOK(req.Get("/api/atelier/")), $LISTFIND($LISTBUILD(200, 401, 403), req.HttpResponse.StatusCode) {
                set found = "atelier"
            }
        }
    } catch {}
    quit found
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

/// Fire-and-forget AutoRegister in the background (probing and installing take a while); never fails the caller. The caller's
/// login travels to the job encrypted as a job argument (like MirrorCopy.Start) and is never stored; it is only handed over for a
/// user holding HCMP_Mirror (installing): others register members without installing.
ClassMethod KickAutoRegister()
{
    try {
        quit:'$SYSTEM.Mirror.IsPrimary()
        set enc = "", service = 0
        if $ISOBJECT($GET(%request)), ##class(%ZHCMP.REST.Authz).HasResource("HCMP_Mirror") {
            set enc = ##class(%ZHCMP.Util.Secrets).Encrypt(%request.GetCgiEnv("HTTP_AUTHORIZATION"))
            set service = ##class(%ZHCMP.REST.Authz).HasResource("HCMP_Security")
        }
        job ##class(%ZHCMP.Portal.Nodes).AutoRegister(enc, service, $USERNAME)
    } catch {}
}

}
