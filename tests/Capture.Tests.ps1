$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Transport.ps1')
. (Join-Path $PSScriptRoot '../DS213-Recording.ps1')
. (Join-Path $PSScriptRoot '../DS213-LocalProtocol.ps1')
class FakeFullDevice {
    [int]$Revision=0x25
    [int]$Total=512
    [int]$Fault=0
    [int]$Pages=0
    [byte[]]Exchange([byte[]]$req){
        $page=$req[4];$offset=$page*240;$len=[Math]::Min(240,$this.Total-$offset)
        if($req[3] -ne 16 -or $page -ne $this.Pages -or $req[5] -ne $(if($page){23}else{0}) -or $req[6] -ne $(if($page){1}else{0}) -or $req[7]){throw 'Wrong request'}
        $this.Pages++
        $r=[byte[]]::new(27+2*$len)
        $r[4]=0
        if($this.Fault -eq 1 -and $page -eq 1){$r[4]=3;return $r[0..6]}
        [BitConverter]::GetBytes([uint16]$this.Total).CopyTo($r,7)
        [BitConverter]::GetBytes([uint16]$len).CopyTo($r,9)
        [BitConverter]::GetBytes([uint16]$offset).CopyTo($r,11)
        [BitConverter]::GetBytes([uint16]279).CopyTo($r,13)
        [BitConverter]::GetBytes([uint32]42).CopyTo($r,15)
        ([byte[]](15,7,1,7,1,95,96,0)).CopyTo($r,19)
        if($this.Fault -eq 2 -and $page -eq 1){$r[15]=43}
        if($this.Fault -eq 3 -and $page -eq 2){$r[13]=24}
        if($this.Fault -eq 4 -and $page -eq 2){$r[26]=1}
        for($i=0;$i -lt $len;$i++){
            $j=$i+$offset
            $r[$i+27]=if($j -eq 311){255}else{$j%200}
            $r[$i+27+$len]=if($j -eq 491){251}else{200-$j%200}
        }
        if($this.Fault -eq 5 -and $page -eq 2){return $r[0..($r.Length-2)]}
        return $r
    }
}
foreach($n in 16,240,241,353,480,481,512){
    $fake=[FakeFullDevice]::new();$fake.Total=$n
    $cap=Read-Ds213Capture $fake
    if($cap.Count -ne $n -or $cap.A.Count -ne $n -or $cap.B.Count -ne $n -or $cap.Publication -ne 42 -or $fake.Pages -ne [Math]::Ceiling($n/240.0)){throw "Capture count $n"}
    for($i=0;$i -lt $n;$i++){
        if($cap.A[$i] -ne $(if($i -eq 311){255}else{$i%200}) -or $cap.B[$i] -ne $(if($i -eq 491){251}else{200-$i%200})){throw "Sample $i lost"}
    }
}
foreach($i in 1..5){
    $fake=[FakeFullDevice]::new();$fake.Fault=$i
    try{$null=Read-Ds213Capture $fake;throw 'ACCEPTED_INVALID'}catch{if($_.Exception.Message -eq 'ACCEPTED_INVALID'){throw}}
}
if((ConvertFrom-Ds213LocalCommand '{"Action":"capture","Arguments":{}}').Kind -ne 'Capture'){throw 'Local capture'}
$base=Join-Path ([IO.Path]::GetTempPath()) ('ds213-'+[guid]::NewGuid().ToString('N'))
$rec=$base+'.ds213rec';$csv=$base+'.csv'
try{
    Export-Ds213Recording $cap $rec
    $round=Import-Ds213Recording $rec
    if(($round|ConvertTo-Json -Compress) -cne ($cap|ConvertTo-Json -Compress)){throw 'Capture roundtrip changes values'}
    try{Export-Ds213Recording (New-Ds213DemoRecording) $rec;throw 'OVERWRITTEN'}catch{if($_.Exception.Message -eq 'OVERWRITTEN'){throw}}
    Export-Ds213RecordingCsv $round $csv
    $rows=Import-Csv $csv
    if($rows.Count -ne 512 -or $rows[311].a_adc_count -ne '255' -or $rows[491].b_adc_count -ne '251'){throw 'CSV has missing or rounded samples'}
    $s=Get-Ds213RawStats $round.A 308 313
    if($s.Maximum -ne 255 -or $s.Minimum -ne 108 -or $s.PeakToPeak -ne 147){throw 'Stats lost impulse'}
    [IO.File]::WriteAllText($rec,([IO.File]::ReadAllText($rec).Replace('"Count":512','"Count":511')))
    try{$null=Import-Ds213Recording $rec;throw 'ACCEPTED_PARTIAL'}catch{if($_.Exception.Message -eq 'ACCEPTED_PARTIAL'){throw}}
}finally{[IO.File]::Delete($rec);[IO.File]::Delete($csv)}
'FULL_CAPTURE_ROUNDTRIP_OK'

$m=New-Ds213DemoRecording
$r=ConvertTo-Ds213Recording $m
$r.Publication=3278
$r.ReceivedUtc='2026-01-02T03:04:05.0000000Z'
$r.A[78]=[byte](([int]$r.A[78]+3)%256)
$cmp=Get-Ds213Comparison $m $r
$diff=Get-Ds213ComparisonCursor $m $r 78
if(!$cmp.CanOverlay -or $diff.A -ne -3 -or $diff.B -ne 0){throw 'Identical acquisition setup should preserve raw values and support numeric difference'}
foreach($change in @(@('TimebaseIndex',14),@('RangeA',6),@('CouplingA',2),@('PositionA',94),
                     @('RangeB',6),@('CouplingB',2),@('PositionB',94),@('Origin','device-window'),@('Count',240))){
    $alt=ConvertTo-Ds213Recording $m
    $alt.($change[0])=$change[1]
    if($change[0] -eq 'Count'){
        $alt.A=[byte[]]$alt.A[0..239];$alt.B=[byte[]]$alt.B[0..239]
    }
    if((Get-Ds213Comparison $m $alt).CanOverlay){throw "Mismatch should separate: $($change[0])"}
    try{$null=Get-Ds213ComparisonCursor $m $alt 1;throw 'OVERLAY_MISMATCH'}catch{if($_.Exception.Message -eq 'OVERLAY_MISMATCH'){throw}}
}
'COMPARISON_COMPATIBILITY_OK'
$m=New-Ds213DemoRecording
$r=ConvertTo-Ds213Recording $m
$r.A[13]=215;$r.B[13]=18
$r.A[17]=19;$r.B[17]=214
$n=[int]$m.Count
$d=Get-Ds213ComparisonCursor $m $r 15 -Shift 2
if($d.ReferenceIndex -ne 13 -or $d.A -ne ([int]$m.A[15]-215) -or $d.B -ne ([int]$m.B[15]-18)){throw 'Positive shift'}
$d=Get-Ds213ComparisonCursor $m $r 15 -Shift -2
if($d.ReferenceIndex -ne 17 -or $d.A -ne ([int]$m.A[15]-19) -or $d.B -ne ([int]$m.B[15]-214)){throw 'Negative shift'}
$left=Get-Ds213ComparisonCursor $m $r 0 -Shift ($n-1)
$right=Get-Ds213ComparisonCursor $m $r ($n-1) -Shift (-($n-1))
if($left.HasReference -or $right.HasReference -or $null -ne $left.A -or $null -ne $right.ReferenceIndex){throw 'No data must not report zero or wrap'}
$one=Get-Ds213ComparisonCursor $m $r ($n-1) -Shift ($n-1)
$two=Get-Ds213ComparisonCursor $m $r 0 -Shift (-($n-1))
if(!$one.HasReference -or !$two.HasReference -or $one.ReferenceIndex -ne 0 -or $two.ReferenceIndex -ne ($n-1)){throw 'Single-point overlap'}
foreach($wrong in $n,(-$n),[int]::MinValue,[int]::MaxValue){
    try{$null=Get-Ds213ComparisonCursor $m $r 0 -Shift $wrong;throw 'ACCEPTED_INVALID_SHIFT'}catch{if($_.Exception.Message -eq 'ACCEPTED_INVALID_SHIFT'){throw}}
}
$base=Join-Path $env:TEMP ('DS213-shift-'+[guid]::NewGuid().ToString('N'))
$csv1=$base+'-1.csv';$csv2=$base+'-2.csv';$file1=$base+'-1.ds213rec';$file2=$base+'-2.ds213rec'
try {
    Export-Ds213RecordingCsv $m $csv1; Export-Ds213Recording $r $file1
    foreach($shift in -18,18){for($i=0;$i -lt $n;$i++){$null=Get-Ds213ComparisonCursor $m $r $i -Shift $shift}}
    Export-Ds213RecordingCsv $m $csv2; Export-Ds213Recording $r $file2
    if((Get-FileHash $csv1).Hash -ne (Get-FileHash $csv2).Hash -or (Get-FileHash $file1).Hash -ne (Get-FileHash $file2).Hash){throw 'Comparison mutated data or CSV'}
}finally{foreach($fp in $csv1,$csv2,$file1,$file2){[IO.File]::Delete($fp)}}
'REFERENCE_SHIFT_AND_EXPORT_OK'