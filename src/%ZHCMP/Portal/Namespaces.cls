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

ClassMethod Delete(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Config.Namespaces).Delete(name)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
