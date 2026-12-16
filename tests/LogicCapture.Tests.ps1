$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Transport.ps1')
. (Join-Path $PSScriptRoot '../DS213-Recording.ps1')
. (Join-Path $PSScriptRoot '../DS213-LocalProtocol.ps1')
class FakeMixedDevice {
    [int]$Revision=0x26
    [int]$Total=512
    [int]$Fault=0
    [int]$Pages=0
    [bool]$UartBoundary=$false
    [byte[]]Exchange([byte[]]$req){
        $page=$req[4];$offset=$page*208;$len=[Math]::Min(208,$this.Total-$offset)
        if($req[3] -ne 17 -or $page -ne $this.Pages -or $req[5] -ne $(if($page){23}else{0}) -or $req[6] -ne $(if($page){1}else{0}) -or $req[7]){throw 'Wrong request'}
        $this.Pages++
        $r=[byte[]]::new(27+2*$len+[int][Math]::Ceiling($len/4.0))
        $r[4]=0
        if($this.Fault -eq 1 -and $page -eq 1){$r[4]=3;return $r[0..6]}
        [BitConverter]::GetBytes([uint16]$this.Total).CopyTo($r,7)
        [BitConverter]::GetBytes([uint16]$len).CopyTo($r,9)
        [BitConverter]::GetBytes([uint16]$offset).CopyTo($r,11)
        [BitConverter]::GetBytes([uint16]279).CopyTo($r,13)
        [BitConverter]::GetBytes([uint32]42).CopyTo($r,15)
        ([byte[]](15,7,1,7,1,95,96,1)).CopyTo($r,19)
        if($this.Fault -eq 2 -and $page -eq 1){$r[15]=43}
        if($this.Fault -eq 3 -and $page -eq 2){$r[13]=24}
        if($this.Fault -eq 4 -and $page -eq 2){$r[26]=0}
        for($i=0;$i -lt $len;$i++){
            $j=$i+$offset
            $r[$i+27]=if($j -eq 311){255}else{$j%200}
            $r[$i+27+$len]=if($j -eq 491){251}else{200-$j%200}
        }
        for($i=0;$i -lt $len;$i++){
            $j=$i+$offset
            $flags=([int]($j%5 -lt 2))+2*([int]($j%13 -gt 6))
            if($this.UartBoundary){
                $bit=1
                if($j -ge 189 -and $j -lt 299){
                    $k=[int][Math]::Floor(($j-189)/11.0)
                    $bit=if($k -eq 0){0}elseif($k -eq 9){1}else{(0xB2 -shr ($k-1)) -band 1}
                }
                $flags=($flags -band 2) -bor $bit
            }
            $r[27+2*$len+($i -shr 2)]=$r[27+2*$len+($i -shr 2)] -bor ($flags -shl (2*($i -band 3)))
        }
        if($this.Fault -eq 6 -and $page -eq 2){$r[-1]=$r[-1] -bor 0x80}
        if($this.Fault -eq 5 -and $page -eq 2){return $r[0..($r.Length-2)]}
        return $r
    }
}

foreach($n in 16,207,208,209,353,415,416,417,511,512){
    $fake=[FakeMixedDevice]::new();$fake.Total=$n
    $cap=Read-Ds213Capture $fake
    if($cap.Format -cne 'ds213.raw-mixed.v1' -or $cap.Count -ne $n -or $cap.C.Count -ne $n -or $cap.D.Count -ne $n -or $fake.Pages -ne [Math]::Ceiling($n/208.0)){throw "Mixed count $n"}
    for($i=0;$i -lt $n;$i++){
        if($cap.A[$i] -ne $(if($i -eq 311){255}else{$i%200}) -or $cap.B[$i] -ne $(if($i -eq 491){251}else{200-$i%200}) -or $cap.C[$i] -ne [int]($i%5 -lt 2) -or $cap.D[$i] -ne [int]($i%13 -gt 6)){throw "Mixed sample $i lost"}
    }
}
foreach($i in 1..6){
    $fake=[FakeMixedDevice]::new();$fake.Total=511;$fake.Fault=$i
    try{$null=Read-Ds213Capture $fake;throw 'ACCEPTED_INVALID'}catch{if($_.Exception.Message -eq 'ACCEPTED_INVALID'){throw}}
}
$rec=Join-Path ([IO.Path]::GetTempPath()) ('ds213-mixed-'+[guid]::NewGuid().ToString('N')+'.ds213rec')
$csv=$rec+'.csv'
try{
    Export-Ds213Recording $cap $rec
    $read=Import-Ds213Recording $rec
    if(($read|ConvertTo-Json -Compress) -cne ($cap|ConvertTo-Json -Compress)){throw 'Mixed roundtrip'}
    Export-Ds213RecordingCsv $read $csv
    $rows=Import-Csv $csv
    if($rows.Count -ne 512 -or $rows[208].d_logic -ne [string]$cap.D[208] -or $rows[416].c_logic -ne [string]$cap.C[416]){throw 'Mixed CSV'}
    $bad=ConvertTo-Ds213Recording $read;$bad.C[208]=2
    try{$null=ConvertTo-Ds213Recording $bad;throw 'ACCEPTED_INVALID'}catch{if($_.Exception.Message -eq 'ACCEPTED_INVALID'){throw}}
    & pwsh -NoProfile -STA -File (Join-Path $PSScriptRoot '../DS213-Analyse.ps1') -Path $rec -SelfTest
    if($LASTEXITCODE){throw 'Mixed WPF test failed'}
}finally{[IO.File]::Delete($rec);[IO.File]::Delete($csv)}
'DS213_MIXED_CAPTURE_OK'

. (Join-Path $PSScriptRoot '../DS213-Logic.ps1')
$fake=[FakeMixedDevice]::new();$fake.UartBoundary=$true
$cap=Read-Ds213Capture $fake
$decode=@(Read-Ds213Uart8N1 $cap.C 11)
if($decode.Count -ne 1 -or $decode[0].Start -ne 189 -or $decode[0].Byte -ne 0xB2){throw 'USB page boundary changed UART framing'}
'DS213_UART_THROUGH_USB_PAGE_BOUNDARY_OK'
