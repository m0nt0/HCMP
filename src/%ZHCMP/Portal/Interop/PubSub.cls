/// Interoperability -> Publish/Subscribe (EnsLib.PubSub.*), M18 phase 5: domains, subscribers and subscriptions with CRUD. The product
/// has no separate topic object: a topic is the text of a subscription (it may contain wildcards), so topics are listed from the
/// subscriptions and added/removed with them. Errors containing "not found" -> 404 (Dispatch).
Class %ZHCMP.Portal.Interop.PubSub Extends %RegisteredObject
{

ClassMethod Domains(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name, Description FROM EnsLib_PubSub.DomainName ORDER BY Name")
    while rs.%Next() {
        set d = rs.%Get("Name")
        do result.%Push({"name": (d), "description": (rs.%Get("Description")), "subscribers": (..Count("EnsLib_PubSub.Subscriber", d)), "subscriptions": (..Count("EnsLib_PubSub.Subscription", d))})
    }
    quit result
}

ClassMethod Count(table As %String, domain As %String) As %Integer [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) FROM " _ table _ " WHERE DomainName = ?", domain)
    do rs.%Next()
    quit +rs.%GetData(1)
}

ClassMethod DomainExists(name As %String) As %Boolean [ Private ]
{
    quit:(name = "") 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) FROM EnsLib_PubSub.DomainName WHERE Name = ?", name)
    do rs.%Next()
    quit +rs.%GetData(1)
}

ClassMethod Domain(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if '..DomainExists(name) { set sc = $$$ERROR($$$GeneralError, "PubSub domain not found: " _ name) quit {} }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Description FROM EnsLib_PubSub.DomainName WHERE Name = ?", name)
    do rs.%Next()
    set out = {"name": (name), "description": (rs.%Get("Description")), "subscribers": [], "topics": []}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID, Name, Target, Address FROM EnsLib_PubSub.Subscriber WHERE DomainName = ? ORDER BY Name", name)
    while rs.%Next() {
        set topics = []
        set t = ##class(%SQL.Statement).%ExecDirect(, "SELECT Topic FROM EnsLib_PubSub.Subscription WHERE DomainName = ? AND Subscriber->Name = ? ORDER BY Topic", name, rs.%Get("Name"))
        while t.%Next() { do topics.%Push(t.%Get("Topic")) }
        do out.subscribers.%Push({"id": (rs.%Get("ID")), "name": (rs.%Get("Name")), "target": (rs.%Get("Target")), "address": (rs.%Get("Address")), "topics": (topics)})
    }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Topic, COUNT(*) AS N FROM EnsLib_PubSub.Subscription WHERE DomainName = ? GROUP BY Topic ORDER BY Topic", name)
    while rs.%Next() { do out.topics.%Push({"topic": (rs.%Get("Topic")), "subscribers": (+rs.%Get("N"))}) }
    quit out
}

/// id "" = create (body.name); body.description.
ClassMethod DomainSave(ns As %String, name As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if name = "" {
        set name = $ZSTRIP(body.%Get("name"), "<>W")
        if name = "" { set sc = $$$ERROR($$$GeneralError, "A domain name is required") quit {} }
        if ..DomainExists(name) { set sc = $$$ERROR($$$GeneralError, "Domain " _ name _ " already exists") quit {} }
        set sc = ##class(EnsLib.PubSub.Utils).AddDomain(name, body.%Get("description"))
        quit:$$$ISERR(sc) {}
    } else {
        if '..DomainExists(name) { set sc = $$$ERROR($$$GeneralError, "PubSub domain not found: " _ name) quit {} }
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM EnsLib_PubSub.DomainName WHERE Name = ?", name)
        do rs.%Next()
        set d = ##class(EnsLib.PubSub.DomainName).%OpenId(rs.%Get("ID"))
        set d.Description = body.%Get("description")
        set sc = d.%Save()
        quit:$$$ISERR(sc) {}
    }
    quit {"name": (name), "description": (body.%Get("description"))}
}

ClassMethod DomainDelete(ns As %String, name As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if '..DomainExists(name) { set sc = $$$ERROR($$$GeneralError, "PubSub domain not found: " _ name) quit {} }
    set sc = ##class(EnsLib.PubSub.Utils).DeleteDomain(name)
    quit {"deleted": (name)}
}

ClassMethod SubId(domain As %String, sub As %String) As %String [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM EnsLib_PubSub.Subscriber WHERE DomainName = ? AND Name = ?", domain, sub)
    quit $SELECT(rs.%Next(): rs.%Get("ID"), 1: "")
}

/// sub "" = create (body.name); body: target, address (the business host that gets the message, and its address).
ClassMethod SubscriberSave(ns As %String, domain As %String, sub As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if '..DomainExists(domain) { set sc = $$$ERROR($$$GeneralError, "PubSub domain not found: " _ domain) quit {} }
    if sub = "" {
        set sub = $ZSTRIP(body.%Get("name"), "<>W")
        if sub = "" { set sc = $$$ERROR($$$GeneralError, "A subscriber name is required") quit {} }
        if ..SubId(domain, sub) '= "" { set sc = $$$ERROR($$$GeneralError, "Subscriber " _ sub _ " already exists in " _ domain) quit {} }
        set sc = ##class(EnsLib.PubSub.Utils).AddSubscriber(domain, sub, body.%Get("target"), body.%Get("address"))
        if $$$ISOK(sc) && (..SubId(domain, sub) = "") {
            // 2025.3: AddSubscriber ignores pDomain and stores the subscriber without a domain: set it on the row just created
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 ID FROM EnsLib_PubSub.Subscriber WHERE Name = ? AND (DomainName IS NULL OR DomainName = '') ORDER BY ID DESC", sub)
            if rs.%Next() {
                set s = ##class(EnsLib.PubSub.Subscriber).%OpenId(rs.%Get("ID"))
                set s.DomainName = ##class(EnsLib.PubSub.DomainName).%OpenId(domain)  // a reference to the domain, not a string
                set sc = s.%Save()
            }
        }
    } else {
        set id = ..SubId(domain, sub)
        if id = "" { set sc = $$$ERROR($$$GeneralError, "PubSub subscriber not found: " _ sub) quit {} }
        set s = ##class(EnsLib.PubSub.Subscriber).%OpenId(id)
        if body.%IsDefined("target") set s.Target = body.%Get("target")
        if body.%IsDefined("address") set s.Address = body.%Get("address")
        set sc = s.%Save()
    }
    quit:$$$ISERR(sc) {}
    quit {"domain": (domain), "name": (sub)}
}

ClassMethod SubscriberDelete(ns As %String, domain As %String, sub As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set id = ..SubId(domain, sub)
    if id = "" { set sc = $$$ERROR($$$GeneralError, "PubSub subscriber not found: " _ sub) quit {} }
    set sc = ##class(EnsLib.PubSub.Utils).DeleteSubscriber(id, domain)
    quit {"deleted": (sub)}
}

ClassMethod SubscriptionAdd(ns As %String, domain As %String, sub As %String, topic As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if ..SubId(domain, sub) = "" { set sc = $$$ERROR($$$GeneralError, "PubSub subscriber not found: " _ sub) quit {} }
    if $ZSTRIP(topic, "<>W") = "" { set sc = $$$ERROR($$$GeneralError, "A topic is required") quit {} }
    set sc = ##class(EnsLib.PubSub.Utils).AddSubscription(domain, sub, topic)
    quit:$$$ISERR(sc) {}
    quit {"domain": (domain), "subscriber": (sub), "topic": (topic)}
}

ClassMethod SubscriptionDelete(ns As %String, domain As %String, sub As %String, topic As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM EnsLib_PubSub.Subscription WHERE DomainName = ? AND Subscriber->Name = ? AND UPPER(Topic) = UPPER(?)", domain, sub, topic)
    if 'rs.%Next() { set sc = $$$ERROR($$$GeneralError, "PubSub subscription not found: " _ topic) quit {} }
    set id = rs.%Get("ID")
    set sc = ##class(EnsLib.PubSub.Subscription).%DeleteId(id)
    quit:$$$ISERR(sc) {}
    quit {"deleted": (topic)}
}

}
