/// Security → Users. Backed by Security.Users, confirmed live: CreateOne/ModifyOne's array keys
/// match Create()'s formal parameter names (Name, Password, Roles, FullName, Enabled, Comment, ...).
Class %ZHCMP.Portal.Users Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Security.Users", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute()
    while resultset.%Next() {
        do result.%Push({
            "name": (resultset.%Get("Name")),
            "enabled": (resultset.%Get("Enabled")),
            "roles": (resultset.%Get("Roles")),
            "lastLoginTime": (resultset.%Get("LastLoginTime"))
        })
    }
    quit result
}

ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.Users).Get(name, .props)
    quit:$$$ISERR(sc) {}
    kill props("Password"), props("Salt"), props("LegacyPassword"), props("HOTPKey")
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

/// payload must include "Name"; typically also Password, Roles (comma-separated), FullName, Enabled, Comment.
ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    set sc = ##class(Security.Users).CreateOne(.props)
    quit {"name": (payload.Name), "ok": ($$$ISOK(sc))}
}

ClassMethod Modify(name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    set props("Name") = name
    set sc = ##class(Security.Users).ModifyOne(.props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.Users).Delete(name)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
