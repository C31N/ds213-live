[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$code=Split-Path -Parent $PSScriptRoot
. (Join-Path $code 'DS213-Protocol.ps1')
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('DS213-RawCsvNullByte-'+[Guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($fixture)|Out-Null
$owned=[Collections.Generic.List[string]]::new()
try{
$nul=[char]0
$ah='sample_index,a_adc_count,b_adc_count';$dh='sample_index,c_logic,d_logic';$mh='sample_index,a_adc_count,b_adc_count,c_logic,d_logic'
$list=[Collections.Generic.List[object]]::new()
function Case([string]$Name,[string]$Header,[string[]]$Rows,[bool]$Accept,[string]$Kind,[string]$Encoding='utf8',[string]$Sep="`n",[bool]$Final=$true){
 $list.Add([pscustomobject]@{Name=$Name;Text=($Header+$Sep+($Rows -join $Sep)+$(if($Final){$Sep}else{''}));Accept=$Accept;Kind=$Kind;Encoding=$Encoding})
}
Case 'good-digital' $dh @('0,0,1','1,1,0') $true 'digital-csv'
Case 'good-analog' $ah @('0,0,255','1,255,0') $true 'analog-csv' 'utf8' "`r`n"
Case 'good-mixed' $mh @('0,0,255,0,1','1,255,0,1,0') $true 'mixed-csv'
Case 'good-utf8-bom' $ah @('0,0,255','1,255,0') $true 'analog-csv' 'utf8bom'
Case 'good-utf16-bom' $mh @('0,0,255,0,1','1,255,0,1,0') $true 'mixed-csv' 'utf16'
Case 'good-no-final-newline' $ah @('0,0,255','1,255,0') $true 'analog-csv' 'utf8' "`n" $false
Case 'good-leading-zero' $ah @('00,000,255','01,255,000') $true 'analog-csv'
# Each value here originally has a valid numerical interpretation (0/1/255), but is not a valid raw token.
Case 'digital-index-trailing-nul' $dh @("0${nul},0,1",'1,1,0') $false 'digital-csv'
Case 'digital-second-index-trailing-nul' $dh @('0,0,1',"1${nul}${nul},1,0") $false 'digital-csv'
Case 'analog-index-trailing-nul' $ah @("0${nul},0,255",'1,255,0') $false 'analog-csv'
Case 'analog-a-trailing-nul' $ah @("0,0${nul},255",'1,255,0') $false 'analog-csv'
Case 'analog-b-trailing-nul' $ah @("0,0,255${nul}",'1,255,0') $false 'analog-csv'
Case 'analog-final-b-multiple-nul' $ah @('0,0,255',"1,255,0${nul}${nul}") $false 'analog-csv' 'utf8' "`n" $false
Case 'mixed-index-trailing-nul' $mh @("0${nul},0,255,0,1",'1,255,0,1,0') $false 'mixed-csv'
Case 'mixed-a-trailing-nul' $mh @("0,0${nul},255,0,1",'1,255,0,1,0') $false 'mixed-csv'
Case 'mixed-b-trailing-nul' $mh @("0,0,255${nul},0,1",'1,255,0,1,0') $false 'mixed-csv'
Case 'mixed-utf8-bom-b-trailing-nul' $mh @("0,0,255${nul},0,1",'1,255,0,1,0') $false 'mixed-csv' 'utf8bom'
Case 'mixed-utf16-bom-a-trailing-nul' $mh @("0,0${nul},255,0,1",'1,255,0,1,0') $false 'mixed-csv' 'utf16'
Case 'digital-lane-nul' $dh @("0,0${nul},1",'1,1,0') $false 'digital-csv'
Case 'analog-b-leading-nul' $ah @("0,0,${nul}255",'1,255,0') $false 'analog-csv'
Case 'analog-b-mid-token-nul' $ah @("0,0,25${nul}5",'1,255,0') $false 'analog-csv'
Case 'bad-header-nul' ($ah+$nul) @('0,0,255','1,255,0') $false 'analog-csv'
Case 'bad-index-gap' $ah @('0,0,255','2,255,0') $false 'analog-csv'
Case 'bad-analog-overflow' $ah @('0,256,255','1,255,0') $false 'analog-csv'
$results=@(foreach($c in $list){
 $f=Join-Path $fixture ($c.Name+'.csv');$owned.Add($f)
 $enc=switch($c.Encoding){'utf8'{[Text.UTF8Encoding]::new($false,$true)};'utf8bom'{[Text.UTF8Encoding]::new($true,$true)};'utf16'{[Text.UnicodeEncoding]::new($false,$true,$true)};default{throw 'test encoding'}}
 [IO.File]::WriteAllText($f,$c.Text,$enc);$before=(Get-FileHash -LiteralPath $f).Hash.ToLowerInvariant()
 $actual=$false;$metadata=$null;$errorText=$null
 try{$r=Import-Ds213SignalWindow $f;$actual=$true;$metadata=[ordered]@{Format=$r.Format;Count=$r.Count;A=($r.A -join ',');B=($r.B -join ',');C=($r.C -join ',');D=($r.D -join ',');Source=$r.Source.Sha256};if($r.Format -cne $c.Kind -or $r.Count -ne 2 -or $r.Source.Sha256 -cne $before){throw 'unexpected successful metadata'};if($c.Kind -in 'analog-csv','mixed-csv' -and ($metadata.A -cne '0,255' -or $metadata.B -cne '255,0')){throw 'unexpected ADC values'};if($c.Kind -in 'digital-csv','mixed-csv' -and ($metadata.C -cne '0,1' -or $metadata.D -cne '1,0')){throw 'unexpected logic values'}}catch{if($actual){throw};$errorText=$_.Exception.Message}
 if((Get-FileHash -LiteralPath $f).Hash.ToLowerInvariant() -cne $before){throw 'source mutated'}
 [pscustomobject]@{Case=$c.Name;ExpectedAccept=$c.Accept;ActualAccept=$actual;Passed=($actual -eq $c.Accept);Sha256=$before;Imported=$metadata;Error=$errorText}
})
if($list.Count -ne 24 -or @($results|Where-Object Passed).Count -ne 24){$results|Where-Object {-not $_.Passed}|ConvertTo-Json -Depth 7;throw 'DS213 Raw CSV NUL guard failed'}
'DS213_RAW_CSV_NUL_24_CHECKS_OK'
}finally{foreach($p in $owned){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}};[IO.Directory]::Delete($fixture)}
