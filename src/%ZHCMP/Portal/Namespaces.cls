/// System Administration → Configuration → Namespaces. Backed by %SYS.Namespace / Config.Namespaces,
/// the same classes doc/zIA.xml uses to back up/restore this category (confirmed live in Phase 0 —
/// Config.Namespaces.Create/Delete are inherited from Config.CommonMultipleMethods).
Class %ZHCMP.Portal.Namespaces Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Config.Namespaces", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute()
    while resultset.%Next() {
        do result.%Push({
            "name": (resultset.%Get("Namespace")),
            "globalsDatabase": (resultset.%Get("Globals")),
            "routinesDatabase": (resultset.%Get("Routines"))
        })
    }
    quit result
}

/// payload: {"name": "...", "globalsDatabase": "...", "routinesDatabase": "..." (optional),
///           "createDatabase": true (optional: create a new local database for it first, named globalsDatabase or, if empty,
///           like the namespace, in <mgr>/<name lowercase>/; routines default to it too)}
ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set name = payload.name, created = ""
    set globalsDb = payload.globalsDatabase, routinesDb = payload."routinesDatabase"
    if payload.createDatabase {
        set:(globalsDb = "") globalsDb = name
        if ##class(Config.Databases).Exists(globalsDb) {
            set sc = $$$ERROR($$$GeneralError, "A database named " _ globalsDb _ " already exists: untick 'Create a new local database' to use it")
            quit {"name": (name), "ok": false}
        }
        set dir = ##class(%File).NormalizeDirectory($ZCONVERT(globalsDb, "L"), ##class(%File).ManagerDirectory())
        set r = ##class(%ZHCMP.Portal.Databases).Create({"name": (globalsDb), "directory": (dir)}, .sc)
        quit:$$$ISERR(sc) {"name": (name), "ok": false}
        set created = globalsDb
    }
    if (globalsDb = "") {
        set sc = $$$ERROR($$$GeneralError, "Globals database is required (or tick 'Create a new local database')")
        quit {"name": (name), "ok": false}
    }
    set properties("Globals") = globalsDb
    set:(routinesDb '= "") properties("Routines") = routinesDb
    set sc = ##class(Config.Namespaces).Create(name, .properties)
    // the namespace failed: don't leave behind the database created just for it
    if $$$ISERR(sc) && (created '= "") do ##class(%ZHCMP.Portal.Databases).Delete(created, 1)
    quit {"name": (name), "ok": ($$$ISOK(sc)), "databaseCreated": (created)}
}

ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Config.Namespaces).Get(name, .props)
    quit:$$$ISERR(sc) {}
    quit {"name": (name), "globalsDatabase": (props("Globals")), "routinesDatabase": (props("Routines"))}
}

ClassMethod Modify(name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    kill properties
    set globalsDb = payload."globalsDatabase"
    if (globalsDb '= "") {
        set properties("Globals") = globalsDb
    }
    set routinesDb = payload."routinesDatabase"
    if (routinesDb '= "") {
        set properties("Routines") = routinesDb
    }
    set sc = ##class(Config.Namespaces).Modify(name, .properties)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

/// What "delete the namespace and everything linked" would remove, without touching anything: {"name",
/// "databases": [{"name","directory","role","action": "delete"|"keep","reason"}], "applications": [...], "roles": [...]}.
/// A database is kept when it is a system or mirrored one, still used by another namespace (default globals/routines
/// database or a mapping) or its directory is shared with another database entry.
ClassMethod Plan(name As %String, Output sc As %Status) As %DynamicObject
{
    set ns = $ZCONVERT(name, "U"), apps = [], roles = [], dbs = []
    set sc = ##class(Config.Namespaces).Get(name, .props)
    quit:$$$ISERR(sc) {}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM Security.Applications WHERE UPPER(NameSpace) = ?", ns)
    while rs.%Next() { do apps.%Push(rs.%Get("Name")) }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM Security.Roles WHERE Name %STARTSWITH '%EnsRole_'")
    // the part after %EnsRole_<kind>_ must be exactly this namespace (not one ending like it)
    while rs.%Next() { do:($ZCONVERT($PIECE(rs.%Get("Name"), "_", 3, *), "U") = ns) roles.%Push(rs.%Get("Name")) }
    kill seen
    for role = "globals", "routines" {
        set db = props($SELECT(role = "globals": "Globals", 1: "Routines"))
        continue:(db = "")||$DATA(seen(db))
        set seen(db) = "", dir = ##class(Config.Databases).GetDirectory(db), reason = "", others = ""
        // a remote (ECP) database: only the local definition ever goes, the data stays on the data server
        set remote = ##class(%ZHCMP.Portal.Databases).RemoteServer(db), chk = $SELECT(remote = "": dir, 1: "")
        kill nsp do ##class(Config.Namespaces).NamespacesByDB(db, .nsp)
        for i = 1:1:$LENGTH($GET(nsp), ",") {
            set n = $PIECE(nsp, ",", i)
            set:(n '= "")&&($ZCONVERT(n, "U") '= ns) others = others _ $SELECT(others '= "": ", ", 1: "") _ n
        }
        if ##class(%ZHCMP.Portal.Databases).IsSystem(db, chk) {
            set reason = "system database"
        } elseif (chk '= "") && ##class(SYS.Database).%ExistsId(chk) && ##class(SYS.Database).%OpenId(chk).Mirrored {
            set reason = "mirrored database, never deleted from here"
        } elseif others '= "" {
            set reason = "still used by namespace(s) " _ others
        } elseif remote = "" {
            kill syn do ##class(Config.Databases).SynonymDBs(db, .syn)
            set:($LENGTH($GET(syn), ",") > 1) reason = "its directory is shared with other database entries (" _ syn _ ")"
        }
        do dbs.%Push({"name": (db), "directory": (dir), "role": (role), "action": ($SELECT(reason = "": "delete", 1: "keep")), "reason": (reason), "server": (remote)})
    }
    quit {"name": (name), "databases": (dbs), "applications": (apps), "roles": (roles)}
}

/// Namespaces IRIS or HCMP itself depend on: never deleted from here.
ClassMethod IsSystem(name As %String) As %Boolean
{
    quit ($EXTRACT(name) = "%") || $LISTFIND($LISTFROMSTRING("HCMP,HSSYSLOCALTEMP,USER,HSLIB,HSCUSTOM,HSSYS,ENSLIB,DOCBOOK,SAMPLES"), $ZCONVERT(name, "U"))
}

/// removeDependents: also delete what IRIS leaves behind when a namespace goes - the web applications whose namespace it
/// is (e.g. /csp/healthshare/<ns>... created when interoperability was enabled) and the %EnsRole_<kind>_<NS> roles.
/// Done only after the namespace itself was deleted; what was removed (or failed) is returned.
/// linked (implies removeDependents): also delete the databases Plan lists with action "delete" (definition and file,
/// through Databases.Delete after a dismount: IRIS APIs only, never removing files).
ClassMethod Delete(name As %String, Output sc As %Status, removeDependents As %Boolean = 0, linked As %Boolean = 0) As %DynamicObject
{
    set ns = $ZCONVERT(name, "U")
    // HCMP's own namespace (removed only by its Uninstall), %ALL (carries its mappings) and the other system ones
    if ##class(%ZHCMP.Portal.Namespaces).IsSystem(name) {
        set sc = $$$ERROR($$$GeneralError, name _ " is a system or HCMP namespace and cannot be deleted here")
        quit {"name": (name), "ok": false}
    }
    set removeDependents = removeDependents || linked
    if removeDependents {
        set plan = ..Plan(name, .sc)
        quit:$$$ISERR(sc) {"name": (name), "ok": false}
    }
    set sc = ##class(Config.Namespaces).Delete(name)
    set result = {"name": (name), "ok": ($$$ISOK(sc))}
    quit:('removeDependents || $$$ISERR(sc)) result
    set removed = [], failed = []
    set apps = plan.applications, roles = plan.roles
    set it = apps.%GetIterator()
    while it.%GetNext(, .a) {
        set dsc = ##class(Security.Applications).Delete(a)
        if $$$ISOK(dsc) { do removed.%Push("web application " _ a) } else { do failed.%Push("web application " _ a _ ": " _ $SYSTEM.Status.GetErrorText(dsc)) }
    }
    set it = roles.%GetIterator()
    while it.%GetNext(, .r) {
        set dsc = ##class(Security.Roles).Delete(r)
        if $$$ISOK(dsc) { do removed.%Push("role " _ r) } else { do failed.%Push("role " _ r _ ": " _ $SYSTEM.Status.GetErrorText(dsc)) }
    }
    if linked {
        set it = plan.databases.%GetIterator()
        while it.%GetNext(, .d) {
            if d.action '= "delete" { do removed.%Push("database " _ d.name _ " kept (" _ d.reason _ ")") continue }
            // a remote database: definition only, never a dismount or a file delete (its directory is a path on the data server)
            if d.server '= "" {
                do ##class(%ZHCMP.Portal.Databases).Delete(d.name, 0, .dsc)
                if $$$ISOK(dsc) { do removed.%Push("remote database " _ d.name _ " (definition only, the data stays on " _ d.server _ ")") } else { do failed.%Push("database " _ d.name _ ": " _ $SYSTEM.Status.GetErrorText(dsc)) }
                continue
            }
            // a mounted database cannot be deleted: dismount it through the IRIS API first
            if d.directory '= "" do ##class(SYS.Database).DismountDatabase(d.directory)
            do ##class(%ZHCMP.Portal.Databases).Delete(d.name, 1, .dsc)
            if $$$ISOK(dsc) { do removed.%Push("database " _ d.name _ " (definition and file)") } else { do failed.%Push("database " _ d.name _ ": " _ $SYSTEM.Status.GetErrorText(dsc)) }
        }
    }
    if removed.%Size() do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "config", "namespace " _ name _ " deleted, with " _ removed.%Size() _ " linked object(s): " _ $EXTRACT(..Join(removed), 1, 900), "")
    do result.%Set("removed", removed), result.%Set("failed", failed)
    quit result
}

ClassMethod Join(arr As %DynamicArray) As %String [ Private ]
{
    set s = "", it = arr.%GetIterator()
    while it.%GetNext(, .v) { set s = s _ $SELECT(s '= "": ", ", 1: "") _ v }
    quit s
}

}
