# One worker owns WinUSB. A requested setting is never replayed after reconnect.
function Invoke-Ds213UiCycle {
    param([ref]$CurrentDevice,$Requested,$LocalRequest)
    $ErrorActionPreference='Stop'
    $write=$Requested -and $Requested.Kind -notin 'Frame','Capture'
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
    $capture=$null
    if($Requested -and $Requested.Kind -eq 'Capture' -and (!$LocalRequest -or $LocalRequest.Active)){
        try {
            $capture=Read-Ds213Capture $CurrentDevice.Value
            $msg=if($capture.Format -ceq 'ds213.raw-mixed.v1'){'Vollständiger A/B/C/D-Messblock übernommen.'}else{'Vollständiger A/B-Messblock übernommen.'}
        } catch {
            $ok=$false; $msg=$_.Exception.Message
        }
    }
    try {
        $f=Read-Ds213Frame -Device $CurrentDevice.Value
        [pscustomobject]@{Frame=$f;CommandMessage=$msg;CommandOk=$ok;Capture=$capture}
    } catch {
        try {$null=Close-Ds213 -Device $CurrentDevice.Value} catch {}
        $CurrentDevice.Value=$null
        [pscustomobject]@{Frame=[pscustomobject]@{State='Error'};CommandOk=$false;CommandMessage='USB-Verbindung wird neu geprüft. Keine automatische Wiederholung.'}
    }
}
