/// One registered mirror-member node HCMP knows about. See doc/plan.md §5/§9.
/// Credential fields are write-only from the REST layer (never serialized back) — see
/// %ZHCMP.Portal.Nodes for the JSON projection that enforces this.
Class %ZHCMP.Data.Node Extends %Persistent
{

Property Hostname As %String(MAXLEN = 255) [ Required ];

/// Short label for the instance rail (optional).
Property DisplayName As %String(MAXLEN = 64);

Property SuperServerPort As %Integer [ InitialExpression = 1972 ];

Property WebServerPort As %Integer [ InitialExpression = 52773 ];

Property IRISUsername As %String(MAXLEN = 128);

/// AES-encrypted by %ZHCMP.Util.Secrets (key kept in a file outside the database). Write-only:
/// %ZHCMP.Portal.Nodes never projects it back.
Property IRISPasswordEncrypted As %String(MAXLEN = 512);

/// Talk to this node's Web Gateway over https; SSLConfig is the local client TLS config used for it.
Property UseHTTPS As %Boolean [ InitialExpression = 0 ];

Property SSLConfig As %String(MAXLEN = 128);

Property SSHUser As %String(MAXLEN = 128);

Property SSHAuthMethod As %String(VALUELIST = ",password,key") [ InitialExpression = "key" ];

Property SSHSecretEncrypted As %String(MAXLEN = 4096);

Property MirrorMemberName As %String(MAXLEN = 255);

Property MirrorRole As %String(VALUELIST = ",Primary,Backup,Async,Unknown") [ InitialExpression = "Unknown" ];

Property HCMPInstalled As %Boolean [ InitialExpression = 0 ];

Property LastSeenUTC As %TimeStamp;

Property LastSyncStatus As %String(MAXLEN = 255);

/// An instance is host + web port: several IRIS instances can sit on one server or behind one gateway host.
Index HostPortIdx On (Hostname, WebServerPort) [ Unique ];

Storage Default
{
<Data name="NodeDefaultData">
<Value name="1">
<Value>%%CLASSNAME</Value>
</Value>
<Value name="2">
<Value>Hostname</Value>
</Value>
<Value name="3">
<Value>SuperServerPort</Value>
</Value>
<Value name="4">
<Value>WebServerPort</Value>
</Value>
<Value name="5">
<Value>IRISUsername</Value>
</Value>
<Value name="6">
<Value>IRISPasswordEncrypted</Value>
</Value>
<Value name="7">
<Value>SSHUser</Value>
</Value>
<Value name="8">
<Value>SSHAuthMethod</Value>
</Value>
<Value name="9">
<Value>SSHSecretEncrypted</Value>
</Value>
<Value name="10">
<Value>MirrorMemberName</Value>
</Value>
<Value name="11">
<Value>MirrorRole</Value>
</Value>
<Value name="12">
<Value>HCMPInstalled</Value>
</Value>
<Value name="13">
<Value>LastSeenUTC</Value>
</Value>
<Value name="14">
<Value>LastSyncStatus</Value>
</Value>
<Value name="15">
<Value>DisplayName</Value>
</Value>
</Data>
<DataLocation>^%ZHCMP.Data.NodeD</DataLocation>
<DefaultData>NodeDefaultData</DefaultData>
<IdLocation>^%ZHCMP.Data.NodeD</IdLocation>
<IndexLocation>^%ZHCMP.Data.NodeI</IndexLocation>
<StreamLocation>^%ZHCMP.Data.NodeS</StreamLocation>
<Type>%Storage.Persistent</Type>
}

}
