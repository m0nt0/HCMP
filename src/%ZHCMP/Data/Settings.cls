/// Singleton application settings for HCMP. Persistent classes for the
/// data model are described in doc/plan.md §5.
Class %ZHCMP.Data.Settings Extends %Persistent
{

/// Off by default — see doc/plan.md §8.1. Only the single-row Get()/SetKeepMirrorConfigInSync()
/// API below should be used to read/flip this; do not %New() additional rows.
Property KeepMirrorConfigInSync As %Boolean [ InitialExpression = 0 ];

Property MirrorSyncIntervalSeconds As %Integer [ InitialExpression = 300 ];

Property LastFullScanUTC As %TimeStamp;

/// Auto-sync period in seconds (M6); "" on rows created before M6 = default 60. Minimum 10 (%ZHCMP.Portal.AutoSync).
Property AutoSyncIntervalSeconds As %Integer [ InitialExpression = 60 ];

/// JSON summary of the last automatic run on THIS node (no secrets); never replicated.
Property LastAutoRun As %String(MAXLEN = 30000);

/// Mirror initial copy (%ZHCMP.Portal.MirrorCopy), per node: where THIS node writes the online backup when it is the primary.
/// "" = <mgr>/hcmp-copy/.
Property CopyBackupDir As %String(MAXLEN = 1024);

/// Where THIS node receives the backup (or, on shared storage, finds the primary's backup) when it is a member.
/// "" = the same as CopyBackupDir.
Property CopyRestoreDir As %String(MAXLEN = 1024);

/// The backup path is a share (e.g. NFS) that every mirror member mounts: the primary does not send the files, each member
/// reads them from its restore path after checking they are all visible there.
Property CopySharedStorage As %Boolean [ InitialExpression = 0 ];

/// Returns the singleton settings row, creating it with defaults if it doesn't exist yet.
/// Relies on this table only ever holding one row, so the first %Save() lands on ID 1 and
/// every subsequent call finds it via %OpenId(1) — do not %New() a second row elsewhere.
ClassMethod Get() As %ZHCMP.Data.Settings
{
    set obj = ..%OpenId(1, , .sc)
    if $$$ISERR(sc) {
        set obj = ..%New()
        do obj.%Save()
    }
    quit obj
}

ClassMethod IsKeepMirrorConfigInSync() As %Boolean
{
    quit ..Get().KeepMirrorConfigInSync
}

Storage Default
{
<Data name="SettingsDefaultData">
<Value name="1">
<Value>%%CLASSNAME</Value>
</Value>
<Value name="2">
<Value>KeepMirrorConfigInSync</Value>
</Value>
<Value name="3">
<Value>MirrorSyncIntervalSeconds</Value>
</Value>
<Value name="4">
<Value>LastFullScanUTC</Value>
</Value>
<Value name="5">
<Value>AutoSyncIntervalSeconds</Value>
</Value>
<Value name="6">
<Value>LastAutoRun</Value>
</Value>
<Value name="7">
<Value>CopyBackupDir</Value>
</Value>
<Value name="8">
<Value>CopyRestoreDir</Value>
</Value>
<Value name="9">
<Value>CopySharedStorage</Value>
</Value>
</Data>
<DataLocation>^%ZHCMP.Data.SettingsD</DataLocation>
<DefaultData>SettingsDefaultData</DefaultData>
<IdLocation>^%ZHCMP.Data.SettingsD</IdLocation>
<IndexLocation>^%ZHCMP.Data.SettingsI</IndexLocation>
<StreamLocation>^%ZHCMP.Data.SettingsS</StreamLocation>
<Type>%Storage.Persistent</Type>
}

}
