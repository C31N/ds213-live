$ErrorActionPreference='Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'DS213-UiWorker.ps1')
$script:opens=0;$script:closes=0;$script:writes=0;$script:failRead=$false;$script:armed=$false;$script:connected=$false
function Open-Ds213 {
    if(!$script:connected){throw 'Device physically detached'}
    $script:opens++
    [pscustomobject]@{Instance=$script:opens}
}
function Read-Ds213Frame($Device){
    if($script:failRead){$script:connected=$false;throw 'USB was interrupted'}
    [pscustomobject]@{State=$(if($script:armed){'Live'}else{'Locked'});Instance=$Device.Instance}
}
function Set-Ds213Control($Device,$Kind,$Arguments){
    if(!$script:armed){throw 'Physical consent required'}
    $script:writes++
}
function Close-Ds213($Device){$script:closes++}
$d=$null
$desired=[pscustomobject]@{Kind='Position';Arguments=@{Channel=0;Position=96}}
$r=Invoke-Ds213UiCycle ([ref]$d) $null $null
if($r.Frame.State -ne 'NoDevice' -or $r.CommandOk -or $d){throw 'No-device state wrong'}
$connected=$true
$r=Invoke-Ds213UiCycle ([ref]$d) $desired $null
if($r.CommandOk -or $opens -or $writes){throw 'Queued control raced reconnect'}
$r=Invoke-Ds213UiCycle ([ref]$d) $null $null
if($r.Frame.State -ne 'Locked' -or $opens -ne 1 -or $writes){throw 'Startup did not require consent'}
$r=Invoke-Ds213UiCycle ([ref]$d) $desired $null
if($r.CommandOk -or $writes){throw 'Locked device changed'}
$armed=$true
$r=Invoke-Ds213UiCycle ([ref]$d) $desired ([pscustomobject]@{Active=$false})
if($r.CommandOk -or $writes){throw 'Expired local request executed'}
$r=Invoke-Ds213UiCycle ([ref]$d) $desired ([pscustomobject]@{Active=$true})
if(!$r.CommandOk -or $writes -ne 1 -or $r.Frame.State -ne 'Live'){throw 'Authorized command was not delivered'}
$failRead=$true
$r=Invoke-Ds213UiCycle ([ref]$d) $null $null
if($r.Frame.State -ne 'Error' -or $r.CommandOk -or $d -or $closes -ne 1){throw 'Interrupted USB device not closed'}
$failRead=$false;$armed=$false;$connected=$true
$r=Invoke-Ds213UiCycle ([ref]$d) $null $null
if($r.Frame.State -ne 'Locked' -or $r.Frame.Instance -ne 2 -or $opens -ne 2 -or $writes -ne 1){throw 'Reconnect replayed an old setting or displayed stale state'}
Close-Ds213 $d
'USB_WORKER_RECOVERY_OK'
