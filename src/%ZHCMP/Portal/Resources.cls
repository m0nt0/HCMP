/// Security → Resources. Backed by Security.Resources.
Class %ZHCMP.Portal.Resources Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Security.Resources", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute()
    while resultset.%Next() {
        do result.%Push({
            "name": (resultset.%Get("Name")),
            "description": (resultset.%Get("Description")),
            "publicPermission": (##class(%ZHCMP.Util.Compat).Col(resultset, "PublicPermissionLong", $ZSTRIP($REPLACE($REPLACE($REPLACE(resultset.%Get("PublicPermission"), "R", "READ,"), "W", "WRITE,"), "U", "USE,"), ">", ","))),
            "type": (resultset.%Get("ResourceType"))
        })
    }
    quit result
}

ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.Resources).Get(name, .props)
    quit:$$$ISERR(sc) {}
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

/// payload: Name, Description, PublicPermission (integer bitmask), Type (0=Resource,1=System,2=%Admin...).
ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    set sc = ##class(Security.Resources).CreateOne(.props)
    quit {"name": (payload.Name), "ok": ($$$ISOK(sc))}
}

ClassMethod Modify(name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    set props("Name") = name
    set sc = ##class(Security.Resources).ModifyOne(.props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.Resources).Delete(name)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
