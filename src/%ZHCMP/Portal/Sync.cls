/// Mirror config sync, baseline flavour (doc/plan.md §8.1-8.2, §15.10): inventory of the mirror-relevant
/// config categories, primary-vs-members diff (preview), and apply of a user-selected subset.
/// Every item = {category, key, hash, payload}. `payload` is the object's own IRIS export
/// (Security.*.Export / %SYS.Task.ExportTasks XML text, or a JSON object of Config.* properties) and is
/// applied on the target with the matching Import / Create / Modify call. `hash` is a SHA-1 (base64) of the
/// canonical content: the payload with the volatile/host-specific fields listed in DropFields() / ExcludedProps()
/// removed, so "identical" means "same configuration", not "same bytes".
/// Never touched: Config.Mirrors / MirrorMember / MapMirrors, journal/startup/memory, encryption keys, license.
Class %ZHCMP.Portal.Sync Extends %RegisteredObject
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
        "keepMirrorConfigInSync": (##class(%ZHCMP.Data.Settings).Get().KeepMirrorConfigInSync = 1),
        "isMirrorMember": (role '= ""),
        "role": (role),
        "isPrimary": (role = "Primary"),
        "memberName": (..LocalMemberName()),
        "lastFullScanUTC": (##class(%ZHCMP.Data.Settings).Get().LastFullScanUTC),
        "autoSync": (##class(%ZHCMP.Portal.AutoSync).Status())
    }
}

/// {"keepMirrorConfigInSync": bool, "confirm": true}. Enabling needs confirm:true (the UI sends it only
/// from its blocking Modal) and must happen on the primary; disabling is always allowed.
ClassMethod SetKeep(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if 'payload.%IsDefined("keepMirrorConfigInSync") { set sc = $$$ERROR($$$GeneralError, "keepMirrorConfigInSync is required") quit {} }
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
    set settings = ##class(%ZHCMP.Data.Settings).Get()
    set settings.KeepMirrorConfigInSync = want
    set sc = settings.%Save()
    do:$$$ISOK(sc) ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "settings", "KeepMirrorConfigInSync set to " _ want, ..LocalMemberName())
    if $$$ISOK(sc) {
        // the (suspended) task follows the flag; enabling starts a first run right away, disabling tells the members
        // first so a later failover does not wake auto-sync up on a stale "on"
        do ##class(%ZHCMP.Portal.AutoSync).EnsureTask()
        if want { do ##class(%ZHCMP.Portal.AutoSync).RunNow() }
        elseif ..LocalRole() = "Primary" {
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM %ZHCMP_Data.Node WHERE HCMPInstalled = 1")
            while rs.%Next() { do ##class(%ZHCMP.Portal.AutoSync).PushConfig(rs.%Get("ID"), 1) }
        }
    }
    quit ..Settings()
}

ClassMethod Audit(limit As %Integer = 200) As %DynamicArray
{
    set result = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP ? WhenUTC,Actor,Category,Message,TargetNode FROM %ZHCMP_Data.AuditLog WHERE Category IN ('sync','settings','nodes','install','mirror-copy','interop','health') ORDER BY ID DESC", +limit)
    while rs.%Next() {
        do result.%Push({"whenUTC": (rs.%Get("WhenUTC")), "actor": (rs.%Get("Actor")), "category": (rs.%Get("Category")), "message": (rs.%Get("Message")), "targetNode": (rs.%Get("TargetNode"))})
    }
    quit result
}

// ---- inventory ------------------------------------------------------------------------------

/// Names in a category -> $LIST of keys. The SSL configs %MirrorServer/%MirrorClient are node identity (this member's own cert/key
/// as the mirror DN) and are never synced: replicating them overwrote the members' cert files with the primary's (found in the TLS lab, 15.18).
ClassMethod Keys(category As %String) As %List [ Private ]
{
    set list = ""
    if $LISTFIND($LISTBUILD("resource", "role", "user", "webapp", "sslconfig", "x509", "task"), category) {
        set sql = $CASE(category, "resource": "SELECT Name FROM Security.Resources", "role": "SELECT Name FROM Security.Roles",
            "user": "SELECT Name FROM Security.Users WHERE Name <> 'HCMP_Service'", "webapp": "SELECT Name FROM Security.Applications",
            "sslconfig": "SELECT Name FROM Security.SSLConfigs WHERE Name NOT IN ('%MirrorServer','%MirrorClient')", "x509": "SELECT Alias AS Name FROM %SYS.X509Credentials",
            "task": "SELECT Name FROM %SYS.Task WHERE ID > 999 AND TaskClass NOT LIKE 'HS.%' AND TaskClass NOT LIKE '%ZHCMP.%'") // %ZHCMP.* = HCMP's own auto-sync task, managed per node by %ZHCMP.Portal.AutoSync // HS.* = product-internal tasks whose Settings blob is runtime state (confirmed live: Mirror OAuth2 config sync task)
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
            continue:((ns = "%SYS") || (ns = "%ALL") || (ns = "HCMP")) // IRIS-internal mappings; HCMP's own namespace/%ALL are per node
            set rs = ##class(%ResultSet).%New(cls _ ":List")
            do rs.Execute(ns)
            while rs.Next() { set list = list _ $LISTBUILD(ns _ "|" _ rs.Get("Name")) }
        }
    }
    // every node has its own HCMP install: its database, namespace (and %ALL, which holds its mappings) and resource are never synced
    set skip = $CASE(category, "database": $LISTBUILD("HCMP"), "namespace": $LISTBUILD("HCMP", "%ALL"), "resource": $LISTBUILD("%DB_HCMP"), : "")
    if skip '= "" {
        set pos = 0, out = ""
        while $LISTNEXT(list, pos, k) { set:'$LISTFIND(skip, k) out = out _ $LISTBUILD(k) }
        set list = out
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
    set files = "", taskId = "", interop = ""
    if $LISTFIND($LISTBUILD("resource", "role", "user", "webapp", "sslconfig", "x509", "task", "interop"), category) {
        set payload = ..ExportXML(category, key)
        quit:(payload = "") ""
        set:(category = "sslconfig") files = ..SSLFiles(key, withPayload)
        set:(category = "task") taskId = ..TaskId(key)
        set sig = ..FilesSig(files) // a changed certificate/key/CA file must count as "different"
        // the primary's task ID is part of the task's identity (it wins on members): same task under another ID = different
        set hash = ..Sha(..Canonical(category, payload) _ $SELECT(sig '= "": "|files:" _ sig, 1: "") _ $SELECT(taskId '= "": "|id:" _ taskId, 1: ""))
    } else {
        // a mirrored database is reported as such (not as "absent"): the primary then leaves it alone instead of pushing
        // its own, non-mirrored config of the same name at every sync cycle
        if category = "database", ##class(Config.Databases).Get(key, .mp) = 1, ##class(SYS.Database).%ExistsId(mp("Directory")), ##class(SYS.Database).%OpenId(mp("Directory")).Mirrored {
            set item = {"category": "database", "key": (key), "hash": "mirrored", "mirrored": true, "directory": (mp("Directory"))}
            do:withPayload item.%Set("payload", "mirrored database: managed by the mirror")
            quit item
        }
        set props = ..Props(category, key)
        quit:'$ISOBJECT(props) ""
        set payload = props.%ToJSON()
        set text = "", it = props.%GetIterator()
        while it.%GetNext(.pk, .pv) { set:'$LISTFIND($LISTFROMSTRING(..ExcludedProps(category)), pk) text = text _ pk _ "=" _ pv _ $CHAR(10) }
        // an interoperability-enabled namespace is enabled on the members too (EnableNamespace is not part of Config.Namespaces): part of the hash
        if category = "namespace" { set interop = ''##class(%Library.EnsembleMgr).IsEnsembleNamespace(key), text = text _ "interop=" _ interop _ $CHAR(10) }
        set hash = ..Sha(text)
    }
    set item = {"category": (category), "key": (key), "hash": (hash)}
    do:(taskId '= "") item.%Set("taskId", taskId)
    do:(interop '= "") item.%Set("interop", interop, "boolean")
    if category = "database" { do item.%Set("directory", props.Directory), item.%Set("usedBy", ..UsedBy(key)) }
    do:withPayload item.%Set("payload", payload)
    if $ISOBJECT(files) {
        do item.%Set("files", files)
        do item.%Set("needsPassword", ..NeedsPassword(key), "boolean")
    }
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
        "user": "|CreateDateTime|CreateUsername|LastModifiedDateTime|LastModifiedInfo|LastModifiedUsername|PasswordChangedDateTime|Password|Salt|HOTPKey|PasswordHashAlgorithm|PasswordHashWorkFactor",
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
    // cert/key/CA paths are host-specific (the member keeps them in its own <mgr>/certs): compare the file name only;
    // the files' contents are part of the hash through FilesSig
    if category = "sslconfig" set xml = ##class(%Regex.Matcher).%New("<(CAFile|CertificateFile|PrivateKeyFile)>(?:[^<]*[/\\])?([^<]*)</\1>", xml).ReplaceAll("<$1>$2</$1>")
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

/// Namespaces and mappings on this node that reference database `name` ("namespace A", "global mapping A|^X").
ClassMethod UsedBy(name As %String) As %DynamicArray [ Private ]
{
    set list = [], nsrs = ##class(%ResultSet).%New("Config.Namespaces:List")
    do nsrs.Execute()
    while nsrs.Next() {
        set ns = nsrs.Get("Namespace")
        if ##class(Config.Namespaces).Get(ns, .np) = 1, ($ZCONVERT($GET(np("Globals")), "U") = $ZCONVERT(name, "U")) || ($ZCONVERT($GET(np("Routines")), "U") = $ZCONVERT(name, "U")) {
            do list.%Push("namespace " _ ns)
        }
        for cat = "mapglobal", "maproutine", "mappackage" {
            set cls = ..MapClass(cat), rs = ##class(%ResultSet).%New(cls _ ":List")
            do rs.Execute(ns)
            while rs.Next() {
                if $CLASSMETHOD(cls, "Get", ns, rs.Get("Name"), .mp) = 1, $ZCONVERT($GET(mp("Database")), "U") = $ZCONVERT(name, "U") do list.%Push($REPLACE(cat, "map", "") _ " mapping " _ ns _ "|" _ rs.Get("Name"))
            }
        }
    }
    quit list
}

/// Key used to match primary and member objects. IRIS treats these names case-insensitively, so "ZAutoRole" and
/// "zautorole" are the same object (a different-case twin is reported as "different", never as a second object).
ClassMethod Ck(category As %String, key As %String) As %String [ Private ]
{
    quit category _ "|" _ $SELECT($LISTFIND($LISTBUILD("resource", "role", "user", "sslconfig", "x509", "database", "namespace", "webapp"), category): $ZCONVERT(key, "U"), 1: key)
}

/// Certificate/key/CA files an SSL config points at: existence, SHA-1, and (withData) the bytes as base64 for the
/// authenticated node-to-node /sync/import. Never logged or audited. A file over 2 MB is refused (certificates are small).
ClassMethod SSLFiles(name As %String, withData As %Boolean = 0) As %DynamicArray [ Private ]
{
    set files = [], certs = ##class(%File).NormalizeDirectory("certs", ##class(%File).ManagerDirectory())
    quit:(##class(Security.SSLConfigs).Get(name, .p) '= 1) files
    for field = "CAFile", "CertificateFile", "PrivateKeyFile" {
        set path = $GET(p(field))
        continue:(path = "")
        set full = ##class(%File).NormalizeFilename(path, ##class(%File).ManagerDirectory())
        set sha = "", data = ""
        if ##class(%File).Exists(full) {
            set stream = ##class(%Stream.FileBinary).%New()
            do stream.LinkToFile(full)
            set sha = $SYSTEM.Encryption.Base64Encode($SYSTEM.Encryption.SHA1HashStream(stream))
            if withData {
                if stream.Size > 2097152 throw ##class(%Exception.General).%New("Sync", 5001, , field _ " " _ ##class(%File).GetFilename(full) _ " is larger than 2 MB")
                do stream.Rewind()
                set data = $SYSTEM.Encryption.Base64Encode(stream.Read(stream.Size))
            }
        }
        set f = {"field": (field), "path": (path), "name": (##class(%File).GetFilename(full)), "exists": (sha '= ""), "sha1": (sha),
            "inCerts": (($EXTRACT(full, 1, $LENGTH(certs)) = certs))}
        do:(data '= "") f.%Set("data", data)
        do files.%Push(f)
    }
    quit files
}

ClassMethod NeedsPassword(name As %String) As %Boolean [ Private ]
{
    quit:(##class(Security.SSLConfigs).Get(name, .p) '= 1) 0
    quit ($GET(p("PrivateKeyPassword")) '= "")
}

ClassMethod FilesSig(files As %DynamicArray) As %String [ Private ]
{
    set sig = ""
    quit:'$ISOBJECT(files) sig
    set it = files.%GetIterator()
    while it.%GetNext(, .f) { set sig = sig _ f.field _ "=" _ f.sha1 _ ";" }
    quit sig
}

// ---- dependencies, deletion rules -----------------------------------------------------------

/// What an item needs on the member before it can be applied: [{"type": "database"|"namespace", "name"}].
/// namespace -> its globals/routines/temp databases; mapping -> its database and namespace; web app / task / interop -> namespace.
ClassMethod Deps(category As %String, key As %String) As %DynamicArray
{
    set deps = [], names = ""
    try {
        if (category = "namespace") || (..MapClass(category) '= "") {
            set props = ..Props(category, key)
            if $ISOBJECT(props) {
                for f = "Globals", "Routines", "TempGlobals", "Database" {
                    set v = props.%Get(f)
                    if (v '= ""), '$LISTFIND(names, "d" _ $ZCONVERT(v, "U")) { set names = names _ $LISTBUILD("d" _ $ZCONVERT(v, "U")) do deps.%Push({"type": "database", "name": (v)}) }
                }
            }
            if category '= "namespace" do deps.%Push({"type": "namespace", "name": ($PIECE(key, "|"))})
        } elseif category = "webapp" {
            if ##class(Security.Applications).Get(key, .p) = 1, $GET(p("NameSpace")) '= "", $EXTRACT(p("NameSpace")) '= "%" do deps.%Push({"type": "namespace", "name": (p("NameSpace"))})
        } elseif category = "task" {
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT NameSpace FROM %SYS.Task WHERE ID > 999 AND Name = ?", key)
            if rs.%Next(), rs.%Get("NameSpace") '= "", $EXTRACT(rs.%Get("NameSpace")) '= "%" do deps.%Push({"type": "namespace", "name": (rs.%Get("NameSpace"))})
        } elseif category = "interop" {
            do deps.%Push({"type": "namespace", "name": (key)})
        }
    } catch {}
    quit deps
}

/// The key exists in this node's inventory scope (Keys), compared the way IRIS compares names.
ClassMethod Present(category As %String, key As %String) As %Boolean [ Private ]
{
    set keys = ..Keys(category), want = ..Ck(category, key), pos = 0, found = 0
    while $LISTNEXT(keys, pos, k) { if ..Ck(category, k) = want { set found = 1 quit } }
    quit found
}

/// Objects sync never deletes: system (%) objects, IRIS-supplied accounts/databases/namespaces and web apps, HCMP's own.
/// (%EnsRole_* roles are created per interoperability namespace and go with it.) Checked on the primary AND on the member.
ClassMethod Protected(category As %String, key As %String) As %Boolean
{
    set u = $ZCONVERT(key, "U")
    quit:(($EXTRACT(key) = "%") && ($EXTRACT(key, 1, 9) '= "%EnsRole_")) 1
    quit $CASE(category,
        "database": ((u = "HCMP") || ($EXTRACT(u, 1, 4) = "IRIS") || ##class(%ZHCMP.Portal.Databases).IsSystem(key, ##class(Config.Databases).GetDirectory(key))),
        "namespace": $LISTFIND($LISTBUILD("HCMP", "USER", "HSLIB", "HSSYS", "HSCUSTOM", "HSSYSLOCALTEMP", "ENSEMBLE", "DOCBOOK", "SAMPLES"), u),
        "user": $LISTFIND($LISTBUILD("_SYSTEM", "ADMIN", "SUPERUSER", "UNKNOWNUSER", "CSPSYSTEM", "IRISSYSTEM", "_ENSEMBLE", "HCMP_SERVICE"), u),
        "webapp": (($EXTRACT(u, 1, 8) = "/CSP/SYS") || ($EXTRACT(u, 1, 9) = "/API/HCMP") || (u = "/CSP/BROKER")),
        : 0)
}

/// Member side: "" or the reason this item has to wait (a database / namespace it needs is not here yet).
ClassMethod Waiting(item As %DynamicObject) As %String [ Private ]
{
    set reason = ""
    quit:'$ISOBJECT(item.deps) reason
    set it = item.deps.%GetIterator()
    while it.%GetNext(, .d) {
        if ((d.type = "database") && '##class(Config.Databases).Exists(d.name)) || ((d.type = "namespace") && '##class(Config.Namespaces).Exists(d.name)) {
            set reason = "waiting for " _ d.type _ " " _ d.name _ " on " _ ..LocalMemberName()
            quit
        }
    }
    quit reason
}

/// Member side of a deletion ("gone from the primary"): removes the object with its normal delete. Throws when refused.
/// database = configuration entry only (IRIS.DAT stays); namespace = with its dependents (web apps of the namespace, %EnsRole_*_<NS>).
ClassMethod DeleteItem(item As %DynamicObject, Output info As %String) As %String [ Private ]
{
    set category = item.category, key = item.key, info = "deleted (gone from the primary)", sc = $$$OK
    if '$LISTFIND($LISTFROMSTRING(..#ORDER), category) throw ##class(%Exception.General).%New("Import", 5001, , "unknown category " _ category)
    if ..Protected(category, key) throw ##class(%Exception.General).%New("Import", 5001, , category _ " " _ key _ " is protected: never deleted by sync")
    if '..Present(category, key) { set info = "already gone" quit "" }
    if category = "database" {
        set cur = ..Item("database", key, 0)
        if $ISOBJECT(cur), cur.mirrored throw ##class(%Exception.General).%New("Import", 5001, , "mirrored database: managed by the mirror, not deleted")
        do ##class(Config.Namespaces).NamespacesByDB(key, .nsp)
        if $GET(nsp) '= "" throw ##class(%Exception.General).%New("Import", 5001, , "database " _ key _ " is still used by namespace(s) " _ nsp _ ": not removed")
    }
    set io = $IO, null = "/dev/null"
    open null:"WNS":1
    use null
    try {
        if category = "resource" { set sc = ##class(Security.Resources).Delete(key) }
        elseif category = "role" { set sc = ##class(Security.Roles).Delete(key) }
        elseif category = "user" { set sc = ##class(Security.Users).Delete(key) }
        elseif category = "webapp" { set sc = ##class(Security.Applications).Delete(key) }
        elseif category = "sslconfig" { set sc = ##class(Security.SSLConfigs).Delete(key) }
        elseif category = "x509" { set sc = ##class(%SYS.X509Credentials).Delete(key) }
        elseif category = "task" { set sc = ##class(%SYS.Task).%DeleteId(..TaskId(key)) }
        elseif category = "database" { set sc = ##class(Config.Databases).Delete(key) }
        elseif category = "namespace" {
            set r = ##class(%ZHCMP.Portal.Namespaces).Delete(key, .sc, 1)
            if $ISOBJECT(r.removed), r.removed.%Size() { set info = info _ "; with " _ r.removed.%Size() _ " dependent object(s)" }
            if $ISOBJECT(r.failed), r.failed.%Size() { set info = info _ "; could not remove: " _ r.failed.%ToJSON() }
        } elseif category = "interop" {
            new $NAMESPACE
            set $NAMESPACE = key
            set sc = ##class(Ens.Config.DefaultSettings).%KillExtent()
        } else { set sc = $CLASSMETHOD(..MapClass(category), "Delete", $PIECE(key, "|"), $PIECE(key, "|", 2, *)) }
    } catch ex {
        use io
        close null
        throw ex
    }
    use io
    close null
    if $$$ISERR(sc) throw ##class(%Exception.StatusException).CreateFromStatus(sc)
    if ..Present(category, key) throw ##class(%Exception.General).%New("Import", 5001, , "deleted, but the object is still present afterwards")
    quit ""
}

// ---- preview (primary) ----------------------------------------------------------------------

ClassMethod RequirePrimary() As %Status [ Private ]
{
    quit:(..LocalRole() = "Primary") $$$OK
    quit $$$ERROR($$$GeneralError, "This action runs on the mirror primary only" _ $SELECT(..LocalRole() = "": " (this instance is not a mirror member)", 1: " (this member is " _ ..LocalRole() _ ")"))
}

/// Diff primary vs every registered node whose HCMP answered a connection test.
/// items[].nodes[<nodeId>] = missing | different | identical; items[].warnings[<nodeId>] = text.
ClassMethod Preview(Output sc As %Status) As %DynamicObject
{
    set sc = ..RequirePrimary()
    quit:$$$ISERR(sc) {}
    set local = ..Inventory(0)
    set nodes = [], rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM %ZHCMP_Data.Node ORDER BY Hostname")
    kill remote
    while rs.%Next() {
        set node = ##class(%ZHCMP.Data.Node).%OpenId(rs.%Get("ID")), id = node.%Id()
        set info = {"id": (id), "hostname": (node.Hostname), "memberName": (node.MirrorMemberName), "role": (node.MirrorRole), "ok": false, "extra": 0, "pending": 0, "pendingItems": []}
        if 'node.HCMPInstalled {
            set info.error = "HCMP not confirmed on this node - run Test connection first"
        } else {
            set inv = ##class(%ZHCMP.Portal.Nodes).Call(node, "GET", "/sync/inventory?payload=0", , .csc)
            if $$$ISERR(csc) {
                set info.error = $SYSTEM.Status.GetErrorText(csc)
            } elseif inv.role = "Primary" {
                set info.error = "This is the primary itself - nothing to sync"
            } else {
                set info.ok = 1, info.role = inv.role, info.memberName = inv.member
                set it = inv.items.%GetIterator()
                while it.%GetNext(, .ri) {
                    set rk = ..Ck(ri.category, ri.key)
                    set remote(id, rk) = ri.hash, remote(id, rk, "f") = ..FilesSig(ri.files), remote(id, rk, "key") = ri.key, remote(id, rk, "tid") = ri.taskId, remote(id, rk, "dir") = ri.directory
                    set remote(id, rk, "use") = $SELECT($ISOBJECT(ri.usedBy): ri.usedBy.%ToJSON(), 1: "")
                    set:(ri.taskId '= "") taskAt(id, ri.taskId) = ri.key
                    if ri.mirrored { set seen(id, rk) = 1 continue } // the mirror's, never "extra on member"
                    set info.extra = info.extra + 1
                }
            }
        }
        do nodes.%Push(info)
    }
    // the primary's databases (a mirrored one is not copied by config sync: items that need it wait until the mirror has put it on the member)
    kill ldb, lmir
    set it = local.items.%GetIterator()
    while it.%GetNext(, .li) { if li.category = "database" { set ldb(..Ck("database", li.key)) = 1 set:li.mirrored lmir(..Ck("database", li.key)) = 1 } }
    set items = [], it = local.items.%GetIterator(), order = $LISTFROMSTRING(..#ORDER)
    while it.%GetNext(, .li) {
        continue:li.mirrored // the primary's own mirrored databases: the mirror carries them, config sync never does
        set row ={"category": (li.category), "key": (li.key), "hash": (li.hash), "nodes": {}, "warnings": {}, "actions": {}, "pending": {}}
        set ck = ..Ck(li.category, li.key), lsig = ..FilesSig(li.files), deps = ..Deps(li.category, li.key)
        for n = 0:1:nodes.%Size() - 1 {
            set info = nodes.%Get(n)
            continue:'info.ok
            set id = info.id
            set st = $SELECT('$DATA(remote(id, ck)): "missing", remote(id, ck) = li.hash: "identical", 1: "different")
            // mirrored on that member: owned by the mirror, nothing for config sync to do there
            if ($GET(remote(id, ck)) = "mirrored") { set st = "identical" do row.warnings.%Set(id, "mirrored on this member: managed by the mirror") }
            elseif st = "identical" { set:($GET(^%ZHCMP.Sync("synced", id, ck)) '= li.hash) ^%ZHCMP.Sync("synced", id, ck) = li.hash } // found identical = synced: a later removal on the primary is propagated
            // pending: needs a primary-mirrored database that is not on the member yet, or a namespace that is itself waiting
            set reason = ""
            if st '= "identical" {
                set di = deps.%GetIterator()
                while di.%GetNext(, .d) {
                    set dck = ..Ck(d.type, d.name)
                    if (d.type = "database") && $DATA(lmir(dck)) && '$DATA(remote(id, dck)) { set reason = "waiting for database " _ d.name _ " on " _ $SELECT(info.memberName '= "": info.memberName, 1: info.hostname) _ " (mirrored: the mirror's initial copy brings it)" quit }
                    if (d.type = "namespace") && '$DATA(remote(id, dck)) && $DATA(pend(id, dck)) { set reason = "waiting for namespace " _ d.name _ " on " _ $SELECT(info.memberName '= "": info.memberName, 1: info.hostname) _ " (" _ pend(id, dck) _ ")" quit }
                }
            }
            if reason '= "" {
                set st = "pending", pend(id, ck) = reason
                do row.pending.%Set(id, reason), info.pendingItems.%Push({"category": (li.category), "key": (li.key), "reason": (reason)})
                set info.pending = info.pending + 1
            }
            do row.nodes.%Set(id, st)
            // explicit actions the apply will take on the member (also written to the audit log at apply time)
            set act = ""
            if st '= "identical" {
                if li.category = "task", li.taskId '= "" {
                    set rtid = $GET(remote(id, ck, "tid")), occ = $GET(taskAt(id, li.taskId))
                    set:((st = "different") && (rtid '= "") && (rtid '= li.taskId)) act = act _ "member task #" _ rtid _ " '" _ li.key _ "' will move to the primary's ID #" _ li.taskId _ "; "
                    set:((occ '= "") && (occ '= li.key)) act = act _ "member task #" _ li.taskId _ " '" _ occ _ "' will move to a new ID; "
                } elseif li.category = "database", st = "different", $GET(remote(id, ck, "dir")) '= "", ##class(%File).NormalizeDirectory($GET(remote(id, ck, "dir"))) '= ##class(%File).NormalizeDirectory(li.directory) {
                    set use = $GET(remote(id, ck, "use"))
                    set act = "member database " _ $GET(remote(id, ck, "key")) _ " (" _ remote(id, ck, "dir") _ ") is not the primary's database: it will be renamed " _ li.key _ "_LOCAL (next free suffix if taken), "
                    set act = act _ "namespaces/mappings using it are updated" _ $SELECT(use '= "" && (use '= "[]"): " (" _ use _ ")", 1: "") _ ", its directory and data stay untouched; then the primary's database is created as " _ li.key _ " at " _ li.directory
                } elseif (st = "different"), $GET(remote(id, ck, "key")) '= li.key, $LISTFIND($LISTBUILD("resource", "role", "user", "sslconfig", "x509", "namespace", "webapp"), li.category) {
                    set act = "member has it as '" _ $GET(remote(id, ck, "key")) _ "' (different case; IRIS names are case-insensitive): IRIS refuses to import over it, so this item fails until one of the two is renamed"
                }
            }
            do:(act '= "") row.actions.%Set(id, act)
            if $DATA(remote(id, ck)), '$DATA(seen(id, ck)) { set info.extra = info.extra - 1, seen(id, ck) = 1 }
            if (li.category = "sslconfig"), (lsig '= $GET(remote(id, ck, "f"))), (lsig '= "") {
                do row.warnings.%Set(id, "Certificate/key/CA files differ or are missing on this member; they are copied into its mgr/certs together with the configuration")
            }
        }
        do items.%Push(row)
    }
    // present on a member, not in the primary's inventory:
    //  - "deleted on primary": this primary synced it to that member earlier (^%ZHCMP.Sync("synced")) and it is really gone from the
    //    primary (checked against the key lists, not the exports: a failed export must never delete anything) -> removed on the member;
    //  - otherwise "extra on member" (never synced from here): only reported.
    for i = 1:1:$LISTLENGTH(order) { set cat = $LISTGET(order, i), lk = ..Keys(cat), pos = 0  while $LISTNEXT(lk, pos, k) { set lkeys(..Ck(cat, k)) = 1 } }
    kill delrow
    for n = 0:1:nodes.%Size() - 1 {
        set info = nodes.%Get(n), extras = []
        continue:'info.ok
        set k = ""
        for {
            set k = $ORDER(remote(info.id, k)) quit:(k = "")
            continue:$DATA(seen(info.id, k))
            set cat = $PIECE(k, "|"), rkey = remote(info.id, k, "key")
            if $DATA(^%ZHCMP.Sync("synced", info.id, k)), '$DATA(lkeys(k)), '..Protected(cat, rkey) {
                set o = +$LISTFIND(order, cat)
                if '$DATA(delrow(o, k)) { set delrow(o, k) = {"category": (cat), "key": (rkey), "hash": "", "nodes": {}, "warnings": {}, "actions": {}, "pending": {}} }
                do delrow(o, k).nodes.%Set(info.id, "deleted")
                set info.extra = info.extra - 1
                continue
            }
            do extras.%Push({"category": (cat), "key": (rkey)})
        }
        set info.extraItems = extras
    }
    // deletions last, in reverse dependency order (web apps / mappings / tasks before namespaces, namespaces before databases)
    set o = ""
    for {
        set o = $ORDER(delrow(o), -1) quit:(o = "")
        set k = ""
        for { set k = $ORDER(delrow(o, k)) quit:(k = "")  do items.%Push(delrow(o, k)) }
    }
    set settings = ##class(%ZHCMP.Data.Settings).Get()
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
    set results = [], okCount = 0, failCount = 0, pendCount = 0, nodeId = ""
    for {
        set nodeId = $ORDER(sel(nodeId)) quit:(nodeId = "")
        set node = ##class(%ZHCMP.Data.Node).%OpenId(nodeId)
        if ..LocalRole() '= "Primary" {  // demoted while applying: stop writing, report every remaining item
            set o = ""
            for {
                set o = $ORDER(sel(nodeId, o)) quit:(o = "")
                set q = ""
                for { set q = $ORDER(sel(nodeId, o, q), 1, pair) quit:(q = "")  do ..Result(results, node, $LISTGET(pair, 1), $LISTGET(pair, 2), 0, "not applied: this node is no longer the mirror primary", "", from, .okCount, .failCount) }
            }
            continue
        }
        set send = [], pending = [], okBefore = okCount, failBefore = failCount
        kill dels
        set o = ""
        for {
            set o = $ORDER(sel(nodeId, o)) quit:(o = "")
            set q = ""
            for {
                set q = $ORDER(sel(nodeId, o, q), 1, pair) quit:(q = "")
                set category = $LISTGET(pair, 1), key = $LISTGET(pair, 2)
                try { set item = ..Item(category, key, 1), err = "" } catch ex { set item = "", err = $SYSTEM.Status.GetErrorText(ex.AsStatus()) }
                if $ISOBJECT(item) {
                    do item.%Set("deps", ..Deps(category, key))
                    do send.%Push(item), pending.%Push({"category": (category), "key": (key), "hash": (item.hash)})
                } elseif (err = ""), $DATA(^%ZHCMP.Sync("synced", nodeId, ..Ck(category, key))), '..Protected(category, key), '..Present(category, key) {
                    set dels(o, q) = pair // synced from here earlier and gone from the primary: delete on the member
                } else {
                    do ..Result(results, node, category, key, 0, $SELECT(err '= "": "export failed on the primary: " _ err, 1: "no longer exists (or is out of scope) on the primary"), "", from, .okCount, .failCount)
                }
            }
        }
        // deletions after the applies, in REVERSE dependency order
        set o = ""
        for {
            set o = $ORDER(dels(o), -1) quit:(o = "")
            set q = ""
            for {
                set q = $ORDER(dels(o, q), 1, pair) quit:(q = "")
                do send.%Push({"category": ($LISTGET(pair, 1)), "key": ($LISTGET(pair, 2)), "delete": true}), pending.%Push({"category": ($LISTGET(pair, 1)), "key": ($LISTGET(pair, 2)), "delete": true})
            }
        }
        if '$ISOBJECT(node) {
            set pi = pending.%GetIterator()
            while pi.%GetNext(, .p) { do ..Result(results, "", p.category, p.key, 0, "node " _ nodeId _ " not found", "", from, .okCount, .failCount) }
            continue
        }
        if 'send.%Size() continue
        if 'node.HCMPInstalled {  // never block on a node we could not reach at the last test
            set pi = pending.%GetIterator()
            while pi.%GetNext(, .p) { do ..Result(results, node, p.category, p.key, 0, "node is not Ready (HCMP not confirmed there): run Test connection first", "", from, .okCount, .failCount) }
            continue
        }
        set reply = ##class(%ZHCMP.Portal.Nodes).Call(node, "POST", "/sync/import", {"from": (from), "items": (send)}, .csc, , 900)
        set remoteResults = $SELECT($$$ISOK(csc) && $ISOBJECT(reply.results): reply.results, 1: "")
        for i = 0:1:pending.%Size() - 1 {
            set p = pending.%Get(i), r = $SELECT($ISOBJECT(remoteResults): remoteResults.%Get(i), 1: "")
            if $ISOBJECT(r) {
                do ..Result(results, node, p.category, p.key, r.ok = 1, r.error, r.warning, from, .okCount, .failCount, r.info, (r.pending = 1), .pendCount)
                if r.ok = 1 {  // remember what was synced to this member; a deletion forgets it
                    set pck = ..Ck(p.category, p.key)
                    if p.delete { kill ^%ZHCMP.Sync("synced", nodeId, pck) } else { set ^%ZHCMP.Sync("synced", nodeId, pck) = p.hash }
                }
            }
            else { do ..Result(results, node, p.category, p.key, 0, $SYSTEM.Status.GetErrorText($GET(csc)), "", from, .okCount, .failCount) }
        }
        set node.LastSyncStatus = "Applied " _ (okCount - okBefore) _ " ok / " _ (failCount - failBefore) _ " failed @ " _ $ZDATETIME($ZTIMESTAMP, 3, 1, 3) _ " UTC"
        do node.%Save()
    }
    set sc = $$$OK
    quit {"ok": (okCount), "failed": (failCount), "pending": (pendCount), "results": (results)}
}

/// Records one applied item: in the response and in the audit log (no payloads, no secrets).
/// pend = the member says it has to wait (database/namespace not there yet): neither ok nor failed, not audited (retried every cycle).
ClassMethod Result(results As %DynamicArray, node, category, key, ok, error, warning, from, ByRef okCount, ByRef failCount, info As %String = "", pend As %Boolean = 0, ByRef pendCount As %Integer = 0) [ Private ]
{
    set host = $SELECT($ISOBJECT(node): node.Hostname, 1: "")
    set r = {"nodeId": ($SELECT($ISOBJECT(node): node.%Id(), 1: "")), "hostname": (host), "category": (category), "key": (key), "ok": (ok = 1)}
    do:(error '= "") r.%Set("error", error)
    do:(warning '= "") r.%Set("warning", warning)
    do:(info '= "") r.%Set("info", info)
    if pend {
        do r.%Set("pending", 1, "boolean")
        do results.%Push(r)
        set pendCount = pendCount + 1
        quit
    }
    do results.%Push(r)
    if ok { set okCount = okCount + 1 } else { set failCount = failCount + 1 }
    set msg = category _ " " _ key _ " from " _ from _ " to " _ host _ ": " _ $SELECT(ok: "ok", 1: "ERROR " _ error) _ $SELECT(warning '= "": " (warning: " _ warning _ ")", 1: "") _ $SELECT(info '= "": " (" _ info _ ")", 1: "")
    do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "sync", $EXTRACT(msg, 1, 1000), host)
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
        set err = "", warning = "", info = ""
        set wait = $SELECT(item.delete = 1: "", 1: ..Waiting(item))
        if wait '= "" {  // a database/namespace it needs is not here yet: not applied, not an error, the primary retries every cycle
            do results.%Push({"category": (item.category), "key": (item.key), "ok": false, "pending": true, "error": (wait)})
            continue
        }
        try { if item.delete = 1 { set warning = ..DeleteItem(item, .info) } else { set warning = ..ApplyItem(item, .info) } } catch ex { set err = $SYSTEM.Status.GetErrorText(ex.AsStatus()) }
        set r = {"category": (item.category), "key": (item.key), "ok": (err = "")}
        do:(err '= "") r.%Set("error", err)
        do:(warning '= "") r.%Set("warning", warning)
        do:(info '= "") r.%Set("info", info)
        do results.%Push(r)
        do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "sync", $EXTRACT("received " _ item.category _ " " _ item.key _ " from " _ from _ ": " _ $SELECT(err = "": "ok", 1: "ERROR " _ err) _ $SELECT(info '= "": " (" _ info _ ")", 1: ""), 1, 1000), ..LocalMemberName())
    }
    quit {"results": (results)}
}

/// Applies one item; throws on failure, returns a warning text ("" = none).
ClassMethod ApplyItem(item As %DynamicObject, Output info As %String) As %String [ Private ]
{
    set category = item.category, key = item.key, warning = "", payload = item.payload, missing = "", info = ""
    // IRIS refuses an SSL config whose cert/key/CA file is absent (confirmed live, ERROR #5012): the files travel with
    // the item and are written to <mgr>/certs first; a reference whose file the primary does not have either is dropped.
    if category = "sslconfig" {
        set payload = ..StageSSLFiles(item, payload, .info)
        set payload = ..StripMissingFiles(payload, .missing)
    }
    if '$LISTFIND($LISTFROMSTRING(..#ORDER), category) throw ##class(%Exception.General).%New("Import", 5001, , "unknown category " _ category)
    // referenced objects must exist here (apply order handles it when everything is synced; a selective apply can miss one)
    if category = "webapp" {
        set m = ##class(%Regex.Matcher).%New("<NameSpace>([^<]+)</NameSpace>", payload)
        if m.Locate(), $EXTRACT(m.Group(1)) '= "%", '##class(Config.Namespaces).Exists(m.Group(1)) throw ##class(%Exception.General).%New("Import", 5001, , "namespace " _ m.Group(1) _ " does not exist on this member: sync the namespace first")
    }
    set moved = ""
    // Security.*.Import / ImportTasks print progress to the current device, which here is the HTTP
    // response body (confirmed live: it corrupted the JSON reply) - so run them against /dev/null.
    set io = $IO, null = "/dev/null"
    open null:"WNS":1
    use null
    try {
        if $LISTFIND($LISTBUILD("resource", "role", "user", "webapp", "sslconfig", "x509", "task", "interop"), category) {
            do ..ImportXML(category, key, payload, item.taskId, .moved)
        } else {
            do ..ImportProps(category, key, {}.%FromJSON(item.payload), .moved)
        }
    } catch ex {
        use io
        close null
        throw ex
    }
    use io
    close null
    set info = info _ $SELECT((info '= "") && (moved '= ""): "; ", 1: "") _ moved
    // the primary's namespace is interoperability-enabled: enable it here too (after the namespace and its databases exist; Enable has its own device redirect)
    if category = "namespace", item.interop = 1, ##class(%Library.EnsembleMgr).IsEnsembleNamespace(key) = 0 {
        do ##class(%ZHCMP.Portal.Interop.Util).Enable(key, .esc)
        if $$$ISERR(esc) throw ##class(%Exception.General).%New("Import", 5001, , "namespace applied, but enabling interoperability failed: " _ $SYSTEM.Status.GetErrorText(esc))
        set info = info _ $SELECT(info '= "": "; ", 1: "") _ "interoperability enabled"
    }
    // left alone on purpose (a mirrored database of this member): nothing to verify
    quit:(info [ "managed by the mirror") info
    // The point of a sync: the member must now hash like the primary did.
    set after = ..Item(category, key, 0)
    if '$ISOBJECT(after) { throw ##class(%Exception.General).%New("Import", 5001, , "applied but the object is not present afterwards") }
    if missing '= "" {
        set warning = "applied WITHOUT " _ $LISTTOSTRING(missing, ", ") _ ": file not present on the primary either"
    } elseif after.hash '= item.hash {
        set warning = "applied, but the local content hash still differs from the primary's (host-specific field?)"
    }
    if category = "sslconfig", item.needsPassword {
        set warning = warning _ $SELECT(warning '= "": "; ", 1: "") _ "the private-key password is not transferred: re-enter it on this member"
    }
    quit warning
}

/// Writes the SSL config's cert/key/CA files into <mgr>/certs (created if missing), verifies each by SHA-1 after writing,
/// chmod 600 for the private key / 644 otherwise, and rewrites the paths in the XML to the local files. The file names
/// come from the primary, so they are restricted to [A-Za-z0-9._-] (no directory part). Returns the payload; `info` says what was copied.
ClassMethod StageSSLFiles(item As %DynamicObject, payload As %String, Output info As %String) As %String [ Private ]
{
    set info = "", dir = ##class(%ZHCMP.Portal.Certificates).CertsDirectory()
    quit:'$ISOBJECT(item.files) payload
    kill seen
    set it = item.files.%GetIterator()
    while it.%GetNext(, .f) {
        continue:('f.exists || (f.data = ""))
        set name = f.name
        if (name '? 1(1AN,1"_").(1AN,1".",1"-",1"_")) || ($EXTRACT(name) = ".") {
            throw ##class(%Exception.General).%New("Import", 5001, , "refusing file name '" _ $EXTRACT(name, 1, 80) _ "' (allowed: letters, digits, . _ -)")
        }
        if $DATA(seen(name)), seen(name) '= f.sha1 throw ##class(%Exception.General).%New("Import", 5001, , "two different files named " _ name _ " in one SSL config")
        set seen(name) = f.sha1, full = dir _ name
        set current = ""
        if ##class(%File).Exists(full) set current = ..FileSha(full)
        if current '= f.sha1 {
            // a different file of the same name is already in mgr/certs (e.g. another config's): keep it, never lose it
            if current '= "" {
                set bak = full _ ".replaced-" _ $TRANSLATE($ZDATETIME($ZTIMESTAMP, 8, 1, 0), " :", "T")
                do ##class(%File).CopyFile(full, bak)
                do $ZF(-100, "", "chmod", "600", bak)
                set info = info _ $SELECT(info '= "": "; ", 1: "") _ "the different " _ name _ " already on this member was kept as " _ ##class(%File).GetFilename(bak)
            }
            set stream = ##class(%Stream.FileBinary).%New()
            do stream.LinkToFile(full)
            do stream.Write($SYSTEM.Encryption.Base64Decode(f.data))
            set sc = stream.%Save()
            if $$$ISERR(sc) throw ##class(%Exception.StatusException).CreateFromStatus(sc)
            set stream = ""
            if ..FileSha(full) '= f.sha1 throw ##class(%Exception.General).%New("Import", 5001, , name _ ": hash mismatch after writing")
            set info = info _ $SELECT(info '= "": "; ", 1: "") _ "copied " _ f.field _ " " _ name _ " to mgr/certs" _ $SELECT('f.inCerts: " (on the primary it was outside mgr/certs: " _ f.path _ ")", 1: "")
        } else {
            set info = info _ $SELECT(info '= "": "; ", 1: "") _ f.field _ " " _ name _ " already identical in mgr/certs"
        }
        do $ZF(-100, "", "chmod", $SELECT(f.field = "PrivateKeyFile": "600", 1: "644"), full)
        set payload = $REPLACE(payload, "<" _ f.field _ ">" _ f.path _ "</" _ f.field _ ">", "<" _ f.field _ ">" _ full _ "</" _ f.field _ ">")
    }
    quit payload
}

ClassMethod FileSha(file As %String) As %String [ Private ]
{
    set stream = ##class(%Stream.FileBinary).%New()
    do stream.LinkToFile(file)
    quit $SYSTEM.Encryption.Base64Encode($SYSTEM.Encryption.SHA1HashStream(stream))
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

ClassMethod ImportXML(category As %String, key As %String, xml As %String, taskId As %String = "", ByRef info As %String) [ Private ]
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
            set sc = ..PlaceTask(key, file, taskId, .info), n = 1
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

/// Puts the primary's task (file = its export) on this member under the PRIMARY'S task ID (ExportTasks/ImportTasks do not carry
/// the ID: ImportTasks always takes the next free one, so the ID counter is set to wantId-1 for the import, confirmed live).
///  - a DIFFERENT task already sitting on wantId is moved to a fresh ID (exported, deleted, re-imported: schedule, suspended
///    state and settings travel in the export);
///  - a task with the same NAME on another ID is replaced (its content is overwritten by the primary's, ID follows the primary's);
///  - on any failure everything is put back (backup exports re-imported at their original IDs) and the error is thrown.
/// Product-internal HS.* tasks are never moved. `info` describes what happened.
ClassMethod PlaceTask(key As %String, file As %String, wantId As %String, ByRef info As %String) As %Status [ Private ]
{
    set info = "", n = 0, imported = 0
    lock +^%ZHCMP.AutoSync("taskid"):10
    if '$TEST quit $$$ERROR($$$GeneralError, "could not take the task-ID lock")
    try {
        set sameId = ..TaskId(key)
        if wantId '= "", ##class(%SYS.Task).%ExistsId(wantId) {
            set occ = ##class(%SYS.Task).%OpenId(wantId), occName = occ.Name, occClass = occ.TaskClass, occ = ""
            if occName '= key {
                if $EXTRACT(occClass, 1, 3) = "HS." throw ##class(%Exception.General).%New("Import", 5001, , "task ID #" _ wantId _ " is used by the product-internal task '" _ occName _ "' on this member: not moved")
                do ..BackupTask(wantId, .undo, .n)
                set sc = ..ImportAt(undo(n,"file"))
                if $$$ISERR(sc) throw ##class(%Exception.StatusException).CreateFromStatus(sc)
                set newId = ..TaskId(occName), undo(n,"moved") = newId
                set info = "member task #" _ wantId _ " '" _ occName _ "' moved to new ID #" _ newId
            }
        }
        if sameId '= "" {
            do ..BackupTask(sameId, .undo, .n)
            set info = info _ $SELECT(info '= "": "; ", 1: "") _ "member task '" _ key _ "' (was #" _ sameId _ ") replaced by the primary's"
        }
        set sc = ..ImportAt(file, wantId), imported = 1
        if $$$ISERR(sc) throw ##class(%Exception.StatusException).CreateFromStatus(sc)
        set got = ..TaskId(key)
        if (wantId '= ""), (got '= wantId) throw ##class(%Exception.General).%New("Import", 5001, , "task was created as #" _ got _ " instead of #" _ wantId)
    } catch ex {
        // restore: drop what we imported, then put every backed-up task back on its original ID
        if imported, ..TaskId(key) '= "" do ##class(%SYS.Task).%DeleteId(..TaskId(key))
        for i = n:-1:1 {
            do:(undo(i,"moved") '= "") ##class(%SYS.Task).%DeleteId(undo(i,"moved"))
            do:('##class(%SYS.Task).%ExistsId(undo(i,"orig"))) ..ImportAt(undo(i,"file"), undo(i,"orig"))
        }
        do ..DropBackups(.undo, n)
        lock -^%ZHCMP.AutoSync("taskid")
        throw ex
    }
    do ..DropBackups(.undo, n)
    lock -^%ZHCMP.AutoSync("taskid")
    quit $$$OK
}

/// Exports task `id` to a temp file, deletes it, remembers it in undo(n).
ClassMethod BackupTask(id As %String, ByRef undo, ByRef n As %Integer) [ Private ]
{
    set file = ##class(%File).TempFilename("xml")
    set sc = ##class(%SYS.Task).ExportTasks($LISTBUILD(id), file)
    if $$$ISERR(sc) throw ##class(%Exception.StatusException).CreateFromStatus(sc)
    set n = n + 1, undo(n,"orig") = id, undo(n,"file") = file, undo(n,"moved") = ""
    set sc = ##class(%SYS.Task).%DeleteId(id)
    if $$$ISERR(sc) throw ##class(%Exception.StatusException).CreateFromStatus(sc)
}

ClassMethod DropBackups(ByRef undo, n As %Integer) [ Private ]
{
    for i = 1:1:n do ##class(%File).Delete(undo(i,"file"))
}

/// ImportTasks, optionally forcing the new task's ID (system ID counter ^SYS("Task","TaskD"), set to id-1 for the import
/// and afterwards to max(old, id) so it never runs backwards).
ClassMethod ImportAt(file As %String, id As %String = "") As %Status [ Private ]
{
    set ctr = $NAME(^SYS("Task", "TaskD")), old = +$GET(@ctr)
    if id '= "" set @ctr = id - 1
    set sc = ##class(%SYS.Task).ImportTasks(file)
    if id '= "" set @ctr = $SELECT(old > id: old, 1: id)
    quit sc
}

ClassMethod ImportProps(category As %String, key As %String, props As %DynamicObject, ByRef info As %String) [ Private ]
{
    set it = props.%GetIterator()
    while it.%GetNext(.name, .value) { set p(name) = value }
    if category = "database" {
        set dir = ##class(%File).NormalizeDirectory(props.Directory), renamed = "", exists = (##class(Config.Databases).Get(key, .cur) = 1)
        // a database that is MIRRORED on this member belongs to the mirror (its copy, read-only on a backup): never rewritten by
        // config sync, even when the primary's database of that name is not mirrored (e.g. right after "remove from mirror")
        if exists, ##class(SYS.Database).%ExistsId(cur("Directory")), ##class(SYS.Database).%OpenId(cur("Directory")).Mirrored {
            set info = "mirrored on this member: managed by the mirror, left as it is"
            quit
        }
        // the primary's directory must not already belong to another database on the member (whatever its name)
        set rs = ##class(%ResultSet).%New("Config.Databases:List")
        do rs.Execute()
        while rs.Next() {
            if (rs.Get("Name") '= key), ##class(Config.Databases).Get(rs.Get("Name"), .od), ##class(%File).NormalizeDirectory(od("Directory")) = dir {
                throw ##class(%Exception.General).%New("Import", 5001, , "conflict: the primary's directory " _ dir _ " is already used by member database " _ rs.Get("Name") _ ": not touched")
            }
        }
        if exists, ##class(%File).NormalizeDirectory(cur("Directory")) '= dir {
            // same name, but not the same database (other directory): the member's one is renamed, its data stays where it is
            if $EXTRACT(key, 1, 4) = "IRIS" throw ##class(%Exception.General).%New("Import", 5001, , "conflict: " _ key _ " is a system database on this member: not touched")
            if ##class(SYS.Database).%ExistsId(cur("Directory")), ##class(SYS.Database).%OpenId(cur("Directory")).Mirrored throw ##class(%Exception.General).%New("Import", 5001, , "conflict: " _ key _ " is a mirrored database on this member: not touched")
            set used = ..UsedBy(key), suffix = "", new = key _ "_LOCAL"
            while ##class(Config.Databases).Exists(new) { set suffix = suffix + 1, new = key _ "_LOCAL" _ (suffix + 1) }
            set sc = ##class(Config.Databases).Rename(key, new)
            if $$$ISERR(sc) throw ##class(%Exception.StatusException).CreateFromStatus(sc)
            set renamed = new, exists = 0
            set info = "member database " _ key _ " (" _ cur("Directory") _ ") renamed " _ new _ "; namespaces/mappings updated: " _ $SELECT(used.%Size(): used.%ToJSON(), 1: "none") _ "; directory and data untouched"
        }
        if exists {
            kill p("Directory")
            set sc = ##class(Config.Databases).Modify(key, .p)
        } else {
            // the primary's directory; an empty database file is created if missing (data is not copied)
            set created = ##class(%ZHCMP.Portal.Databases).Create({"name": (key), "directory": (props.Directory), "mountAtStartup": (props."MountAtStartup")}, .sc)
            if $$$ISERR(sc), renamed '= "" { do ##class(Config.Databases).Rename(renamed, key) set info = "" }  // roll the rename back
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
