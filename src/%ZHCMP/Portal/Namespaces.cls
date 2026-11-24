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

/// removeDependents: also delete what IRIS leaves behind when a namespace goes - the web applications whose namespace it
/// is (e.g. /csp/healthshare/<ns>... created when interoperability was enabled) and the %EnsRole_<kind>_<NS> roles.
/// Done only after the namespace itself was deleted; what was removed (or failed) is returned.
ClassMethod Delete(name As %String, Output sc As %Status, removeDependents As %Boolean = 0) As %DynamicObject
{
    set ns = $ZCONVERT(name, "U"), apps = [], roles = []
    // HCMP's own namespace (removed only by its Uninstall) and the %ALL pseudo-namespace that carries its mappings
    if (ns = "HCMP") || (ns = "%ALL") {
        set sc = $$$ERROR($$$GeneralError, name _ " belongs to HCMP: it is removed only by uninstalling HCMP")
        quit {"name": (name), "ok": false}
    }
    if removeDependents {
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM Security.Applications WHERE UPPER(NameSpace) = ?", ns)
        while rs.%Next() { do apps.%Push(rs.%Get("Name")) }
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM Security.Roles WHERE Name %STARTSWITH '%EnsRole_'")
        // the part after %EnsRole_<kind>_ must be exactly this namespace (not one ending like it)
        while rs.%Next() { do:($ZCONVERT($PIECE(rs.%Get("Name"), "_", 3, *), "U") = ns) roles.%Push(rs.%Get("Name")) }
    }
    set sc = ##class(Config.Namespaces).Delete(name)
    set result = {"name": (name), "ok": ($$$ISOK(sc))}
    quit:('removeDependents || $$$ISERR(sc)) result
    set removed = [], failed = []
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
    if removed.%Size() do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "config", "namespace " _ name _ " deleted, with " _ removed.%Size() _ " dependent object(s): " _ $EXTRACT(..Join(removed), 1, 900), "")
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
