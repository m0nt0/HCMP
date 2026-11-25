/// Security → Applications (Web/Client/Privileged-routine/DocDB — all share Security.Applications;
/// distinguish by the "type" field in the response). See doc/plan.md §6.
Class %ZHCMP.Portal.Applications Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Security.Applications", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute()
    while resultset.%Next() {
        do result.%Push({
            "name": (resultset.%Get("Name")),
            "namespace": (resultset.%Get("Namespace")),
            "enabled": (resultset.%Get("Enabled")),
            "type": (resultset.%Get("Type")),
            "dispatchClass": (resultset.%Get("Dispatch Class")),
            "isSystemApp": (resultset.%Get("IsSystemApp"))
        })
    }
    quit result
}

ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.Applications).Get(name, .props)
    quit:$$$ISERR(sc) {}
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

/// payload must include "Name" (the web app path, e.g. "/csp/myapp") plus properties such as
/// NameSpace, DispatchClass, Enabled, AutheEnabled — see Security.Applications' property list.
ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    set name = payload.Name
    kill props("Name")
    set sc = ..ApplyType(.props)
    quit:$$$ISERR(sc) {"name": (name), "ok": 0}
    set sc = ##class(Security.Applications).Create(name, .props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Modify(name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    kill props("Name")
    set sc = ..ApplyType(.props)
    quit:$$$ISERR(sc) {"name": (name), "ok": 0}
    set sc = ##class(Security.Applications).Modify(name, .props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

/// The stock portal's REST / CSP-ZEN choice (props("AppType")): normal clears DispatchClass,
/// REST requires one. Absent AppType leaves DispatchClass as sent.
ClassMethod ApplyType(ByRef props) As %Status [ Private ]
{
    set type = $get(props("AppType"))
    kill props("AppType")
    if type = "CSP" set props("DispatchClass") = ""
    if (type = "REST") && ($get(props("DispatchClass")) = "") quit $$$ERROR($$$GeneralError, "A REST application requires a Dispatch Class")
    quit $$$OK
}

ClassMethod Delete(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.Applications).Delete(name)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
