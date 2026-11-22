/// Scheduled task behind the ongoing mirror-config sync. Created/suspended by IMPHC.Portal.AutoSync:EnsureTask when
/// KeepMirrorConfigInSync changes; on every member, but it only does anything on the mirror primary.
Class IMPHC.Task.AutoSync Extends %SYS.Task.Definition
{

Parameter TaskName = "IMPHC Auto Sync";

Method OnTask() As %Status
{
    do ##class(IMPHC.Portal.AutoSync).TaskTick()
    quit $$$OK
}

}
