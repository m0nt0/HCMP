/// Mirror → Status. Read-only detection only — never writes mirror configuration.
/// Class names confirmed live against IRIS 2026.1 in Phase 0 (doc/portal-inventory.md
/// "Open item carried forward"). Works fine on a non-mirrored instance — the mirror-* calls
/// simply report "not a member" rather than erroring.
Class %ZHCMP.Portal.Mirror Extends %RegisteredObject
{

ClassMethod Status() As %DynamicObject
{
    set isMember = $SYSTEM.Mirror.IsMember()
    if ('isMember) {
        quit {"isMember": false}
    }

    // $SYSTEM.Mirror.MirrorName() is empty on an async member (confirmed live); the CPF name is not
    set mirrorName = $SYSTEM.Mirror.MirrorName()
    set:mirrorName="" mirrorName = ##class(Config.Mirrors).GetMirrorName()
    set role = "Unknown"
    if ($SYSTEM.Mirror.IsPrimary()) {
        set role = "Primary"
    } elseif ($SYSTEM.Mirror.IsBackup()) {
        set role = "Backup"
    } elseif ($SYSTEM.Mirror.IsAsyncMember()) {
        set role = "Async"
    }

    do ##class(Config.Mirrors).Get(mirrorName, .mirror)
    set members = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("SYS.Mirror", "MemberStatusList")
    if $$$ISOK(sc) {
        // MemberStatusList takes only MirrorName (verified live on 2026.3); an extra arg fails silently
        set resultset = statement.%Execute(mirrorName)
        while resultset.%Next() {
            do members.%Push({
                "name": (resultset.%Get("MemberName")),
                "role": (resultset.%Get("CurrentRole")),
                "status": (resultset.%Get("CurrentStatus")),
                "journalLatency": (resultset.%Get("JournalLatency")),
                "databaseLatency": (resultset.%Get("DatabaseLatency"))
            })
        }
    }

    quit {
        "isMember": true,
        "mirrorName": (mirrorName),
        "role": (role),
        "useSSL": (+$get(mirror("UseSSL"))),
        "members": (members)
    }
}

/// Runs a class query and returns its rows as an array of objects keyed by column name.
ClassMethod QueryRows(class As %String, query As %String, args...) As %DynamicArray [ Private ]
{
    set rows = []
    set statement = ##class(%SQL.Statement).%New()
    // queries without an SQL projection (SYS.Mirror:PendingNewMembers, found with SSL mirrors) cannot be prepared: %ResultSet runs them
    if $$$ISERR(statement.%PrepareClassQuery(class, query)) {
        set rs = ##class(%ResultSet).%New(class _ ":" _ query)
        quit:'$ISOBJECT(rs) rows
        quit:$$$ISERR(rs.Execute(args...)) rows
        while rs.Next() {
            set row = {}
            for i = 1:1:rs.GetColumnCount() do row.%Set(rs.GetColumnName(i), rs.GetData(i))
            do rows.%Push(row)
        }
        quit rows
    }
    set resultset = statement.%Execute(args...)
    // a member whose mirror config was removed by the primary (orphaned, role "Unknown") has queries that fail: no rows, not a 500
    quit:(('$ISOBJECT(resultset)) || (resultset.%SQLCODE < 0)) rows
    set columns = resultset.%GetMetadata().columns
    while resultset.%Next() {
        set row = {}
        for i = 1:1:columns.Count() {
            set name = columns.GetAt(i).colName
            do row.%Set(name, resultset.%Get(name))
        }
        do rows.%Push(row)
    }
    quit rows
}

/// Mirror → Monitor, same sources as %CSP.UI.Portal.Mirror.Monitor (confirmed live on 2026.3):
/// SYS.Mirror queries MemberStatusList / MirroredDatabaseList / MissingMirroredDatabases /
/// AsyncMemberList (primary side) / MirrorTrackedByAsyncMember (async side) / PendingNewMembers.
ClassMethod Monitor() As %DynamicObject
{
    set status = ..Status()
    quit:'status.isMember status
    set name = status.mirrorName
    set status.info = $SYSTEM.Mirror.GetInfo()
    set status.members = ..QueryRows("SYS.Mirror", "MemberStatusList", name)
    set status.databases = ..QueryRows("SYS.Mirror", "MirroredDatabaseList")
    set status.missingDatabases = ..QueryRows("SYS.Mirror", "MissingMirroredDatabases", name)
    set status.asyncMembers = ..QueryRows("SYS.Mirror", "AsyncMemberList")
    set status.trackedMirrors = ..QueryRows("SYS.Mirror", "MirrorTrackedByAsyncMember")
    set status.pendingMembers = ..QueryRows("SYS.Mirror", "PendingNewMembers", name)
    quit status
}

/// Editable mirror settings: Config.Mirrors (set-wide) + Config.MirrorMember (this member, keys prefixed "member").
ClassMethod Settings(Output sc As %Status) As %DynamicObject
{
    set result = {}
    set sc = ##class(Config.MirrorMember).Get(.member)
    set name = ##class(Config.Mirrors).GetMirrorName()
    if $$$ISOK(sc), name '= "" set sc = ##class(Config.Mirrors).Get(name, .mirror)
    quit:$$$ISERR(sc) result
    set result.mirrorName = name
    set key = "" for { set key = $order(mirror(key)) quit:key=""  do result.%Set(key, mirror(key)) }
    set key = "" for { set key = $order(member(key)) quit:key=""  do result.%Set("member" _ key, member(key)) }
    quit result
}

/// All local databases with their mirror flags — the "add existing DB to mirror" picker.
ClassMethod Databases() As %DynamicArray
{
    set result = []
    set iter = ##class(%ZHCMP.Portal.Databases).List().%GetIterator()
    while iter.%GetNext(, .db) {
        continue:'##class(SYS.Database).%ExistsId(db.directory)
        continue:db.system  // IRISSYS, IRISLIB, IRISTEMP... can never be mirrored
        set sys = ##class(SYS.Database).%OpenId(db.directory)
        set db.mirrored = +sys.Mirrored
        set db.mirrorDBName = sys.MirrorDBName
        set db.size = sys.Size
        do result.%Push(db)
    }
    quit result
}

}
