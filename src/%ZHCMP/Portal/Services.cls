/// Security → Services. Fixed set — you can enable/disable and configure the built-in services
/// (confirmed live: no Create/Delete on Security.Services, only Get/Modify) but not add new ones.
/// Includes %Service_Mirror, relevant again once mirror-sync work (doc/plan.md M4+) resumes.
Class %ZHCMP.Portal.Services Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Security.Services", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute()
    while resultset.%Next() {
        do result.%Push({
            "name": (resultset.%Get("Name")),
            "enabled": (resultset.%Get("Enabled")),
            "public": (resultset.%Get("Public")),
            "description": (resultset.%Get("Description"))
        })
    }
    quit result
}

ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.Services).Get(name, .props)
    quit:$$$ISERR(sc) {}
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

ClassMethod Modify(name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    set sc = ##class(Security.Services).Modify(name, .props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
