/// Interoperability -> Workflow (EnsLib.Workflow.*), M18 phase 5. Configuration (HCMP_Config): roles, users, role membership and tasks
/// (list, create a task for a role, delete). Worklist (HCMP_Operate): the tasks of a workflow user and take / release / complete.
/// Tasks normally come from business processes; creating one here is for operators and tests. Errors containing "not found" -> 404.
Class %ZHCMP.Portal.Interop.Workflow Extends %RegisteredObject
{

ClassMethod Roles(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name, Description, Capacity FROM EnsLib_Workflow.RoleDefinition ORDER BY Name")
    while rs.%Next() {
        set members = []
        set m = ##class(%SQL.Statement).%ExecDirect(, "SELECT UserName, Ranking, Title FROM EnsLib_Workflow.RoleMembership WHERE RoleName = ? ORDER BY Ranking, UserName", rs.%Get("Name"))
        while m.%Next() { do members.%Push({"user": (m.%Get("UserName")), "ranking": (m.%Get("Ranking")), "title": (m.%Get("Title"))}) }
        do result.%Push({"name": (rs.%Get("Name")), "description": (rs.%Get("Description")), "capacity": (rs.%Get("Capacity")), "members": (members)})
    }
    quit result
}

ClassMethod Id(table As %String, name As %String) As %String [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM EnsLib_Workflow." _ table _ " WHERE Name = ?", name)
    quit $SELECT(rs.%Next(): rs.%Get("ID"), 1: "")
}

/// name "" = create (body.name); body: description, capacity.
ClassMethod RoleSave(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if name = "" {
        set name = $ZSTRIP(body.%Get("name"), "<>W")
        if name = "" { set sc = $$$ERROR($$$GeneralError, "A role name is required") quit {} }
        if ..Id("RoleDefinition", name) '= "" { set sc = $$$ERROR($$$GeneralError, "Role " _ name _ " already exists") quit {} }
        set r = ##class(EnsLib.Workflow.RoleDefinition).%New()
        set r.Name = name
    } else {
        set id = ..Id("RoleDefinition", name)
        if id = "" { set sc = $$$ERROR($$$GeneralError, "Workflow role not found: " _ name) quit {} }
        set r = ##class(EnsLib.Workflow.RoleDefinition).%OpenId(id)
    }
    if body.%IsDefined("description") set r.Description = body.%Get("description")
    if body.%IsDefined("capacity") set r.Capacity = +body.%Get("capacity")
    set sc = r.%Save()
    quit:$$$ISERR(sc) {}
    quit {"name": (name)}
}

ClassMethod RoleDelete(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set id = ..Id("RoleDefinition", name)
    if id = "" { set sc = $$$ERROR($$$GeneralError, "Workflow role not found: " _ name) quit {} }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) FROM EnsLib_Workflow.TaskResponse WHERE TaskStatus_RoleName = ? AND TaskStatus_IsComplete = 0", name)
    do rs.%Next()
    if rs.%GetData(1) { set sc = $$$ERROR($$$GeneralError, "Role " _ name _ " still has " _ rs.%GetData(1) _ " open task(s): complete or delete them first") quit {} }
    // memberships first (they reference the role)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM EnsLib_Workflow.RoleMembership WHERE RoleName = ?", name)
    while rs.%Next() { do ##class(EnsLib.Workflow.RoleMembership).%DeleteId(rs.%Get("ID")) }
    set sc = ##class(EnsLib.Workflow.RoleDefinition).%DeleteId(id)
    quit:$$$ISERR(sc) {}
    quit {"deleted": (name)}
}

/// body: user, ranking (1 = highest ... 5), title.
ClassMethod MemberAdd(ns As %String, role As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if ..Id("RoleDefinition", role) = "" { set sc = $$$ERROR($$$GeneralError, "Workflow role not found: " _ role) quit {} }
    set user = body.%Get("user")
    if ..Id("UserDefinition", user) = "" { set sc = $$$ERROR($$$GeneralError, "Workflow user not found: " _ user) quit {} }
    set sc = ##class(EnsLib.Workflow.RoleDefinition).AddUserToRole(role, user, $SELECT(body.%Get("ranking") = "": 3, 1: +body.%Get("ranking")), body.%Get("title"))
    quit:$$$ISERR(sc) {}
    quit {"role": (role), "user": (user)}
}

ClassMethod MemberRemove(ns As %String, role As %String, user As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) FROM EnsLib_Workflow.RoleMembership WHERE RoleName = ? AND UserName = ?", role, user)
    do rs.%Next()
    if 'rs.%GetData(1) { set sc = $$$ERROR($$$GeneralError, "Workflow role membership not found: " _ user _ " in " _ role) quit {} }
    set sc = ##class(EnsLib.Workflow.RoleDefinition).RemoveUserFromRole(role, user)
    quit:$$$ISERR(sc) {}
    quit {"deleted": (user)}
}

ClassMethod Users(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name, FullName, IsActive FROM EnsLib_Workflow.UserDefinition ORDER BY Name")
    while rs.%Next() {
        set roles = []
        set m = ##class(%SQL.Statement).%ExecDirect(, "SELECT RoleName FROM EnsLib_Workflow.RoleMembership WHERE UserName = ? ORDER BY 1", rs.%Get("Name"))
        while m.%Next() { do roles.%Push(m.%Get("RoleName")) }
        do result.%Push({"name": (rs.%Get("Name")), "fullName": (rs.%Get("FullName")), "isActive": (''rs.%Get("IsActive")), "roles": (roles)})
    }
    quit result
}

/// name "" = create (body.name); body: fullName, isActive.
ClassMethod UserSave(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if name = "" {
        set name = $ZSTRIP(body.%Get("name"), "<>W")
        if name = "" { set sc = $$$ERROR($$$GeneralError, "A user name is required") quit {} }
        if ..Id("UserDefinition", name) '= "" { set sc = $$$ERROR($$$GeneralError, "Workflow user " _ name _ " already exists") quit {} }
        set u = ##class(EnsLib.Workflow.UserDefinition).%New()
        set u.Name = name, u.IsActive = 1
    } else {
        set id = ..Id("UserDefinition", name)
        if id = "" { set sc = $$$ERROR($$$GeneralError, "Workflow user not found: " _ name) quit {} }
        set u = ##class(EnsLib.Workflow.UserDefinition).%OpenId(id)
    }
    if body.%IsDefined("fullName") set u.FullName = body.%Get("fullName")
    if body.%IsDefined("isActive") set u.IsActive = +body.%Get("isActive")
    set sc = u.%Save()
    quit:$$$ISERR(sc) {}
    quit {"name": (name)}
}

ClassMethod UserDelete(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if ..Id("UserDefinition", name) = "" { set sc = $$$ERROR($$$GeneralError, "Workflow user not found: " _ name) quit {} }
    set sc = ##class(EnsLib.Workflow.UserDefinition).DeleteUser(name)
    quit:$$$ISERR(sc) {}
    quit {"deleted": (name)}
}

// ---- tasks

ClassMethod TaskRow(rs) As %DynamicObject [ Private ]
{
    quit {"id": (rs.%Get("ID")), "subject": (rs.%Get("%Subject")), "message": ($EXTRACT(rs.%Get("%Message"), 1, 500)), "priority": (rs.%Get("%Priority")), "actions": (rs.%Get("%Actions")),
        "role": (rs.%Get("TaskStatus_RoleName")), "assignedTo": (rs.%Get("TaskStatus_AssignedTo")), "complete": (''rs.%Get("TaskStatus_IsComplete")),
        "action": (rs.%Get("%Action")), "created": (##class(%ZHCMP.Portal.Interop.Util).Iso(rs.%Get("TaskStatus_TimeCreated"))), "completed": (##class(%ZHCMP.Portal.Interop.Util).Iso(rs.%Get("TaskStatus_TimeCompleted")))}
}

ClassMethod TaskCols() As %String [ Private ]
{
    quit "ID, %Subject, %Message, %Priority, %Actions, %Action, TaskStatus_RoleName, TaskStatus_AssignedTo, TaskStatus_IsComplete, TaskStatus_TimeCreated, TaskStatus_TimeCompleted"
}

/// f: role, user (assigned to), complete (0/1); at most 300 newest.
ClassMethod Tasks(ns As %String, f As %DynamicObject, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    set where = "1 = 1", n = 0
    if f.%Get("role") '= "" set where = where _ " AND TaskStatus_RoleName = ?", n = n + 1, p(n) = f.%Get("role")
    if f.%Get("user") '= "" set where = where _ " AND TaskStatus_AssignedTo = ?", n = n + 1, p(n) = f.%Get("user")
    if f.%Get("complete") '= "" set where = where _ " AND TaskStatus_IsComplete = ?", n = n + 1, p(n) = +f.%Get("complete")
    set p = n
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 300 " _ ..TaskCols() _ " FROM EnsLib_Workflow.TaskResponse WHERE " _ where _ " ORDER BY ID DESC", p...)
    while rs.%Next() { do result.%Push(..TaskRow(rs)) }
    quit result
}

/// Creates a task for a role: body.role, subject, message, actions (csv), priority; body.user assigns it to a member right away.
ClassMethod TaskCreate(ns As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set role = body.%Get("role")
    set rid = ..Id("RoleDefinition", role)
    if rid = "" { set sc = $$$ERROR($$$GeneralError, "Workflow role not found: " _ role) quit {} }
    set req = ##class(EnsLib.Workflow.TaskRequest).%New()
    set req.%Subject = body.%Get("subject"), req.%Message = body.%Get("message"), req.%Actions = body.%Get("actions"), req.%Priority = +body.%Get("priority")
    set sc = req.%Save()
    quit:$$$ISERR(sc) {}
    set t = ##class(EnsLib.Workflow.TaskResponse).%New()
    set t.%Subject = req.%Subject, t.%Message = req.%Message, t.%Actions = req.%Actions, t.%Priority = req.%Priority
    set t.%TaskStatus.Request = req
    set t.%TaskStatus.Role = ##class(EnsLib.Workflow.RoleDefinition).%OpenId(rid)
    set t.%TaskStatus.TimeCreated = $ZDATETIME($ZTIMESTAMP, 3, 1, 3)
    set t.%TaskStatus.Source = "HCMP"
    set sc = t.%Save()
    quit:$$$ISERR(sc) {}
    if body.%Get("user") '= "" {
        set sc = ..Assign(t, body.%Get("user"))
        quit:$$$ISERR(sc) {}
    }
    quit {"id": (t.%Id()), "role": (role)}
}

ClassMethod Assign(t, user As %String) As %Status [ Private ]
{
    if ..Id("UserDefinition", user) = "" quit $$$ERROR($$$GeneralError, "Workflow user not found: " _ user)
    quit ##class(EnsLib.Workflow.Engine).AssignTask(t, user, .count)
}

/// Removes the task and its worklist entries.
ClassMethod TaskDelete(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if '##class(EnsLib.Workflow.TaskResponse).%ExistsId(+id) { set sc = $$$ERROR($$$GeneralError, "Workflow task not found: " _ id) quit {} }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM EnsLib_Workflow.Worklist WHERE Task = ?", +id)
    while rs.%Next() { do ##class(EnsLib.Workflow.Worklist).%DeleteId(rs.%Get("ID")) }
    set sc = ##class(EnsLib.Workflow.TaskResponse).%DeleteId(+id)
    quit:$$$ISERR(sc) {}
    quit {"deleted": (id)}
}

// ---- worklist

/// The tasks of a workflow user: assigned to them, plus the open tasks of their roles nobody has taken (take = assign to oneself).
ClassMethod Worklist(ns As %String, user As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if ..Id("UserDefinition", user) = "" { set sc = $$$ERROR($$$GeneralError, "Workflow user not found: " _ user) quit {} }
    set mine = [], open = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT " _ ..TaskCols() _ " FROM EnsLib_Workflow.TaskResponse WHERE TaskStatus_IsComplete = 0 AND TaskStatus_AssignedTo = ? ORDER BY %Priority, ID", user)
    while rs.%Next() { do mine.%Push(..TaskRow(rs)) }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT " _ ..TaskCols() _ " FROM EnsLib_Workflow.TaskResponse WHERE TaskStatus_IsComplete = 0 AND (TaskStatus_AssignedTo IS NULL OR TaskStatus_AssignedTo = '') AND TaskStatus_RoleName IN (SELECT RoleName FROM EnsLib_Workflow.RoleMembership WHERE UserName = ?) ORDER BY %Priority, ID", user)
    while rs.%Next() { do open.%Push(..TaskRow(rs)) }
    quit {"user": (user), "assigned": (mine), "available": (open)}
}

ClassMethod Open(id As %String, Output sc As %Status) As %RegisteredObject [ Private ]
{
    set sc = $$$OK
    set t = ##class(EnsLib.Workflow.TaskResponse).%OpenId(+id)
    if '$ISOBJECT(t) set sc = $$$ERROR($$$GeneralError, "Workflow task not found: " _ id)
    quit t
}

/// op: take | release | complete. user is the workflow user; action is the chosen action of a complete.
ClassMethod Act(ns As %String, id As %String, op As %String, user As %String, action As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set t = ..Open(id, .sc)
    quit:$$$ISERR(sc) {}
    if ..Id("UserDefinition", user) = "" { set sc = $$$ERROR($$$GeneralError, "Workflow user not found: " _ user) quit {} }
    if t.%TaskStatus.IsComplete { set sc = $$$ERROR($$$GeneralError, "Task " _ id _ " is already complete") quit {} }
    set cur = t.%TaskStatus.AssignedTo
    if op = "take" {
        if (cur '= "") && (cur '= user) { set sc = $$$ERROR($$$GeneralError, "Task " _ id _ " is assigned to " _ cur) quit {} }
        set sc = ##class(EnsLib.Workflow.Engine).AssignTask(t, user, .count)
    } elseif op = "release" {
        if cur '= user { set sc = $$$ERROR($$$GeneralError, "Task " _ id _ " is not assigned to " _ user) quit {} }
        set sc = ##class(EnsLib.Workflow.Engine).UnassignTask(t, user)
    } elseif op = "complete" {
        if cur '= user { set sc = $$$ERROR($$$GeneralError, "Task " _ id _ " is not assigned to " _ user) quit {} }
        if (t.%Actions '= "") && '$LISTFIND($LISTFROMSTRING(t.%Actions, ","), action) { set sc = $$$ERROR($$$GeneralError, "Action must be one of: " _ t.%Actions) quit {} }
        if t.%TaskStatus.Source = "HCMP" {
            // created here: no business process waits for the response, so just close it
            set t.%TaskStatus.IsComplete = 1, t.%TaskStatus.TimeCompleted = $ZDATETIME($ZTIMESTAMP, 3, 1, 3), t.%Action = action
            set sc = t.%Save()
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM EnsLib_Workflow.Worklist WHERE Task = ?", +id)
            while rs.%Next() { do ##class(EnsLib.Workflow.Worklist).%DeleteId(rs.%Get("ID")) }
        } else {
            // the engine sends the response to the requesting business process: the production must be running
            set sc = ##class(EnsLib.Workflow.Engine).CompleteTask(t, action)
            if $$$ISERR(sc) set sc = $$$ERROR($$$GeneralError, "The task could not be completed (the production must be running and the requester waiting): " _ $SYSTEM.Status.GetErrorText(sc))
        }
    } else {
        set sc = $$$ERROR($$$GeneralError, "Unknown task operation: " _ op)
    }
    quit:$$$ISERR(sc) {}
    quit {"id": (id), "operation": (op)}
}

}
