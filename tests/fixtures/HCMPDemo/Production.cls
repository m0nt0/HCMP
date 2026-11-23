Class HCMPDemo.Production Extends Ens.Production
{

XData ProductionDefinition
{
<Production Name="HCMPDemo.Production" TestingEnabled="true" LogGeneralTraceEvents="false">
  <Description>HCMP test fixture: not shipped with the HCMP package</Description>
  <ActorPoolSize>1</ActorPoolSize>
  <Item Name="Generator" Category="demo" ClassName="HCMPDemo.Service" PoolSize="1" Enabled="true" Foreground="false" Comment="a message every 5 s" LogTraceEvents="false" Schedule="">
    <Setting Target="Adapter" Name="CallInterval">5</Setting>
  </Item>
  <Item Name="Router" Category="demo" ClassName="HCMPDemo.Router" PoolSize="1" Enabled="true" Foreground="false" Comment="" LogTraceEvents="false" Schedule="">
  </Item>
  <Item Name="FileOut" Category="demo" ClassName="HCMPDemo.FileOp" PoolSize="1" Enabled="true" Foreground="false" Comment="" LogTraceEvents="false" Schedule="">
    <Setting Target="Adapter" Name="FilePath">/tmp/hcmpdemo/</Setting>
  </Item>
  <Item Name="BadOut" Category="demo" ClassName="HCMPDemo.BadOp" PoolSize="1" Enabled="true" Foreground="false" Comment="always fails" LogTraceEvents="false" Schedule="">
    <Setting Target="Host" Name="FailureTimeout">0</Setting>
  </Item>
</Production>
}

}
