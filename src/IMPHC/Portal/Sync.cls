/// Mirror config sync, baseline flavour (doc/plan.md §8.1-8.2, §15.10): inventory of the mirror-relevant
/// config categories, primary-vs-members diff (preview), and apply of a user-selected subset.
/// Every item = {category, key, hash, payload}. `payload` is the object's own IRIS export
/// (Security.*.Export / %SYS.Task.ExportTasks XML text, or a JSON object of Config.* properties) and is
/// applied on the target with the matching Import / Create / Modify call. `hash` is a SHA-1 (base64) of the
/// canonical content: the payload with the volatile/host-specific fields listed in DropFields() / ExcludedProps()
/// removed, so "identical" means "same configuration", not "same bytes".
/// Never touched: Config.Mirrors / MirrorMember / MapMirrors, journal/startup/memory, encryption keys, license.
Class IMPHC.Portal.Sync Extends %RegisteredObject
{

/// Referenced objects first: this is both the apply order and the display order.
Parameter ORDER = "resource,role,user,sslconfig,x509,database,namespace,mapglobal,maproutine,mappackage,webapp,task,interop";

ClassMethod LocalRole() As %String
{
    quit $SELECT('$SYSTEM.Mirror.IsMember(): "", $SYSTEM.Mirror.IsPrimary(): "Primary", $SYSTEM.Mirror.IsBackup(): "Backup", $SYSTEM.Mirror.IsAsyncMember(): "Async", 1: "Unknown")
}

ClassMethod LocalMemberName() As %String
{
    do ##class(Config.MirrorMember).Get(.member)
    quit $GET(member("SystemName"))
}

// ---- settings -------------------------------------------------------------------------------

ClassMethod Settings() As %DynamicObject
{
    set role = ..LocalRole()
    quit {
        "keepMirrorConfigInSync": (##class(IMPHC.Data.Settings).Get().KeepMirrorConfigInSync = 1),
        "isMirrorMember": (role '= ""),
        "role": (role),
        "isPrimary": (role = "Primary"),
        "memberName": (..LocalMemberName()),
        "lastFullScanUTC": (##class(IMPHC.Data.Settings).Get().LastFullScanUTC)
    }
}

/// {"keepMirrorConfigInSync": bool, "confirm": true}. Enabling needs confirm:true (the UI sends it only
/// from its blocking Modal) and must happen on the primary; disabling is always allowed.
ClassMethod SetKeep(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    set want = (payload.keepMirrorConfigInSync = 1)
    if want {
        if 'payload.confirm {
            set sc = $$$ERROR($$$GeneralError, "Enabling mirror config sync requires confirm: true (the warning must be explicitly accepted)")
            quit {}
        }
        if ..LocalRole() '= "Primary" {
            set sc = $$$ERROR($$$GeneralError, "Mirror config sync can only be enabled on the mirror primary" _ $SELECT(..LocalRole() = "": " (this instance is not a mirror member)", 1: " (this member is " _ ..LocalRole() _ ")"))
            quit {}
        }
    }
    set settings = ##class(IMPHC.Data.Settings).Get()
    set settings.KeepMirrorConfigInSync = want
    set sc = settings.%Save()
    do:$$$ISOK(sc) ##class(IMPHC.Data.AuditLog).Record($USERNAME, "settings", "KeepMirrorConfigInSync set to " _ want, ..LocalMemberName())
    quit ..Settings()
}

ClassMethod Audit(limit As %Integer = 200) As %DynamicArray
{
    set result = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP ? WhenUTC,Actor,Category,Message,TargetNode FROM IMPHC_Data.AuditLog WHERE Category IN ('sync','settings','nodes','install') ORDER BY ID DESC", +limit)
    while rs.%Next() {
        do result.%Push({"whenUTC": (rs.%Get("WhenUTC")), "actor": (rs.%Get("Actor")), "category": (rs.%Get("Category")), "message": (rs.%Get("Message")), "targetNode": (rs.%Get("TargetNode"))})
    }
    quit result
}

// ---- inventory ------------------------------------------------------------------------------

/// Names in a category -> $LIST of keys.
ClassMethod Keys(category As %String) As %List [ Private ]
{
    set list = ""
    if $LISTFIND($LISTBUILD("resource", "role", "user", "webapp", "sslconfig", "x509", "task"), category) {
        set sql = $CASE(category, "resource": "SELECT Name FROM Security.Resources", "role": "SELECT Name FROM Security.Roles",
            "user": "SELECT Name FROM Security.Users", "webapp": "SELECT Name FROM Security.Applications",
            "sslconfig": "SELECT Name FROM Security.SSLConfigs", "x509": "SELECT Alias AS Name FROM %SYS.X509Credentials",
            "task": "SELECT Name FROM %SYS.Task WHERE ID > 999 AND TaskClass NOT LIKE 'HS.%'") // HS.* = product-internal tasks whose Settings blob is runtime state (confirmed live: Mirror OAuth2 config sync task)
        set rs = ##class(%SQL.Statement).%ExecDirect(, sql _ " ORDER BY 1")
        while rs.%Next() { set list = list _ $LISTBUILD(rs.%Get("Name")) }
    } elseif category = "database" {
        set rs = ##class(%ResultSet).%New("Config.Databases:List")
        do rs.Execute()
        while rs.Next() { set list = list _ $LISTBUILD(rs.Get("Name")) }
    } elseif category = "namespace" {
        set rs = ##class(%ResultSet).%New("Config.Namespaces:List")
        do rs.Execute()
        while rs.Next() { set list = list _ $LISTBUILD(rs.Get("Namespace")) }
    } elseif category = "interop" {
        set rs = ##class(%ResultSet).%New("Config.Namespaces:List")
        do rs.Execute()
        while rs.Next() {
            set ns = rs.Get("Namespace")
            if ##class(%EnsembleMgr).IsEnsembleNamespace(ns), $DATA(^|ns|Ens.Config.DefaultSettingsD) set list = list _ $LISTBUILD(ns)
        }
    } else {
        // mapglobal | maproutine | mappackage: "<namespace>|<mapping name>"
        set cls = ..MapClass(category)
        set nsrs = ##class(%ResultSet).%New("Config.Namespaces:List")
        do nsrs.Execute()
        while nsrs.Next() {
            set ns = nsrs.Get("Namespace")
            continue:(ns = "%SYS") // IRIS-internal mappings
            set rs = ##class(%ResultSet).%New(cls _ ":List")
            do rs.Execute(ns)
            while rs.Next() { set list = list _ $LISTBUILD(ns _ "|" _ rs.Get("Name")) }
        }
    }
    quit list
}

ClassMethod MapClass(category As %String) As %String [ Private ]
{
    quit $CASE(category, "mapglobal": "Config.MapGlobals", "maproutine": "Config.MapRoutines", "mappackage": "Config.MapPackages", : "")
}

/// {"member","role","items":[...]}; withPayload=0 gives hashes only (what a primary asks of the members, so
/// member password hashes etc. never travel towards the primary).
ClassMethod Inventory(withPayload As %Boolean = 1) As %DynamicObject
{
    set items = []
    set orderList = $LISTFROMSTRING(..#ORDER)
    for i = 1:1:$LISTLENGTH(orderList) {
        set category = $LISTGET(orderList, i), keys = ..Keys(category)
        for k = 1:1:$LISTLENGTH(keys) {
            try { set item = ..Item(category, $LISTGET(keys, k), withPayload) } catch ex { set item = "" }
            do:$ISOBJECT(item) items.%Push(item)
        }
    }
    quit {"member": (..LocalMemberName()), "role": (..LocalRole()), "generatedUTC": ($ZDATETIME($ZTIMESTAMP, 3, 1, 3)), "items": (items)}
}

/// One item (or "" if it does not exist or is deliberately out of scope). Throws on export errors.
ClassMethod Item(category As %String, key As %String, withPayload As %Boolean = 1) As %DynamicObject
{
    set files = ""
    if $LISTFIND($LISTBUILD("resource", "role", "user", "webapp", "sslconfig", "x509", "task", "interop"), category) {
        set payload = ..ExportXML(category, key)
        quit:(payload = "") ""
        set hash = ..Sha(..Canonical(category, payload))
        set:(category = "sslconfig") files = ..SSLFiles(key)
    } else {
        set props = ..Props(category, key)
        quit:'$ISOBJECT(props) ""
        set payload = props.%ToJSON()
        set text = "", it = props.%GetIterator()
        while it.%GetNext(.pk, .pv) { set:'$LISTFIND($LISTFROMSTRING(..ExcludedProps(category)), pk) text = text _ pk _ "=" _ pv _ $CHAR(10) }
        set hash = ..Sha(text)
    }
    set item = {"category": (category), "key": (key), "hash": (hash)}
    do:withPayload item.%Set("payload", payload)
    do:$ISOBJECT(files) item.%Set("files", files)
    quit item
}

ClassMethod Sha(text As %String) As %String
{
    quit $SYSTEM.Encryption.Base64Encode($SYSTEM.Encryption.SHA1Hash($ZCONVERT(text, "O", "UTF8")))
}

/// Elements dropped from an exported XML before hashing, per category. Everything not listed is hashed.
///  user:  timestamps + last-modified bookkeeping, and the credential material (Password hash, Salt, hash
///         algorithm/work factor, HOTPKey) - those are per-node random, so two nodes with the same account
///         would otherwise never match. Consequence: a password change alone is NOT detected as a difference.
///  webapp: Path (physical path, host-specific; an existing app keeps its local Path on apply).
///  task:  JobGUID, LastSchedule/LastStarted/LastFinished, Suspended (runtime state, not configuration).
///  all:   Version (class schema version, differs across releases).
ClassMethod DropFields(category As %String) As %String
{
    quit "Version" _ $CASE(category,
        "user": "|CreateDateTime|LastModifiedDateTime|LastModifiedInfo|LastModifiedUsername|PasswordChangedDateTime|Password|Salt|HOTPKey|PasswordHashAlgorithm|PasswordHashWorkFactor",
        "webapp": "|Path",
        "task": "|JobGUID|LastSchedule|LastStarted|LastFinished|Suspended",
        : "")
}

/// Config.* properties left out of the hash: the physical directory/stream location of a database (host-local).
ClassMethod ExcludedProps(category As %String) As %String
{
    quit $CASE(category, "database": "Directory,StreamLocation", : "")
}

ClassMethod Canonical(category As %String, xml As %String) As %String
{
    // Security.Roles.Export omits EscalationOnly on a role created through the API but writes "false" once the
    // same role was imported (confirmed live): same configuration, so treat the default as absent.
    set xml = $REPLACE(xml, "<EscalationOnly>false</EscalationOnly>", "")
    set names = ..DropFields(category)
    set xml = ##class(%Regex.Matcher).%New("(?s)<(" _ names _ ")>.*?</\1>|<(" _ names _ ")/>", xml).ReplaceAll("")
    quit ##class(%Regex.Matcher).%New("\s+", xml).ReplaceAll(" ")
}

ClassMethod TempRead(file As %String) As %String [ Private ]
{
    set stream = ##class(%Stream.FileCharacter).%New()
    set stream.TranslateTable = "UTF8"
    do stream.LinkToFile(file)
    quit stream.Read($$$MaxStringLength)
}

ClassMethod TempWrite(file As %String, text As %String) [ Private ]
{
    set stream = ##class(%Stream.FileCharacter).%New()
    set stream.TranslateTable = "UTF8"
    do stream.LinkToFile(file)
    do stream.Write(text)
    do stream.%Save()
}

/// The object's own IRIS export as text; "" if it does not exist.
ClassMethod ExportXML(category As %String, key As %String) As %String [ Private ]
{
    set file = ##class(%File).TempFilename("xml"), xml = "", n = 0, sc = $$$OK
    try {
        if category = "user" { set sc = ##class(Security.Users).Export(file, .n, key) }
        elseif category = "role" { set sc = ##class(Security.Roles).Export(file, .n, key) }
        elseif category = "resource" { set sc = ##class(Security.Resources).Export(file, .n, key) }
        elseif category = "webapp" { set sc = ##class(Security.Applications).Export(file, .n, key) }
        elseif category = "sslconfig" { set sc = ##class(Security.SSLConfigs).Export(file, .n, key, 1) } // NoPwd=1: private-key password never exported
        elseif category = "x509" { set sc = ##class(%SYS.X509Credentials).Export(file, .n, key, 0) } // IncludePrivateKey=0
        elseif category = "task" {
            set id = ..TaskId(key)
            if id '= "" { do ##class(%SYS.Task).ExportTasks($LISTBUILD(id), file) set n = 1 }
        } elseif category = "interop" {
            new $NAMESPACE
            set $NAMESPACE = key
            set sc = ##class(Ens.Config.DefaultSettings).%Export(file), n = 1
        }
        if $$$ISOK(sc), n > 0 { set xml = ..TempRead(file) }
    } catch ex {
        do ##class(%File).Delete(file)
        throw ex
    }
    do ##class(%File).Delete(file)
    if $$$ISERR(sc) throw ##class(%Exception.StatusException).CreateFromStatus(sc)
    quit xml
}

ClassMethod TaskId(name As %String) As %String [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM %SYS.Task WHERE ID > 999 AND Name = ?", name)
    quit $SELECT(rs.%Next(): rs.%Get("ID"), 1: "")
}

/// Config.* properties of a database / namespace / mapping as a %DynamicObject; "" = not present or out of scope
/// (remote, mirrored and IRIS* system databases are never synced: directories and mirror state are host-local).
ClassMethod Props(category As %String, key As %String) As %DynamicObject [ Private ]
{
    if category = "database" {
        quit:($EXTRACT(key, 1, 4) = "IRIS") ""
        quit:(##class(Config.Databases).Get(key, .p) '= 1) ""
        quit:(p("Server") '= "") ""
        quit:(##class(SYS.Database).%ExistsId(p("Directory")) && ##class(SYS.Database).%OpenId(p("Directory")).Mirrored) ""
    } elseif category = "namespace" {
        quit:(##class(Config.Namespaces).Get(key, .p) '= 1) ""
    } else {
        quit:(..MapClass(category) = "") ""
        quit:($CLASSMETHOD(..MapClass(category), "Get", $PIECE(key, "|"), $PIECE(key, "|", 2, *), .p) '= 1) ""
    }
    set result = {}, name = ""
    for { set name = $ORDER(p(name)) quit:(name = "")  do result.%Set(name, p(name)) }
    quit result
}

/// Certificate/key/CA files an SSL config points at, with existence + SHA-1: reported (and compared
/// in the preview) but never transferred here - file replication into <mgr>/certs is M6.
ClassMethod SSLFiles(name As %String) As %DynamicArray [ Private ]
{
    set files = []
    quit:(##class(Security.SSLConfigs).Get(name, .p) '= 1) files
    for field = "CAFile", "CertificateFile", "PrivateKeyFile" {
        set path = $GET(p(field))
        continue:(path = "")
        set full = ##class(%File).NormalizeFilename(path, ##class(%File).ManagerDirectory())
        set sha = ""
        if ##class(%File).Exists(full) {
            set stream = ##class(%Stream.FileBinary).%New()
            do stream.LinkToFile(full)
            set sha = $SYSTEM.Encryption.Base64Encode($SYSTEM.Encryption.SHA1HashStream(stream))
        }
        do files.%Push({"field": (field), "path": (path), "exists": (sha '= ""), "sha1": (sha)})
    }
    quit files
}

ClassMethod FilesSig(files As %DynamicArray) As %String [ Private ]
{
    set sig = ""
    quit:'$ISOBJECT(files) sig
    set it = files.%GetIterator()
    while it.%GetNext(, .f) { set sig = sig _ f.field _ "=" _ f.sha1 _ ";" }
    quit sig
}

// ---- preview (primary) ----------------------------------------------------------------------

ClassMethod RequirePrimary() As %Status [ Private ]
{
    quit:(..LocalRole() = "Primary") $$$OK
    quit $$$ERROR($$$GeneralError, "This action runs on the mirror primary only" _ $SELECT(..LocalRole() = "": " (this instance is not a mirror member)", 1: " (this member is " _ ..LocalRole() _ ")"))
}

/// Diff primary vs every registered node whose IMPHC answered a connection test.
/// items[].nodes[<nodeId>] = missing | different | identical; items[].warnings[<nodeId>] = text.
ClassMethod Preview(Output sc As %Status) As %DynamicObject
{
    set sc = ..RequirePrimary()
    quit:$$$ISERR(sc) {}
    set local = ..Inventory(0)
    set nodes = [], rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM IMPHC_Data.Node ORDER BY Hostname")
    kill remote
    while rs.%Next() {
        set node = ##class(IMPHC.Data.Node).%OpenId(rs.%Get("ID")), id = node.%Id()
        set info = {"id": (id), "hostname": (node.Hostname), "memberName": (node.MirrorMemberName), "role": (node.MirrorRole), "ok": false, "extra": 0}
        if 'node.IMPHCInstalled {
            set info.error = "IMPHC not confirmed on this node - run Test connection first"
        } else {
            set inv = ##class(IMPHC.Portal.Nodes).Call(node, "GET", "/sync/inventory?payload=0", , .csc)
            if $$$ISERR(csc) {
                set info.error = $SYSTEM.Status.GetErrorText(csc)
            } elseif inv.role = "Primary" {
                set info.error = "This is the primary itself - nothing to sync"
            } else {
                set info.ok = 1, info.role = inv.role, info.memberName = inv.member
                set it = inv.items.%GetIterator()
                while it.%GetNext(, .ri) { set remote(id, ri.category _ "|" _ ri.key) = ri.hash, remote(id, ri.category _ "|" _ ri.key, "f") = ..FilesSig(ri.files), info.extra = info.extra + 1 }
            }
        }
        do nodes.%Push(info)
    }
    set items = [], it = local.items.%GetIterator()
    while it.%GetNext(, .li) {
        set row = {"category": (li.category), "key": (li.key), "hash": (li.hash), "nodes": {}, "warnings": {}}
        set ck = li.category _ "|" _ li.key, lsig = ..FilesSig(li.files)
        for n = 0:1:nodes.%Size() - 1 {
            set info = nodes.%Get(n)
            continue:'info.ok
            set id = info.id
            do row.nodes.%Set(id, $SELECT('$DATA(remote(id, ck)): "missing", remote(id, ck) = li.hash: "identical", 1: "different"))
            if $DATA(remote(id, ck)) { set info.extra = info.extra - 1 }
            if (li.category = "sslconfig"), (lsig '= $GET(remote(id, ck, "f"))), (lsig '= "") {
                do row.warnings.%Set(id, "Certificate/key/CA files differ or are missing on this member; file contents are not copied by this sync (planned: M6)")
            }
        }
        do items.%Push(row)
    }
    set settings = ##class(IMPHC.Data.Settings).Get()
    set settings.LastFullScanUTC = $ZDATETIME($ZTIMESTAMP, 3, 1, 3)
    do settings.%Save()
    quit {"primary": {"memberName": (local.member), "role": (local.role)}, "scannedUTC": (settings.LastFullScanUTC), "nodes": (nodes), "items": (items)}
}

// ---- apply (primary) ------------------------------------------------------------------------

/// body: {"confirm": true, "items": [{"nodeId", "category", "key"}]}. Payloads are exported fresh on the primary
/// at apply time (not taken from the preview), grouped per node in ORDER and POSTed to the node's /sync/import.
ClassMethod Apply(body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = ..RequirePrimary()
    quit:$$$ISERR(sc) {}
    if 'body.confirm { set sc = $$$ERROR($$$GeneralError, "Apply requires confirm: true") quit {} }
    if '$ISOBJECT(body.items) || 'body.items.%Size() { set sc = $$$ERROR($$$GeneralError, "No items selected") quit {} }
    set from = ..LocalMemberName(), order = $LISTFROMSTRING(..#ORDER)
    kill sel
    set it = body.items.%GetIterator()
    while it.%GetNext(, .s) {
        set sel(s.nodeId, +$LISTFIND(order, s.category), $INCREMENT(seq)) = $LISTBUILD(s.category, s.key)
    }
    set results = [], okCount = 0, failCount = 0, nodeId = ""
    for {
        set nodeId = $ORDER(sel(nodeId)) quit:(nodeId = "")
        set node = ##class(IMPHC.Data.Node).%OpenId(nodeId)
        set send = [], pending = [], okBefore = okCount, failBefore = failCount
        set o = ""
        for {
            set o = $ORDER(sel(nodeId, o)) quit:(o = "")
            set q = ""
            for {
                set q = $ORDER(sel(nodeId, o, q), 1, pair) quit:(q = "")
                set category = $LISTGET(pair, 1), key = $LISTGET(pair, 2)
                try { set item = ..Item(category, key, 1), err = "" } catch ex { set item = "", err = $SYSTEM.Status.GetErrorText(ex.AsStatus()) }
                if $ISOBJECT(item) {
                    do send.%Push(item), pending.%Push({"category": (category), "key": (key)})
                } else {
                    do ..Result(results, node, category, key, 0, $SELECT(err '= "": "export failed on the primary: " _ err, 1: "no longer exists (or is out of scope) on the primary"), "", from, .okCount, .failCount)
                }
            }
        }
        if '$ISOBJECT(node) {
            set pi = pending.%GetIterator()
            while pi.%GetNext(, .p) { do ..Result(results, "", p.category, p.key, 0, "node " _ nodeId _ " not found", "", from, .okCount, .failCount) }
            continue
        }
        if 'send.%Size() continue
        set reply = ##class(IMPHC.Portal.Nodes).Call(node, "POST", "/sync/import", {"from": (from), "items": (send)}, .csc, , 900)
        set remoteResults = $SELECT($$$ISOK(csc) && $ISOBJECT(reply.results): reply.results, 1: "")
        for i = 0:1:pending.%Size() - 1 {
            set p = pending.%Get(i), r = $SELECT($ISOBJECT(remoteResults): remoteResults.%Get(i), 1: "")
            if $ISOBJECT(r) { do ..Result(results, node, p.category, p.key, r.ok = 1, r.error, r.warning, from, .okCount, .failCount) }
            else { do ..Result(results, node, p.category, p.key, 0, $SYSTEM.Status.GetErrorText($GET(csc)), "", from, .okCount, .failCount) }
        }
        set node.LastSyncStatus = "Applied " _ (okCount - okBefore) _ " ok / " _ (failCount - failBefore) _ " failed @ " _ $ZDATETIME($ZTIMESTAMP, 3, 1, 3) _ " UTC"
        do node.%Save()
    }
    set sc = $$$OK
    quit {"ok": (okCount), "failed": (failCount), "results": (results)}
}

/// Records one applied item: in the response and in the audit log (no payloads, no secrets).
ClassMethod Result(results As %DynamicArray, node, category, key, ok, error, warning, from, ByRef okCount, ByRef failCount) [ Private ]
{
    set host = $SELECT($ISOBJECT(node): node.Hostname, 1: "")
    set r = {"nodeId": ($SELECT($ISOBJECT(node): node.%Id(), 1: "")), "hostname": (host), "category": (category), "key": (key), "ok": (ok = 1)}
    do:(error '= "") r.%Set("error", error)
    do:(warning '= "") r.%Set("warning", warning)
    do results.%Push(r)
    if ok { set okCount = okCount + 1 } else { set failCount = failCount + 1 }
    set msg = category _ " " _ key _ " from " _ from _ " to " _ host _ ": " _ $SELECT(ok: "ok", 1: "ERROR " _ error) _ $SELECT(warning '= "": " (warning: " _ warning _ ")", 1: "")
    do ##class(IMPHC.Data.AuditLog).Record($USERNAME, "sync", $EXTRACT(msg, 1, 1000), host)
}

// ---- import (member) ------------------------------------------------------------------------

/// Node-to-node: apply items {category,key,payload,hash} sent by the primary. Refused on a mirror primary so the
/// sync can never write back over the source of truth.
ClassMethod Import(body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if ..LocalRole() = "Primary" {
        set sc = $$$ERROR($$$GeneralError, "Refusing to import on the mirror primary")
        quit {}
    }
    set results = [], it = body.items.%GetIterator(), from = body.from
    while it.%GetNext(, .item) {
        set err = "", warning = ""
        try { set warning = ..ApplyItem(item) } catch ex { set err = $SYSTEM.Status.GetErrorText(ex.AsStatus()) }
        set r = {"category": (item.category), "key": (item.key), "ok": (err = "")}
        do:(err '= "") r.%Set("error", err)
        do:(warning '= "") r.%Set("warning", warning)
        do results.%Push(r)
        do ##class(IMPHC.Data.AuditLog).Record($USERNAME, "sync", $EXTRACT("received " _ item.category _ " " _ item.key _ " from " _ from _ ": " _ $SELECT(err = "": "ok", 1: "ERROR " _ err), 1, 1000), ..LocalMemberName())
    }
    quit {"results": (results)}
}

/// Applies one item; throws on failure, returns a warning text ("" = none).
ClassMethod ApplyItem(item As %DynamicObject) As %String [ Private ]
{
    set category = item.category, key = item.key, warning = "", payload = item.payload, missing = ""
    // IRIS refuses an SSL config whose cert/key/CA file is absent (confirmed live, ERROR #5012). File contents are not
    // copied here (M6), so import the config without those references and say so, instead of failing the item.
    if category = "sslconfig" set payload = ..StripMissingFiles(payload, .missing)
    if '$LISTFIND($LISTFROMSTRING(..#ORDER), category) throw ##class(%Exception.General).%New("Import", 5001, , "unknown category " _ category)
    // Security.*.Import / ImportTasks print progress to the current device, which here is the HTTP
    // response body (confirmed live: it corrupted the JSON reply) - so run them against /dev/null.
    set io = $IO, null = "/dev/null"
    open null:"WNS":1
    use null
    try {
        if $LISTFIND($LISTBUILD("resource", "role", "user", "webapp", "sslconfig", "x509", "task", "interop"), category) {
            do ..ImportXML(category, key, payload)
        } else {
            do ..ImportProps(category, key, {}.%FromJSON(item.payload))
        }
    } catch ex {
        use io
        close null
        throw ex
    }
    use io
    close null
    // The point of a sync: the member must now hash like the primary did.
    set after = ..Item(category, key, 0)
    if '$ISOBJECT(after) { throw ##class(%Exception.General).%New("Import", 5001, , "applied but the object is not present afterwards") }
    if missing '= "" {
        set warning = "applied WITHOUT " _ $LISTTOSTRING(missing, ", ") _ ": file not present on this member (file copy is planned: M6)"
    } elseif after.hash '= item.hash {
        set warning = "applied, but the local content hash still differs from the primary's (host-specific field?)"
    }
    quit warning
}

/// Removes <CAFile|CertificateFile|PrivateKeyFile> elements whose file does not exist locally; `missing` = $LIST of "Field path".
ClassMethod StripMissingFiles(xml As %String, Output missing As %List) As %String [ Private ]
{
    set missing = "", drop = ""
    set m = ##class(%Regex.Matcher).%New("<(CAFile|CertificateFile|PrivateKeyFile)>(.+?)</\1>", xml)
    while m.Locate() {
        continue:##class(%File).Exists(##class(%File).NormalizeFilename(m.Group(2), ##class(%File).ManagerDirectory()))
        set missing = missing _ $LISTBUILD(m.Group(1) _ " " _ m.Group(2)), drop = drop _ $LISTBUILD(m.Group(0))
    }
    for i = 1:1:$LISTLENGTH(drop) set xml = $REPLACE(xml, $LISTGET(drop, i), "")
    quit xml
}

ClassMethod ImportXML(category As %String, key As %String, xml As %String) [ Private ]
{
    set file = ##class(%File).TempFilename("xml"), n = 0, sc = $$$OK
    try {
        do ..TempWrite(file, xml)
        if category = "user" { set sc = ##class(Security.Users).Import(file, .n, 0) }
        elseif category = "role" { set sc = ##class(Security.Roles).Import(file, .n, 0) }
        elseif category = "resource" { set sc = ##class(Security.Resources).Import(file, .n, 0) }
        elseif category = "webapp" {
            // keep the member's own physical path when the app already exists here (Path is host-specific)
            set existed = (##class(Security.Applications).Get(key, .old) = 1), path = $GET(old("Path"))
            set sc = ##class(Security.Applications).Import(file, .n, 0)
            if existed, $$$ISOK(sc), path '= "" {
                set sc = ##class(Security.Applications).Get(key, .cur)
                set cur("Path") = path
                set:$$$ISOK(sc) sc = ##class(Security.Applications).Modify(key, .cur)
            }
        }
        elseif category = "sslconfig" { set sc = ##class(Security.SSLConfigs).Import(file, .n, 0) }
        elseif category = "x509" { set sc = ##class(%SYS.X509Credentials).Import(file, .n, 0) }
        elseif category = "task" {
            set id = ..TaskId(key)
            // ImportTasks adds, it does not replace by name: delete the old task first, but keep an
            // export of it so a failed import puts it back instead of losing it
            set backup = ""
            if id '= "" {
                set backup = ##class(%File).TempFilename("xml")
                set sc = ##class(%SYS.Task).ExportTasks($LISTBUILD(id), backup)
                set:$$$ISOK(sc) sc = ##class(%SYS.Task).%DeleteId(id)
            }
            set:$$$ISOK(sc) sc = ##class(%SYS.Task).ImportTasks(file), n = 1
            if $$$ISERR(sc), backup '= "", '##class(%SYS.Task).%ExistsId(id) do ##class(%SYS.Task).ImportTasks(backup)
            do:backup'="" ##class(%File).Delete(backup)
        } elseif category = "interop" {
            new $NAMESPACE
            set $NAMESPACE = key
            set sc = ##class(Ens.Config.DefaultSettings).%Import(file), n = 1
        }
    } catch ex {
        do ##class(%File).Delete(file)
        throw ex
    }
    do ##class(%File).Delete(file)
    if $$$ISERR(sc) throw ##class(%Exception.StatusException).CreateFromStatus(sc)
    if 'n throw ##class(%Exception.General).%New("Import", 5001, , "nothing was imported")
}

ClassMethod ImportProps(category As %String, key As %String, props As %DynamicObject) [ Private ]
{
    set it = props.%GetIterator()
    while it.%GetNext(.name, .value) { set p(name) = value }
    if category = "database" {
        if ##class(Config.Databases).Get(key, .cur) = 1 {
            kill p("Directory")
            set sc = ##class(Config.Databases).Modify(key, .p)
        } else {
            // same path as on the primary; an empty database file is created if missing (data is not copied)
            set created = ##class(IMPHC.Portal.Databases).Create({"name": (key), "directory": (props.Directory), "mountAtStartup": (props."MountAtStartup")}, .sc)
        }
    } elseif category = "namespace" {
        set sc = $SELECT(##class(Config.Namespaces).Get(key, .cur) = 1: ##class(Config.Namespaces).Modify(key, .p), 1: ##class(Config.Namespaces).Create(key, .p))
    } else {
        set cls = ..MapClass(category), ns = $PIECE(key, "|"), name = $PIECE(key, "|", 2, *)
        set sc = $SELECT($CLASSMETHOD(cls, "Get", ns, name, .cur) = 1: $CLASSMETHOD(cls, "Modify", ns, name, .p), 1: $CLASSMETHOD(cls, "Create", ns, name, .p))
    }
    if $$$ISERR(sc) throw ##class(%Exception.StatusException).CreateFromStatus(sc)
}

}
