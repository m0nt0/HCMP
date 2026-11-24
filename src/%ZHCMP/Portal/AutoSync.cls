/// Ongoing mirror-config sync (doc/plan.md §8.3, §15.12). While KeepMirrorConfigInSync is on, the mirror PRIMARY
/// re-runs the M4 inventory/diff against every registered node in state Ready and applies every missing or
/// different item WITHOUT confirmation (that is the product requirement; the confirmation happens once, when the
/// flag is switched on). Triggers: the %ZHCMP.Task.AutoSync scheduled task (poll, covers changes made outside HCMP)
/// and Kick() (push right after an HCMP write, see %ZHCMP.REST.Dispatch:OnPostHTTP).
/// Everything is synchronized, deletions included: an object this primary synced to a member earlier (^%ZHCMP.Sync("synced")) that is
/// gone from the primary is deleted on the member (reverse dependency order). Objects only the member has are reported as "extra on member".
/// Items that need a database not on the member yet (typically one mirrored on the primary and not yet copied) are "pending":
/// not applied, not failed, listed per node, and retried at every cycle.
/// Node-local state lives in ^%ZHCMP.AutoSync (lock/pending/last start/last-pushed signatures), the last run summary in
/// %ZHCMP.Data.Settings.LastAutoRun. Nothing here logs file contents or passwords.
Class %ZHCMP.Portal.AutoSync Extends %RegisteredObject
{

Parameter TASKNAME = "HCMP Auto Sync";

Parameter MINSECONDS = 10;

ClassMethod Enabled() As %Boolean
{
    quit (##class(%ZHCMP.Data.Settings).Get().KeepMirrorConfigInSync = 1)
}

ClassMethod Interval() As %Integer
{
    set n = +##class(%ZHCMP.Data.Settings).Get().AutoSyncIntervalSeconds
    quit $SELECT(n = 0: 60, n < ..#MINSECONDS: ..#MINSECONDS, 1: n)
}

ClassMethod NowSec() As %Integer [ Private ]
{
    quit $PIECE($ZTIMESTAMP, ",", 1) * 86400 + $PIECE($ZTIMESTAMP, ",", 2)
}

ClassMethod Utc() As %String [ Private ]
{
    quit $ZDATETIME($ZTIMESTAMP, 3, 1, 3)
}

ClassMethod UtcOf(sec As %Integer) As %String [ Private ]
{
    quit $ZDATETIME((sec \ 86400) _ "," _ (sec # 86400), 3, 1, 0)
}

// ---- the scheduled task ---------------------------------------------------------------------

ClassMethod TaskId() As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM %SYS.Task WHERE Name = ?", ..#TASKNAME)
    quit $SELECT(rs.%Next(): rs.%Get("ID"), 1: "")
}

/// Creates the task (when the flag is on) or suspends it (flag off). Every member keeps the task; it only acts on the primary.
/// Task Manager has a one-minute floor, so the task fires every minute and loops inside the minute for shorter intervals.
ClassMethod EnsureTask() As %Status
{
    set want = ..Enabled(), id = ..TaskId()
    if id = "" {
        quit:'want $$$OK
        set task = ##class(%SYS.Task).%New()
        set task.Name = ..#TASKNAME
        set task.Description = "HCMP: keep mirror member configuration in sync (runs on the mirror primary only)"
        set task.NameSpace = "%SYS", task.TaskClass = "%ZHCMP.Task.AutoSync"
        set task.RunAsUser = $SELECT(##class(Security.Users).Exists("_SYSTEM"): "_SYSTEM", 1: $USERNAME)
        set task.TimePeriod = 0, task.TimePeriodEvery = 1
        set task.DailyFrequency = 1, task.DailyFrequencyTime = 0, task.DailyIncrement = 1
        set task.DailyStartTime = 0, task.DailyEndTime = 86399
        set task.StartDate = +$HOROLOG
    } else {
        set task = ##class(%SYS.Task).%OpenId(id)
        quit:'$ISOBJECT(task) $$$OK
        quit:(task.Suspended = ('want)) $$$OK
    }
    set task.Suspended = 'want
    quit task.%Save()
}

/// Called by the task (every minute): runs when due, repeatedly inside the minute for intervals under 60 s.
ClassMethod TaskTick()
{
    set end = $ZHOROLOG + 55
    for {
        quit:'..Enabled()
        quit:(##class(%ZHCMP.Portal.Sync).LocalRole() '= "Primary")
        if (..NowSec() - +$GET(^%ZHCMP.AutoSync("lastStartSec"))) >= (..Interval() - 1) do ..Run("interval")
        quit:($ZHOROLOG + 3 > end)
        hang 2
    }
}

// ---- push hook ------------------------------------------------------------------------------

/// Cheap, non-blocking, coalescing: marks work pending and starts at most one background worker.
ClassMethod Kick()
{
    try {
        quit:'..Enabled()
        quit:(##class(%ZHCMP.Portal.Sync).LocalRole() '= "Primary")
        set ^%ZHCMP.AutoSync("pending") = 1
        quit:$DATA(^%ZHCMP.AutoSync("worker"))  // a live worker sees `pending` (the lock below is the real guard)
        job ##class(%ZHCMP.Portal.AutoSync).Worker()
    } catch {}
}

ClassMethod Worker()
{
    lock +^%ZHCMP.AutoSync("worker"):0
    quit:'$TEST
    set ^%ZHCMP.AutoSync("worker") = $JOB
    try {
        set tries = 0
        while $GET(^%ZHCMP.AutoSync("pending")) {
            hang 2 // debounce: a burst of writes becomes one run
            kill ^%ZHCMP.AutoSync("pending")
            set result = ..Run("push")
            if (result.reason = "another run in progress"), $INCREMENT(tries) < 12 {
                set ^%ZHCMP.AutoSync("pending") = 1
                hang 5
            }
        }
    } catch {}
    kill ^%ZHCMP.AutoSync("worker")
    lock -^%ZHCMP.AutoSync("worker")
    if $GET(^%ZHCMP.AutoSync("pending")), ..Enabled() job ##class(%ZHCMP.Portal.AutoSync).Worker()
}

/// Runs in the background (JOB): the "Sync now" button.
ClassMethod RunNow()
{
    set ^%ZHCMP.AutoSync("pending") = 1
    do ..Kick()
}

// ---- the run --------------------------------------------------------------------------------

/// One full cycle. Never throws. {"ran": false, "reason"} when it did nothing.
ClassMethod Run(trigger As %String = "interval") As %DynamicObject
{
    quit:'..Enabled() {"ran": false, "reason": "disabled"}
    quit:(##class(%ZHCMP.Portal.Sync).LocalRole() '= "Primary") {"ran": false, "reason": "not the mirror primary"}
    lock +^%ZHCMP.AutoSync("run"):0
    quit:'$TEST {"ran": false, "reason": "another run in progress"}
    set ^%ZHCMP.AutoSync("running") = $JOB, ^%ZHCMP.AutoSync("lastStartSec") = ..NowSec()
    set run = {"ran": true, "trigger": (trigger), "startUTC": (..Utc()), "nodes": [], "errors": [], "applied": 0, "failed": 0}
    try {
        do ..DoRun(run)
    } catch ex {
        do run.errors.%Push($EXTRACT($SYSTEM.Status.GetErrorText(ex.AsStatus()), 1, 300))
    }
    set run.endUTC = ..Utc(), run.ok = ((run.failed = 0) && 'run.errors.%Size())
    kill ^%ZHCMP.AutoSync("running")
    set settings = ##class(%ZHCMP.Data.Settings).Get()
    set settings.LastAutoRun = run.%ToJSON()
    do settings.%Save()
    if run.applied || run.failed || run.errors.%Size() {
        do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "sync", "auto-sync (" _ trigger _ "): " _ run.applied _ " applied, " _ run.failed _ " failed" _ $SELECT(run.errors.%Size(): ", " _ run.errors.%Size() _ " error(s): " _ $EXTRACT(run.errors.%Get(0), 1, 300), 1: ""), ##class(%ZHCMP.Portal.Sync).LocalMemberName())
    }
    lock -^%ZHCMP.AutoSync("run")
    quit run
}

ClassMethod DoRun(run As %DynamicObject) [ Private ]
{
    // learn about nodes that are not Ready yet (new rows, nodes that came back); quiet = no audit row per attempt
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM %ZHCMP_Data.Node")
    while rs.%Next() {
        set node = ##class(%ZHCMP.Data.Node).%OpenId(rs.%Get("ID"))
        do:('node.HCMPInstalled) ##class(%ZHCMP.Portal.Nodes).Test(node.%Id(), , 1)
    }
    set pv = ##class(%ZHCMP.Portal.Sync).Preview(.sc)
    if $$$ISERR(sc) { do run.errors.%Push($SYSTEM.Status.GetErrorText(sc)) quit }
    kill rec, hashOf
    set n = 0
    while n < pv.nodes.%Size() {
        set info = pv.nodes.%Get(n), n = n + 1
        set one = {"id": (info.id), "hostname": (info.hostname), "memberName": (info.memberName), "role": (info.role), "ok": (info.ok = 1),
            "applied": 0, "failed": 0, "extra": (info.extra), "extraItems": (info.extraItems), "pending": ($SELECT($ISOBJECT(info.pendingItems): info.pendingItems, 1: [])), "pendingCount": (info.pending), "errors": []}
        do:(info.ok '= 1) one.errors.%Push(info.error)
        set rec(info.id) = one
    }
    set sel = [], it = pv.items.%GetIterator()
    while it.%GetNext(, .row) {
        set id = ""
        for {
            set id = $ORDER(rec(id)) quit:(id = "")
            set r = rec(id)
            continue:'r.ok
            set st = row.nodes.%Get(id), ck = row.category _ "|" _ row.key
            continue:((st '= "missing") && (st '= "different") && (st '= "deleted")) // "pending" waits for its database: not applied, not failed
            // a "different" item that still differs right after our own apply (host-specific field) is not re-applied every cycle
            continue:((st = "different") && ($GET(^%ZHCMP.AutoSync("noop", id, ck)) = row.hash))
            set hashOf(id, ck) = row.hash
            do sel.%Push({"nodeId": (id), "category": (row.category), "key": (row.key)})
        }
    }
    if sel.%Size() {
        set ap = ##class(%ZHCMP.Portal.Sync).Apply({"confirm": true, "items": (sel)}, .asc)
        if $$$ISERR(asc) {
            do run.errors.%Push($SYSTEM.Status.GetErrorText(asc))
        } else {
            set ri = ap.results.%GetIterator()
            while ri.%GetNext(, .r) {
                set ck = r.category _ "|" _ r.key, id = r.nodeId
                continue:'$DATA(rec(id))
                set nr = rec(id)
                if r.pending {  // the member lacks a database/namespace the item needs (a failed apply earlier in this run): waits, retried next cycle
                    do nr.pending.%Push({"category": (r.category), "key": (r.key), "reason": (r.error)})
                    set nr.pendingCount = nr.pendingCount + 1
                } elseif r.ok {
                    set nr.applied = nr.applied + 1
                    if $EXTRACT(r.warning, 1, 20) = "applied, but the loc" { set ^%ZHCMP.AutoSync("noop", id, ck) = $GET(hashOf(id, ck)) } else { kill ^%ZHCMP.AutoSync("noop", id, ck) }
                } else {
                    set nr.failed = nr.failed + 1
                    do:(nr.errors.%Size() < 5) nr.errors.%Push(r.category _ " " _ r.key _ ": " _ $EXTRACT(r.error, 1, 200))
                }
            }
        }
    }
    set id = ""
    for {
        set id = $ORDER(rec(id)) quit:(id = "")
        set r = rec(id)
        if r.ok {
            set perr = ..PushConfig(id)
            do:(perr '= "") r.errors.%Push("HCMP settings/registry: " _ perr)
        }
        set run.applied = run.applied + r.applied, run.failed = run.failed + r.failed
        do:r.errors.%Size() run.errors.%Push(r.hostname _ ": " _ r.errors.%Get(0))
        do run.nodes.%Push(r)
    }
}

// ---- HCMP's own settings + registry follow the primary -------------------------------------

/// What follows the primary: the flag, the interval and the node registry (hostname, port, https, ssl config, user,
/// member name, password). The registry password is decrypted here and travels inside the same authenticated channel as
/// every other sync payload; the member re-encrypts it with ITS OWN node key (<mgr>/hcmp-node.key never leaves a node).
/// Not replicated: the last-run summary, the auto-sync bookkeeping, node state (each node tests its own).
/// Pushed only when something changed since the last successful push to that node (signature in ^%ZHCMP.AutoSync).
/// Returns "" or an error text.
ClassMethod PushConfig(nodeId As %String, force As %Boolean = 0) As %String
{
    set node = ##class(%ZHCMP.Data.Node).%OpenId(nodeId)
    quit:'$ISOBJECT(node) "node not found"
    set settings = ##class(%ZHCMP.Data.Settings).Get(), rows = [], sigText = settings.KeepMirrorConfigInSync _ "|" _ ..Interval()
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM %ZHCMP_Data.Node ORDER BY Hostname")
    while rs.%Next() {
        set n = ##class(%ZHCMP.Data.Node).%OpenId(rs.%Get("ID"))
        continue:(n.%Id() = nodeId)
        do rows.%Push({"hostname": (n.Hostname), "webServerPort": (n.WebServerPort), "useHttps": (n.UseHTTPS = 1), "sslConfig": (n.SSLConfig),
            "username": (n.IRISUsername), "mirrorMemberName": (n.MirrorMemberName), "password": (##class(%ZHCMP.Util.Secrets).Decrypt(n.IRISPasswordEncrypted))})
        set sigText = sigText _ "|" _ n.Hostname _ n.WebServerPort _ n.UseHTTPS _ n.SSLConfig _ n.IRISUsername _ n.MirrorMemberName _ n.IRISPasswordEncrypted
    }
    set sig = ##class(%ZHCMP.Portal.Sync).Sha(sigText)
    quit:('force && ($GET(^%ZHCMP.AutoSync("pushed", nodeId)) = sig)) ""
    set reply = ##class(%ZHCMP.Portal.Nodes).Call(node, "POST", "/sync/hcmp-config", {"from": (##class(%ZHCMP.Portal.Sync).LocalMemberName()),
        "settings": {"keepMirrorConfigInSync": (settings.KeepMirrorConfigInSync = 1), "autoSyncIntervalSeconds": (..Interval())}, "nodes": (rows)}, .sc)
    quit:$$$ISERR(sc) $SYSTEM.Status.GetErrorText(sc)
    set ^%ZHCMP.AutoSync("pushed", nodeId) = sig
    quit ""
}

/// Member side of PushConfig. Refused on the primary.
ClassMethod ReceiveConfig(body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if ##class(%ZHCMP.Portal.Sync).LocalRole() = "Primary" {
        set sc = $$$ERROR($$$GeneralError, "Refusing to import on the mirror primary")
        quit {}
    }
    set local = ##class(%ZHCMP.Portal.Sync).LocalMemberName(), settings = ##class(%ZHCMP.Data.Settings).Get()
    set settings.KeepMirrorConfigInSync = (body.settings.keepMirrorConfigInSync = 1)
    set:(+body.settings.autoSyncIntervalSeconds > 0) settings.AutoSyncIntervalSeconds = body.settings.autoSyncIntervalSeconds
    set sc = settings.%Save()
    quit:$$$ISERR(sc) {}
    set sc = ..EnsureTask()
    set count = 0, it = body.nodes.%GetIterator()
    while it.%GetNext(, .r) {
        continue:((r.mirrorMemberName '= "") && (r.mirrorMemberName = local)) // never register this node on itself
        continue:(r.hostname = "")
        set node = ##class(%ZHCMP.Data.Node).HostPortIdxOpen(r.hostname, r.webServerPort)
        set:'$ISOBJECT(node) node = ##class(%ZHCMP.Data.Node).%New()
        set node.Hostname = r.hostname, node.WebServerPort = r.webServerPort, node.UseHTTPS = (r.useHttps = 1), node.SSLConfig = r.sslConfig
        set node.IRISUsername = r.username
        set:(r.mirrorMemberName '= "") node.MirrorMemberName = r.mirrorMemberName
        set:(r.password '= "") node.IRISPasswordEncrypted = ##class(%ZHCMP.Util.Secrets).Encrypt(r.password)
        if $$$ISOK(node.%Save()) set count = count + 1
    }
    do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "sync", "received HCMP settings (flag " _ settings.KeepMirrorConfigInSync _ ", interval " _ settings.AutoSyncIntervalSeconds _ " s) and " _ count _ " registry node(s) from " _ body.from, local)
    quit {"ok": true, "nodes": (count)}
}

// ---- status / settings for the UI -----------------------------------------------------------

ClassMethod Status() As %DynamicObject
{
    set settings = ##class(%ZHCMP.Data.Settings).Get(), role = ##class(%ZHCMP.Portal.Sync).LocalRole()
    set id = ..TaskId(), suspended = "", last = {}
    if id '= "" {
        set trs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Suspended FROM %SYS.Task WHERE ID = ?", id)
        if trs.%Next() set suspended = (trs.%GetData(1) = 1)
    }
    if settings.LastAutoRun '= "" try { set last = {}.%FromJSON(settings.LastAutoRun) } catch {}
    set running = ($GET(^%ZHCMP.AutoSync("running")) '= "") && $DATA(^$JOB(^%ZHCMP.AutoSync("running")))
    set start = +$GET(^%ZHCMP.AutoSync("lastStartSec"))
    quit {
        "enabled": (..Enabled()),
        "role": (role),
        "activeHere": (..Enabled() && (role = "Primary")),
        "intervalSeconds": (..Interval()),
        "minIntervalSeconds": (..#MINSECONDS),
        "taskExists": (id '= ""),
        "taskSuspended": (suspended),
        "running": (running),
        "lastRun": (last),
        "pending": (..PendingOf(last)),
        "nextRunUTC": ($SELECT(..Enabled() && (role = "Primary") && start: ..UtcOf(start + ..Interval()), 1: ""))
    }
}

/// The primary's to-do list from the last run: per node with something waiting, its pending count and items with the reason.
ClassMethod PendingOf(last As %DynamicObject) As %DynamicArray [ Private ]
{
    set out = []
    quit:'$ISOBJECT(last.nodes) out
    set it = last.nodes.%GetIterator()
    while it.%GetNext(, .n) {
        if +n.pendingCount { do out.%Push({"nodeId": (n.id), "hostname": (n.hostname), "memberName": (n.memberName), "count": (n.pendingCount), "items": (n.pending)}) }
    }
    quit out
}

ClassMethod SetInterval(seconds As %Integer, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if (+seconds < ..#MINSECONDS) || (+seconds > 86400) || (+seconds '= seconds) {
        set sc = $$$ERROR($$$GeneralError, "interval must be a whole number of seconds between " _ ..#MINSECONDS _ " and 86400")
        quit {}
    }
    set settings = ##class(%ZHCMP.Data.Settings).Get()
    set settings.AutoSyncIntervalSeconds = seconds
    set sc = settings.%Save()
    do:$$$ISOK(sc) ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "settings", "auto-sync interval set to " _ seconds _ " s", ##class(%ZHCMP.Portal.Sync).LocalMemberName())
    quit ..Status()
}

}
