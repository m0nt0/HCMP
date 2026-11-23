/// System Administration → Configuration → Namespace Mappings. One namespace at a time —
/// backed by Config.MapGlobals/MapRoutines/MapPackages, whose Create/Delete are inherited from
/// Config.CommonMapMethods (confirmed live: Create(Namespace,Name,.Properties),
/// Delete(Namespace,Name)) — the same classes doc/zIA.xml uses to back these up.
Class %ZHCMP.Portal.Mappings Extends %RegisteredObject
{

ClassMethod ListGlobals(namespace As %String) As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Config.MapGlobals", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute(namespace)
    while resultset.%Next() {
        do result.%Push({"name": (resultset.%Get("Name")), "database": (resultset.%Get("Database"))})
    }
    quit result
}

ClassMethod ListRoutines(namespace As %String) As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Config.MapRoutines", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute(namespace)
    while resultset.%Next() {
        do result.%Push({"name": (resultset.%Get("Name")), "database": (resultset.%Get("Database"))})
    }
    quit result
}

ClassMethod ListPackages(namespace As %String) As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Config.MapPackages", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute(namespace)
    while resultset.%Next() {
        do result.%Push({"name": (resultset.%Get("Name")), "database": (resultset.%Get("Database"))})
    }
    quit result
}

/// payload: {"namespace": "...", "type": "global"|"routine"|"package", "name": "...", "database": "..."}
ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set namespace = payload.namespace
    set name = payload.name
    set properties("Database") = payload.database
    set cls = ..ClassFor(payload.type)
    if (cls = "") {
        set sc = $$$ERROR($$$GeneralError, "Unknown mapping type: " _ payload.type)
        quit {"ok": false}
    }
    set sc = $CLASSMETHOD(cls, "Create", namespace, name, .properties)
    quit {"namespace": (namespace), "name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(type As %String, namespace As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    set cls = ..ClassFor(type)
    if (cls = "") {
        set sc = $$$ERROR($$$GeneralError, "Unknown mapping type: " _ type)
        quit {"ok": false}
    }
    set sc = $CLASSMETHOD(cls, "Delete", namespace, name)
    quit {"namespace": (namespace), "name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod ClassFor(type As %String) As %String [ Private ]
{
    quit $CASE(type, "global": "Config.MapGlobals", "routine": "Config.MapRoutines", "package": "Config.MapPackages", : "")
}

}
