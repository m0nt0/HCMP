/// Mirror management (write side) — M16, doc/plan.md §15. Mirrors the calls the stock portal pages
/// (%CSP.UI.Portal.Mirror.Create / JoinFailover / JoinAsync / EditFailover / EditAsync / Monitor /
/// Dialog.*Remove*) make, all introspected and exercised live on IRIS for Health 2026.3.
/// Topology-destroying actions (promote, demote, remove DB / member / configuration) refuse unless
/// the payload carries confirm = true; the UI shows a Modal first, this is the server-side backstop.
Class %ZHCMP.Portal.MirrorAdmin Extends %RegisteredObject
{

/// Sets sc to an error and returns 0 unless payload.confirm is true.
ClassMethod Confirmed(payload As %DynamicObject, what As %String, Output sc As %Status) As %Boolean [ Private ]
{
    set sc = $$$OK
    quit:payload.confirm=1 1
    set sc = $$$ERROR($$$GeneralError, what _ " changes the mirror topology and requires confirm: true")
    quit 0
}

/// Copies the listed payload fields (if present) into array target(field).
ClassMethod Pick(payload As %DynamicObject, fields As %String, ByRef target) [ Private ]
{
    for i = 1:1:$length(fields, ",") {
        set key = $piece(fields, ",", i)
        set:payload.%IsDefined(key) target(key) = payload.%Get(key)
    }
}

/// payload.ssl = {CAFile, CertificateFile, PrivateKeyFile, PrivateKeyPassword, TLSMinVersion, TLSMaxVersion} (server-side paths,
/// e.g. files already in <mgr>/certs) -> SSLInfo for SYS.Mirror create/join, which creates or updates the %MirrorServer and
/// %MirrorClient SSL configurations (SYS.Mirror.UpdateMirrorSSL) when UseSSL is on. Omitted = use the configs already present.
ClassMethod SSLInfo(payload As %DynamicObject, ByRef ssl) [ Private ]
{
    quit:'$ISOBJECT(payload.ssl)
    do ..Pick(payload.ssl, "CAFile,CertificateFile,PrivateKeyFile,PrivateKeyPassword,TLSMinVersion,TLSMaxVersion", .ssl)
}

/// Create a mirror set with this instance as first failover member (portal: Mirror.Create → SaveData).
ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ..Pick(payload, "QOSTimeout,UseSSL,VirtualAddress,VirtualAddressInterface,AgentPort,ECPAddress,MirrorAddress,AgentAddress,ArbiterNode,CompressionForFailoverMembers,CompressionForAsyncMembers,CompressionTypeForFailoverMembers,CompressionTypeForAsyncMembers,AllowParallelDejournaling", .info)
    do ..SSLInfo(payload, .ssl)
    set sc = ##class(SYS.Mirror).CreateNewMirrorSet(payload.mirrorName, payload.systemName, .info, .ssl)
    quit {"mirrorName": (payload.mirrorName), "ok": ($$$ISOK(sc))}
}

/// Join an existing mirror as failover member (portal: JoinFailover → SaveData).
ClassMethod JoinFailover(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ..Pick(payload, "VirtualAddressInterface,AgentPort,ECPAddress,MirrorAddress,AgentAddress", .local)
    do ..SSLInfo(payload, .ssl)
    set sc = ##class(SYS.Mirror).JoinMirrorAsFailoverMember(payload.mirrorName, payload.systemName, payload.instanceName, payload.remoteAgentAddress, $select(payload.remoteAgentPort'="":payload.remoteAgentPort, 1:2188), .local, .ssl)
    quit {"mirrorName": (payload.mirrorName), "ok": ($$$ISOK(sc))}
}

/// Join as async member; asyncType 0 = DR, 1 = read-only reporting, 2 = read-write reporting.
/// Uses the documented SYS.Mirror.JoinMirrorAsAsyncMember wrapper rather than the portal's
/// RetrieveMirrorConfig + CreateNewShadow pair (same effect, confirmed live against node3).
ClassMethod JoinAsync(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ..Pick(payload, "AgentPort,ECPAddress,MirrorAddress,AgentAddress", .local)
    do ..SSLInfo(payload, .ssl)
    set sc = ##class(SYS.Mirror).JoinMirrorAsAsyncMember(payload.mirrorName, payload.systemName, payload.instanceName, payload.remoteAgentAddress, $select(payload.remoteAgentPort'="":payload.remoteAgentPort, 1:2188), +payload.asyncType, .local, .ssl)
    quit {"mirrorName": (payload.mirrorName), "ok": ($$$ISOK(sc))}
}

/// Update the %MirrorServer/%MirrorClient SSL configs (payload.ssl, see SSLInfo) and/or switch the set between SSL and
/// non-SSL (payload.useSSL true/false), like the portal's Edit Mirror SSL. Topology-wide, so it needs confirm.
ClassMethod SSL(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    quit:'..Confirmed(payload, "Changing mirror SSL", .sc) {"ok": false}
    set sc = $$$OK
    do ..SSLInfo(payload, .ssl)
    if $data(ssl) set sc = ##class(SYS.Mirror).UpdateMirrorSSL(.ssl)
    if $$$ISOK(sc), payload.%IsDefined("useSSL") set sc = ##class(SYS.Mirror).UpdateMirrorUseSSL(##class(Config.Mirrors).GetMirrorName(), +payload.useSSL)
    quit {"ok": ($$$ISOK(sc))}
}

/// Primary only: authorize new members waiting for approval (SSL mirrors; payload.dns = [subject DN, ...], taken from
/// the pendingMembers rows of /mirror/monitor) - portal: Monitor "Authorize".
ClassMethod Authorize(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set dns = ""
    if '$isobject(payload.dns) || 'payload.dns.%Size() { set sc = $$$ERROR($$$GeneralError, "dns: non-empty array of subject DNs required") quit {"ok": false} }
    set iter = payload.dns.%GetIterator()
    while iter.%GetNext(, .dn) { set dns = dns _ $listbuild(dn) }
    // a $LIST in gives a $LIST of per-DN statuses back: the first failure is the answer
    set res = ##class(SYS.Mirror).AuthorizePendingMembers(dns)
    set sc = $$$OK
    for i = 1:1:$listlength(res) { if $$$ISERR($list(res, i)) set sc = $list(res, i) quit }
    // the authorized member gets HCMP right away (registered, installed with this login)
    do:$$$ISOK(sc) ##class(%ZHCMP.Portal.Nodes).KickAutoRegister()
    quit {"ok": ($$$ISOK(sc))}
}

/// Edit set-wide (Config.Mirrors) and this-member (Config.MirrorMember) settings, like the
/// portal's EditFailover.SaveMirrorConfig / EditAsync.SaveData. Only whitelisted keys are applied.
ClassMethod Modify(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set name = ##class(Config.Mirrors).GetMirrorName()
    if name = "" {
        set sc = $$$ERROR($$$GeneralError, "This instance is not a mirror member")
        quit {"ok": false}
    }
    set sc = ##class(Config.Mirrors).Get(name, .mirror)
    quit:$$$ISERR(sc) {"ok": false}
    do ..Pick(payload, "QOSTimeout,ArbiterNode,VirtualAddress,CompressionForFailoverMembers,CompressionForAsyncMembers,CompressionTypeForFailoverMembers,CompressionTypeForAsyncMembers,AllowParallelDejournaling", .mirror)
    set sc = ##class(Config.Mirrors).Modify(name, .mirror)
    quit:$$$ISERR(sc) {"ok": false}
    set sc = ##class(Config.MirrorMember).Get(.member)
    quit:$$$ISERR(sc) {"ok": false}
    do ..Pick(payload, "AsyncMemberType,AsyncUseSystemPurgeInterval,VirtualAddressInterface", .member)
    set sc = ##class(Config.MirrorMember).Modify(.member)
    quit {"ok": ($$$ISOK(sc))}
}

/// Primary: mark a local DB as mirrored (SYS.MirrorConfiguration.AddDatabaseToMirrorSet, as the portal's
/// MirrorAddDatabases task does). Backup/async: the DB must already be mirrored on the primary; create the
/// empty local mirrored copy (SYS.Database.CreateDatabase with MirrorDBName/MirrorSetName, same as
/// %Api.Admin SysCRUD.RunPost) and catch it up (SYS.Mirror.CatchupDB) — confirmed live on the backup.
/// payload: {directory, mirrorDBName, copy ("auto" = initial copy job, primary only), name (config name, non-primary only), size}
ClassMethod AddDatabase(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set directory = payload.directory
    set:$extract(directory, *)'="/" directory = directory _ "/"
    if $SYSTEM.Mirror.IsPrimary() {
        // automatic copy: refuse before the database becomes mirrored when the backup path cannot hold it
        set err = $SELECT(payload.copy = "auto": ##class(%ZHCMP.Portal.MirrorCopy).Preflight(directory), 1: "")
        if err '= "" { set sc = $$$ERROR($$$GeneralError, err) quit {"directory": (directory), "ok": false} }
        set sc = ##class(SYS.MirrorConfiguration).AddDatabaseToMirrorSet(directory, payload.mirrorDBName)
        set result = {"directory": (directory), "ok": ($$$ISOK(sc))}
        // copy "auto" starts the background initial copy to the other members (%ZHCMP.Portal.MirrorCopy); anything else = manual
        if $$$ISOK(sc), payload.copy = "auto" {
            set payload.directory = directory
            set job = ##class(%ZHCMP.Portal.MirrorCopy).Start(payload, .csc)
            if $$$ISOK(csc) { set result.copyId = job.copyId } else { set result.copyError = $SYSTEM.Status.GetErrorText(csc) }
        }
        quit result
    }
    set sc = $$$OK
    // a pre-existing non-mirrored DB here cannot become a mirror copy (CatchupDB would silently do nothing)
    if ##class(SYS.Database).%ExistsId(directory), '##class(SYS.Database).%OpenId(directory).Mirrored {
        set sc = $$$ERROR($$$GeneralError, "A non-mirrored database already exists at " _ directory _ "; delete it or choose another directory")
        quit {"directory": (directory), "ok": false}
    }
    if '##class(SYS.Database).%ExistsId(directory) {
        if '##class(%File).DirectoryExists(directory) set sc = ##class(%File).CreateDirectoryChain(directory)
        if $$$ISOK(sc) set sc = ##class(SYS.Database).CreateDatabase(directory, $select(+payload.size:+payload.size, 1:1), , 0, , 2, payload.mirrorDBName, ##class(Config.Mirrors).GetMirrorName())
        // before 2025.1 an empty copy is refused when the primary's DB was made mirrored after creation: it needs a real copy
        if $$$ISERR(sc), $SYSTEM.Status.GetErrorCodes(sc) [ "2105" {
            set sc = $$$ERROR($$$GeneralError, $SYSTEM.Status.GetErrorText(sc) _ ". On this IRIS version the database must be copied from the primary: use the initial copy (copy: auto on the primary) or restore a backup here, then add it again")
        }
    }
    if $$$ISOK(sc), '##class(Config.Databases).Exists($select(payload.name'="":payload.name, 1:payload.mirrorDBName)) {
        set props("Directory") = directory
        set sc = ##class(Config.Databases).Create($select(payload.name'="":payload.name, 1:payload.mirrorDBName), .props)
    }
    if $$$ISOK(sc) {
        // CatchupDB returns a plain 0/1 (or "0,<text>"), not a %Status; the follow-up status poll is the real check
        set rc = ##class(SYS.Mirror).CatchupDB($listbuild(+$zu(49, directory)))
        set:$piece(rc, ",", 2)'="" sc = $$$ERROR($$$GeneralError, $piece(rc, ",", 2, *))
    }
    quit {"directory": (directory), "ok": ($$$ISOK(sc))}
}

/// Remove a DB from the mirror on THIS member (run on the primary last; the backup lists it as missing until then).
ClassMethod RemoveDatabase(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    quit:'..Confirmed(payload, "Removing a mirrored database", .sc) {"ok": false}
    set sc = ##class(SYS.Mirror).RemoveMirroredDatabase(payload.directory)
    quit {"directory": (payload.directory), "ok": ($$$ISOK(sc))}
}

/// Async → failover (portal: Monitor.PromoteToFailoverMember).
ClassMethod Promote(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    quit:'..Confirmed(payload, "Promotion", .sc) {"ok": false}
    set sc = ##class(SYS.MirrorConfiguration).PromoteToFailoverMember("", .down, "", 0, payload.virtualInterface)
    quit {"ok": ($$$ISOK(sc)), "unavailableMembers": ($GET(down))}  // not set when the call fails early
}

/// Failover → DR async (portal: Monitor.DemoteToDR).
ClassMethod Demote(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    quit:'..Confirmed(payload, "Demotion", .sc) {"ok": false}
    set sc = ##class(SYS.MirrorConfiguration).DemoteToAsyncMember("")
    quit {"ok": ($$$ISOK(sc))}
}

/// Remove ANOTHER member (failover or async) from the mirror set (portal: Dialog.FailoverRemoveOthers, which is
/// exactly Config.MapMirrors.Delete; exercised live on a throwaway 2-node mirror for both a backup and an async
/// member, 15.16). Same rules as the portal dialog: only a failover member can do it, a backup may only remove
/// async members (the other failover member could be the primary now). The removed instance is NOT cleaned up by
/// this: it keeps its own copy of the mirror config (role Unknown / "Restart") until "Remove mirror configuration"
/// (/mirror/remove) is run on it, hence removedMemberNeedsCleanup.
ClassMethod RemoveMember(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    quit:'..Confirmed(payload, "Removing a member", .sc) {"ok": false}
    set mirror = ##class(Config.Mirrors).GetMirrorName(), name = payload.name
    set mm = ##class(Config.MirrorMember).Open()
    if (mirror = "") || '$ISOBJECT(mm) {
        set sc = $$$ERROR($$$GeneralError, "This instance is not a mirror member")
    } elseif name = "" {
        set sc = $$$ERROR($$$GeneralError, "name (the member to remove) is required")
    } elseif name = mm.SystemName {
        set sc = $$$ERROR($$$GeneralError, "A member cannot remove itself; use Remove mirror configuration")
    } elseif '##class(Config.MapMirrors).Exists(mirror, name, .map) {
        set sc = $$$ERROR($$$GeneralError, "Mirror " _ mirror _ " has no member " _ name)
    } elseif '$SYSTEM.Mirror.IsPrimary() && '$SYSTEM.Mirror.IsBackup() {
        set sc = $$$ERROR($$$GeneralError, "Only a failover member can remove another member")
    } elseif $SYSTEM.Mirror.IsBackup() && (map.MemberType = 0) {
        set sc = $$$ERROR($$$GeneralError, "A backup member cannot remove another failover member (it could be the primary now); do it from the primary")
    } else {
        set sc = ##class(Config.MapMirrors).Delete(mirror, name)
    }
    quit {"name": (name), "ok": ($$$ISOK(sc)), "removedMemberNeedsCleanup": ($$$ISOK(sc))}
}

/// Leave the mirror: remove the mirror configuration from THIS instance (portal: Dialog.FailoverRemoveConfig /
/// AsyncRemoveConfig → SYS.MirrorConfiguration.RemoveMirrorConfiguration). cleanJournal true → 2 (as the portal).
ClassMethod RemoveConfig(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    quit:'..Confirmed(payload, "Removing the mirror configuration", .sc) {"ok": false}
    set sc = ##class(SYS.MirrorConfiguration).RemoveMirrorConfiguration(+payload.deleteDatabases, $select(payload.cleanJournal=1:2, 1:1), +payload.cleanSSL)
    quit {"ok": ($$$ISOK(sc))}
}

}
