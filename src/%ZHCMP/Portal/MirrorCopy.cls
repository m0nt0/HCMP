/// Mirror -> initial copy of a newly mirrored database to the other members (doc/plan.md 15.18).
/// On the primary a full online backup of just this database (Backup.Online.Run "F"; NEVER ExternalFreeze / SuspendWD: the
/// write daemon is only paused briefly and internally, independent of the DB size). Every file of the backup directory
/// (manifest included) is streamed in chunks to every other member found in the node registry (HCMP REST,
/// /mirror/copy/receive/*, sha256 per file); the member runs Backup.Online.Restore + FinishRestore, mounts, ActivateMirroredDatabase
/// + CatchupDB. Manual mode uses Needs / Activate on the member after the user copied the database themselves.
/// Job state lives in ^%ZHCMP.MirrorCopy(id) (polled via GET /mirror/copy/:id), every step is audited in %ZHCMP.Data.AuditLog.
Class %ZHCMP.Portal.MirrorCopy Extends %RegisteredObject
{

/// Raw bytes per chunk (sent base64 in a JSON body).
Parameter CHUNK = 1048576;

ClassMethod StagingDir(override As %String = "") As %String [ Private ]
{
    set dir = ##class(%File).NormalizeDirectory($SELECT(override '= "": override, 1: $SYSTEM.Util.ManagerDirectory() _ "hcmp-copy"))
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
    set iter = ##class(%ZHCMP.Portal.Databases).List().%GetIterator()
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
    set ^%ZHCMP.MirrorCopy(id, "f", field) = value
}

ClassMethod PutM(id As %String, member As %String, state As %String, message As %String = "") [ Private ]
{
    set ^%ZHCMP.MirrorCopy(id, "m", member) = $LISTBUILD(state, message)
}

ClassMethod Get(id As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if '$DATA(^%ZHCMP.MirrorCopy(+id, "f")) {
        set sc = $$$ERROR($$$GeneralError, "Copy job " _ id _ " not found")
        quit {}
    }
    set id = +id, r = {"id": (id), "members": []}
    set f = "" for {
        set f = $ORDER(^%ZHCMP.MirrorCopy(id, "f", f)) quit:f=""
        do r.%Set(f, ^%ZHCMP.MirrorCopy(id, "f", f), $SELECT((f = "bytes") || (f = "size"): "number", 1: "string"))
    }
    set m = "" for {
        set m = $ORDER(^%ZHCMP.MirrorCopy(id, "m", m)) quit:m=""
        set v = ^%ZHCMP.MirrorCopy(id, "m", m)
        do r.members.%Push({"member": (m), "state": ($LIST(v, 1)), "message": ($LIST(v, 2))})
    }
    quit r
}

/// Most recent jobs first.
ClassMethod List() As %DynamicArray
{
    set result = [], id = "", n = 0
    for {
        set id = $ORDER(^%ZHCMP.MirrorCopy(id), -1) quit:((id = "") || ($INCREMENT(n) > 20))
        continue:'$DATA(^%ZHCMP.MirrorCopy(id, "f"))
        do result.%Push(..Get(id))
    }
    quit result
}

ClassMethod Finish(id As %String, state As %String, message As %String = "") [ Private ]
{
    do ..Put(id, "state", state)
    do ..Put(id, "message", message)
    do ..Put(id, "finishedUTC", $ZDATETIME($ZTIMESTAMP, 3, 1, 3))
    do ##class(%ZHCMP.Data.AuditLog).Record($GET(^%ZHCMP.MirrorCopy(id, "f", "actor")), "mirror-copy", "initial copy of " _ $GET(^%ZHCMP.MirrorCopy(id, "f", "directory")) _ " (job " _ id _ "): " _ state _ $SELECT(message '= "": " - " _ message, 1: ""))
}

// ---- primary: the job -------------------------------------------------------------------------

/// payload: {directory, stagingDir (optional)}.
/// Returns at once; the job runs in the background.
ClassMethod Start(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, dir = ..Dir(payload.directory)
    if '$SYSTEM.Mirror.IsPrimary() {
        set sc = $$$ERROR($$$GeneralError, "The initial copy has to be started on the mirror primary")
    } elseif ('##class(SYS.Database).%ExistsId(dir)) || '##class(SYS.Database).%OpenId(dir).Mirrored {
        set sc = $$$ERROR($$$GeneralError, dir _ " is not a mirrored database")
    } else {
        lock +^%ZHCMP.MirrorCopy("run"):0
        if $TEST { lock -^%ZHCMP.MirrorCopy("run") } else { set sc = $$$ERROR($$$GeneralError, "Another initial copy is already running") }
    }
    quit:$$$ISERR(sc) {"ok": false}
    set name = "", iter = ##class(%ZHCMP.Portal.Mirror).Databases().%GetIterator()
    while iter.%GetNext(, .db) { set:(db.directory = dir) name = db.name }
    set id = $INCREMENT(^%ZHCMP.MirrorCopy)
    set ^%ZHCMP.MirrorCopy(id, "f", "state") = "Queued", ^%ZHCMP.MirrorCopy(id, "f", "directory") = dir, ^%ZHCMP.MirrorCopy(id, "f", "name") = name
    set ^%ZHCMP.MirrorCopy(id, "f", "mirrorDBName") = ##class(SYS.Database).%OpenId(dir).MirrorDBName
    set ^%ZHCMP.MirrorCopy(id, "f", "actor") = $USERNAME, ^%ZHCMP.MirrorCopy(id, "f", "startedUTC") = $ZDATETIME($ZTIMESTAMP, 3, 1, 3)
    set ^%ZHCMP.MirrorCopy(id, "o", "stagingDir") = payload.stagingDir
    set ^%ZHCMP.MirrorCopy(id, "o", "replace") = ''payload.replaceExisting
    // members without a stored service account are called with the starter's own login: hand it to the job encrypted,
    // the job deletes it as soon as it has read it
    if $ISOBJECT($GET(%request)) set ^%ZHCMP.MirrorCopy(id, "o", "auth") = ##class(%ZHCMP.Util.Secrets).Encrypt(%request.GetCgiEnv("HTTP_AUTHORIZATION"))
    job ##class(%ZHCMP.Portal.MirrorCopy).Run(id)
    quit {"ok": true, "copyId": (id)}
}

ClassMethod Run(id As %String)
{
    new %HCMPCallerAuth
    set enc = $GET(^%ZHCMP.MirrorCopy(id, "o", "auth"))
    kill ^%ZHCMP.MirrorCopy(id, "o", "auth")
    set:(enc '= "") %HCMPCallerAuth = ##class(%ZHCMP.Util.Secrets).Decrypt(enc)
    try { do ..Execute(id) } catch ex { do ..Finish(id, "Failed", ex.DisplayString()) }
}

ClassMethod Execute(id As %String) [ Private ]
{
    set dir = ^%ZHCMP.MirrorCopy(id, "f", "directory"), name = ^%ZHCMP.MirrorCopy(id, "f", "name")
    lock +^%ZHCMP.MirrorCopy("run"):0
    if '$TEST { do ..Finish(id, "Failed", "Another initial copy is already running") quit }
    set bdir = ..StagingDir(^%ZHCMP.MirrorCopy(id, "o", "stagingDir")) _ "copy" _ id _ "/"
    do ..Put(id, "state", "Backing up")
    do ##class(%ZHCMP.Data.AuditLog).Record(^%ZHCMP.MirrorCopy(id, "f", "actor"), "mirror-copy", "initial copy of " _ dir _ " started (job " _ id _ "): online backup (brief internal write-daemon pauses, no freeze)")
    set err = ..Backup(id, name, bdir)
    if err '= "" {
        do ##class(%File).RemoveDirectoryTree(bdir)
        do ..Finish(id, "Failed", err)
        quit
    }

    do ..Put(id, "state", "Hashing")
    do ..Files(bdir, "", .files)
    set total = 0, rel = ""
    for {
        set rel = $ORDER(files(rel)) quit:rel=""
        set files(rel) = $LISTBUILD(##class(%File).GetFileSize(bdir _ rel), ..HashFile(bdir _ rel)), total = total + $LIST(files(rel), 1)
    }
    do ..Put(id, "bytes", total)
    set self = ##class(%ZHCMP.Portal.Sync).LocalMemberName(), pending = 0, iter = ##class(%ZHCMP.Portal.Mirror).Monitor().members.%GetIterator()
    while iter.%GetNext(, .mem) {
        continue:(mem.MemberName = self)
        set member = mem.MemberName, node = ..NodeFor(member)
        if '$ISOBJECT(node) {
            do ..PutM(id, member, "manual-needed", "Not in the HCMP node registry (or not tested yet): copy the database by hand, then use Activate + Catch up on that member")
            set pending = 1
            continue
        }
        do ..Put(id, "state", "Sending")
        do ..PutM(id, member, "Sending", "0 / " _ total _ " bytes")
        set ok = ..SendTo(id, node, member, bdir, .files, total, .msg)
        do ..PutM(id, member, $SELECT(ok: "Done", 1: "Failed"), msg)
        do ##class(%ZHCMP.Data.AuditLog).Record(^%ZHCMP.MirrorCopy(id, "f", "actor"), "mirror-copy", "copy of " _ dir _ " to " _ member _ ": " _ $SELECT(ok: "done", 1: "failed - " _ msg), node.Hostname)
        set:'ok pending = 1
    }
    do ##class(%File).RemoveDirectoryTree(bdir)
    do ..Finish(id, $SELECT(pending: "Partial", 1: "Done"), $SELECT(pending: "Some members need attention (see members)", 1: ""))
}

/// Full online backup of ONE database into bdir; returns "" or the error. The Backup.General database list is replaced by this
/// database for the run and ALWAYS put back (also after an error). No ExternalFreeze / SuspendWD anywhere: the write daemon is
/// only paused by IRIS itself for a few seconds in total, independent of the database size.
ClassMethod Backup(id As %String, name As %String, bdir As %String) As %String [ Private ]
{
    set err = "", saved = "", listChanged = 0
    try {
        if ##class(Backup.General).GetAbortStatus() { set err = "A backup abort is in progress on this instance" quit }
        // shortcut: IRIS has no "is a backup running" call; our run lock plus Backup.Online.Run (it fails while another backup
        // is active) are the guard. AbortBackup is deliberately never called: it would kill somebody else's backup.
        if '##class(%File).CreateDirectoryChain(bdir) { set err = "Cannot create the backup directory " _ bdir quit }
        set rs = ##class(%ResultSet).%New("Backup.General:DatabaseList")
        do rs.Execute()
        while rs.Next() { set saved = saved _ $LISTBUILD(rs.GetData(1)) }
        set listChanged = 1
        set sc = ##class(Backup.General).ClearDatabaseList()
        set:$$$ISOK(sc) sc = ##class(Backup.General).AddDatabaseToList(name)
        set:$$$ISOK(sc) sc = ##class(Backup.Online).Run("F", bdir, "HCMP initial mirror copy " _ id)
        if $$$ISERR(sc) { set err = "Online backup failed: " _ $SYSTEM.Status.GetOneErrorText(sc) quit }
        set sc = ##class(Backup.Online).GetManifest(bdir, .man)
        if $$$ISERR(sc) { set err = "Backup manifest unreadable: " _ $SYSTEM.Status.GetOneErrorText(sc) quit }
        do ..Put(id, "firstJournalForRecovery", man.firstJournalForRecovery)
    } catch ex { set err = ex.DisplayString() }
    if listChanged {
        set rsc = ##class(Backup.General).ClearDatabaseList()
        // put back every entry even if one fails (e.g. a DB deleted meanwhile): a short list would silently shrink the user's backups
        for i = 1:1:$LISTLENGTH(saved) { set asc = ##class(Backup.General).AddDatabaseToList($LIST(saved, i)) set:$$$ISERR(asc)&&$$$ISOK(rsc) rsc = asc }
        set:$$$ISERR(rsc) err = err _ $SELECT(err '= "": "; ", 1: "") _ "could not restore the Backup.General database list: " _ $SYSTEM.Status.GetOneErrorText(rsc) _ " (it was: " _ $LISTTOSTRING(saved) _ ")"
    }
    quit err
}

/// files(relativePath) for every file below root (recursive).
ClassMethod Files(root As %String, sub As %String, ByRef files) [ Private ]
{
    set rs = ##class(%File).FileSetFunc(root _ sub, "*", , 1)
    while rs.%Next() {
        set rel = sub _ rs.%Get("ItemName")
        if rs.%Get("Type") = "D" { do ..Files(root, rel _ "/", .files) } else { set files(rel) = "" }
    }
}

ClassMethod NodeFor(member As %String) As %ZHCMP.Data.Node [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM %ZHCMP_Data.Node WHERE MirrorMemberName = ?", member)
    quit:'rs.%Next() ""
    quit ##class(%ZHCMP.Data.Node).%OpenId(rs.%Get("ID"))
}

/// Streams every file of the backup directory to one member and waits until its restored copy is an active, caught-up
/// mirrored database. Returns 1 on success; msg says what happened either way.
ClassMethod SendTo(id As %String, node As %ZHCMP.Data.Node, member As %String, bdir As %String, ByRef files, total As %Integer, Output msg As %String) As %Boolean [ Private ]
{
    set dir = ^%ZHCMP.MirrorCopy(id, "f", "directory"), msg = "", sc = $$$OK, sent = 0, rel = "", last = "", fail = 0
    for { set rel = $ORDER(files(rel)) quit:rel=""  set last = rel }
    set rel = ""
    for {
        set rel = $ORDER(files(rel)) quit:rel=""
        set size = $LIST(files(rel), 1)
        set r = ##class(%ZHCMP.Portal.Nodes).Call(node, "POST", "/mirror/copy/receive/begin", {"directory": (dir), "name": (^%ZHCMP.MirrorCopy(id, "f", "name")), "size": (size), "sha256": ($LIST(files(rel), 2)), "group": ("j" _ id), "file": (rel), "total": (total), "replace": (+$GET(^%ZHCMP.MirrorCopy(id, "o", "replace")))}, .sc, , 60)
        if $$$ISERR(sc) { set msg = $SYSTEM.Status.GetErrorText(sc) quit }
        if r.alreadyActive { set msg = "Already an active mirrored database on this member" quit }
        set token = r.token, off = 0, stream = ##class(%Stream.FileBinary).%New()
        do stream.LinkToFile(bdir _ rel)
        while 'stream.AtEnd {
            set data = stream.Read(..#CHUNK)
            do ##class(%ZHCMP.Portal.Nodes).Call(node, "POST", "/mirror/copy/receive/chunk", {"token": (token), "offset": (off), "data": ($SYSTEM.Encryption.Base64Encode(data))}, .sc, , 120)
            if $$$ISERR(sc) { set msg = $SYSTEM.Status.GetErrorText(sc) do ..Abort(node, token) set fail = 1 quit }
            set off = off + $LENGTH(data), sent = sent + $LENGTH(data)
            do ..PutM(id, member, "Sending", sent _ " / " _ total _ " bytes (" _ rel _ ")")
        }
        quit:fail
        // every file is verified (size + sha256) by its finish; the last one also installs the whole backup
        if rel = last do ..PutM(id, member, "Activating", "restoring the backup")
        do ##class(%ZHCMP.Portal.Nodes).Call(node, "POST", "/mirror/copy/receive/finish", {"token": (token), "install": (rel = last)}, .sc, , 3600)
        if $$$ISERR(sc) { set msg = $SYSTEM.Status.GetErrorText(sc) do ..Abort(node, token) quit }
    }
    quit:(msg '= "") ($EXTRACT(msg, 1, 7) = "Already")
    do ..PutM(id, member, "Verifying", "")
    for i = 1:1:60 {
        set mon = ##class(%ZHCMP.Portal.Nodes).Call(node, "GET", "/mirror/monitor", , .sc, , 30)
        if $$$ISOK(sc) {
            set iter = mon.databases.%GetIterator()
            while iter.%GetNext(, .row) {
                if (row.Directory = dir) && (row.Latency = "Caught up") && (row.MirrorStatus = "Dejournaling") set msg = "Active mirrored database, caught up (" _ row.MirrorStatus _ ")" quit
            }
            quit:(msg '= "")
        }
        hang 3
    }
    if msg = "" set msg = "Restored and activated, but the database did not report 'Caught up' within 3 minutes"
    quit ($EXTRACT(msg, 1, 6) = "Active")
}

ClassMethod Abort(node As %ZHCMP.Data.Node, token As %String) [ Private ]
{
    do ##class(%ZHCMP.Portal.Nodes).Call(node, "POST", "/mirror/copy/receive/abort", {"token": (token)}, , , 30)
}

// ---- member: receive the backup files --------------------------------------------------------

/// payload: {directory, name, size, sha256, group?, file?, total?}. One call per backup file: group names the backup (staging
/// dir <mgr>/hcmp-copy/rx<group>/), file is its path inside the backup directory. Checks the target; returns {token}.
ClassMethod ReceiveBegin(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, dir = ..Dir(payload.directory), name = payload.name, size = +payload.size, total = +payload.total
    set:(total < size) total = size
    set token = $INCREMENT(^%ZHCMP.MirrorCopy("rx")), group = $SELECT(payload.group '= "": payload.group, 1: "t" _ token), rel = $SELECT(payload.file '= "": payload.file, 1: "file")
    if '$SYSTEM.Mirror.IsMember() || $SYSTEM.Mirror.IsPrimary() {
        set sc = $$$ERROR($$$GeneralError, "Not a backup/async mirror member")
    } elseif ($EXTRACT(dir) '= "/") || (dir [ "..") || '$MATCH(name, "[A-Za-z0-9_%-]+") || (size < 1) || (payload.sha256 = "") {
        set sc = $$$ERROR($$$GeneralError, "directory (absolute), name, size and sha256 are required")
    } elseif '$MATCH(group, "[A-Za-z0-9]+") || '$MATCH(rel, "[A-Za-z0-9_.%/ -]+") || (rel [ "..") || ($EXTRACT(rel) = "/") {
        set sc = $$$ERROR($$$GeneralError, "invalid group or file name")
    } elseif ##class(Config.Databases).Exists(name, .cfg) && (cfg.Directory '= dir) {
        set sc = $$$ERROR($$$GeneralError, "Database name " _ name _ " is already configured for " _ cfg.Directory)
    } elseif '..Configured(dir) && ##class(%File).Exists(dir _ "IRIS.DAT") {
        set sc = $$$ERROR($$$GeneralError, dir _ "IRIS.DAT exists but is not a configured database; remove it or use Activate + Catch up")
    } elseif ..Configured(dir) {
        set db = ##class(SYS.Database).%OpenId(dir)
        if 'db.Mirrored && 'payload.replace {
            set sc = $$$ERROR($$$GeneralError, "A non-mirrored database already exists at " _ dir _ " on this member: start the copy again with 'replace the members' database' (its file is kept as IRIS.DAT.pre-mirror-<time>)")
        } elseif db.InActiveMirror && 'db.MirrorActivationRequired {
            quit {"ok": true, "alreadyActive": true}
        }
    }
    quit:$$$ISERR(sc) {"ok": false}
    set staging = ..StagingDir()
    do ##class(%File).GetDirectorySpace(staging, .free, , 0)
    if free < (2 * total) {
        set sc = $$$ERROR($$$GeneralError, "Not enough free space in " _ staging _ " (needs " _ (2 * total) _ " bytes, " _ free _ " free)")
        quit {"ok": false}
    }
    set file = ..RxDir(group) _ rel
    do ##class(%File).CreateDirectoryChain(##class(%File).GetDirectory(file))
    do ##class(%File).Delete(file)
    set ^%ZHCMP.MirrorCopy("rx", token) = $LISTBUILD(dir, name, file, size, payload.sha256, group, +payload.replace)
    quit {"ok": true, "token": (token)}
}

ClassMethod RxDir(group As %String) As %String [ Private ]
{
    quit ..StagingDir() _ "rx" _ group _ "/"
}

/// Forgets every transfer of the group and deletes its staging dir.
ClassMethod DropGroup(group As %String) [ Private ]
{
    set t = ""
    for {
        set t = $ORDER(^%ZHCMP.MirrorCopy("rx", t)) quit:t=""
        kill:($LIST(^%ZHCMP.MirrorCopy("rx", t), 6) = group) ^%ZHCMP.MirrorCopy("rx", t)
    }
    do ##class(%File).RemoveDirectoryTree(..RxDir(group))
}

ClassMethod ReceiveChunk(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, token = +payload.token
    if '$DATA(^%ZHCMP.MirrorCopy("rx", token)) { set sc = $$$ERROR($$$GeneralError, "Unknown transfer " _ token) quit {"ok": false} }
    set rx = ^%ZHCMP.MirrorCopy("rx", token), file = $LIST(rx, 3), have = $SELECT(##class(%File).Exists(file): ##class(%File).GetFileSize(file), 1: 0)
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

/// Drops the whole backup (every file of the token's group).
ClassMethod ReceiveAbort(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, token = +payload.token
    do:$DATA(^%ZHCMP.MirrorCopy("rx", token)) ..DropGroup($LIST(^%ZHCMP.MirrorCopy("rx", token), 6))
    quit {"ok": true}
}

/// payload: {token, install (default 1)}. Verifies size + sha256 of that file. With install the whole backup (all files of the
/// group are there by now) is restored: Backup.Online.Restore + FinishRestore, config created if missing, mount, activate,
/// catch up. On any failure the member is put back as it was: nothing half-mounted, no new config, no stray file.
ClassMethod ReceiveFinish(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, token = +payload.token
    if '$DATA(^%ZHCMP.MirrorCopy("rx", token)) { set sc = $$$ERROR($$$GeneralError, "Unknown transfer " _ token) quit {"ok": false} }
    set rx = ^%ZHCMP.MirrorCopy("rx", token), dir = $LIST(rx, 1), name = $LIST(rx, 2), file = $LIST(rx, 3), group = $LIST(rx, 6)
    set install = $SELECT(payload.%IsDefined("install"): payload.install, 1: 1)
    if (##class(%File).GetFileSize(file) '= $LIST(rx, 4)) || (..HashFile(file) '= $LIST(rx, 5)) {
        set sc = $$$ERROR($$$GeneralError, "Received file is incomplete or its sha256 does not match")
    } elseif install {
        set sc = ..Install(dir, name, ..RxDir(group), +$LISTGET(rx, 7))
    } else {
        quit {"ok": true}
    }
    do ..DropGroup(group)
    do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "mirror-copy", "received initial copy of " _ dir _ " (" _ name _ "): " _ $SELECT($$$ISOK(sc): "activated", 1: $SYSTEM.Status.GetErrorText(sc)))
    quit {"ok": ($$$ISOK(sc))}
}

/// bdir = the received backup directory (manifest.json + one dir per database).
ClassMethod Install(dir As %String, name As %String, bdir As %String, replace As %Boolean = 0) As %Status [ Private ]
{
    set existed = ..Configured(dir), cfgCreated = 0, sc = $$$OK, kept = ""
    if '##class(%File).Exists(bdir _ "manifest.json") {
        quit $$$ERROR($$$GeneralError, "The received files are not an online backup (no manifest.json)")
    }
    if existed {
        set db = ##class(SYS.Database).%OpenId(dir), wasMirrored = db.Mirrored
        if 'wasMirrored && 'replace quit $$$ERROR($$$GeneralError, "A non-mirrored database already exists at " _ dir)
        if db.Mounted set sc = ##class(SYS.Database).DismountDatabase(dir)
        // replacing a non-mirrored database: never delete it, keep its file next to the new one
        if $$$ISOK(sc) && 'wasMirrored {
            set kept = dir _ "IRIS.DAT.pre-mirror-" _ $TRANSLATE($ZDATETIME($HOROLOG, 8), " :", "-")
            set:'##class(%File).Rename(dir _ "IRIS.DAT", kept) sc = $$$ERROR($$$GeneralError, "Could not keep the existing " _ dir _ "IRIS.DAT aside")
        }
    } else {
        set:'##class(%File).DirectoryExists(dir) sc = ##class(%File).CreateDirectoryChain(dir)
        set props("Directory") = dir
        set:$$$ISOK(sc) sc = ##class(Config.Databases).Create(name, .props), cfgCreated = 1
        // the config of a database without IRIS.DAT may or may not leave it mounted: make sure it is not
        if $$$ISOK(sc), ##class(SYS.Database).%ExistsId(dir), ##class(SYS.Database).%OpenId(dir).Mounted set sc = ##class(SYS.Database).DismountDatabase(dir)
    }
    if $$$ISOK(sc) {
        set sc = ##class(Backup.Online).Restore(bdir, .dj, "", $LISTBUILD(dir))
        set fsc = ##class(Backup.Online).FinishRestore()
        set:$$$ISOK(sc) sc = fsc
    }
    set:$$$ISOK(sc) sc = ..ActivateDir(dir)
    if $$$ISERR(sc) {
        // roll back, dismounted first so the file can go
        set err = sc
        if ##class(SYS.Database).%ExistsId(dir), ##class(SYS.Database).%OpenId(dir).Mounted do ##class(SYS.Database).DismountDatabase(dir)
        do:cfgCreated ##class(Config.Databases).Delete(name)
        do:'existed ##class(%File).Delete(dir _ "IRIS.DAT")
        // put the member's own database back exactly as it was
        if kept '= "" {
            do ##class(%File).Delete(dir _ "IRIS.DAT")
            do ##class(%File).Rename(kept, dir _ "IRIS.DAT")
            do ##class(SYS.Database).MountDatabase(dir)
        }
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
    // the process may still hold this object from before the restore (same oref, stale Mirrored/Mounted): re-read it
    do db.%Reload()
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
    do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "mirror-copy", "activate + catch up " _ dir _ ": " _ $SELECT($$$ISOK(sc): "done", 1: $SYSTEM.Status.GetErrorText(sc)))
    quit {"directory": (dir), "ok": ($$$ISOK(sc))}
}

/// What needs action on THIS member: mirrored databases it does not have yet (missing), and local mirrored
/// databases that wait for ActivateMirroredDatabase ("activate") or are not part of the active mirror ("catchup",
/// e.g. dismounted on a backup).
ClassMethod Needs() As %DynamicObject
{
    set mon = ##class(%ZHCMP.Portal.Mirror).Monitor()
    quit:'mon.isMember {"isMember": false, "role": "", "missing": [], "local": []}
    set result = {"isMember": true, "role": (mon.role), "missing": (mon.missingDatabases), "local": []}
    quit:(mon.role = "Primary") result
    set iter = ##class(%ZHCMP.Portal.Mirror).Databases().%GetIterator()
    while iter.%GetNext(, .db) {
        continue:'db.mirrored
        set sys = ##class(SYS.Database).%OpenId(db.directory)
        set kind = $SELECT(sys.MirrorActivationRequired: "activate", 'sys.InActiveMirror: "catchup", 1: "")
        do:(kind '= "") result.local.%Push({"name": (db.name), "directory": (db.directory), "mirrorDBName": (db.mirrorDBName), "kind": (kind), "mounted": (sys.Mounted = 1)})
    }
    quit result
}

}
