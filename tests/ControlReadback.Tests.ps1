$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'DS213-UiWorker.ps1')
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'DS213-Dashboard.ps1'),[ref]$null,[ref]$null)
$f=$ast.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Finish-LocalRequest'},$true)
if(!$f){throw 'Dashboard response function not found'}
. ([scriptblock]::Create($f.Extent.Text))
$script:writes=0;$script:opens=0;$script:closes=0;$script:failure='none';$script:frameFails=$false
function Open-Ds213 {$script:opens++;[pscustomobject]@{Instance=$script:opens}}
function Close-Ds213($Device){$script:closes++}
function Set-Ds213Control($Device,$Kind,$Arguments){
 if($script:failure -eq 'before'){throw 'fixture rejected before write'}
 $script:writes++
 if($script:failure -eq 'unconfirmed'){throw 'fixture readback failed after write'}
}
function Read-Ds213Frame($Device){if($script:frameFails){throw 'fixture later frame failure'};[pscustomobject]@{State='Ready'}}
function Read-Ds213Capture($Device){[pscustomobject]@{Format='ds213.raw-mixed.v1';Count=16}}
$fail=[Collections.Generic.List[string]]::new();$script:checks=0
function Check([bool]$ok,[string]$name){$script:checks++;if(!$ok){$fail.Add($name)}}
function Reply($result,[bool]$active=$true){
 $req=[pscustomobject]@{Active=$active;Json=$null}
 $req|Add-Member -MemberType ScriptMethod -Name Complete -Value {param($json) $this.Json=$json}
 Finish-LocalRequest ([pscustomobject]@{Request=$req}) $result
 if($req.Json){return ($req.Json|ConvertFrom-Json)}
}
$d=Open-Ds213;$req=[pscustomobject]@{Kind='Position';Arguments=@{Channel=0;Position=96}}
$script:frameFails=$true
$r=Invoke-Ds213UiCycle ([ref]$d) $req $null
Check ($r.Frame.State -eq 'Error' -and !$d -and $script:closes -eq 1) 'later frame failure closes device'
Check ($script:writes -eq 1 -and $r.CommandOk) 'confirmed write retained; frame error separate'
Check ($r.CommandMessage -match 'bestätigt' -and $r.CommandMessage -match 'danach') 'confirmed command and subsequent disconnect distinguished'
$j=Reply $r
Check ($j.Ok -and $j.Frame.State -eq 'Error' -and $j.Message -match 'danach' -and !$j.Error) 'local JSON preserves confirmed command and transport warning'
$script:frameFails=$false;$r=Invoke-Ds213UiCycle ([ref]$d) $null $null
Check ($script:writes -eq 1 -and $script:opens -eq 2 -and $r.Frame.State -eq 'Ready') 'reconnect never replays write'
$script:failure='unconfirmed';$script:frameFails=$true;$r=Invoke-Ds213UiCycle ([ref]$d) $req $null
Check (!$r.CommandOk -and $script:writes -eq 2 -and !$d -and $r.CommandMessage -match 'nicht bestätigt') 'unconfirmed write remains failure despite later disconnect'
$j=Reply $r
Check (!$j.Ok -and $j.Frame.State -eq 'Error' -and $j.Error -match 'nicht bestätigt') 'local JSON does not claim unconfirmed write success'
$script:failure='none';$script:frameFails=$false;$null=Invoke-Ds213UiCycle ([ref]$d) $null $null
$r=Invoke-Ds213UiCycle ([ref]$d) $req ([pscustomobject]@{Active=$false})
Check (!$r.CommandOk -and $script:writes -eq 2) 'expired request never writes'
$r=Invoke-Ds213UiCycle ([ref]$d) $req $null
$j=Reply $r
Check ($r.CommandOk -and $j.Ok -and $j.Frame.State -eq 'Ready' -and $script:writes -eq 3) 'normal command remains confirmed'
Check ($null -eq (Reply $r $false)) 'expired local reply is not emitted'
$script:frameFails=$true;$r=Invoke-Ds213UiCycle ([ref]$d) ([pscustomobject]@{Kind='Capture'}) $null
$j=Reply $r
Check ($j.Ok -and $j.Capture.Count -eq 16 -and $j.Frame.State -eq 'Error' -and $j.Message -match 'danach') 'confirmed capture JSON also retains subsequent disconnect message'
[pscustomobject]@{checks=$script:checks;failed=$fail.Count;errors=@($fail);physical_device_used=$false}|ConvertTo-Json -Depth 3
if($fail.Count){exit 1}
'DS213_CONTROL_READBACK_11_CHECKS_OK'
