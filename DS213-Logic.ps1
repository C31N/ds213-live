# Offline, single-window protocol decoders. Channel values are logical bits.
function Read-Ds213Uart8N1 {
    param([byte[]]$Bits,[double]$SamplesPerBit)
    if(![double]::IsFinite($SamplesPerBit) -or $SamplesPerBit -lt 8 -or $SamplesPerBit -gt 512){throw 'UART benötigt 8 bis 512 Samples pro Bit.'}
    if($Bits.Count -gt 512 -or @($Bits.Where({$_ -gt 1})).Count){throw 'Ungültige Logikspur.'}
    for($i=1;$i -lt $Bits.Count;$i++){
        if(!$Bits[$i-1] -or $Bits[$i]){continue}
        if($i+[Math]::Ceiling(10*$SamplesPerBit) -gt $Bits.Count){
            [pscustomobject]@{Start=$i;Status='Partial';Byte=$null}
            break
        }
        if($Bits[$i+[int][Math]::Floor(0.5*$SamplesPerBit)]){continue}
        $value=0
        for($b=0;$b -lt 8;$b++){
            $at=$i+[int][Math]::Floor(($b+1.5)*$SamplesPerBit)
            $value=$value -bor ([int]$Bits[$at] -shl $b)
        }
        $stop=$i+[int][Math]::Floor(9.5*$SamplesPerBit)
        if(!$Bits[$stop]){
            [pscustomobject]@{Start=$i;Status='FramingError';Byte=$null}
            break # No re-sync after an ambiguous malformed frame inside the same window.
        }
        [pscustomobject]@{Start=$i;Status='Byte';Byte=$value}
        # Never skip a falling start edge at an immediately adjacent byte.
        $i=$i+[int][Math]::Floor(9.5*$SamplesPerBit)
    }
}
function Read-Ds213I2c7 {
    param([byte[]]$Clock,[byte[]]$Data)
    if($Clock.Count -ne $Data.Count -or $Clock.Count -gt 512 -or @($Clock.Where({$_ -gt 1})).Count -or @($Data.Where({$_ -gt 1})).Count){throw 'Ungültige I²C-Spuren.'}
    $active=$false; $pending=-1; $bits=0; $value=0; $address=$false; $anchor=-1
    for($i=1;$i -lt $Clock.Count;$i++){
        $clockChange=$Clock[$i] -ne $Clock[$i-1]; $dataChange=$Data[$i] -ne $Data[$i-1]
        if($clockChange -and $dataChange){
            if($active){[pscustomobject]@{Start=$i;Status='Ambiguous';Byte=$null;Ack=$null};$active=$false}
            continue
        }
        if($Clock[$i] -and !$clockChange -and $dataChange){
            if($active -and $bits){[pscustomobject]@{Start=$anchor;Status='Partial';Byte=$null;Ack=$null}}
            if(!$Data[$i]){
                [pscustomobject]@{Start=$i;Status=if($active){'Restart'}else{'Start'};Byte=$null;Ack=$null}
                $active=$true;$address=$true
            }elseif($active){
                [pscustomobject]@{Start=$i;Status='Stop';Byte=$null;Ack=$null};$active=$false
            }
            $pending=-1;$bits=0;$value=0;$anchor=-1
            continue
        }
        if(!$active -or !$clockChange){continue}
        if($Clock[$i]){$pending=[int]$Data[$i];if(!$bits){$anchor=$i};continue}
        if($pending -lt 0){continue}
        if($bits -eq 8){
            [pscustomobject]@{Start=$anchor;Status=if($address){'Address'}else{'Byte'};Byte=$value;Ack=($pending -eq 0)}
            $bits=0;$value=0;$address=$false;$anchor=-1
        }else{
            $value=($value -shl 1) -bor $pending
            $bits++
        }
        $pending=-1
    }
    if($active){[pscustomobject]@{Start=($Clock.Count-1);Status='Open';Byte=$null;Ack=$null}}
}
