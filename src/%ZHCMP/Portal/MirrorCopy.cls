/// Mirror -> initial copy of a newly mirrored database to the other members (doc/plan.md 15.18).
/// On the primary a full online backup of just this database (Backup.Online.Run "F"; NEVER ExternalFreeze / SuspendWD: the
/// write daemon is only paused briefly and internally, independent of the DB size). Every file of the backup directory
/// (manifest included) is streamed in chunks to every other member found in the node registry (HCMP REST,
/// /mirror/copy/receive/*, sha256 per file); the member runs Backup.Online.Restore + FinishRestore, mounts, ActivateMirroredDatabase
/// + CatchupDB. Manual mode uses Needs / Activate on the member after the user copied the database themselves.
/// Paths come from %ZHCMP.Data.Settings of each node (CopyBackupDir on the primary, CopyRestoreDir on the member). With
/// CopySharedStorage on the primary nothing is sent: each member checks that the whole backup is visible on its restore path
/// (/mirror/copy/shared) and restores it from there.
/// Job state lives in ^%ZHCMP.MirrorCopy(id) (polled via GET /mirror/copy/:id), every step is audited in %ZHCMP.Data.AuditLog.
Class %ZHCMP.Portal.MirrorCopy Extends %RegisteredObject
{

/// Raw bytes per chunk (sent base64 in a JSON body).
Parameter CHUNK = 1048576;

/// The backup path of this node (settings CopyBackupDir, default <mgr>/hcmp-copy/), created if missing.
ClassMethod StagingDir(override As %String = "") As %String [ Private ]
{
    set dir = ..Path("backup", override)
    do:'##class(%File).DirectoryExists(dir) ##class(%File).CreateDirectoryChain(dir)
    quit dir
}

/// The restore path of this node (settings CopyRestoreDir, default = its backup path), created if missing.
ClassMethod RestoreBase() As %String [ Private ]
{
    set dir = ..Path("restore")
    do:'##class(%File).DirectoryExists(dir) ##class(%File).CreateDirectoryChain(dir)
    quit dir
}

/// kind "backup" or "restore": the configured path, normalized, without creating it.
ClassMethod Path(kind As %String, override As %String = "") As %String [ Private ]
{
    set s = ##class(%ZHCMP.Data.Settings).Get()
    set dir = $SELECT(override '= "": override, (kind = "restore") && (s.CopyRestoreDir '= ""): s.CopyRestoreDir, s.CopyBackupDir '= "": s.CopyBackupDir, 1: $SYSTEM.Util.ManagerDirectory() _ "hcmp-copy")
    quit ##class(%File).NormalizeDirectory(dir)
}

/// Free bytes on the filesystem that holds dir (its nearest existing parent when dir does not exist yet); -1 = unknown.
ClassMethod FreeBytes(dir As %String) As %Integer [ Private ]
{
    set d = ##class(%File).NormalizeDirectory(dir)
    for i = 1:1:64 {
        quit:##class(%File).DirectoryExists(d)
        set p = ##class(%File).NormalizeDirectory(d _ "..")
        quit:(p = d)
        set d = p
    }
    quit:'##class(%File).DirectoryExists(d) -1
    set sc = ##class(%File).GetDirectorySpace(d, .free, , 0)
    quit $SELECT($$$ISOK(sc) && (free '= ""): +free, 1: -1)
}

ClassMethod MB(bytes As %Integer) As %String [ Private ]
{
    quit $FNUMBER(bytes / 1048576, ",", 0) _ " MB"
}

/// Before the backup: the backup path must exist (or be creatable) and have room for the database. The IRIS.DAT size
/// (+10%) is an upper bound, an online backup holds the used blocks only. Returns "" or the problem.
ClassMethod Preflight(dir As %String, override As %String = "") As %String
{
    set bdir = ..StagingDir(override)
    quit:'##class(%File).DirectoryExists(bdir) "The backup path " _ bdir _ " does not exist and cannot be created (HCMP settings: Mirror / Monitor, Initial copy storage)"
    set need = ##class(%File).GetFileSize(..Dir(dir) _ "IRIS.DAT") * 1.1 \ 1, free = ..FreeBytes(bdir)
    quit:(free < 0) "Cannot read the free space of the backup path " _ bdir
    quit:(free < need) "Not enough free space in the backup path " _ bdir _ " for the backup of " _ dir _ ": needs up to " _ ..MB(need) _ ", " _ ..MB(free) _ " free. Free some space or choose another backup path (Mirror / Monitor, Initial copy storage)."
    quit ""
}

/// Settings of the initial copy on THIS node, with the effective paths and their free space.
ClassMethod Storage() As %DynamicObject
{
    set s = ##class(%ZHCMP.Data.Settings).Get(), r = {"backupDir": (s.CopyBackupDir), "restoreDir": (s.CopyRestoreDir), "defaultDir": (##class(%File).NormalizeDirectory($SYSTEM.Util.ManagerDirectory() _ "hcmp-copy"))}
    do r.%Set("sharedStorage", s.CopySharedStorage = 1, "boolean")
    for kind = "backup", "restore" {
        set p = ..Path(kind), info = {"path": (p), "freeBytes": (..FreeBytes(p))}
        do info.%Set("exists", ##class(%File).DirectoryExists(p) = 1, "boolean"), r.%Set(kind, info)
    }
    quit r
}

/// payload: {backupDir?, restoreDir?, sharedStorage?}. A path is "" (default) or absolute; it is created if missing and must be writable.
ClassMethod SetStorage(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, s = ##class(%ZHCMP.Data.Settings).Get(), changes = ""
    for key = "backupDir", "restoreDir" {
        continue:'payload.%IsDefined(key)
        set p = $ZSTRIP(payload.%Get(key), "<>W")
        if p '= "" {
            if ($EXTRACT(p) '= "/") || (p [ "..") || '$MATCH(p, "[A-Za-z0-9_.%/ -]+") { set sc = $$$ERROR($$$GeneralError, key _ " must be an absolute path") quit }
            set p = ##class(%File).NormalizeDirectory(p)
            do:'##class(%File).DirectoryExists(p) ##class(%File).CreateDirectoryChain(p)
            set probe = p _ ".hcmp-write-test-" _ $JOB, f = ##class(%File).%New(probe)
            if '##class(%File).DirectoryExists(p) || $$$ISERR(f.Open("WSN")) { set sc = $$$ERROR($$$GeneralError, "Cannot create or write " _ p _ " (it must be writable by the IRIS OS user)") quit }
            do f.Close(), ##class(%File).Delete(probe)
        }
        set $PROPERTY(s, $SELECT(key = "backupDir": "CopyBackupDir", 1: "CopyRestoreDir")) = p
        set changes = changes _ key _ "=" _ $SELECT(p = "": "(default)", 1: p) _ " "
    }
    quit:$$$ISERR(sc) {}
    if payload.%IsDefined("sharedStorage") set s.CopySharedStorage = ''payload.sharedStorage, changes = changes _ "sharedStorage=" _ s.CopySharedStorage
    set sc = s.%Save()
    do:$$$ISOK(sc) ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "settings", "initial copy storage: " _ changes, ##class(%ZHCMP.Portal.Sync).LocalMemberName())
    quit ..Storage()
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
        do r.%Set(f, ^%ZHCMP.MirrorCopy(id, "f", f), $SELECT((f = "bytes") || (f = "size"): "number", f = "sharedStorage": "boolean", 1: "string"))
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
    if $$$ISOK(sc) {
        set err = ..Preflight(dir, payload.stagingDir)
        set:(err '= "") sc = $$$ERROR($$$GeneralError, err)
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
    set ^%ZHCMP.MirrorCopy(id, "f", "sharedStorage") = ''##class(%ZHCMP.Data.Settings).Get().CopySharedStorage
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
    set shared = +$GET(^%ZHCMP.MirrorCopy(id, "f", "sharedStorage")), self = ##class(%ZHCMP.Portal.Sync).LocalMemberName()
    // the member name in it: on a share another primary (after a failover) numbers its jobs from 1 too
    set sub = "copy" _ id _ "-" _ $TRANSLATE(self, "-.", "__"), bdir = ..StagingDir(^%ZHCMP.MirrorCopy(id, "o", "stagingDir")) _ sub _ "/"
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
        // shortcut: on shared storage only the manifest is hashed (members check sizes + manifest sha256, not every byte
        // over NFS); hash every file there too if a share ever corrupts data silently
        set files(rel) = $LISTBUILD(##class(%File).GetFileSize(bdir _ rel), $SELECT('shared || (rel = "manifest.json"): ..HashFile(bdir _ rel), 1: "")), total = total + $LIST(files(rel), 1)
    }
    do ..Put(id, "bytes", total)
    set pending = 0, iter = ##class(%ZHCMP.Portal.Mirror).Monitor().members.%GetIterator()
    while iter.%GetNext(, .mem) {
        continue:(mem.MemberName = self)
        set member = mem.MemberName, node = ..NodeFor(member)
        if '$ISOBJECT(node) {
            do ..PutM(id, member, "manual-needed", "Not in the HCMP node registry (or not tested yet): copy the database by hand, then use Activate + Catch up on that member")
            set pending = 1
            continue
        }
        if shared {
            do ..Put(id, "state", "Restoring from shared storage")
            set ok = ..SharedTo(id, node, member, sub, .files, .msg)
        } else {
            do ..Put(id, "state", "Sending")
            do ..PutM(id, member, "Sending", "0 / " _ total _ " bytes")
            set ok = ..SendTo(id, node, member, bdir, .files, total, .msg)
        }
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
    quit ..WaitActive(id, node, member, dir, .msg)
}

/// Shared storage: nothing is sent. The member first checks that the whole backup (sub under its restore path) is visible
/// with the right sizes and manifest, then restores it from there. The files stay: the primary deletes them at the end.
ClassMethod SharedTo(id As %String, node As %ZHCMP.Data.Node, member As %String, sub As %String, ByRef files, Output msg As %String) As %Boolean [ Private ]
{
    set dir = ^%ZHCMP.MirrorCopy(id, "f", "directory"), msg = "", list = {}, rel = ""
    for { set rel = $ORDER(files(rel)) quit:rel=""  do list.%Set(rel, $LIST(files(rel), 1), "number") }
    set body = {"directory": (dir), "name": (^%ZHCMP.MirrorCopy(id, "f", "name")), "backup": (sub), "files": (list), "manifestSha256": ($LISTGET($GET(files("manifest.json")), 2)),
        "replace": (+$GET(^%ZHCMP.MirrorCopy(id, "o", "replace"))), "install": false}
    // up to 2 minutes: an NFS client may see a new file (or its final size) only after its attribute cache expires
    for try = 1:1:24 {
        do ..PutM(id, member, "Checking", "is the backup visible on the member's restore path?" _ $SELECT(try > 1: " (try " _ try _ ")", 1: ""))
        set r = ##class(%ZHCMP.Portal.Nodes).Call(node, "POST", "/mirror/copy/shared", body, .sc, , 60)
        quit:($$$ISOK(sc) || '($SYSTEM.Status.GetErrorText(sc) [ "not visible on this member"))
        hang 5
    }
    if $$$ISERR(sc) { set msg = $SYSTEM.Status.GetErrorText(sc) quit 0 }
    if r.alreadyActive { set msg = "Already an active mirrored database on this member" quit 1 }
    do ..PutM(id, member, "Activating", "backup visible at " _ r.path _ ", restoring it from there")
    set body.install = 1
    set r = ##class(%ZHCMP.Portal.Nodes).Call(node, "POST", "/mirror/copy/shared", body, .sc, , 3600)
    if $$$ISERR(sc) { set msg = $SYSTEM.Status.GetErrorText(sc) quit 0 }
    quit ..WaitActive(id, node, member, dir, .msg)
}

/// Waits until the member reports dir as an active, caught-up mirrored database.
ClassMethod WaitActive(id As %String, node As %ZHCMP.Data.Node, member As %String, dir As %String, Output msg As %String) As %Boolean [ Private ]
{
    set msg = ""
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
    if (size < 1) || (payload.sha256 = "") {
        set sc = $$$ERROR($$$GeneralError, "directory (absolute), name, size and sha256 are required")
    } elseif '$MATCH(group, "[A-Za-z0-9]+") || '..SafeRel(rel) {
        set sc = $$$ERROR($$$GeneralError, "invalid group or file name")
    } elseif ..CheckTarget(dir, name, payload.replace, .sc) {
        quit {"ok": true, "alreadyActive": true}
    }
    quit:$$$ISERR(sc) {"ok": false}
    set staging = ..RestoreBase()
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
    quit ..RestoreBase() _ "rx" _ group _ "/"
}

ClassMethod SafeRel(rel As %String) As %Boolean [ Private ]
{
    quit $MATCH(rel, "[A-Za-z0-9_.%/ -]+") && '(rel [ "..") && ($EXTRACT(rel) '= "/")
}

/// Can this member take a copy of the mirrored database dir (config name `name`)? Returns 1 when it is already an
/// active mirrored database here (nothing to do); sc carries the refusal.
ClassMethod CheckTarget(dir As %String, name As %String, replace As %Boolean, Output sc As %Status) As %Boolean [ Private ]
{
    set sc = $$$OK
    if '$SYSTEM.Mirror.IsMember() || $SYSTEM.Mirror.IsPrimary() {
        set sc = $$$ERROR($$$GeneralError, "Not a backup/async mirror member")
    } elseif ($EXTRACT(dir) '= "/") || (dir [ "..") || '$MATCH(name, "[A-Za-z0-9_%-]+") {
        set sc = $$$ERROR($$$GeneralError, "directory (absolute), name, size and sha256 are required")
    } elseif ##class(Config.Databases).Exists(name, .cfg) && (cfg.Directory '= dir) {
        set sc = $$$ERROR($$$GeneralError, "Database name " _ name _ " is already configured for " _ cfg.Directory)
    } elseif '..Configured(dir) && ##class(%File).Exists(dir _ "IRIS.DAT") {
        set sc = $$$ERROR($$$GeneralError, dir _ "IRIS.DAT exists but is not a configured database; remove it or use Activate + Catch up")
    } elseif ..Configured(dir) {
        set db = ##class(SYS.Database).%OpenId(dir)
        if 'db.Mirrored && 'replace {
            set sc = $$$ERROR($$$GeneralError, "A non-mirrored database already exists at " _ dir _ " on this member: start the copy again with 'replace the members' database' (its file is kept as IRIS.DAT.pre-mirror-<time>)")
        } elseif db.InActiveMirror && 'db.MirrorActivationRequired {
            quit 1
        }
    }
    quit 0
}

/// Shared storage, member side. payload: {directory, name, backup (its folder under this node's restore path),
/// files {relativePath: size}, manifestSha256, replace, install}. Checks that every file is visible with its size, the
/// manifest sha256 and the free space for the restored database (one look: the primary retries, NFS attribute caching can
/// lag). With install it restores from there. The files are never deleted here: they belong to the primary's job.
ClassMethod ReceiveShared(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set dir = ..Dir(payload.directory), name = payload.name, sub = payload.backup
    quit:..CheckTarget(dir, name, payload.replace, .sc) {"ok": true, "alreadyActive": true}
    quit:$$$ISERR(sc) {"ok": false}
    if '$MATCH(sub, "[A-Za-z0-9_-]+") || '$ISOBJECT(payload.files) || (payload.manifestSha256 = "") {
        set sc = $$$ERROR($$$GeneralError, "backup (folder name), files and manifestSha256 are required")
        quit {"ok": false}
    }
    set bdir = ..Path("restore") _ sub _ "/", missing = [], total = 0, it = payload.files.%GetIterator()
    while it.%GetNext(.rel, .size) {
        if '..SafeRel(rel) { set sc = $$$ERROR($$$GeneralError, "invalid file name " _ rel) quit }
        set total = total + size, have = $SELECT(##class(%File).Exists(bdir _ rel): ##class(%File).GetFileSize(bdir _ rel), 1: -1)
        do:(have '= size) missing.%Push(rel _ $SELECT(have < 0: " missing", 1: " has " _ have _ " of " _ size _ " bytes"))
    }
    quit:$$$ISERR(sc) {"ok": false}
    if missing.%Size() {
        set list = "" for i = 0:1:$SELECT(missing.%Size() > 5: 4, 1: missing.%Size() - 1) { set list = list _ $SELECT(i: ", ", 1: "") _ missing.%Get(i) }
        set sc = $$$ERROR($$$GeneralError, "The backup is not visible on this member at " _ bdir _ " (" _ list _ $SELECT(missing.%Size() > 5: ", ...", 1: "") _ "). Check that this member's restore path (HCMP settings: Mirror / Monitor, Initial copy storage) is the same shared storage as the primary's backup path.")
    } elseif ..HashFile(bdir _ "manifest.json") '= payload.manifestSha256 {
        set sc = $$$ERROR($$$GeneralError, bdir _ " holds a different backup than the primary's (manifest.json sha256 differs)")
    } else {
        set free = ..FreeBytes(dir)
        set:((free >= 0) && (free < total)) sc = $$$ERROR($$$GeneralError, "Not enough free space in " _ dir _ " to restore the database: needs " _ ..MB(total) _ ", " _ ..MB(free) _ " free")
    }
    quit:$$$ISERR(sc) {"ok": false, "path": (bdir)}
    quit:'payload.install {"ok": true, "path": (bdir), "bytes": (total)}
    set sc = ..Install(dir, name, bdir, +payload.replace)
    do ##class(%ZHCMP.Data.AuditLog).Record($USERNAME, "mirror-copy", "restored initial copy of " _ dir _ " (" _ name _ ") from shared storage " _ bdir _ ": " _ $SELECT($$$ISOK(sc): "activated", 1: $SYSTEM.Status.GetErrorText(sc)))
    quit {"ok": ($$$ISOK(sc)), "path": (bdir)}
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
