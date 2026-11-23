/// Append-only log of settings changes, replication actions, and install actions.
/// See doc/plan.md §5 and §10.
Class %ZHCMP.Data.AuditLog Extends %Persistent
{

Property WhenUTC As %TimeStamp [ InitialExpression = {$ZDATETIME($ZTIMESTAMP, 3, 1, 3)} ];

Property Actor As %String(MAXLEN = 128);

/// Free-text category, e.g. "settings", "replication", "install".
Property Category As %String(MAXLEN = 64);

Property Message As %String(MAXLEN = 1000);

/// Hostname of the node this action targeted, if any (replication/install actions).
Property TargetNode As %String(MAXLEN = 255);

Index WhenIdx On WhenUTC;

ClassMethod Record(actor As %String, category As %String, message As %String, targetNode As %String = "") As %Status
{
    set entry = ..%New()
    set entry.Actor = actor
    set entry.Category = category
    set entry.Message = message
    set entry.TargetNode = targetNode
    quit entry.%Save()
}

Storage Default
{
<Data name="AuditLogDefaultData">
<Value name="1">
<Value>%%CLASSNAME</Value>
</Value>
<Value name="2">
<Value>WhenUTC</Value>
</Value>
<Value name="3">
<Value>Actor</Value>
</Value>
<Value name="4">
<Value>Category</Value>
</Value>
<Value name="5">
<Value>Message</Value>
</Value>
<Value name="6">
<Value>TargetNode</Value>
</Value>
</Data>
<DataLocation>^%ZHCMP.Data.AuditLogD</DataLocation>
<DefaultData>AuditLogDefaultData</DefaultData>
<IdLocation>^%ZHCMP.Data.AuditLogD</IdLocation>
<IndexLocation>^%ZHCMP.Data.AuditLogI</IndexLocation>
<StreamLocation>^%ZHCMP.Data.AuditLogS</StreamLocation>
<Type>%Storage.Persistent</Type>
}

}
