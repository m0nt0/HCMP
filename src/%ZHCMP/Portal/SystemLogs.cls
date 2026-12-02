/// System Operations → System Logs. Couldn't find a single real portal page class covering this
/// (only %CSP.UI.Portal.ViewLog, which is specifically the "View System Monitor Log" item, one
/// entry under the System Logs menu, not the general console-log viewer) — implements the same
/// functional behavior confirmed live in that class (tail large files instead of loading the
/// whole thing, report size) generalized to every real log file under <mgr>, not just one.
/// Restricted to a fixed whitelist of the actual log files IRIS writes there — never an arbitrary
/// path — since this reads server-side files by name from a REST call.
Class %ZHCMP.Portal.SystemLogs Extends %RegisteredObject
{

/// The fixed whitelist of real log filenames under <mgr> this area exposes.
ClassMethod FileList() As %String
{
    quit "messages.log,journal.log,alerts.log,SystemMonitor.log,ensinstall.log,iboot.log"
}

ClassMethod List() As %DynamicArray
{
    set result = []
    set dir = $SYSTEM.Util.ManagerDirectory()
    set names = ..FileList()
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%PrepareClassQuery("%File", "FileSet")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute(dir, "*.log", "Name", 0, 0)
    while rs.%Next() {
        set fullPath = rs.%Get("Name")
        set fname = ##class(%File).GetFilename(fullPath)
        if (","_names_",") [ (","_fname_",") {
            do result.%Push({
                "name": (fname),
                "size": (rs.%Get("Size")),
                "dateModified": (rs.%Get("DateModified"))
            })
        }
    }
    quit result
}

/// tailBytes: how much of the end of the file to return (default 1MB, matches the real portal's
/// own ViewLog default). Returns the whole file if it's smaller than that.
ClassMethod Read(name As %String, tailBytes As %Integer = 1048576, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if (..FileList() '[ name) {
        set sc = $$$ERROR($$$GeneralError, "Unknown log file")
        quit {}
    }
    set path = $SYSTEM.Util.ManagerDirectory() _ name
    if '##class(%File).Exists(path) {
        set sc = $$$ERROR($$$GeneralError, "File does not exist")
        quit {}
    }
    set stream = ##class(%Stream.FileCharacter).%New()
    set stream.Filename = path
    set size = stream.Size
    set truncated = 0
    if (size > tailBytes) {
        set truncated = 1
        do stream.MoveTo(size - tailBytes)
    }
    set content = ""
    while 'stream.AtEnd {
        set content = content _ stream.ReadLine() _ $C(10)
    }
    quit {"name": (name), "size": (size), "truncated": (truncated), "content": (content)}
}

}
