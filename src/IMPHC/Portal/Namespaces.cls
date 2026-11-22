/// System Administration → Configuration → Namespaces. Backed by %SYS.Namespace / Config.Namespaces,
/// the same classes doc/zIA.xml uses to back up/restore this category (confirmed live in Phase 0 —
/// Config.Namespaces.Create/Delete are inherited from Config.CommonMultipleMethods).
Class IMPHC.Portal.Namespaces Extends %RegisteredObject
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

/// payload: {"name": "...", "globalsDatabase": "...", "routinesDatabase": "..." (optional)}
ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set name = payload.name
    set properties("Globals") = payload.globalsDatabase
    set routinesDb = payload."routinesDatabase"
    if (routinesDb '= "") {
        set properties("Routines") = routinesDb
    }
    set sc = ##class(Config.Namespaces).Create(name, .properties)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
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
