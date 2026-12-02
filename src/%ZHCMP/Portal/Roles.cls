/// Security → Roles. Backed by Security.Roles.
Class %ZHCMP.Portal.Roles Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Security.Roles", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute()
    while resultset.%Next() {
        do result.%Push({
            "name": (resultset.%Get("Name")),
            "description": (resultset.%Get("Description")),
            "grantedRoles": (resultset.%Get("GrantedRoles")),
            "canBeEdited": (resultset.%Get("CanBeEdited"))
        })
    }
    quit result
}

ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.Roles).Get(name, .props)
    quit:$$$ISERR(sc) {}
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

/// payload: Name, Description, Resources (comma-separated "Resource:Permission" list), GrantedRoles.
ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    set sc = ##class(Security.Roles).CreateOne(.props)
    quit {"name": (payload.Name), "ok": ($$$ISOK(sc))}
}

ClassMethod Modify(name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    set props("Name") = name
    set sc = ##class(Security.Roles).ModifyOne(.props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.Roles).Delete(name)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
