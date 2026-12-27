$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Protocol.ps1')
$tests=0
function Check($condition,[string]$message){if(!$condition){throw $message};$script:tests++}
function Reject([scriptblock]$action){$ok=$false;try{& $action|Out-Null}catch{$ok=$true};Check $ok 'ungueltige Vorschau akzeptiert'}
$n=2000000;$a=[byte[]]::new($n);$b=[byte[]]::new($n);$c=[byte[]]::new($n);$d=[byte[]]::new($n);$a[0]=255;$a[1999999]=253;$a[1000001]=254;$b[97531]=201;$c[1000002]=1;$d[-1]=1
$hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($a))
$lanes=@([Ds213.Protocol.Decoder]::Overview($a,$b,$c,$d,0,$n,127))
Check (($lanes.Channel -join ',') -ceq 'A,B,C,D') 'Spuren fehlen'
foreach($l in $lanes){
 Check ($l.Buckets.Count -eq 127 -and $l.Buckets[0].Start -eq 0 -and $l.Buckets[-1].EndExclusive -eq $n) 'Fenster gekuerzt'
 for($i=1;$i -lt $l.Buckets.Count;$i++){Check ($l.Buckets[$i-1].EndExclusive -eq $l.Buckets[$i].Start) 'Luecke/dupliziert'}
}
Check ((($lanes[0].Buckets|Where-Object {$_.Start -le 1000001 -and $_.EndExclusive -gt 1000001}).Max) -eq 254) 'Einzelsampleimpuls verloren'
Check ($lanes[0].Buckets[0].Max -eq 255 -and $lanes[0].Buckets[-1].Max -eq 253) 'Randimpuls verloren'
Check ((($lanes[1].Buckets|Where-Object {$_.Start -le 97531 -and $_.EndExclusive -gt 97531}).Max) -eq 201) 'B Impuls verloren'
Check ((($lanes[2].Buckets|Where-Object {$_.Start -le 1000002 -and $_.EndExclusive -gt 1000002}).Max) -eq 1) 'C Impuls verloren'
Check ($lanes[3].Buckets[-1].Max -eq 1) 'D Endimpuls verloren'
Check ($hash -ceq [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($a))) 'Quelle mutiert'
$x=@([Ds213.Protocol.Decoder]::Overview($null,$null,$c,$d,1000000,1000005,1600));Check (($x.Channel -join ',') -ceq 'C,D' -and ($x[0].Buckets.First -join ',') -eq '0,0,1,0,0') 'Exakte Punkte oder Digital-only'
$y=@([Ds213.Protocol.Decoder]::Overview($a,$b,$null,$null,$n-1,$n,1600));Check (($y.Channel -join ',') -ceq 'A,B' -and $y[0].Buckets.Count -eq 1 -and $y[0].Buckets[0].First -eq 253) 'Analog-only Einzelsample'
Reject {[Ds213.Protocol.Decoder]::Overview($null,$null,$null,$null,0,1,1)}
Reject {[Ds213.Protocol.Decoder]::Overview($a,$b,$c,$d,-1,50,5)}
Reject {[Ds213.Protocol.Decoder]::Overview($a,$b,$c,$d,2,2,5)}
Reject {[Ds213.Protocol.Decoder]::Overview($a,$b,$c,$d,2,$n+1,5)}
Reject {[Ds213.Protocol.Decoder]::Overview($a,$b,$c,$d,0,50,1601)}
Reject {[Ds213.Protocol.Decoder]::Overview($a,$b,$c,$d,0,50,0)}
Reject {[Ds213.Protocol.Decoder]::Overview($a,([byte[]](0,1)),$null,$null,0,1,1)}
Reject {[Ds213.Protocol.Decoder]::Overview($null,$null,([byte[]](0,2)),$null,0,2,2)}
$gui=@(& (Join-Path $PSHOME 'pwsh.exe') -NoLogo -NoProfile -NonInteractive -STA -File (Join-Path $PSScriptRoot '../DS213-Signalstudio.ps1') -OverviewSelfTest 2>&1)
if($LASTEXITCODE -ne 0 -or $gui -cnotcontains 'DS213_SIGNAL_OVERVIEW_GUI_OK'){throw "GUI: $($gui -join "`n")"}
$gui
"DS213_SIGNAL_OVERVIEW_$($tests)_CHECKS_OK"
'DS213_SIGNAL_OVERVIEW_OK'