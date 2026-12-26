$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Recording.ps1')
$primary=New-Ds213DemoRecording
$analog=ConvertTo-Ds213Recording $primary
$d=[ordered]@{};foreach($p in $primary.PSObject.Properties){$d[$p.Name]=$p.Value};$d.Format='ds213.raw-mixed.v1';$d.C=[byte[]]@(0..($primary.Count-1)|ForEach-Object{$_%2});$d.D=[byte[]]@(0..($primary.Count-1)|ForEach-Object{([int][math]::Floor($_/3))%2});$primary=ConvertTo-Ds213Recording $d;$ref=ConvertTo-Ds213Recording $primary
$ref.C[12]=1-$primary.C[12];$ref.D[12]=1-$primary.D[12]
$diff=Get-Ds213ComparisonCursor $primary $ref 12
if($null -eq $diff.CMatches -or $diff.CMatches -or $diff.DMatches -or $diff.CPrimary -ne $primary.C[12] -or $diff.CReference -ne $ref.C[12]){throw 'Wrong logical mismatch'}
foreach($shift in -2,2){$index=12+$shift;$diff=Get-Ds213ComparisonCursor $primary $ref $index -Shift $shift;if($diff.ReferenceIndex -ne 12 -or $diff.CMatches -ne ($primary.C[$index] -eq $ref.C[12]) -or $diff.DMatches -ne ($primary.D[$index] -eq $ref.D[12])){throw 'Shift did not preserve digital original indices'}}
$no=Get-Ds213ComparisonCursor $primary $ref 0 -Shift ($primary.Count-1)
if($no.HasReference -or $null -ne $no.CMatches -or $null -ne $no.DPrimary -or $null -ne $no.CReference){throw 'Missing samples must not be interpreted as logic 0'}
$anal=Get-Ds213ComparisonCursor $analog $analog 0;if($anal.PSObject.Properties.Name -contains 'CMatches'){throw 'Analog only should not gain invented digital values'}
$tmp=Join-Path $env:TEMP ('DS213-mixed-ref-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($tmp)|Out-Null
try{
 $pa=Join-Path $tmp 'a.ds213rec';$pr=Join-Path $tmp 'ref.ds213rec';$pd=Join-Path $tmp 'different.ds213rec';$an=Join-Path $tmp 'analog.ds213rec'
 Export-Ds213Recording $primary $pa;Export-Ds213Recording $ref $pr;Export-Ds213Recording $analog $an
 $different=ConvertTo-Ds213Recording $ref;$different.RangeA=([int]$different.RangeA+1)%10;Export-Ds213Recording $different $pd
 $old=(Get-FileHash $pa).Hash;$oldRef=(Get-FileHash $pr).Hash
 foreach($pair in @(@($pa,$pr),@($pa,$pd),@($pa,$an),@($an,$pr))){
  $output=@(& (Join-Path $PSHOME 'pwsh.exe') -NoLogo -NoProfile -NonInteractive -STA -File (Join-Path $PSScriptRoot '../DS213-Analyse.ps1') -SelfTest -Path $pair[0] -ReferencePath $pair[1] 2>&1)
  if($LASTEXITCODE -ne 0 -or $output -notcontains 'DS213_MIXED_REFERENCE_SELFTEST_OK'){throw "Mixed reference GUI test failed: $output"}
 }
 if((Get-FileHash $pa).Hash -ne $old -or (Get-FileHash $pr).Hash -ne $oldRef){throw 'Reference mutated original capture'}
} finally {foreach($f in $pa,$pr,$pd,$an){if($f -and [IO.File]::Exists($f)){[IO.File]::Delete($f)}};[IO.Directory]::Delete($tmp)}
'DS213_DIGITAL_REFERENCE_CURSOR_AND_4_GUI_CASES_OK'
