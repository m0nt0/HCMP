/// System Administration → Encryption (portal EncryptionCreate / EncryptionDatabase /
/// EncryptionManage(d) / Dialog.EncAddAdmin). Every call here is the one the real portal page makes,
/// confirmed live by reading those pages' SaveData/ActivateKey/... methods: the ^EncryptionKey
/// routine ($$Create, $$ActivateDB, $$DeactivateDB, $$AdminAdd/AdminRemove/AdminList, $$KeyAdd/
/// KeyRemove/KeyList, $$ActivateMK/DeactivateMK), $SYSTEM.Security.System (GetDBEncKeyIDList,
/// SetDBEncKeyDefault, SetJrnEncKey, ...) and $$ConfigStart^DATABASE1 for the startup options.
/// Key files only ever live in <mgr>/encryption/ (same single-location rule as Certificates): callers
/// pass a bare file name, never a path. Passwords go in, never out; responses carry only key IDs,
/// lengths, descriptions and administrator names — never key material. Node-specific by nature:
/// never mirror-synced (doc/plan.md §6).
Class %ZHCMP.Portal.Encryption Extends %RegisteredObject
{

ClassMethod Directory() As %String
{
    set dir = ##class(%File).NormalizeDirectory("encryption", $SYSTEM.Util.ManagerDirectory())
    if '##class(%File).DirectoryExists(dir) do ##class(%File).CreateDirectoryChain(dir)
    quit dir
}

/// Bare file name -> full path inside <mgr>/encryption, or "" (with sc set) for a name that tries
/// to escape the directory.
ClassMethod Path(file As %String, Output sc As %Status) As %String
{
    set sc = $$$OK
    if (file = "") || (file '= ##class(%File).GetFilename(file)) || (file [ "..") {
        set sc = $$$ERROR($$$GeneralError, "Key file must be a plain file name (it lives in <mgr>/encryption)")
        quit ""
    }
    quit ..Directory() _ file
}

/// Overview of the whole area: active database keys, default/journal key, data-element keys,
/// startup options and the key files available in <mgr>/encryption.
ClassMethod Status() As %DynamicObject
{
    set ids = $SYSTEM.Security.System.GetDBEncKeyIDList()
    set lens = $SYSTEM.Security.System.GetDBEncKeyLenList()
    set keys = []
    for i = 1:1:$LENGTH(ids, ",") {
        if $PIECE(ids, ",", i) '= "" do keys.%Push({"keyID": ($PIECE(ids, ",", i)), "keyLength": ($PIECE(lens, ",", i))})
    }
    set managed = []
    set mk = $SYSTEM.Security.System.GetMKEncKeyIDList()
    for i = 1:1:$LENGTH(mk, ",") {
        if $PIECE(mk, ",", i) '= "" do managed.%Push($PIECE(mk, ",", i))
    }
    set sys = ##class(Security.System).%OpenId("SYSTEM")
    quit {
        "activeKeys": (keys),
        "defaultKeyID": ($SYSTEM.Security.System.GetDBEncKeyID()),
        "journalKeyID": ($SYSTEM.Security.System.GetJrnEncKeyID(2)),
        "managedKeyIDs": (managed),
        "startup": {
            "mode": (sys.DBEncStartMode),
            "keyFile": (sys.DBEncStartKeyFile),
            "kmipServer": (sys.DBEncStartKMIPServer),
            "journal": (sys.DBEncJournal),
            "irisSecurity": (##class(%ZHCMP.Util.Compat).Prop(sys, "DBEncIRISSecurity", 0)),
            "irisTemp": (sys.DBEncIRISTemp),
            "auditEncrypt": (sys.AuditEncrypt)
        },
        "keyFiles": (..KeyFiles())
    }
}

ClassMethod KeyFiles() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    quit:$$$ISERR(stmt.%PrepareClassQuery("%File", "FileSet")) result
    set rs = stmt.%Execute(..Directory(), "*", "Name", 0, 0)
    while rs.%Next() {
        if rs.%Get("Type") '= "D" do result.%Push(##class(%File).GetFilename(rs.%Get("Name")))
    }
    quit result
}

/// payload: {"file","username","password","keyLength" (16|24|32, default 32),"description"}.
/// Refuses an existing file name (the portal's $$Create would silently start a new key file).
ClassMethod CreateKeyFile(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set path = ..Path(payload.file, .sc)
    quit:$$$ISERR(sc) {"ok": 0}
    if ##class(%File).Exists(path) {
        set sc = $$$ERROR($$$GeneralError, "Key file "_payload.file_" already exists")
        quit {"ok": 0}
    }
    set len = +payload.keyLength
    if len = 0 set len = 32
    set keyID = $$Create^EncryptionKey(path, payload.username, payload.password, len, .sc, "2.0", payload.description)
    quit {"file": (payload.file), "keyID": (keyID), "ok": ($$$ISOK(sc))}
}

/// Administrators and keys of one key file (names/IDs/lengths/descriptions only).
ClassMethod KeyFile(file As %String, Output sc As %Status) As %DynamicObject
{
    set path = ..Path(file, .sc)
    quit:$$$ISERR(sc) {}
    set admins = $$AdminList^EncryptionKey(path, .sc, 1)
    quit:$$$ISERR(sc) {}
    set keyList = $$KeyList^EncryptionKey(path, .sc)
    quit:$$$ISERR(sc) {}
    set a = [], k = []
    for i = 1:1:$LENGTH(admins, ",") {
        if $PIECE(admins, ",", i) '= "" do a.%Push($PIECE(admins, ",", i))
    }
    for i = 1:1:$LENGTH(keyList, ",") {
        set id = $PIECE(keyList, ",", i)
        if id '= "" do k.%Push({"keyID": (id), "keyLength": ($$KeyLenGet^EncryptionKey(path, id, .s2)), "description": ($$KeyDescGet^EncryptionKey(path, id, .s2))})
    }
    quit {"file": (file), "administrators": (a), "keys": (k)}
}

/// Dialog.EncAddAdmin: payload {"username","password"} = an existing administrator,
/// {"newUsername","newPassword"} = the one to add.
ClassMethod AddAdmin(file As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set path = ..Path(file, .sc)
    quit:$$$ISERR(sc) {"ok": 0}
    set sc = $$AdminAdd^EncryptionKey(path, payload.username, payload.password, payload.newUsername, payload.newPassword)
    quit {"ok": ($$$ISOK(sc))}
}

ClassMethod RemoveAdmin(file As %String, username As %String, Output sc As %Status) As %DynamicObject
{
    set path = ..Path(file, .sc)
    quit:$$$ISERR(sc) {"ok": 0}
    set sc = $$AdminRemove^EncryptionKey(path, username)
    quit {"ok": ($$$ISOK(sc))}
}

/// Dialog.EncAddAdmin (key variant): payload {"username","password","description","keyLength"}.
ClassMethod AddKey(file As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set path = ..Path(file, .sc)
    quit:$$$ISERR(sc) {"ok": 0}
    set len = +payload.keyLength
    if len = 0 set len = 32
    set sc = $$KeyAdd^EncryptionKey(path, payload.username, payload.password, payload.description, len)
    quit {"ok": ($$$ISOK(sc))}
}

ClassMethod RemoveKey(file As %String, keyID As %String, Output sc As %Status) As %DynamicObject
{
    set path = ..Path(file, .sc)
    quit:$$$ISERR(sc) {"ok": 0}
    set sc = $$KeyRemove^EncryptionKey(path, keyID)
    quit {"ok": ($$$ISOK(sc))}
}

/// Activates every database key in the file. payload {"file","username","password"}. When
/// payload.managed is true it is the data-element (managed) key variant, EncryptionManaged page.
ClassMethod Activate(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set path = ..Path(payload.file, .sc)
    quit:$$$ISERR(sc) {"ok": 0}
    if payload.managed {
        set sc = $$ActivateMK^EncryptionKey(path, payload.username, payload.password)
    } else {
        set sc = $$ActivateDB^EncryptionKey(path, payload.username, payload.password)
    }
    quit {"ok": ($$$ISOK(sc))}
}

/// payload {"keyID","managed"}. Confirmed live: the default key can only be deactivated last
/// (ERROR #1214 otherwise), that error is passed through as `error`.
ClassMethod Deactivate(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    if payload.managed {
        set sc = $$DeactivateMK^EncryptionKey(payload.keyID)
    } else {
        set sc = $$DeactivateDB^EncryptionKey(payload.keyID)
    }
    quit {"ok": ($$$ISOK(sc))}
}

/// EncryptionDatabase "set default" links. payload {"keyID","journal"}: journal=true sets the key for
/// new journal files instead of the default database key (same two calls the portal makes, plus the
/// Security.System bookkeeping properties it saves).
ClassMethod SetDefaultKey(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sys = ##class(Security.System).%OpenId("SYSTEM")
    if payload.journal {
        set sc = $SYSTEM.Security.System.SetJrnEncKey(payload.keyID)
        set sys.DBEncJournalKeyID = payload.keyID
    } else {
        set sc = $SYSTEM.Security.System.SetDBEncKeyDefault(payload.keyID)
        set sys.DBEncDefaultKeyID = payload.keyID
    }
    if $$$ISOK(sc) set sc = sys.%Save()
    quit {"ok": ($$$ISOK(sc))}
}

/// EncryptionDatabase "Configure startup": payload {"mode" 0=none 1=interactive 2=unattended 3=KMIP,
/// "journal","irisSecurity","irisTemp","auditEncrypt" (0/1), and for mode 2 "file","username",
/// "password" (key file in <mgr>/encryption), for mode 3 "kmipServer"} -> $$ConfigStart^DATABASE1,
/// the exact call the portal's SaveStartup makes. The portal zeroes the journal/IRISSecurity/
/// IRISTemp/audit flags for mode 0, so this does too.
ClassMethod SetStartup(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set mode = +payload.mode
    set keyFile = ""
    if mode = 2 {
        set keyFile = ..Path(payload.file, .sc)
        quit:$$$ISERR(sc) {"ok": 0}
    } elseif mode = 3 {
        set keyFile = payload.kmipServer
    }
    if mode = 0 {
        set (j, s, t, a) = 0
    } else {
        set j = +payload.journal, s = +payload.irisSecurity, t = +payload.irisTemp, a = +payload.auditEncrypt
    }
    if ##class(%Dictionary.CompiledProperty).%ExistsId("Security.System||DBEncIRISSecurity") {
        set sc = $$ConfigStart^DATABASE1(mode, j, s, t, keyFile, payload.username, payload.password, a)
    } else {  // before 2025.3: no IRISSECURITY database, no IRISSecurity argument (same call as that version's portal)
        set sc = $$ConfigStart^DATABASE1(mode, j, t, keyFile, payload.username, payload.password, a)
    }
    quit {"ok": ($$$ISOK(sc))}
}

}
