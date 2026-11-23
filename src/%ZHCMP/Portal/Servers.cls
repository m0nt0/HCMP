/// Connectivity & Servers → Servers (SuperServer listener configurations — confirmed live via the
/// real portal's own %CSP.UI.Portal.Servers, which queries this exact class). Compound key
/// (Port, BindAddress), same query-param detail pattern as Applications since neither half alone
/// is unique and BindAddress can be empty.
Class %ZHCMP.Portal.Servers Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%PrepareClassQuery("Security.Servers", "List")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute()
    while rs.%Next() {
        do result.%Push({
            "port": (rs.%Get("Port")),
            "bindAddress": (rs.%Get("BindAddress")),
            "enabled": (rs.%Get("Enabled")),
            "systemDefault": (rs.%Get("SystemDefault"))
        })
    }
    quit result
}

ClassMethod Get(port As %String, bindAddress As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.Servers).Get(port, bindAddress, .props)
    quit:$$$ISERR(sc) {}
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set port = payload.Port
    set bindAddress = payload.BindAddress
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    kill props("Port"), props("BindAddress")
    set sc = ##class(Security.Servers).Create(port, bindAddress, .props)
    quit {"port": (port), "bindAddress": (bindAddress), "ok": ($$$ISOK(sc))}
}

ClassMethod Modify(port As %String, bindAddress As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    kill props("Port"), props("BindAddress")
    set sc = ##class(Security.Servers).Modify(+port, bindAddress, .props)
    quit {"port": (port), "bindAddress": (bindAddress), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(port As %String, bindAddress As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.Servers).Delete(port, bindAddress)
    quit {"port": (port), "bindAddress": (bindAddress), "ok": ($$$ISOK(sc))}
}

}
