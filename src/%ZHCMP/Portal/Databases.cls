/// System Administration → Configuration → Local & Remote Databases. Create does the full job for
/// a local database — creates the physical directory and .DAT file (SYS.Database.CreateDatabase,
/// confirmed live it needs the directory to pre-exist, hence CreateDirectoryChain first) and then
/// registers the friendly Name (Config.Databases.Create, inherited from
/// Config.CommonMultipleMethods, same pattern as Namespaces). A Remote Database is the exact same
/// Config.Databases row with `Server` set instead of a local `Directory` — confirmed live via the
/// real portal's own Remote Databases page (queries the same Config.Databases class, just
/// filtered) — so it's the same Create/List/Get/Modify/Delete here, not a separate area; payload
/// with `server` set skips all the local file/SYS.Database work.
Class %ZHCMP.Portal.Databases Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Config.Databases", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute()
    while resultset.%Next() {
        set directory = resultset.%Get("Directory"), server = resultset.%Get("Server")
        set mounted = "", encrypted = "", mirrored = ""
        // a remote entry's Directory is a path on the data server: never look it up locally (it could be a different local database)
        if (server = "") && (directory '= "") && (##class(SYS.Database).%ExistsId(directory)) {
            set db = ##class(SYS.Database).%OpenId(directory)
            set mounted = db.Mounted, encrypted = db.EncryptedDB, mirrored = db.Mirrored
        }
        do result.%Push({
            "name": (resultset.%Get("Name")),
            "directory": (directory),
            "server": (server),
            "mountRequired": (resultset.%Get("MountRequired")),
            "mountAtStartup": (resultset.%Get("MountAtStartup")),
            "mounted": (mounted),
            "encrypted": (encrypted),
            "mirrored": (mirrored),
            "system": (..IsSystem(resultset.%Get("Name"), $SELECT(server = "": directory, 1: "")))
        })
    }
    quit result
}

/// payload: {"name","directory","mountAtStartup"} for a local DB — plus optional "size" (MB),
/// "maxSize" (MB, 0=unlimited), "expansionSize" (MB), "encrypted" (bool) passed straight to
/// SYS.Database.CreateDatabase (confirmed live it accepts all of these positionally). Or
/// {"name","server","directory"[,"streamLocation"]} for a remote (ECP) database — server must already exist as an ECP
/// App/Data Server (Configuration → ECP App/Data Servers) and directory is the database's directory ON THE DATA SERVER
/// (see RemoteDirectories) — which just registers a Config.Databases row with no local file work at all.
ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set name = payload.name
    set server = payload.server

    if (server '= "") {
        if '##class(Config.ECPServers).Exists(server) {
            set sc = $$$ERROR($$$GeneralError, "ECP server " _ server _ " does not exist (Configuration, ECP App/Data Servers)")
            quit {"name": (name), "ok": false}
        }
        if payload.directory = "" {
            set sc = $$$ERROR($$$GeneralError, "A remote database needs the directory of the database on the data server")
            quit {"name": (name), "ok": false}
        }
        set properties("Server") = server, properties("Directory") = payload.directory
        set:(payload.streamLocation '= "") properties("StreamLocation") = payload.streamLocation
        set sc = ##class(Config.Databases).Create(name, .properties)
        quit {"name": (name), "ok": ($$$ISOK(sc))}
    }

    set directory = payload.directory
    if ($EXTRACT(directory, *) '= "/") {
        set directory = directory _ "/"
    }

    if '##class(%File).DirectoryExists(directory) {
        set sc = ##class(%File).CreateDirectoryChain(directory)
        quit:$$$ISERR(sc) {"name": (name), "ok": false}
    }

    if '##class(SYS.Database).%ExistsId(directory) {
        set size = +payload.size
        if (size = 0) set size = 1
        set maxSize = +payload.maxSize
        set expansionSize = +payload.expansionSize
        set encrypted = +payload.encrypted
        set sc = ##class(SYS.Database).CreateDatabase(directory, size, , encrypted, , , , , , maxSize, expansionSize)
        quit:$$$ISERR(sc) {"name": (name), "ok": false}
    }

    set properties("Directory") = directory
    set mountAtStartup = payload."mountAtStartup"
    if (mountAtStartup '= "") {
        set properties("MountAtStartup") = mountAtStartup
    }
    set sc = ##class(Config.Databases).Create(name, .properties)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

/// Merges the CPF registration (Config.Databases) with the live SYS.Database object's own
/// size/expansion/encryption/mirroring fields when the database is local — a remote (Server-only)
/// entry has no local SYS.Database object to open.
ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Config.Databases).Get(name, .props)
    quit:$$$ISERR(sc) {}
    set result = {
        "name": (name),
        "directory": (props("Directory")),
        "server": (props("Server")),
        "mountAtStartup": (props("MountAtStartup")),
        "system": (..IsSystem(name, $SELECT(props("Server") = "": props("Directory"), 1: "")))
    }
    if (props("Server") = "") && (props("Directory") '= "") && (##class(SYS.Database).%ExistsId(props("Directory"))) {
        set db = ##class(SYS.Database).%OpenId(props("Directory"))
        do result.%Set("size", db.Size)
        do result.%Set("maxSize", db.MaxSize)
        do result.%Set("expansionSize", db.ExpansionSize)
        do result.%Set("encrypted", db.EncryptedDB)
        do result.%Set("readOnly", db.ReadOnly)
        do result.%Set("mirrored", db.Mirrored)
        do result.%Set("mirrorDBName", db.MirrorDBName)
        do result.%Set("mirrorSetName", db.MirrorSetName)
    }
    // namespaces using it (default globals/routines database or a mapping), for the Encrypt and Delete dialogs
    do ##class(Config.Namespaces).NamespacesByDB(name, .nsp)
    do result.%Set("namespaces", $LISTTOSTRING($LISTFROMSTRING($GET(nsp), ","), ", "))
    quit result
}

/// MountAtStartup goes through the CPF registration as before; maxSize/expansionSize/readOnly go
/// straight onto the live SYS.Database object (Directory changes and re-encrypting an existing
/// database both need dedicated wizards, out of scope here, same reasoning as before).
ClassMethod Modify(name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    kill properties
    set mountAtStartup = payload."mountAtStartup"
    if (mountAtStartup '= "") {
        set properties("MountAtStartup") = mountAtStartup
    }
    set sc = ##class(Config.Databases).Modify(name, .properties)
    quit:$$$ISERR(sc) {"name": (name), "ok": 0}

    set directory = ##class(Config.Databases).GetDirectory(name)
    if (..RemoteServer(name) = "") && (directory '= "") && (##class(SYS.Database).%ExistsId(directory)) {
        set db = ##class(SYS.Database).%OpenId(directory)
        if (payload.maxSize '= "") set db.MaxSize = +payload.maxSize
        if (payload.expansionSize '= "") set db.ExpansionSize = +payload.expansionSize
        if (payload.readOnly '= "") set db.ReadOnly = +payload.readOnly
        set sc = db.%Save()
    }
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

/// deleteFile=0 (default): only the Config.Databases entry goes (the .DAT stays on disk, as before).
/// deleteFile=1 mirrors the real portal's Dialog.DatabaseDelete (confirmed live by reading its
/// Delete method): Config.Databases.Delete, then SYS.Database.DeleteDatabase(directory). Refused up
/// front (the portal itself only refuses the system DBs, the rest is HCMP policy) for system,
/// mirrored, namespace-used or directory-sharing databases, so a failed request never leaves a
/// half-deleted state.
ClassMethod Delete(name As %String, deleteFile As %Boolean = 0, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    set directory = ##class(Config.Databases).GetDirectory(name), server = ..RemoteServer(name)
    if ..IsSystem(name, $SELECT(server = "": directory, 1: "")) {
        set sc = $$$ERROR($$$GeneralError, "Database " _ name _ " is a system database")
        quit {"name": (name), "ok": 0}
    }
    if deleteFile {
        set reason = ""
        if server '= "" {
            set reason = "is a remote database on ECP server " _ server _ ", only its definition can be removed (the data stays on the data server)"
        } elseif directory = "" {
            set reason = "has no local directory, there is no file to delete"
        } elseif ##class(SYS.Database).%ExistsId(directory), ##class(SYS.Database).%OpenId(directory).Mirrored {
            set reason = "is mirrored, remove it from the mirror first"
        } else {
            do ##class(Config.Namespaces).NamespacesByDB(name, .nsp)
            if $GET(nsp) '= "" {
                set reason = "is still used by namespace(s) " _ nsp _ ", delete them first"
            } else {
                do ##class(Config.Databases).SynonymDBs(name, .syn)
                if $LENGTH($GET(syn), ",") > 1 set reason = "shares its directory with other database entries (" _ syn _ ")"
            }
        }
        if reason '= "" {
            set sc = $$$ERROR($$$GeneralError, "Database "_name_" "_reason)
            quit {"name": (name), "ok": 0}
        }
    }
    set sc = ##class(Config.Databases).Delete(name)
    if $$$ISOK(sc), deleteFile {
        set sc = ##class(SYS.Database).DeleteDatabase(directory)
        if $$$ISOK(sc) {
            set kept = ..RemoveEmptyDirectory(directory)
            quit:(kept '= "") {"name": (name), "ok": 1, "directoryKept": (kept)}
        }
    }
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

/// The ECP server of a remote database entry, "" for a local one (or an unknown name).
ClassMethod RemoteServer(name As %String) As %String
{
    quit:'##class(Config.Databases).Exists(name) ""
    do ##class(Config.Databases).Get(name, .props)
    quit $GET(props("Server"))
}

/// The databases of an ECP data server, what the stock portal's remote database wizard offers (SYS.Database:
/// RemoteDatabaseListSMP): [{"name","directory"}]. A not yet connected server is asked to connect first.
ClassMethod RemoteDirectories(server As %String, Output sc As %Status) As %DynamicArray
{
    set result = [], sc = $$$OK
    if '##class(Config.ECPServers).Exists(server) {
        set sc = $$$ERROR($$$GeneralError, "ECP server " _ server _ " does not exist")
        quit result
    }
    // 1 = not connected, 3 = connection failed: ask for a (re)connection, the list is empty otherwise
    if $LISTFIND($LISTFROMSTRING("1,3"), ##class(SYS.ECP).GetServerConnState(server)) do ##class(SYS.ECP).ServerAction(server, 3, 1)
    set rs = ##class(%ResultSet).%New("SYS.Database:RemoteDatabaseListSMP")
    set sc = rs.Execute(server)
    quit:$$$ISERR(sc) result
    while rs.Next() { do result.%Push({"name": (rs.Get("Name")), "directory": (rs.Get("Directory"))}) }
    quit result
}

/// IRIS's own flag (SYS.Database.IsSystemDB, what the portal's database page uses) covers the seven IRIS*
/// databases only; the product databases are not flagged, hence the second list.
/// shortcut: ENSLIB/HS* names are hardcoded because IRIS exposes no flag for them, revisit if one appears.
ClassMethod IsSystem(name As %String, directory As %String = "") As %Boolean
{
    quit:$LISTFIND($LISTFROMSTRING("ENSLIB,HSLIB,HSSYS,HSCUSTOM,HSSYSLOCALTEMP"), name) 1
    quit:(directory = "") 0
    quit +##class(SYS.Database).IsSystemDB(directory)
}

/// DeleteDatabase leaves the directory holding an empty stream/ subdirectory (confirmed live). Remove the
/// directory when that is all it holds; otherwise keep it and return why ("" = removed).
ClassMethod RemoveEmptyDirectory(directory As %String) As %String
{
    set directory = ##class(%File).NormalizeDirectory(directory)
    quit:'##class(%File).DirectoryExists(directory) ""
    set stream = ##class(%File).NormalizeDirectory(directory _ "stream")
    set rs = ##class(%File).FileSetFunc(directory, "*", , 1)
    while rs.%Next() {
        set path = rs.%Get("Name")
        continue:((rs.%Get("Type") = "D") && (##class(%File).NormalizeDirectory(path) = stream))
        set other = path
        quit
    }
    quit:($GET(other) '= "") "directory still contains " _ other
    if ##class(%File).DirectoryExists(stream) {
        set inner = ##class(%File).FileSetFunc(stream, "*", , 1)
        quit:inner.%Next() "stream/ is not empty"
        quit:'##class(%File).RemoveDirectory(stream) "could not remove " _ stream
    }
    quit:'##class(%File).RemoveDirectory(directory) "could not remove " _ directory
    quit ""
}

/// System Operations → Local Databases (operational view) — real portal keeps this separate from
/// the Configuration CRUD (same underlying Config.Databases/SYS.Database data, different actions:
/// mount/dismount instead of create/delete). Confirmed live via SYS.Database:MountDatabase/
/// DismountDatabase.
ClassMethod Mount(name As %String, readOnly As %Boolean = 0, Output sc As %Status) As %DynamicObject
{
    set directory = ##class(Config.Databases).GetDirectory(name)
    if (directory = "") || (..RemoteServer(name) '= "") {
        set sc = $$$ERROR($$$GeneralError, "Database not found or remote (ECP): mount and dismount it on its data server")
        quit {"name": (name), "ok": 0}
    }
    set sc = ##class(SYS.Database).MountDatabase(directory, readOnly)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

/// Encrypts an existing local, mounted, unencrypted, non-mirrored database with the default database encryption key
/// (SYS.Database:EncryptDatabase, what the portal's ^DATABASE/encryption page runs). It needs the database dismounted
/// and that key activated, and is synchronous: the database is dismounted, encrypted and mounted again before returning.
ClassMethod Encrypt(name As %String, Output sc As %Status) As %DynamicObject
{
    set directory = ##class(Config.Databases).GetDirectory(name), fail = {"name": (name), "ok": 0}
    if (directory = "") || (..RemoteServer(name) '= "") || '##class(SYS.Database).%ExistsId(directory) {
        set sc = $$$ERROR($$$GeneralError, "Database not found or remote (ECP): encrypt it on its data server")
        quit fail
    }
    set db = ##class(SYS.Database).%OpenId(directory)
    set reason = $CASE(1, ..IsSystem(name, directory): "is a system database", db.Mirrored: "is mirrored", db.EncryptedDB: "is already encrypted", 'db.Mounted: "is not mounted", 1: "")
    if reason '= "" {
        set sc = $$$ERROR($$$GeneralError, "Database " _ name _ " " _ reason)
        quit fail
    }
    if $SYSTEM.Security.System.GetDBEncKeyID() = "" {
        set sc = $$$ERROR($$$GeneralError, "No database encryption key is active: activate a key (and make it the default) on the Encryption page first")
        quit fail
    }
    set readOnly = db.ReadOnly
    set sc = ##class(SYS.Database).DismountDatabase(directory)
    set:$$$ISOK(sc) sc = ##class(SYS.Database).EncryptDatabase(directory)
    // always bring it back, also when the encryption failed
    set msc = ##class(SYS.Database).MountDatabase(directory, readOnly)
    set:$$$ISOK(sc) sc = msc
    do:$$$ISOK(sc) ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "config", "database " _ name _ " encrypted", "")
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Dismount(name As %String, Output sc As %Status) As %DynamicObject
{
    set directory = ##class(Config.Databases).GetDirectory(name)
    if (directory = "") || (..RemoteServer(name) '= "") {
        set sc = $$$ERROR($$$GeneralError, "Database not found or remote (ECP): mount and dismount it on its data server")
        quit {"name": (name), "ok": 0}
    }
    set sc = ##class(SYS.Database).DismountDatabase(directory)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
