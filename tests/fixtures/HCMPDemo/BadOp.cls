/// Always fails: gives the event log (and the message viewer's Error status) something to show.
Class HCMPDemo.BadOp Extends Ens.BusinessOperation
{

Parameter INVOCATION = "Queue";

Method Fail(pRequest As HCMPDemo.Msg.Request, Output pResponse As Ens.Response) As %Status
{
    quit $$$ERROR($$$GeneralError, "HCMPDemo.BadOp always fails (test fixture)")
}

XData MessageMap
{
<MapItems>
<MapItem MessageType="HCMPDemo.Msg.Request"><Method>Fail</Method></MapItem>
</MapItems>
}

}
