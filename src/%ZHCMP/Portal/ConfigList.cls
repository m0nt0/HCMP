/// System Administration / Configuration — the keyed, CPF-file-backed `Config.*` list areas
/// (confirmed live every one shares the same `ListExecute/Fetch` (row 1 = Name) +
/// `Create/Get/Modify/Delete(Name,&Properties)` shape — one generic wrapper instead of five
/// near-identical classes). `area` is strictly whitelisted and dispatched via `$CLASSMETHOD` onto
/// `Config.<area>`, same reasoning as %ZHCMP.Portal.ConfigSingleton.
Class %ZHCMP.Portal.ConfigList Extends %RegisteredObject
{

/// ECPServers = ECP App/Data servers, Gateways = External Language Servers, MagTapes = magnetic
/// tape devices, WorkQueues = Work Queue Manager queues, Devices = the "Devices" additional
/// settings area, NLS.Locales = National Language Support locales (confirmed live it's the exact
/// same List/Create/Get/Modify/Delete shape as every other area here).
ClassMethod AllowedAreas() As %String
{
    quit "ECPServers,Gateways,MagTapes,WorkQueues,Devices,NLS.Locales"
}

ClassMethod List(area As %String) As %DynamicArray
{
    set result = []
    if (","_..AllowedAreas()_",") '[ (","_area_",") quit result
    set sc = $CLASSMETHOD("Config."_area, "ListExecute", .qh, "*")
    quit:$$$ISERR(sc) result
    for {
        do $CLASSMETHOD("Config."_area, "ListFetch", .qh, .row, .atEnd)
        quit:atEnd
        set item = {"name": ($LIST(row, 1))}
        // External Language Servers: running state ($system.external, as the stock portal)
        if (area = "Gateways") set item.running = ..Running($LIST(row, 1))
        do result.%Push(item)
    }
    quit result
}

ClassMethod Running(name As %String) As %Boolean
{
    quit ''$system.external.isServerRunning(name)
}

/// action: "start" | "stop" on an existing External Language Server.
ClassMethod Control(name As %String, action As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if '##class(Config.Gateways).Exists(name) {
        set sc = $$$ERROR($$$GeneralError, "External Language Server not found")
        quit {"name": (name), "ok": 0}
    }
    set ok = $CASE(action, "start": $system.external.startServer(name), : $system.external.stopServer(name))
    if 'ok set sc = $$$ERROR($$$GeneralError, "Could not " _ action _ " " _ name)
    quit {"name": (name), "ok": (''ok), "running": (..Running(name))}
}

ClassMethod Get(area As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    if (","_..AllowedAreas()_",") '[ (","_area_",") {
        set sc = $$$ERROR($$$GeneralError, "Unknown configuration area")
        quit {}
    }
    set sc = $CLASSMETHOD("Config."_area, "Get", name, .props)
    quit:$$$ISERR(sc) {}
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

/// Confirmed live: these classes' generic `Create` (`Config.CommonMultipleMethods`) throws an
/// `<UNDEFINED>` error — not a friendly "field required" one — for any settable property the
/// caller's Properties array doesn't mention, rather than defaulting it. So every property not in
/// the payload gets a type-appropriate default (0 for Integer/Boolean, "" for everything else)
/// filled in here first.
ClassMethod Create(area As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    if (","_..AllowedAreas()_",") '[ (","_area_",") {
        set sc = $$$ERROR($$$GeneralError, "Unknown configuration area")
        quit {"ok": 0}
    }
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    set name = payload.Name
    kill props("Name")

    set stmt = ##class(%SQL.Statement).%New()
    do stmt.%Prepare("SELECT Name,Type FROM %Dictionary.CompiledProperty WHERE parent = ?")
    set rs = stmt.%Execute("Config."_area)
    while rs.%Next() {
        set pname = rs.%Get("Name")
        if (pname '= "Name") && ('$D(props(pname))) {
            set ptype = rs.%Get("Type")
            set props(pname) = $CASE(ptype, "%Library.Boolean": 0, "%Library.Integer": 0, : "")
        }
    }

    set sc = $CLASSMETHOD("Config."_area, "Create", name, .props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Modify(area As %String, name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    if (","_..AllowedAreas()_",") '[ (","_area_",") {
        set sc = $$$ERROR($$$GeneralError, "Unknown configuration area")
        quit {"name": (name), "ok": 0}
    }
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    kill props("Name")
    set sc = $CLASSMETHOD("Config."_area, "Modify", name, .props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(area As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    if (","_..AllowedAreas()_",") '[ (","_area_",") {
        set sc = $$$ERROR($$$GeneralError, "Unknown configuration area")
        quit {"name": (name), "ok": 0}
    }
    set sc = $CLASSMETHOD("Config."_area, "Delete", name)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}
