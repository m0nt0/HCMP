/// Scheduled task behind the ongoing mirror-config sync. Created/suspended by HCMP.Portal.AutoSync:EnsureTask when
/// KeepMirrorConfigInSync changes; on every member, but it only does anything on the mirror primary.
Class HCMP.Task.AutoSync Extends %SYS.Task.Definition
{

Parameter TaskName = "HCMP Auto Sync";

Method OnTask() As %Status
{
    do ##class(HCMP.Portal.AutoSync).TaskTick()
    quit $$$OK
}

}
