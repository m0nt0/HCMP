/// System Administration → Configuration → Local & Remote Databases. Create does the full job for
/// a local database — creates the physical directory and .DAT file (SYS.Database.CreateDatabase,
/// confirmed live it needs the directory to pre-exist, hence CreateDirectoryChain first) and then
/// registers the friendly Name (Config.Databases.Create, inherited from
/// Config.CommonMultipleMethods, same pattern as Namespaces). A Remote Database is the exact same
/// Config.Databases row with `Server` set instead of a local `Directory` — confirmed live via the
/// real portal's own Remote Databases page (queries the same Config.Databases class, just
/// filtered) — so it's the same Create/List/Get/Modify/Delete here, not a separate area; payload
/// with `server` set skips all the local file/SYS.Database work.
Class IMPHC.Portal.Databases Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Config.Databases", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute()
    while resultset.%Next() {
        set directory = resultset.%Get("Directory")
        set mounted = ""
        if (directory '= "") && (##class(SYS.Database).%ExistsId(directory)) {
            set mounted = ##class(SYS.Database).%OpenId(directory).Mounted
        }
        do result.%Push({
            "name": (resultset.%Get("Name")),
            "directory": (directory),
            "server": (resultset.%Get("Server")),
            "mountRequired": (resultset.%Get("MountRequired")),
            "mountAtStartup": (resultset.%Get("MountAtStartup")),
            "mounted": (mounted)
        })
    }
    quit result
}

/// payload: {"name","directory","mountAtStartup"} for a local DB — plus optional "size" (MB),
/// "maxSize" (MB, 0=unlimited), "expansionSize" (MB), "encrypted" (bool) passed straight to
/// SYS.Database.CreateDatabase (confirmed live it accepts all of these positionally). Or
/// {"name","server"} for a remote (ECP) database — server must already exist as an ECP App/Data
/// Server (Configuration → ECP App/Data Servers) — which just registers a Config.Databases row
/// with no local file work at all.
ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set name = payload.name
    set server = payload.server

    if (server '= "") {
        set properties("Server") = server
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
        "mountAtStartup": (props("MountAtStartup"))
    }
    if (props("Directory") '= "") && (##class(SYS.Database).%ExistsId(props("Directory"))) {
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
    if (directory '= "") && (##class(SYS.Database).%ExistsId(directory)) {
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
/// front (the portal itself only refuses the system DBs, the rest is IMPHC policy) for system,
/// mirrored, namespace-used or directory-sharing databases, so a failed request never leaves a
/// half-deleted state.
ClassMethod Delete(name As %String, deleteFile As %Boolean = 0, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if deleteFile {
        set directory = ##class(Config.Databases).GetDirectory(name)
        set reason = ""
        if directory = "" {
            set reason = "has no local directory (remote database?), there is no file to delete"
        } elseif $LISTFIND($LISTFROMSTRING("IRISAUDIT,IRISSYS,IRISLIB,IRISLOCALDATA,IRISTEMP,IRISMETRICS,IRISSECURITY"), name) {
            set reason = "is a system database"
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
    }
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

/// System Operations → Local Databases (operational view) — real portal keeps this separate from
/// the Configuration CRUD (same underlying Config.Databases/SYS.Database data, different actions:
/// mount/dismount instead of create/delete). Confirmed live via SYS.Database:MountDatabase/
/// DismountDatabase.
ClassMethod Mount(name As %String, readOnly As %Boolean = 0, Output sc As %Status) As %DynamicObject
{
    set directory = ##class(Config.Databases).GetDirectory(name)
    if (directory = "") {
        set sc = $$$ERROR($$$GeneralError, "Database not found or has no local directory (remote database?)")
        quit {"name": (name), "ok": 0}
    }
    set sc = ##class(SYS.Database).MountDatabase(directory, readOnly)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Dismount(name As %String, Output sc As %Status) As %DynamicObject
{
    set directory = ##class(Config.Databases).GetDirectory(name)
    if (directory = "") {
        set sc = $$$ERROR($$$GeneralError, "Database not found or has no local directory (remote database?)")
        quit {"name": (name), "ok": 0}
    }
    set sc = ##class(SYS.Database).DismountDatabase(directory)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
