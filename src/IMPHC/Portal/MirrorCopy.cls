/// Mirror -> initial copy of a newly mirrored database to the other members (doc/plan.md 15.18).
/// Documented IRIS procedure, automated: on the primary ExternalFreeze -> copy IRIS.DAT to a local staging file ->
/// ExternalThaw (always); then the file is streamed in chunks to every other member found in the node registry
/// (IMPHC REST, /mirror/copy/receive/*, sha256 checked); the member places it, mounts it, ActivateMirroredDatabase +
/// CatchupDB. Manual mode uses Needs / Activate on the member after the user copied the file themselves.
/// Job state lives in ^IMPHC.MirrorCopy(id) (polled via GET /mirror/copy/:id), every step is audited in IMPHC.Data.AuditLog.
Class IMPHC.Portal.MirrorCopy Extends %RegisteredObject
{

/// Raw bytes per chunk (sent base64 in a JSON body).
Parameter CHUNK = 1048576;

ClassMethod StagingDir(override As %String = "") As %String [ Private ]
{
    set dir = ##class(%File).NormalizeDirectory($SELECT(override '= "": override, 1: $SYSTEM.Util.ManagerDirectory() _ "imphc-copy"))
    do:'##class(%File).DirectoryExists(dir) ##class(%File).CreateDirectoryChain(dir)
    quit dir
}

ClassMethod HashFile(file As %String) As %String [ Private ]
{
    set s = ##class(%Stream.FileBinary).%New()
    do s.LinkToFile(file)
    quit $SYSTEM.Encryption.Base64Encode($SYSTEM.Encryption.SHAHashStream(256, s))
}

/// Is a database CONFIGURED (Config.Databases) for this directory? SYS.Database.%ExistsId only says an IRIS.DAT is there.
ClassMethod Configured(dir As %String) As %Boolean [ Private ]
{
    set iter = ##class(IMPHC.Portal.Databases).List().%GetIterator()
    set found = 0
    while iter.%GetNext(, .db) { if db.directory = dir set found = 1 quit }
    quit found
}

ClassMethod Dir(directory As %String) As %String [ Private ]
{
    quit $SELECT(($EXTRACT(directory, *) = "/") || (directory = ""): directory, 1: directory _ "/")
}

/// IRIS returns plain 0/1 or "0,<text>" from ActivateMirroredDatabase / CatchupDB, a %Status elsewhere.
ClassMethod Err(rc) As %String [ Private ]
{
    quit $SELECT($LISTVALID(rc): $SYSTEM.Status.GetOneErrorText(rc), $PIECE(rc, ",", 2, *) '= "": $PIECE(rc, ",", 2, *), 1: "returned " _ rc)
}

// ---- job state --------------------------------------------------------------------------------

ClassMethod Put(id As %String, field As %String, value As %String) [ Private ]
{
    set ^IMPHC.MirrorCopy(id, "f", field) = value
}

ClassMethod PutM(id As %String, member As %String, state As %String, message As %String = "") [ Private ]
{
    set ^IMPHC.MirrorCopy(id, "m", member) = $LISTBUILD(state, message)
}

ClassMethod Get(id As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if '$DATA(^IMPHC.MirrorCopy(+id, "f")) {
        set sc = $$$ERROR($$$GeneralError, "Copy job " _ id _ " not found")
        quit {}
    }
    set id = +id, r = {"id": (id), "members": []}
    set f = "" for {
        set f = $ORDER(^IMPHC.MirrorCopy(id, "f", f)) quit:f=""
        do r.%Set(f, ^IMPHC.MirrorCopy(id, "f", f), $SELECT((f = "bytes") || (f = "size"): "number", 1: "string"))
    }
    set m = "" for {
        set m = $ORDER(^IMPHC.MirrorCopy(id, "m", m)) quit:m=""
        set v = ^IMPHC.MirrorCopy(id, "m", m)
        do r.members.%Push({"member": (m), "state": ($LIST(v, 1)), "message": ($LIST(v, 2))})
    }
    quit r
}

/// Most recent jobs first.
ClassMethod List() As %DynamicArray
{
    set result = [], id = "", n = 0
    for {
        set id = $ORDER(^IMPHC.MirrorCopy(id), -1) quit:((id = "") || ($INCREMENT(n) > 20))
        continue:'$DATA(^IMPHC.MirrorCopy(id, "f"))
        do result.%Push(..Get(id))
    }
    quit result
}

ClassMethod Finish(id As %String, state As %String, message As %String = "") [ Private ]
{
    do ..Put(id, "state", state)
    do ..Put(id, "message", message)
    do ..Put(id, "finishedUTC", $ZDATETIME($ZTIMESTAMP, 3, 1, 3))
    do ##class(IMPHC.Data.AuditLog).Record($GET(^IMPHC.MirrorCopy(id, "f", "actor")), "mirror-copy", "initial copy of " _ $GET(^IMPHC.MirrorCopy(id, "f", "directory")) _ " (job " _ id _ "): " _ state _ $SELECT(message '= "": " - " _ message, 1: ""))
}

// ---- primary: the job -------------------------------------------------------------------------

/// payload: {directory, freezeTimeout (s, 1-3600, default 600: ExternalFreezeTimeOut, how long other processes may keep
/// updating before IRIS stalls them), stagingDir, testDelay (tests: seconds to hold the freeze)}.
/// Returns at once; the job runs in the background.
ClassMethod Start(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, dir = ..Dir(payload.directory)
    if '$SYSTEM.Mirror.IsPrimary() {
        set sc = $$$ERROR($$$GeneralError, "The initial copy has to be started on the mirror primary")
    } elseif ('##class(SYS.Database).%ExistsId(dir)) || '##class(SYS.Database).%OpenId(dir).Mirrored {
        set sc = $$$ERROR($$$GeneralError, dir _ " is not a mirrored database")
    } else {
        lock +^IMPHC.MirrorCopy("run"):0
        if $TEST { lock -^IMPHC.MirrorCopy("run") } else { set sc = $$$ERROR($$$GeneralError, "Another initial copy is already running") }
    }
    quit:$$$ISERR(sc) {"ok": false}
    set name = "", iter = ##class(IMPHC.Portal.Mirror).Databases().%GetIterator()
    while iter.%GetNext(, .db) { set:(db.directory = dir) name = db.name }
    set id = $INCREMENT(^IMPHC.MirrorCopy)
    set fz = +payload.freezeTimeout
    set:((fz < 1) || (fz > 3600)) fz = 600
    set ^IMPHC.MirrorCopy(id, "f", "state") = "Queued", ^IMPHC.MirrorCopy(id, "f", "directory") = dir, ^IMPHC.MirrorCopy(id, "f", "name") = name
    set ^IMPHC.MirrorCopy(id, "f", "mirrorDBName") = ##class(SYS.Database).%OpenId(dir).MirrorDBName
    set ^IMPHC.MirrorCopy(id, "f", "actor") = $USERNAME, ^IMPHC.MirrorCopy(id, "f", "startedUTC") = $ZDATETIME($ZTIMESTAMP, 3, 1, 3)
    set ^IMPHC.MirrorCopy(id, "o", "freezeTimeout") = fz, ^IMPHC.MirrorCopy(id, "o", "testDelay") = +payload.testDelay, ^IMPHC.MirrorCopy(id, "o", "stagingDir") = payload.stagingDir
    job ##class(IMPHC.Portal.MirrorCopy).Run(id)
    quit {"ok": true, "copyId": (id)}
}

ClassMethod Run(id As %String)
{
    try { do ..Execute(id) } catch ex { do ..Finish(id, "Failed", ex.DisplayString()) }
}

ClassMethod Execute(id As %String) [ Private ]
{
    set dir = ^IMPHC.MirrorCopy(id, "f", "directory"), fz = ^IMPHC.MirrorCopy(id, "o", "freezeTimeout"), delay = ^IMPHC.MirrorCopy(id, "o", "testDelay")
    lock +^IMPHC.MirrorCopy("run"):0
    if '$TEST { do ..Finish(id, "Failed", "Another initial copy is already running") quit }
    set file = ..StagingDir(^IMPHC.MirrorCopy(id, "o", "stagingDir")) _ "copy" _ id _ ".dat"
    do ..Put(id, "state", "Freezing")
    do ##class(IMPHC.Data.AuditLog).Record(^IMPHC.MirrorCopy(id, "f", "actor"), "mirror-copy", "initial copy of " _ dir _ " started (job " _ id _ "): ExternalFreeze (write daemon suspended) for the local file copy")

    // Frozen window: only the write daemon is suspended (non-clustered IRIS): other processes keep updating buffers + journal and
    // are only stalled if the buffers run out or after fz seconds (ExternalFreezeTimeOut, system default 600). There is NO
    // auto-thaw, so the thaw below must always run. Nothing here writes a global, to stay clear of any stall.
    set frozen = 0, err = ""
    try {
        set fsc = ##class(Backup.General).ExternalFreeze("", "IMPHC initial mirror copy " _ id, 1, 10, 0, 0, fz)
        if $$$ISERR(fsc) {
            set err = "ExternalFreeze failed: " _ ..Err(fsc)
        } else {
            set frozen = 1
            hang:delay delay
            if '##class(%File).CopyFile(dir _ "IRIS.DAT", file, 1, .rc) set err = "Copying IRIS.DAT failed (OS code " _ $GET(rc) _ ")"
        }
    } catch ex { set err = ex.DisplayString() }
    if frozen {
        set tsc = ##class(Backup.General).ExternalThaw()
        set:$$$ISERR(tsc) err = err _ $SELECT(err '= "": "; ", 1: "") _ "ExternalThaw failed: " _ ..Err(tsc) _ " (run Backup.General.ExternalThaw() on the primary by hand!)"
    }
    if err '= "" {
        do ##class(%File).Delete(file)
        do ..Finish(id, "Failed", err _ " - writes on the primary are not frozen")
        quit
    }

    do ..Put(id, "state", "Hashing")
    set size = ##class(%File).GetFileSize(file), hash = ..HashFile(file)
    do ..Put(id, "bytes", size)
    do ..Put(id, "sha256", hash)
    set self = ##class(IMPHC.Portal.Sync).LocalMemberName(), pending = 0, iter = ##class(IMPHC.Portal.Mirror).Monitor().members.%GetIterator()
    while iter.%GetNext(, .mem) {
        continue:(mem.MemberName = self)
        set member = mem.MemberName, node = ..NodeFor(member)
        if '$ISOBJECT(node) {
            do ..PutM(id, member, "manual-needed", "Not in the IMPHC node registry (or not tested yet): copy the database by hand, then use Activate + Catch up on that member")
            set pending = 1
            continue
        }
        do ..Put(id, "state", "Sending")
        do ..PutM(id, member, "Sending", "0 / " _ size _ " bytes")
        set ok = ..SendTo(id, node, member, file, size, hash, .msg)
        do ..PutM(id, member, $SELECT(ok: "Done", 1: "Failed"), msg)
        do ##class(IMPHC.Data.AuditLog).Record(^IMPHC.MirrorCopy(id, "f", "actor"), "mirror-copy", "copy of " _ dir _ " to " _ member _ ": " _ $SELECT(ok: "done", 1: "failed - " _ msg), node.Hostname)
        set:'ok pending = 1
    }
    do ##class(%File).Delete(file)
    do ..Finish(id, $SELECT(pending: "Partial", 1: "Done"), $SELECT(pending: "Some members need attention (see members)", 1: ""))
}

ClassMethod NodeFor(member As %String) As IMPHC.Data.Node [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM IMPHC_Data.Node WHERE MirrorMemberName = ?", member)
    quit:'rs.%Next() ""
    quit ##class(IMPHC.Data.Node).%OpenId(rs.%Get("ID"))
}

/// Streams the staging file to one member and waits until its copy is an active, caught-up mirrored database.
/// Returns 1 on success; msg says what happened either way.
ClassMethod SendTo(id As %String, node As IMPHC.Data.Node, member As %String, file As %String, size As %Integer, hash As %String, Output msg As %String) As %Boolean [ Private ]
{
    set dir = ^IMPHC.MirrorCopy(id, "f", "directory"), msg = ""
    set r = ##class(IMPHC.Portal.Nodes).Call(node, "POST", "/mirror/copy/receive/begin", {"directory": (dir), "name": (^IMPHC.MirrorCopy(id, "f", "name")), "size": (size), "sha256": (hash)}, .sc, , 60)
    if $$$ISERR(sc) { set msg = $SYSTEM.Status.GetErrorText(sc) quit 0 }
    if r.alreadyActive { set msg = "Already an active mirrored database on this member" quit 1 }
    set token = r.token, off = 0, stream = ##class(%Stream.FileBinary).%New()
    do stream.LinkToFile(file)
    while 'stream.AtEnd {
        set data = stream.Read(..#CHUNK)
        do ##class(IMPHC.Portal.Nodes).Call(node, "POST", "/mirror/copy/receive/chunk", {"token": (token), "offset": (off), "data": ($SYSTEM.Encryption.Base64Encode(data))}, .sc, , 120)
        if $$$ISERR(sc) { set msg = $SYSTEM.Status.GetErrorText(sc) do ..Abort(node, token) quit }
        set off = off + $LENGTH(data)
        do ..PutM(id, member, "Sending", off _ " / " _ size _ " bytes")
    }
    quit:$$$ISERR(sc) 0
    do ..PutM(id, member, "Activating", "")
    do ##class(IMPHC.Portal.Nodes).Call(node, "POST", "/mirror/copy/receive/finish", {"token": (token)}, .sc, , 900)
    if $$$ISERR(sc) { set msg = $SYSTEM.Status.GetErrorText(sc) do ..Abort(node, token) quit 0 }
    do ..PutM(id, member, "Verifying", "")
    for i = 1:1:60 {
        set mon = ##class(IMPHC.Portal.Nodes).Call(node, "GET", "/mirror/monitor", , .sc, , 30)
        if $$$ISOK(sc) {
            set iter = mon.databases.%GetIterator()
            while iter.%GetNext(, .row) {
                if (row.Directory = dir) && (row.Latency = "Caught up") && (row.MirrorStatus = "Dejournaling") set msg = "Active mirrored database, caught up (" _ row.MirrorStatus _ ")" quit
            }
            quit:(msg '= "")
        }
        hang 3
    }
    if msg = "" set msg = "Copied and activated, but the database did not report 'Caught up' within 3 minutes"
    quit ($EXTRACT(msg, 1, 6) = "Active")
}

ClassMethod Abort(node As IMPHC.Data.Node, token As %String) [ Private ]
{
    do ##class(IMPHC.Portal.Nodes).Call(node, "POST", "/mirror/copy/receive/abort", {"token": (token)}, , , 30)
}

// ---- member: receive the file ----------------------------------------------------------------

/// payload: {directory, name, size, sha256}. Checks the target and opens a staging file; returns {token}.
ClassMethod ReceiveBegin(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, dir = ..Dir(payload.directory), name = payload.name, size = +payload.size
    if '$SYSTEM.Mirror.IsMember() || $SYSTEM.Mirror.IsPrimary() {
        set sc = $$$ERROR($$$GeneralError, "Not a backup/async mirror member")
    } elseif ($EXTRACT(dir) '= "/") || (dir [ "..") || '$MATCH(name, "[A-Za-z0-9_%-]+") || (size < 1) || (payload.sha256 = "") {
        set sc = $$$ERROR($$$GeneralError, "directory (absolute), name, size and sha256 are required")
    } elseif ##class(Config.Databases).Exists(name, .cfg) && (cfg.Directory '= dir) {
        set sc = $$$ERROR($$$GeneralError, "Database name " _ name _ " is already configured for " _ cfg.Directory)
    } elseif '..Configured(dir) && ##class(%File).Exists(dir _ "IRIS.DAT") {
        set sc = $$$ERROR($$$GeneralError, dir _ "IRIS.DAT exists but is not a configured database; remove it or use Activate + Catch up")
    } elseif ..Configured(dir) {
        set db = ##class(SYS.Database).%OpenId(dir)
        if 'db.Mirrored {
            set sc = $$$ERROR($$$GeneralError, "A non-mirrored database already exists at " _ dir _ "; delete it first")
        } elseif db.InActiveMirror && 'db.MirrorActivationRequired {
            quit {"ok": true, "alreadyActive": true}
        }
    }
    quit:$$$ISERR(sc) {"ok": false}
    set staging = ..StagingDir()
    do ##class(%File).GetDirectorySpace(staging, .free, , 0)
    if free < (2 * size) {
        set sc = $$$ERROR($$$GeneralError, "Not enough free space in " _ staging _ " (needs " _ (2 * size) _ " bytes, " _ free _ " free)")
        quit {"ok": false}
    }
    set token = $INCREMENT(^IMPHC.MirrorCopy("rx")), file = staging _ "rx" _ token _ ".dat"
    do ##class(%File).Delete(file)
    set ^IMPHC.MirrorCopy("rx", token) = $LISTBUILD(dir, name, file, size, payload.sha256)
    quit {"ok": true, "token": (token)}
}

ClassMethod ReceiveChunk(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, token = +payload.token
    if '$DATA(^IMPHC.MirrorCopy("rx", token)) { set sc = $$$ERROR($$$GeneralError, "Unknown transfer " _ token) quit {"ok": false} }
    set rx = ^IMPHC.MirrorCopy("rx", token), file = $LIST(rx, 3), have = $SELECT(##class(%File).Exists(file): ##class(%File).GetFileSize(file), 1: 0)
    if +payload.offset '= have {
        set sc = $$$ERROR($$$GeneralError, "Offset mismatch: expected " _ have _ ", got " _ +payload.offset)
        quit {"ok": false}
    }
    set data = $SYSTEM.Encryption.Base64Decode(payload.data)
    if have + $LENGTH(data) > $LIST(rx, 4) { set sc = $$$ERROR($$$GeneralError, "More data than announced") quit {"ok": false} }
    set stream = ##class(%Stream.FileBinary).%New()
    set sc = stream.LinkToFile(file)
    do stream.MoveToEnd()
    set:$$$ISOK(sc) sc = stream.Write(data)
    set:$$$ISOK(sc) sc = stream.%Save()
    quit {"ok": ($$$ISOK(sc)), "received": (have + $LENGTH(data))}
}

ClassMethod ReceiveAbort(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, token = +payload.token
    if $DATA(^IMPHC.MirrorCopy("rx", token)) {
        do ##class(%File).Delete($LIST(^IMPHC.MirrorCopy("rx", token), 3))
        kill ^IMPHC.MirrorCopy("rx", token)
    }
    quit {"ok": true}
}

/// Verifies size + sha256, places the file as dir/IRIS.DAT (config created if missing), mounts, activates, catches up.
/// On any failure the member is put back as it was: nothing half-mounted, no new config, no stray file.
ClassMethod ReceiveFinish(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, token = +payload.token
    if '$DATA(^IMPHC.MirrorCopy("rx", token)) { set sc = $$$ERROR($$$GeneralError, "Unknown transfer " _ token) quit {"ok": false} }
    set rx = ^IMPHC.MirrorCopy("rx", token), dir = $LIST(rx, 1), name = $LIST(rx, 2), file = $LIST(rx, 3)
    if (##class(%File).GetFileSize(file) '= $LIST(rx, 4)) || (..HashFile(file) '= $LIST(rx, 5)) {
        set sc = $$$ERROR($$$GeneralError, "Received file is incomplete or its sha256 does not match")
    } else {
        set sc = ..Install(dir, name, file)
    }
    do ..ReceiveAbort({"token": (token)})
    do ##class(IMPHC.Data.AuditLog).Record($USERNAME, "mirror-copy", "received initial copy of " _ dir _ " (" _ name _ "): " _ $SELECT($$$ISOK(sc): "activated", 1: $SYSTEM.Status.GetErrorText(sc)))
    quit {"ok": ($$$ISOK(sc))}
}

ClassMethod Install(dir As %String, name As %String, file As %String) As %Status [ Private ]
{
    set existed = ..Configured(dir), cfgCreated = 0, sc = $$$OK
    if existed {
        if ##class(SYS.Database).%OpenId(dir).Mounted set sc = ##class(SYS.Database).DismountDatabase(dir)
    } elseif '##class(%File).DirectoryExists(dir) {
        set sc = ##class(%File).CreateDirectoryChain(dir)
    }
    if $$$ISOK(sc), '##class(%File).CopyFile(file, dir _ "IRIS.DAT", 1, .rc) set sc = $$$ERROR($$$GeneralError, "Placing IRIS.DAT failed (OS code " _ $GET(rc) _ ")")
    if $$$ISOK(sc) {
        if ##class(Config.Databases).Exists(name) {
            set sc = ##class(SYS.Database).MountDatabase(dir, 0, 0, 0)
        } else {
            set props("Directory") = dir, cfgCreated = 1
            set sc = ##class(Config.Databases).Create(name, .props)
        }
    }
    set:$$$ISOK(sc) sc = ..ActivateDir(dir)
    if $$$ISERR(sc) {
        // roll back, dismounted first so the file can go
        set err = sc
        if ##class(SYS.Database).%ExistsId(dir), ##class(SYS.Database).%OpenId(dir).Mounted do ##class(SYS.Database).DismountDatabase(dir)
        do:cfgCreated ##class(Config.Databases).Delete(name)
        do:'existed ##class(%File).Delete(dir _ "IRIS.DAT")
        set sc = err
    }
    quit sc
}

// ---- member: activate + catch up (manual mode, and the last step of the automatic one) ---------

/// Mount if needed, ActivateMirroredDatabase if it asks for it, then CatchupDB.
ClassMethod ActivateDir(dir As %String) As %Status [ Private ]
{
    set db = ##class(SYS.Database).%OpenId(dir)
    quit:'$ISOBJECT(db) $$$ERROR($$$GeneralError, dir _ " is not a configured database")
    quit:'db.Mirrored $$$ERROR($$$GeneralError, dir _ " carries no mirror information (not a copy of a mirrored database)")
    if 'db.Mounted {
        set sc = ##class(SYS.Database).MountDatabase(dir, 0, 0, 0)
        quit:$$$ISERR(sc) sc
        set db = ##class(SYS.Database).%OpenId(dir)
    }
    if db.MirrorActivationRequired {
        set rc = ##class(SYS.Mirror).ActivateMirroredDatabase(dir)
        quit:(+$PIECE(rc, ",") '= 1) $$$ERROR($$$GeneralError, "ActivateMirroredDatabase: " _ ..Err(rc))
    }
    set rc = ##class(SYS.Mirror).CatchupDB($LISTBUILD(+$ZUTIL(49, dir)))
    quit:(+$PIECE(rc, ",") '= 1) $$$ERROR($$$GeneralError, "CatchupDB: " _ ..Err(rc))
    quit $$$OK
}

/// payload: {directory, name?}. Manual mode "Activate + Catch up": the file is already in place (copied by the user).
/// A directory that holds an IRIS.DAT but is not configured yet gets the database config `name` first.
ClassMethod Activate(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, dir = ..Dir(payload.directory), name = payload.name
    if '$SYSTEM.Mirror.IsMember() || $SYSTEM.Mirror.IsPrimary() {
        set sc = $$$ERROR($$$GeneralError, "Run this on a backup or async member")
    } elseif '..Configured(dir) {
        if '##class(%File).Exists(dir _ "IRIS.DAT") {
            set sc = $$$ERROR($$$GeneralError, "No IRIS.DAT in " _ dir _ ": copy the database file there first")
        } elseif '$MATCH(name, "[A-Za-z0-9_%-]+") {
            set sc = $$$ERROR($$$GeneralError, "name (local database name) is required to register " _ dir)
        } elseif ##class(Config.Databases).Exists(name) {
            set sc = $$$ERROR($$$GeneralError, "Database name " _ name _ " already exists")
        } else {
            set props("Directory") = dir
            set sc = ##class(Config.Databases).Create(name, .props)
            do:$$$ISERR(sc) ##class(Config.Databases).Delete(name)
        }
    }
    set:$$$ISOK(sc) sc = ..ActivateDir(dir)
    do ##class(IMPHC.Data.AuditLog).Record($USERNAME, "mirror-copy", "activate + catch up " _ dir _ ": " _ $SELECT($$$ISOK(sc): "done", 1: $SYSTEM.Status.GetErrorText(sc)))
    quit {"directory": (dir), "ok": ($$$ISOK(sc))}
}

/// What needs action on THIS member: mirrored databases it does not have yet (missing), and local mirrored
/// databases that wait for ActivateMirroredDatabase ("activate") or are not part of the active mirror ("catchup",
/// e.g. dismounted on a backup).
ClassMethod Needs() As %DynamicObject
{
    set mon = ##class(IMPHC.Portal.Mirror).Monitor()
    quit:'mon.isMember {"isMember": false, "role": "", "missing": [], "local": []}
    set result = {"isMember": true, "role": (mon.role), "missing": (mon.missingDatabases), "local": []}
    quit:(mon.role = "Primary") result
    set iter = ##class(IMPHC.Portal.Mirror).Databases().%GetIterator()
    while iter.%GetNext(, .db) {
        continue:'db.mirrored
        set sys = ##class(SYS.Database).%OpenId(db.directory)
        set kind = $SELECT(sys.MirrorActivationRequired: "activate", 'sys.InActiveMirror: "catchup", 1: "")
        do:(kind '= "") result.local.%Push({"name": (db.name), "directory": (db.directory), "mirrorDBName": (db.mirrorDBName), "kind": (kind), "mounted": (sys.Mounted = 1)})
    }
    quit result
}

}
