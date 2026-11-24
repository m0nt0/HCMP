/// Interoperability -> Productions: status list, Start/Stop/Update/Recover and the (read-only) production configuration
/// (Ens.Director / Ens.Config.Production, as EnsPortal.Productions and EnsPortal.ProductionConfig do). Phase 1 of M18.
/// Start/Stop/Update/Recover can take a long time, so they run in a JOB and the caller polls the list (state + lastAction).
Class %ZHCMP.Portal.Interop.Productions Extends %RegisteredObject
{

/// Progress/result of the last action per namespace; IRISTEMP is shared by all namespaces and cleared at restart.
Parameter Temp = "^IRIS.Temp.HCMPInterop";

/// Every production class of the namespace with its state; the namespace's current one first-class via "current".
ClassMethod List(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    set current = ##class(%ZHCMP.Portal.Interop.Util).CurrentProduction(ns)
    set last = $GET(@..#Temp@(ns))
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Ens.Config.Production", "ProductionStatus")
    quit:$$$ISERR(sc) result
    set rs = statement.%Execute()
    while rs.%Next() {
        set name = rs.%Get("Production"), state = rs.%Get("Status"), needs = 0, reason = ""
        if (state = "Running") || (state = "Troubled") {
            try { set needs = +##class(Ens.Director).ProductionNeedsUpdate(.reason, 1) } catch { set needs = 0 }
        }
        do result.%Push({
            "name": (name), "state": (state), "stateCode": (+rs.%Get("StatusEnum")),
            "current": ((name = current) + 0), "needsUpdate": (needs), "updateReason": (reason),
            "lastStart": (##class(%ZHCMP.Portal.Interop.Util).Iso(rs.%Get("LastStartTime"))),
            "lastStop": (##class(%ZHCMP.Portal.Interop.Util).Iso(rs.%Get("LastStopTime"))),
            "action": (..ActionInfo(ns, name))
        })
    }
    quit result
}

/// New, empty production class (Ens.Production subclass with an empty ProductionDefinition), compiled; items are added
/// afterwards like in any production. body: {name: "Package.Name", description?}.
ClassMethod Create(ns As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set name = body.%Get("name")
    if '##class(%ZHCMP.Portal.Interop.Defs).ValidName(name) {
        set sc = $$$ERROR($$$GeneralError, "Invalid class name (use package.Name, letters and digits): " _ name)
        quit {}
    }
    if ##class(%Dictionary.ClassDefinition).%ExistsId(name) || ##class(%Dictionary.CompiledClass).%ExistsId(name) {
        set sc = $$$ERROR($$$GeneralError, "Class already exists: " _ name)
        quit {}
    }
    set cls = ##class(%Dictionary.ClassDefinition).%New(name)
    set cls.Super = "Ens.Production", cls.ProcedureBlock = 1
    set xd = ##class(%Dictionary.XDataDefinition).%New()
    set xd.Name = "ProductionDefinition"
    do xd.Data.Write("<Production Name=""" _ name _ """ LogGeneralTraceEvents=""false"">" _ $CHAR(10)
        _ "  <Description>" _ $ZCONVERT(body.%Get("description"), "O", "XML") _ "</Description>" _ $CHAR(10)
        _ "  <ActorPoolSize>2</ActorPoolSize>" _ $CHAR(10) _ "</Production>")
    do cls.XDatas.Insert(xd)
    set result = ##class(%ZHCMP.Portal.Interop.Defs).Finish(name, "", cls.%Save())
    if 'result.compiled { set sc = $$$ERROR($$$GeneralError, "Production not created: " _ result.errors.%Get(0)) quit {} }
    do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "interop", "production " _ name _ " created in " _ ns, ns)
    do result.%Set("name", name)
    quit result
}

/// {action, state: running|done|error, message, time} of the last action on this production, or "" when none is recorded.
ClassMethod ActionInfo(ns As %String, name As %String) As %DynamicObject
{
    set d = $GET(@..#Temp@(ns, name))
    quit:(d = "") {}
    quit {"action": ($LG(d, 1)), "state": ($LG(d, 2)), "message": ($LG(d, 3)), "time": ($LG(d, 4))}
}

/// action = start|stop|update|recover. Validates the transition, then runs it in a background job (202; poll List).
ClassMethod Action(ns As %String, name As %String, action As %String, timeout As %Integer = 10, force As %Boolean = 0, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Util).CheckProduction(name, .sc) {}
    set sc = $$$OK
    if $LISTFIND($LB("start", "stop", "update", "recover"), action) = 0 {
        set sc = $$$ERROR($$$GeneralError, "Unknown production action: " _ action)
        quit {}
    }
    set sc = ##class(Ens.Director).GetProductionStatus(.running, .code, 2, 1)
    set code = $GET(code), running = $GET(running)
    set isThis = (running = name), stateText = ##class(Ens.Config.Production).ProductionStateToText(code, 0)
    // codes: Running=1 Stopped=2 Suspended=3 Troubled=4; a namespace runs one production at a time
    // a Suspended production (stopped with queued messages kept) is resumed by Start
    if (action = "start") && (running '= "") && (code '= 2) && ((code '= 3) || 'isThis) {
        set sc = $$$ERROR($$$GeneralError, "Production " _ running _ " is " _ stateText _ " in " _ ns _ "; stop it first")
    } elseif (action '= "start") && ('isThis || (code = 2) || (code = 3)) {
        set sc = $$$ERROR($$$GeneralError, "Production " _ name _ " is not running (state " _ stateText _ ")")
    } elseif (action = "update") && (code '= 1) {
        set sc = $$$ERROR($$$GeneralError, "Only a running production can be updated (state " _ stateText _ ")")
    } elseif (action = "recover") && (code '= 4) {
        set sc = $$$ERROR($$$GeneralError, "Only a troubled production can be recovered (state " _ stateText _ ")")
    }
    quit:$$$ISERR(sc) {}
    if $LG($GET(@..#Temp@(ns, name)), 2) = "running" {
        set sc = $$$ERROR($$$GeneralError, "Another action (" _ $LG(@..#Temp@(ns, name), 1) _ ") on " _ name _ " is still running")
        quit {}
    }
    set @..#Temp@(ns, name) = $LB(action, "running", "", ..Now())
    set @..#Temp@(ns) = name
    job ##class(%ZHCMP.Portal.Interop.Productions).Run(ns, name, action, +timeout, +force)::5
    if '$TEST {
        set @..#Temp@(ns, name) = $LB(action, "error", "Could not start the background job", ..Now())
        set sc = $$$ERROR($$$GeneralError, "Could not start the background job")
        quit {}
    }
    quit {"accepted": 1, "action": (action), "production": (name)}
}

ClassMethod Now() As %String
{
    quit ##class(%ZHCMP.Portal.Interop.Util).Iso($ZDATETIME($ZTIMESTAMP, 3, 1, 3))
}

/// Background worker of Action.
ClassMethod Run(ns As %String, name As %String, action As %String, timeout As %Integer, force As %Boolean)
{
    set $NAMESPACE = ns
    try {
        if action = "start" {
            set sc = ##class(Ens.Director).StartProduction(name)
        } elseif action = "stop" {
            set sc = ##class(Ens.Director).StopProduction(timeout, force)
        } elseif action = "update" {
            set sc = ##class(Ens.Director).UpdateProduction(timeout, force)
        } else {
            set sc = ##class(Ens.Director).RecoverProduction()
        }
    } catch e {
        set sc = e.AsStatus()
    }
    set @..#Temp@(ns, name) = $LB(action, $SELECT($$$ISOK(sc): "done", 1: "error"), $SELECT($$$ISOK(sc): "", 1: $SYSTEM.Status.GetErrorText(sc)), ..Now())
}

/// Production configuration: production settings + every item with type, enabled, status, adapter, pool size, queue and the
/// settings that are configured on it (overrides of the host/adapter defaults, as stored in the production class).
ClassMethod Items(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Util).CheckProduction(name, .sc) {}
    set prod = ##class(Ens.Config.Production).%OpenId(name, , .sc)
    quit:$$$ISERR(sc) {}
    set sc = ##class(Ens.Director).GetProductionStatus(.running, .code, 2, 1)
    set runningThis = ($GET(running) = name) && ($GET(code) = 1)
    // runtime: jobs and queue lengths by item name
    if runningThis {
        kill jobs
        set statement = ##class(%SQL.Statement).%New()
        do statement.%PrepareClassQuery("Ens.Job", "Enumerate")
        set rs = statement.%Execute()
        while rs.%Next() { set jobs(rs.%Get("ConfigName")) = $GET(jobs(rs.%Get("ConfigName"))) + 1 }
        set statement = ##class(%SQL.Statement).%New()
        do statement.%PrepareClassQuery("Ens.Queue", "Enumerate")
        set rs = statement.%Execute()
        while rs.%Next() { set queues(rs.%Get("Name")) = rs.%Get("Count") }
    }
    set items = []
    for i = 1:1:prod.Items.Count() {
        set item = prod.Items.GetAt(i), iname = item.Name
        set type = $CASE(item.BusinessType(), 1: "service", 2: "process", 3: "operation", : "other")
        set adapter = ""
        try { set adapter = $PARAMETER(item.ClassName, "ADAPTER") } catch { }
        set settings = []
        for s = 1:1:item.Settings.Count() {
            set o = item.Settings.GetAt(s)
            do settings.%Push({"target": (o.Target), "name": (o.Name), "value": (o.Value)})
        }
        set status = $SELECT('item.Enabled: "disabled", 'runningThis: "stopped", $GET(jobs(iname)) > 0: "running", 1: "inactive")
        do items.%Push({
            "name": (iname), "className": (item.ClassName), "type": (type), "category": (item.Category),
            "comment": (item.Comment), "enabled": (''item.Enabled), "status": (status), "adapter": (adapter),
            "poolSize": (item.PoolSize), "jobs": (+$GET(jobs(iname))), "queue": (+$GET(queues(iname))),
            "foreground": (''item.Foreground), "schedule": (item.Schedule), "inactivityTimeout": (item.InactivityTimeout),
            "alertGroups": (item.AlertGroups), "settings": (settings)
        })
    }
    set pset = []
    for s = 1:1:prod.Settings.Count() {
        set o = prod.Settings.GetAt(s)
        do pset.%Push({"target": (o.Target), "name": (o.Name), "value": (o.Value)})
    }
    quit {
        "name": (name), "description": (prod.Description), "actorPoolSize": (prod.ActorPoolSize),
        "running": (runningThis), "items": (items), "settings": (pset)
    }
}

/// Enable/disable one item; a running production is updated by Ens.Director (can take a moment).
ClassMethod SetItemEnabled(ns As %String, name As %String, item As %String, enabled As %Boolean, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    quit:'##class(%ZHCMP.Portal.Interop.Util).CheckProduction(name, .sc) {}
    set prod = ##class(Ens.Config.Production).%OpenId(name, , .sc)
    quit:$$$ISERR(sc) {}
    set found = 0
    for i = 1:1:prod.Items.Count() {
        if prod.Items.GetAt(i).Name = item set found = 1 quit
    }
    if 'found {
        set sc = $$$ERROR($$$GeneralError, "Production item not found: " _ item)
        quit {}
    }
    // Ens.Director logs progress to the current device: send it to the null device so it cannot end up in the JSON response
    set old = $IO, null = $SELECT($ZVERSION [ "Windows": "NUL", 1: "/dev/null")
    open null:"NW"
    use null
    try { set sc = ##class(Ens.Director).EnableConfigItem(item, +enabled, 1) } catch e { set sc = e.AsStatus() }
    use old
    close null
    quit {"item": (item), "enabled": (''enabled)}
}

}
