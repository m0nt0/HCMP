/// Mirror → Status. Read-only detection only — never writes mirror configuration.
/// Class names confirmed live against IRIS 2026.1 in Phase 0 (doc/portal-inventory.md
/// "Open item carried forward"). Works fine on a non-mirrored instance — the mirror-* calls
/// simply report "not a member" rather than erroring.
Class IMPHC.Portal.Mirror Extends %RegisteredObject
{

ClassMethod Status() As %DynamicObject
{
    set isMember = $SYSTEM.Mirror.IsMember()
    if ('isMember) {
        quit {"isMember": false}
    }

    set mirrorName = $SYSTEM.Mirror.MirrorName()
    set role = "Unknown"
    if ($SYSTEM.Mirror.IsPrimary()) {
        set role = "Primary"
    } elseif ($SYSTEM.Mirror.IsBackup()) {
        set role = "Backup"
    } elseif ($SYSTEM.Mirror.IsAsyncMember()) {
        set role = "Async"
    }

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
        "members": (members)
    }
}

}
