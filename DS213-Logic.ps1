# Offline, single-window protocol decoders. Channel values are logical bits.
function Read-Ds213Uart8N1 {
    param([byte[]]$Bits,[double]$SamplesPerBit)
    if(![double]::IsFinite($SamplesPerBit) -or $SamplesPerBit -lt 8 -or $SamplesPerBit -gt 512){throw 'UART benoetigt 8 bis 512 Samples pro Bit.'}
    if($Bits.Count -gt 512 -or @($Bits.Where({$_ -gt 1})).Count){throw 'Ungueltige Logikspur.'}
    if($Bits.Count -lt 2){return}
    # Keep the older Studio/CLI event schema, but use the same validated
    # C# decoding and post-error idle gate as the current Signalstudio.
    if(-not ('Ds213.Protocol.Decoder' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'Ds213ProtocolDecoder.cs') -ErrorAction Stop}
    foreach($event in [Ds213.Protocol.Decoder]::Uart($Bits,$SamplesPerBit,8,'None',1,$false,'C',0)){
        [pscustomobject]@{Start=$event.Start;Status=if($event.Valid){'Byte'}else{$event.Status};Byte=if($event.Valid){$event.Value}else{$null}}
    }
}
# Decode observed 7-bit and 10-bit I2C addresses, retaining each raw byte.
# UM10204 §3.1.11: 10-bit read needs the earlier ACKed write address
# in the same START/Repeated START transaction. Never infer low bits.
function Read-Ds213I2c7 {
    param([byte[]]$Clock,[byte[]]$Data)
    if($Clock.Count -ne $Data.Count -or $Clock.Count -gt 512 -or @($Clock.Where({$_ -gt 1})).Count -or @($Data.Where({$_ -gt 1})).Count){throw 'Ungueltige I2C-Spuren.'}
    function I2cEvent($at,$status,$byte=$null,$ack=$null,$addressBits=$null,$address=$null,$direction=$null) {
        [pscustomobject][ordered]@{Start=$at;Status=$status;Byte=$byte;Ack=$ack;AddressBits=$addressBits;Address=$address;Direction=$direction}
    }
    $active=$false;$pending=-1;$bits=0;$value=0;$anchor=-1
    $phase='none';$high=-1;$lastTen=$null
    for($i=1;$i -lt $Clock.Count;$i++){
        $clockChange=$Clock[$i] -ne $Clock[$i-1];$dataChange=$Data[$i] -ne $Data[$i-1]
        if($clockChange -and $dataChange){
            if($active){I2cEvent $i 'Ambiguous';$active=$false}
            $phase='none';$lastTen=$null;$high=-1
            continue
        }
        if($Clock[$i] -and !$clockChange -and $dataChange){
            if($active -and $phase -eq 'low'){I2cEvent $(if($anchor -ge 0){$anchor}else{$i}) 'Address10Incomplete' $null $null 10 $null 'Write';$lastTen=$null}
            elseif($active -and $bits){I2cEvent $anchor 'Partial';$lastTen=$null}
            if(!$Data[$i]){
                if(!$active){$lastTen=$null}
                I2cEvent $i $(if($active){'Restart'}else{'Start'})
                $active=$true;$phase='address';$high=-1
            }elseif($active){
                I2cEvent $i 'Stop';$active=$false;$phase='none';$lastTen=$null;$high=-1
            }
            $pending=-1;$bits=0;$value=0;$anchor=-1
            continue
        }
        if(!$active -or !$clockChange){continue}
        if($Clock[$i]){$pending=[int]$Data[$i];if(!$bits){$anchor=$i};continue}
        if($pending -lt 0){continue}
        if($bits -eq 8){
            $ack=($pending -eq 0)
            if($phase -eq 'address'){
                $direction=if($value -band 1){'Read'}else{'Write'}
                if(($value -band 0xF8) -eq 0xF0){
                    $high=($value -shr 1) -band 3
                    if($direction -eq 'Write'){
                        $lastTen=$null
                        I2cEvent $anchor 'Address10Header' $value $ack 10 $null $direction
                        $phase=if($ack){'low'}else{'unaddressed'}
                    }elseif($null -ne $lastTen -and ($lastTen -shr 8) -eq $high){
                        I2cEvent $anchor 'Address10Read' $value $ack 10 $lastTen $direction
                        $phase=if($ack){'data'}else{'unaddressed'}
                        if(!$ack){$lastTen=$null}
                    }else{
                        I2cEvent $anchor 'Address10Unresolved' $value $ack 10 $null $direction
                        $lastTen=$null;$phase='unaddressed'
                    }
                }else{
                    $lastTen=$null
                    I2cEvent $anchor 'Address' $value $ack 7 ($value -shr 1) $direction
                    $phase=if($ack){'data'}else{'unaddressed'}
                }
            }elseif($phase -eq 'low'){
                $address=($high -shl 8) -bor $value
                I2cEvent $anchor 'Address10' $value $ack 10 $address 'Write'
                if($ack){$lastTen=$address;$phase='data'}else{$lastTen=$null;$phase='unaddressed'}
            }else{
                I2cEvent $anchor $(if($phase -eq 'data'){'Byte'}else{'UnaddressedByte'}) $value $ack
            }
            $bits=0;$value=0;$anchor=-1
        }else{
            $value=($value -shl 1) -bor $pending
            $bits++
        }
        $pending=-1
    }
    if($active){
        if($phase -eq 'low'){I2cEvent $(if($anchor -ge 0){$anchor}else{$Clock.Count-1}) 'Address10Incomplete' $null $null 10 $null 'Write'}
        elseif($bits){I2cEvent $anchor 'Partial'}
        I2cEvent ($Clock.Count-1) 'Open'
    }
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
