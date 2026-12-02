/// Scheduled task behind the ongoing mirror-config sync. Created/suspended by %ZHCMP.Portal.AutoSync:EnsureTask when
/// KeepMirrorConfigInSync changes; on every member, but it only does anything on the mirror primary.
Class %ZHCMP.Task.AutoSync Extends %SYS.Task.Definition
{

Parameter TaskName = "HCMP Auto Sync";

Method OnTask() As %Status
{
    do ##class(%ZHCMP.Portal.AutoSync).TaskTick()
    quit $$$OK
}

}
