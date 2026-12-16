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

# Offline SPI on one acquired block. Chip-select thresholds are raw ADC counts.
function Read-Ds213Spi {
    param([byte[]]$Clock,[byte[]]$Data,[byte[]]$SelectRaw,
          [ValidateRange(0,3)][int]$Mode,
          [ValidateRange(0,255)][int]$SelectLow,
          [ValidateRange(0,255)][int]$SelectHigh,
          [switch]$ActiveHigh,[switch]$LsbFirst)
    $n=$Clock.Count
    if($n -lt 3 -or $n -gt 512 -or $Data.Count -ne $n -or $SelectRaw.Count -ne $n -or
       @($Clock.Where({$_ -gt 1})).Count -or @($Data.Where({$_ -gt 1})).Count){throw 'SPI benötigt drei gleich lange, gültige Spuren.'}
    if($SelectHigh-$SelectLow -lt 4){throw 'Zwischen den CS-Schwellen müssen mindestens vier ADC-Counts liegen.'}
    $idle=$Mode -shr 1;$trailing=[bool]($Mode -band 1)
    $active=[int][bool]$ActiveHigh
    $cs=-1;$open=$false;$observedInactive=$false
    $first=-1;$lastEdge=-1;$bits=0;$value=0;$bad=$false;$frames=0
    $bytes=[Collections.Generic.List[object]]::new();$firstBit=-1
    for($i=0;$i -lt $n;$i++){
        $next=if($SelectRaw[$i] -le $SelectLow){0}elseif($SelectRaw[$i] -ge $SelectHigh){1}else{$cs}
        $changed=$i -gt 0 -and $Clock[$i] -ne $Clock[$i-1]
        if($cs -ne $next -and $next -ge 0){
            if($next -ne $active){
                if($open){
                    if($changed -or $Clock[$i] -ne $idle -or ($lastEdge -ge 0 -and $i-$lastEdge -lt 2)){$bad=$true}
                    if($bad){[pscustomobject]@{Start=$first;End=$i;Status='SpiAmbiguous';Byte=$null;Ack=$null}}
                    elseif($bits -ne 0 -or !$bytes.Count){[pscustomobject]@{Start=$first;End=$i;Status='SpiIncomplete';Byte=$null;Ack=$null}}
                    else{
                        [pscustomobject]@{Start=$first;End=$i;Status='SpiFrame';Byte=$null;Ack=$null}
                        $bytes.ToArray()
                    }
                    $frames++;$open=$false
                }
                $observedInactive=$true
            }elseif($observedInactive){
                $open=$true;$first=$i;$lastEdge=-1;$bits=0;$value=0;$bytes.Clear()
                $bad=$changed -or $Clock[$i] -ne $idle
            }
            $cs=$next
            continue
        }
        if(!$open -or !$changed){continue}
        if(($lastEdge -ge 0 -and $i-$lastEdge -lt 2) -or ($lastEdge -lt 0 -and $i-$first -lt 2)){$bad=$true}
        $lastEdge=$i
        $sample=($Clock[$i] -eq $idle) -eq $trailing
        if(!$sample){continue}
        if($i+1 -ge $n -or $Data[$i-1] -ne $Data[$i] -or $Data[$i+1] -ne $Data[$i]){$bad=$true}
        if(!$bits){$firstBit=$i}
        if($LsbFirst){$value=$value -bor ([int]$Data[$i] -shl $bits)}else{$value=($value -shl 1) -bor [int]$Data[$i]}
        $bits++
        if($bits -eq 8){
            $bytes.Add([pscustomobject]@{Start=$firstBit;End=$i;Status='Byte';Byte=$value;Ack=$null})
            $bits=0;$value=0
        }
    }
    if($open){[pscustomobject]@{Start=$first;End=$n-1;Status='SpiOpen';Byte=$null;Ack=$null}}
    elseif(!$frames){[pscustomobject]@{Start=0;End=$n-1;Status='SpiNoFrame';Byte=$null;Ack=$null}}
}
