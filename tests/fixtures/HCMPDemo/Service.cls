/// Generates a message every CallInterval seconds (the adapter calls OnProcessInput with an empty input).
Class HCMPDemo.Service Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
    set n = $increment(^HCMPDemo("seq"))
    set req = ##class(HCMPDemo.Msg.Request).%New()
    set req.Text = "demo message " _ n, req.Seq = n
    quit ..SendRequestAsync("Router", req, 0)
}

}
