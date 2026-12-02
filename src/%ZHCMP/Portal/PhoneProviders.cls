/// Security → Two-Factor Phone Providers. Backed by %SYS.PhoneProviders (the SMS-gateway list used
/// for SMS-based two-factor auth). Full CRUD — confirmed live it's a plain %Persistent class with a
/// real Create, unlike Services/Events which are fixed sets.
Class %ZHCMP.Portal.PhoneProviders Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%Prepare("SELECT Name,SMSGateway FROM %SYS.PhoneProviders ORDER BY Name")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute()
    while rs.%Next() {
        do result.%Push({"name": (rs.%Get("Name")), "smsGateway": (rs.%Get("SMSGateway"))})
    }
    quit result
}

ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(%SYS.PhoneProviders).Get(name, .props)
    quit:$$$ISERR(sc) {}
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    set name = payload.Name
    kill props("Name")
    set sc = ##class(%SYS.PhoneProviders).Create(name, .props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Modify(name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    kill props("Name")
    set sc = ##class(%SYS.PhoneProviders).Modify(name, .props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(%SYS.PhoneProviders).Delete(name)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
