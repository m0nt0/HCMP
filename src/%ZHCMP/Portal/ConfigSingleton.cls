/// System Administration / Configuration — the singleton, CPF-file-backed `Config.*` areas
/// (confirmed live every one of these shares the exact same `Get(&Properties)`/
/// `Modify(&Properties)` shape as `Security.System`/`%ZHCMP.Portal.SecuritySettings`, just against
/// a different CPF section — one generic wrapper instead of six near-identical classes).
/// `area` is dispatched via `$CLASSMETHOD` onto `Config.<area>`, so it's strictly whitelisted here
/// against a fixed list — never built from unchecked request input beyond picking from that list.
Class %ZHCMP.Portal.ConfigSingleton Extends %RegisteredObject
{

/// Startup = Memory and Startup, Miscellaneous = the "Advanced" settings bucket the real portal
/// exposes under that name.
ClassMethod AllowedAreas() As %String
{
    quit "Startup,ECP,Journal,Cluster,Miscellaneous,Telnet"
}

ClassMethod Get(area As %String, Output sc As %Status) As %DynamicObject
{
    if (","_..AllowedAreas()_",") '[ (","_area_",") {
        set sc = $$$ERROR($$$GeneralError, "Unknown configuration area")
        quit {}
    }
    set sc = $CLASSMETHOD("Config."_area, "Get", .props)
    quit:$$$ISERR(sc) {}
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

ClassMethod Modify(area As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    if (","_..AllowedAreas()_",") '[ (","_area_",") {
        set sc = $$$ERROR($$$GeneralError, "Unknown configuration area")
        quit {"area": (area), "ok": 0}
    }
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    set sc = $CLASSMETHOD("Config."_area, "Modify", .props)
    quit {"area": (area), "ok": ($$$ISOK(sc))}
}

}
