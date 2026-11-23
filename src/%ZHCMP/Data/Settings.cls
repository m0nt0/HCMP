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
</Data>
<DataLocation>^%ZHCMP.Data.SettingsD</DataLocation>
<DefaultData>SettingsDefaultData</DefaultData>
<IdLocation>^%ZHCMP.Data.SettingsD</IdLocation>
<IndexLocation>^%ZHCMP.Data.SettingsI</IndexLocation>
<StreamLocation>^%ZHCMP.Data.SettingsS</StreamLocation>
<Type>%Storage.Persistent</Type>
}

}
