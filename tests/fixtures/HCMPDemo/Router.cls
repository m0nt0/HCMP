/// Sends every message to FileOut; every third one also to BadOut (which always fails -> event log errors).
Class HCMPDemo.Router Extends Ens.BusinessProcess
{

Method OnRequest(pRequest As HCMPDemo.Msg.Request, Output pResponse As Ens.Response) As %Status
{
    set sc = ..SendRequestAsync("FileOut", pRequest, 0)
    if $$$ISOK(sc) && ((pRequest.Seq # 3) = 0) set sc = ..SendRequestAsync("BadOut", pRequest, 0)
    quit sc
}

}
