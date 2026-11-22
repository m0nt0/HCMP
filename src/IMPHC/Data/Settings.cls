/// Singleton application settings for IMPHC. Persistent classes for the
/// data model are described in doc/plan.md §5.
Class IMPHC.Data.Settings Extends %Persistent
{

/// Off by default — see doc/plan.md §8.1. Only the single-row Get()/SetKeepMirrorConfigInSync()
/// API below should be used to read/flip this; do not %New() additional rows.
Property KeepMirrorConfigInSync As %Boolean [ InitialExpression = 0 ];

Property MirrorSyncIntervalSeconds As %Integer [ InitialExpression = 300 ];

Property LastFullScanUTC As %TimeStamp;

/// Returns the singleton settings row, creating it with defaults if it doesn't exist yet.
/// Relies on this table only ever holding one row, so the first %Save() lands on ID 1 and
/// every subsequent call finds it via %OpenId(1) — do not %New() a second row elsewhere.
ClassMethod Get() As IMPHC.Data.Settings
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
</Data>
<DataLocation>^IMPHC.Data.SettingsD</DataLocation>
<DefaultData>SettingsDefaultData</DefaultData>
<IdLocation>^IMPHC.Data.SettingsD</IdLocation>
<IndexLocation>^IMPHC.Data.SettingsI</IndexLocation>
<StreamLocation>^IMPHC.Data.SettingsS</StreamLocation>
<Type>%Storage.Persistent</Type>
}

}
