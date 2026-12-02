Class HCMPDemo.FileOp Extends Ens.BusinessOperation
{

Parameter ADAPTER = "EnsLib.File.OutboundAdapter";

Property Adapter As EnsLib.File.OutboundAdapter;

Parameter INVOCATION = "Queue";

Method Write(pRequest As HCMPDemo.Msg.Request, Output pResponse As Ens.Response) As %Status
{
    quit ..Adapter.PutString("demo.txt", pRequest.Text _ $char(10))
}

XData MessageMap
{
<MapItems>
<MapItem MessageType="HCMPDemo.Msg.Request"><Method>Write</Method></MapItem>
</MapItems>
}

}
