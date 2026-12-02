/// System Operations → Task Manager. Full CRUD, with the same "form changes per task type"
/// behavior as the stock Management Portal — confirmed live how that actually works under the
/// hood: %SYS.Task (the persistent scheduling row, %SYS.TaskSuper) and %SYS.Task.<Type> (e.g.
/// %SYS.Task.PurgeAudit, a plain %RegisteredObject holding just that type's own properties) are
/// two separate objects bridged by %SYS.TaskSuper:AssignSettings(def) on save and
/// task:GetSettings(.list) on read, which returns a flat $ListBuild of alternating
/// property-name/value pairs for whatever properties that specific TaskClass declares. This
/// class stays fully generic over TaskClass — no per-type code — using $CLASSMETHOD/$PROPERTY
/// indirection driven by ListTypes()/GetTypeSchema(), which the frontend uses to render the
/// right fields for whichever type is selected.
Class %ZHCMP.Portal.Tasks Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("%SYS.Task", "TaskList")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute()
    while resultset.%Next() {
        do result.%Push({
            "id": (resultset.%Get("ID")),
            "name": (resultset.%Get("Task Name")),
            "type": (resultset.%Get("Task Type")),
            "namespace": (resultset.%Get("Namespace")),
            "suspended": (resultset.%Get("Suspended")),
            "lastFinished": (resultset.%Get("Last Finished")),
            "nextScheduled": (resultset.%Get("Next Scheduled"))
        })
    }
    quit result
}

/// Every concrete task type (%SYS.Task.Definition subclass) — what populates the "Task Type"
/// dropdown. Confirmed live: 29 built-in types on this instance (PurgeAudit, RunLegacyTask,
/// IntegrityCheck, BackupFullDatabaseList, ...), each with its own property set.
ClassMethod ListTypes() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%Prepare("SELECT Name FROM %Dictionary.ClassDefinition WHERE Name %STARTSWITH '%SYS.Task.' AND Name <> '%SYS.Task.Definition' ORDER BY Name")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute()
    while resultset.%Next() {
        do result.%Push(resultset.%Get("Name"))
    }
    quit result
}

/// The property schema (name + IRIS type) for one task type's own settings — what the frontend
/// renders as the dynamic, type-specific part of the form. E.g. %SYS.Task.PurgeAudit -> just
/// KeepDays:%Integer; %SYS.Task.IntegrityCheck -> Directory/Filename/KeepDays.
ClassMethod GetTypeSchema(taskClass As %String) As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%Prepare("SELECT Name,Type FROM %Dictionary.PropertyDefinition WHERE parent=? ORDER BY Name")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute(taskClass)
    while resultset.%Next() {
        do result.%Push({"name": (resultset.%Get("Name")), "type": (resultset.%Get("Type"))})
    }
    quit result
}

ClassMethod Get(id As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    set task = ##class(%SYS.Task).%OpenId(id, , .sc)
    quit:$$$ISERR(sc) {}

    do task.GetSettings(.settingsList)
    set typeSettings = {}
    set ptr = 0
    while $LISTNEXT(settingsList, ptr, name) {
        quit:'$LISTNEXT(settingsList, ptr, value)
        do typeSettings.%Set(name, value)
    }

    quit {
        "id": (id),
        "name": (task.Name),
        "namespace": (task.NameSpace),
        "description": (task.Description),
        "taskClass": (task.TaskClass),
        "runAsUser": (task.RunAsUser),
        "suspended": (task.Suspended),
        "timePeriod": (task.TimePeriod),
        "timePeriodEvery": (task.TimePeriodEvery),
        "timePeriodDay": (task.TimePeriodDay),
        "dailyFrequency": (task.DailyFrequency),
        "dailyFrequencyTime": (task.DailyFrequencyTime),
        "dailyIncrement": (task.DailyIncrement),
        "dailyStartTime": (..TimeToString(task.DailyStartTime)),
        "dailyEndTime": (..TimeToString(task.DailyEndTime)),
        "startDate": (..DateToString(task.StartDate)),
        "endDate": (..DateToString(task.EndDate)),
        "typeSettings": (typeSettings)
    }
}

/// payload: {name, namespace, description, taskClass, runAsUser, suspended, timePeriod,
/// timePeriodEvery, timePeriodDay, dailyFrequency, dailyFrequencyTime, dailyIncrement,
/// dailyStartTime ("HH:MM" or "HH:MM:SS"), dailyEndTime, startDate ("YYYY-MM-DD"), endDate,
/// typeSettings: {<type-specific fields>}}
ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set task = ##class(%SYS.Task).%New()
    set sc = ..ApplyCommon(task, payload)
    quit:$$$ISERR(sc) {"ok": false, "error": ($SYSTEM.Status.GetErrorText(sc))}
    do ..ApplyTypeSettings(task, payload)
    set sc = task.%Save()
    quit {"id": (task.%Id()), "ok": ($$$ISOK(sc)), "error": ($SELECT($$$ISERR(sc):$SYSTEM.Status.GetErrorText(sc), 1:""))}
}

ClassMethod Modify(id As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set task = ##class(%SYS.Task).%OpenId(id, , .sc)
    quit:$$$ISERR(sc) {"ok": false}
    set sc = ..ApplyCommon(task, payload)
    quit:$$$ISERR(sc) {"ok": false, "error": ($SYSTEM.Status.GetErrorText(sc))}
    do ..ApplyTypeSettings(task, payload)
    set sc = task.%Save()
    quit {"id": (id), "ok": ($$$ISOK(sc)), "error": ($SELECT($$$ISERR(sc):$SYSTEM.Status.GetErrorText(sc), 1:""))}
}

ClassMethod Delete(id As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(%SYS.Task).%DeleteId(id)
    quit {"id": (id), "ok": ($$$ISOK(sc))}
}

/// Run now (the portal's "Run"): queues the task for immediate execution by the task manager.
ClassMethod Run(id As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(%SYS.Task).RunNow(id)
    quit {"id": (id), "ok": ($$$ISOK(sc)), "error": ($SELECT($$$ISERR(sc):$SYSTEM.Status.GetErrorText(sc), 1:""))}
}

ClassMethod ApplyCommon(task As %SYS.Task, payload As %DynamicObject) As %Status [ Private ]
{
    set task.Name = payload.name
    set task.NameSpace = payload.namespace
    set task.Description = payload."description"
    set task.TaskClass = payload.taskClass
    set task.RunAsUser = payload."runAsUser"
    set task.Suspended = $SELECT(payload."suspended": 1, 1: 0)

    set task.TimePeriod = payload."timePeriod"
    set task.TimePeriodEvery = payload."timePeriodEvery"
    set task.TimePeriodDay = payload."timePeriodDay"
    set task.DailyFrequency = payload."dailyFrequency"
    set task.DailyFrequencyTime = payload."dailyFrequencyTime"
    set task.DailyIncrement = payload."dailyIncrement"

    set startTime = payload."dailyStartTime"
    if (startTime '= "") {
        set task.DailyStartTime = ..StringToTime(startTime)
    }
    set endTime = payload."dailyEndTime"
    if (endTime '= "") {
        set task.DailyEndTime = ..StringToTime(endTime)
    }

    set startDate = payload."startDate"
    if (startDate '= "") {
        set task.StartDate = $ZDATEH(startDate, 3)
    }
    set endDate = payload."endDate"
    if (endDate '= "") {
        set task.EndDate = $ZDATEH(endDate, 3)
    }

    quit $$$OK
}

ClassMethod ApplyTypeSettings(task As %SYS.Task, payload As %DynamicObject) [ Private ]
{
    set def = $CLASSMETHOD(payload.taskClass, "%New")
    set typeSettings = payload."typeSettings"
    if $ISOBJECT(typeSettings) {
        set iter = typeSettings.%GetIterator()
        while iter.%GetNext(.key, .value) {
            try {
                set $PROPERTY(def, key) = value
            } catch {}
        }
    }
    do task.AssignSettings(def)
}

ClassMethod StringToTime(s As %String) As %Integer [ Private ]
{
    if ($LENGTH(s, ":") = 2) {
        set s = s _ ":00"
    }
    quit $ZTIMEH(s)
}

ClassMethod TimeToString(t As %Integer) As %String [ Private ]
{
    quit $SELECT(t = "": "", 1: $ZTIME(t))
}

ClassMethod DateToString(d As %Integer) As %String [ Private ]
{
    quit $SELECT(d = "": "", 1: $ZDATE(d, 3))
}

}
