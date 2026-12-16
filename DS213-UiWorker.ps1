# One worker owns WinUSB. A requested setting is never replayed after reconnect.
function Invoke-Ds213UiCycle {
    param([ref]$CurrentDevice,$Requested,$LocalRequest)
    $ErrorActionPreference='Stop'
    $write=$Requested -and $Requested.Kind -ne 'Frame'
    if($write -and (($LocalRequest -and !$LocalRequest.Active) -or $null -eq $CurrentDevice.Value)){
        return [pscustomobject]@{
            Frame=[pscustomobject]@{State='NoDevice'};CommandOk=$false
            CommandMessage='Keine aktive USB-Verbindung für den Befehl.'
        }
    }
    if($null -eq $CurrentDevice.Value){
        try {$CurrentDevice.Value=Open-Ds213} catch {}
        if($null -eq $CurrentDevice.Value){
            return [pscustomobject]@{Frame=[pscustomobject]@{State='NoDevice'};CommandOk=$false;CommandMessage='Kein unterstütztes USB-Gerät.'}
        }
    }
    $msg='';$ok=$true
    if($write){
        if($LocalRequest -and !$LocalRequest.Active){$ok=$false;$msg='Befehl abgelaufen.'}
        else {
            try {
                $null=Set-Ds213Control -Device $CurrentDevice.Value -Kind $Requested.Kind -Arguments $Requested.Arguments
                $msg='Einstellung bestätigt.'
            } catch {
                $ok=$false; $msg='Einstellung nicht bestätigt. Bitte Gerätestatus prüfen.'
            }
        }
    }
    try {
        $f=Read-Ds213Frame -Device $CurrentDevice.Value
        [pscustomobject]@{Frame=$f;CommandMessage=$msg;CommandOk=$ok}
    } catch {
        try {$null=Close-Ds213 -Device $CurrentDevice.Value} catch {}
        $CurrentDevice.Value=$null
        [pscustomobject]@{Frame=[pscustomobject]@{State='Error'};CommandOk=$false;CommandMessage='USB-Verbindung wird neu geprüft. Keine automatische Wiederholung.'}
    }
}
