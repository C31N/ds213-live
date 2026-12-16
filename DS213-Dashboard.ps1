[CmdletBinding()]
param([switch]$Demo,[switch]$SelfTest,[string]$DemoScreenshot,[switch]$LocalInterface)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
if($DemoScreenshot){$SelfTest=$true}
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    throw 'Bitte dieses Skript mit PowerShell -STA starten.'
}
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$doc=[xml][IO.File]::ReadAllText((Join-Path $PSScriptRoot 'DS213-Dashboard.xaml'))
$reader=[System.Xml.XmlNodeReader]::new($doc)
try { $window=[Windows.Markup.XamlReader]::Load($reader) } finally { $reader.Dispose() }
$ui=@{}
foreach($n in 'Badge','ValueA','ValueB','FrameStamp','Plot','PlotFoot','Footer','RunBtn','HoldBtn','TimeBox','TimeBtn','ChannelBox','RangeBox','CouplingBox','ProbeBox','InputBtn','InputInfo','PositionBox','PositionBtn','CaptureBtn','UartCaptureBtn','AnalyseBtn','ReferenceBtn','TriggerPanel','TriggerSource','TriggerEdge','TriggerApply','TriggerInfo'){
    $ui[$n]=$window.FindName($n)
    if(-not $ui[$n]){throw "Fehlendes Element: $n"}
}
$script:frame=$null
$script:lastFrame=[datetime]::MinValue
$script:current=$null
$script:message=''
$script:cachedA=@()
$script:cachedB=@()
$script:curvesFresh=$false
$script:syncSelectors=$true
$script:worker=$null
$script:triggerInit=$false
$script:simTrigger=@{Source=2;Type=1;Sync=0}
$script:job=$null
$script:pending=$null
$script:commandRejected=$false
$script:simTick=0
$script:simRun=$true
$script:simTime=15
$script:simInput=@(@{RangeIndex=7;CouplingCode=1},@{RangeIndex=6;CouplingCode=2})
$script:simPos=@(111,67)
$timeNames=@('1 s','500 ms','200 ms','100 ms','50 ms','20 ms','10 ms','5 ms','2 ms','1 ms','500 µs','200 µs','100 µs','50 µs','20 µs','10 µs','5 µs','2 µs','1 µs','500 ns','200 ns','100 ns')
$range1=@('10 mV','20 mV','50 mV','100 mV','200 mV','500 mV','1 V','2 V','5 V','10 V')
$range10=@('100 mV','200 mV','500 mV','1 V','2 V','5 V','10 V','20 V','50 V','100 V')
$ui.TimeBox.ItemsSource=$timeNames
$ui.ChannelBox.ItemsSource=@('Kanal A','Kanal B')
$ui.CouplingBox.ItemsSource=@('DC','AC')
$ui.ProbeBox.ItemsSource=@('×1','×10')
$ui.RangeBox.ItemsSource=$range1
$ui.ChannelBox.SelectedIndex=0
$ui.ProbeBox.SelectedIndex=0
$ui.CouplingBox.SelectedIndex=0
$ui.RangeBox.SelectedIndex=7
$ui.TimeBox.SelectedIndex=15
function New-Brush([string]$color){ [Windows.Media.BrushConverter]::new().ConvertFromString($color) }
$brushGrid=New-Brush '#233551'
$brushA=New-Brush '#5DE0FB'
$brushB=New-Brush '#FFD16D'
$brushDim=New-Brush '#849AB5'
$brushGreen=New-Brush '#86E6B1'
$brushOrange=New-Brush '#FFC780'
$script:plotWidth=0.0
$script:plotHeight=0.0
$script:plotSeries=@()
$script:reference=$null
$script:referenceShape=$null
function Reference-Settings($f) {
    if(!$f -or !$f.InputA -or !$f.InputB){return ''}
    return (@($f.TimebaseIndex,$f.OriginalSamples,$f.A.Count,$f.B.Count,$f.InputA.RangeIndex,$f.InputA.CouplingCode,$f.InputB.RangeIndex,$f.InputB.CouplingCode,$f.PositionA,$f.PositionB) -join '/')
}
function Draw-Plot {
    $canvas=$ui.Plot
    $w=$canvas.ActualWidth; $h=$canvas.ActualHeight
    if($w -le 3 -or $h -le 3){return}
    if($w -ne $script:plotWidth -or $h -ne $script:plotHeight){
        $canvas.Children.Clear()
        $script:referenceShape=$null
        # The grid is static until the plot size changes.
        for($i=0;$i -le 10;$i++){
            $l=[Windows.Shapes.Line]::new(); $l.X1=1+($w-2)*$i/10; $l.X2=$l.X1; $l.Y1=1; $l.Y2=$h-1; $l.Stroke=$brushGrid
            $null=$canvas.Children.Add($l)
        }
        for($i=0;$i -le 8;$i++){
            $l=[Windows.Shapes.Line]::new(); $l.Y1=1+($h-2)*$i/8; $l.Y2=$l.Y1; $l.X1=1; $l.X2=$w-1; $l.Stroke=$brushGrid
            $null=$canvas.Children.Add($l)
        }
        $script:plotSeries=@(foreach($color in $brushA,$brushB){
            $line=[Windows.Shapes.Polyline]::new()
            $line.Stroke=$color; $line.StrokeThickness=2
            $null=$canvas.Children.Add($line)
            $line
        })
        $script:plotWidth=$w; $script:plotHeight=$h
    }
    if($script:reference -and !$script:referenceShape){
        $l=[Windows.Shapes.Polyline]::new()
        $l.Stroke=$brushDim;$l.StrokeThickness=2;$l.Opacity=0.56
        [Windows.Controls.Panel]::SetZIndex($l,0)
        $l.StrokeDashArray=[Windows.Media.DoubleCollection]::Parse('4,3')
        $data=$script:reference.A
        $points=[Windows.Media.PointCollection]::new([int]$data.Count)
        for($i=0;$i -lt $data.Count;$i++){
            $points.Add([Windows.Point]::new(1+($w-2)*$i/($data.Count-1),1+($h-2)*(255-[int]$data[$i])/255))
        }
        $points.Freeze();$l.Points=$points
        $canvas.Children.Insert(20,$l);$script:referenceShape=$l
    }
    if($script:referenceShape){
        $script:referenceShape.Visibility=if($script:reference -and $script:curvesFresh -and $script:reference.Settings -ceq (Reference-Settings $script:frame)){'Visible'}else{'Collapsed'}
    }
    $opacity=if($script:curvesFresh){1.0}else{0.38}
    $dy=($h-2)/255.0
    for($ch=0;$ch -lt 2;$ch++){
        $a=if($ch){,$script:cachedB}else{,$script:cachedA}
        $line=$script:plotSeries[$ch]
        $line.Opacity=$opacity
        if($a.Count -lt 2){$line.Visibility='Collapsed'; continue}
        $dx=($w-2)/($a.Count-1)
        $points=[Windows.Media.PointCollection]::new([int]$a.Count)
        for($i=0;$i -lt $a.Count;$i++){
            $points.Add([Windows.Point]::new(1+$dx*$i,1+$dy*(255-[int]$a[$i])))
        }
        $points.Freeze()
        $line.Points=$points
        $line.Visibility='Visible'
    }
}
function Sync-Input {
    if($null -eq $script:frame){return}
    $ch=$ui.ChannelBox.SelectedIndex
    $x=if($ch -eq 1){$script:frame.InputB}else{$script:frame.InputA}
    $pos=if($ch -eq 1){$script:frame.PositionB}else{$script:frame.PositionA}
    if($x -and [int]$x.RangeIndex -in 0..9){
        $script:syncSelectors=$true
        $p=if([int]$x.CouplingCode -gt 2){1}else{0}
        $ui.ProbeBox.SelectedIndex=$p
        $ui.RangeBox.ItemsSource=$(if($p){,$range10}else{,$range1})
        $ui.RangeBox.SelectedIndex=[int]$x.RangeIndex
        $ui.CouplingBox.SelectedIndex=if([int]$x.CouplingCode -in 2,4){1}else{0}
        $script:syncSelectors=$false
    }
    if($null -ne $pos){$ui.PositionBox.Text=[string]$pos}
}
function Request-Control([string]$kind,[hashtable]$argsMap){
    if($script:current -notin 'Live','Ready' -or $script:pending){return}
    $script:pending=@{Kind=$kind;Arguments=$argsMap}
    $script:message='Einstellung wird übertragen …'
}
function Get-SimulationFrame {
    $script:simTick++
    $simA=[byte[]](0..352 | ForEach-Object {[Math]::Round(132+47*[Math]::Sin($_/19+$script:simTick/4))})
    $simB=[byte[]](0..352 | ForEach-Object {[Math]::Round(84+29*[Math]::Cos($_/15-$script:simTick/6))})
    [pscustomobject]@{
        State=$(if($script:simRun){'Live'}else{'Ready'}); A=$(if($script:simRun){,$simA}else{,[byte[]]@()}); B=$(if($script:simRun){,$simB}else{,[byte[]]@()}); TimebaseIndex=$script:simTime; Running=$script:simRun
        InputA=$script:simInput[0]; InputB=$script:simInput[1]; SupportsTelemetry=$true
        SupportsTrigger=$true;Trigger=[pscustomobject]@{Source=$script:simTrigger.Source;Type=$script:simTrigger.Type;Sync=$script:simTrigger.Sync;Running=$script:simRun}
        VavgA=1.75; VavgB=0.02; PositionA=$script:simPos[0]; PositionB=$script:simPos[1]
    }
}
function Apply-SimulationControl($cmd){
    $p=$cmd.Arguments
    switch($cmd.Kind){
        Run {$script:simRun=$true}
        Hold {$script:simRun=$false}
        Timebase {$script:simTime=[int]$p.Index}
        Input {$script:simInput[[int]$p.Channel]=@{RangeIndex=[int]$p.RangeIndex;CouplingCode=[int]$p.CouplingCode}}
        Trigger {$script:simTrigger.Source=[int]$p.Source;$script:simTrigger.Type=[int]$p.Edge}
        Position {$script:simPos[[int]$p.Channel]=[int]$p.Position}
        default {throw 'Unbekannter Befehl'}
    }
}
function Format-Channel($samples,$v){
    $raw=if($samples.Count -gt 0){'{0} Punkte' -f $samples.Count}else{'Keine neuen Punkte'}
    if($null -ne $v){
        $number=0.0
        if([double]::TryParse([Convert]::ToString($v,[cultureinfo]::InvariantCulture),[System.Globalization.NumberStyles]::Float,[cultureinfo]::InvariantCulture,[ref]$number) -and [double]::IsFinite($number)){
            return "$raw   ·   "+$number.ToString('0.000',[cultureinfo]::GetCultureInfo('de-DE'))+' V (Vavg*)'
        }
    }
    $raw
}
function Present-Frame($f){
    $first=$script:current -notin 'Live','Ready'
    $script:frame=$f
    $state=[string]$f.State
    if($state -notin 'Locked','Live','Ready','NoDevice','Error','Stale'){ $state='Error' }
    $hasA=$f.A.Count -in 16..512
    $hasB=$f.B.Count -in 16..512
    if($state -eq 'Live' -and ($hasA -or $hasB)){
        if($hasA){$script:cachedA=@($f.A)}
        if($hasB){$script:cachedB=@($f.B)}
        $script:lastFrame=[datetime]::Now
    }
    $script:current=$state
    $script:curvesFresh=$state -eq 'Live' -and $hasA -and $hasB -and !!$f.Running
    $isDemo=$Demo -or $SelfTest
    $suffix=if($isDemo){'  /  DEMO'}else{''}
    $armed=$state -in 'Live','Ready'
    $inputAvailable=$armed -and $f.InputA -and $f.InputB
    $posAvailable=$armed -and $null -ne $f.PositionA -and $null -ne $f.PositionB
    $scopeVs=$armed -and ($null -ne $f.VavgA -or $null -ne $f.VavgB)
    $ui.ValueA.Text=if($state -eq 'Live'){Format-Channel $f.A $f.VavgA}else{'–'}
    $ui.ValueB.Text=if($state -eq 'Live'){Format-Channel $f.B $f.VavgB}else{'–'}
    if(($first -or ($null -eq $script:priorInput -and $f.InputA)) -and $armed){
        if($null -ne $f.TimebaseIndex -and $f.TimebaseIndex -in 0..21){$ui.TimeBox.SelectedIndex=[int]$f.TimebaseIndex}
        Sync-Input
    }
    $script:priorInput=$f.InputA
    $ui.RunBtn.IsEnabled=$armed -and -not $f.Running
    $ui.HoldBtn.IsEnabled=$armed -and !!$f.Running
    $ui.ReferenceBtn.IsEnabled=$script:curvesFresh -or !!$script:reference
    $ui.UartCaptureBtn.IsEnabled=$LocalInterface -and !$isDemo -and $state -eq 'Live' -and $f.Running -and $f.SupportsLogicCapture
    $ui.UartCaptureBtn.ToolTip=if(!$LocalInterface){'Für UART-Aufnahmen die Liveansicht mit --local starten.'}elseif(!$ui.UartCaptureBtn.IsEnabled){'UART-Suche benötigt einen laufenden A/B/C/D-Messblock.'}else{'Sucht einen vollständigen UART-Start mit geprüftem Vorlauf; keine Änderung am Gerät.'}
    $ui.CaptureBtn.IsEnabled=$armed -and !!$f.Running -and ($isDemo -or $f.SupportsCapture) -and !$script:captureBusy
    $ui.TimeBtn.IsEnabled=$armed -and !!$f.Running
    $ui.TimeBox.IsEnabled=$armed -and !!$f.Running
    foreach($name in 'ChannelBox','RangeBox','CouplingBox','ProbeBox'){$ui[$name].IsEnabled=!!$inputAvailable}
    $ui.InputBtn.IsEnabled=!!$inputAvailable -and !!$f.Running
    $ui.TriggerPanel.Visibility=if($f.SupportsTrigger){'Visible'}else{'Collapsed'}
    $tr=$f.Trigger
    if(!$tr){$script:triggerInit=$false}
    if($tr -and !$script:triggerInit){
        $ui.TriggerSource.SelectedIndex=[int]$tr.Source
        $ui.TriggerEdge.SelectedIndex=if($tr.Type -in 0,1){[int]$tr.Type}else{-1}
        $script:triggerInit=$true
    }
    $canTrigger=$armed -and $tr -and $tr.Running -and $tr.Sync -ne 3
    $ui.TriggerSource.IsEnabled=$ui.TriggerEdge.IsEnabled=$ui.TriggerApply.IsEnabled=[bool]$canTrigger
    $ui.TriggerInfo.Text=if($tr){
        $edge=if($tr.Type -in 0,1){@('fallend','steigend')[$tr.Type]}else{'Typ '+$tr.Type}
        'Gerät: CH {0} · {1} · {2}' -f @('A','B','C','D')[$tr.Source],$edge,@('AUTO','NORM','SINGLE','ROLL')[$tr.Sync]
    }else{'Triggerzustand nicht verfügbar'}
    $ui.PositionBox.IsEnabled=!!$posAvailable; $ui.PositionBtn.IsEnabled=!!$posAvailable -and !!$f.Running
    switch($state){
        Live {
            $taking=$hasA -or $hasB
            $ui.Badge.Text=$(if(!$f.Running){'ANGEHALTEN'}elseif($taking){'LIVE'}else{'WARTE AUF MESSBLOCK'})+$suffix
            $ui.Badge.Foreground=$brushGreen
            $ui.FrameStamp.Text=$(if($taking){$script:lastFrame.ToString('HH:mm:ss.fff')}else{'Keine neuen Kurvendaten'})
            $ui.Footer.Text=if($isDemo){'Simulation · keine USB-Verbindung und keine Messung.'}else{if($f.CableMode){'Kabelmodus: USB-Verbindung gibt den Zugriff frei. Abziehen beendet ihn.'}else{'Freigegeben am Gerät. Zugriff endet automatisch; Eingaben werden nie nach Ablauf erneut gesendet.'}}
            if($null -ne $f.TimebaseIndex -and $f.TimebaseIndex -in 0..21){
                $ui.Footer.Text += '  ·  Gerät: '+$timeNames[[int]$f.TimebaseIndex]+'/div  ·  '+$(if($f.Running){'RUN'}else{'HOLD'})
            }
        }
        Locked {
            $ui.Badge.Text='USB GESPERRT'+$suffix; $ui.Badge.Foreground=$brushOrange
            $ui.FrameStamp.Text='Nicht live'
            $ui.Footer.Text=if($f.CableMode){'Der USB-Zugriff ist am Gerät gesperrt. ■ + ● schaltet die lokale Sperre um.'}else{'Am DS213 ■ und ● bis zum Piepton halten. Die lokale Freigabe läuft nach 60 Sekunden ab.'}
        }
        Ready {
            $ui.Badge.Text=$(if($f.Running){'WARTE AUF MESSBLOCK'}else{'ANGEHALTEN'})+$suffix
            $ui.Badge.Foreground=$brushDim
            $ui.FrameStamp.Text='Keine neuen Kurvendaten'
            $ui.Footer.Text=if($isDemo){'Simulation · keine USB-Verbindung und keine Messung.'}else{'Freigegeben am Gerät. Warte auf einen neuen Messblock.'}
        }
        Stale {
            $ui.Badge.Text='USB ANTWORT AUSSTEHEND'+$suffix
            $ui.Badge.Foreground=$brushOrange; $ui.FrameStamp.Text='Nicht live'
            $ui.Footer.Text='Keine frische Antwort. Die letzte Kurve bleibt als Verlauf sichtbar.'
        }
        default {
            $ui.Badge.Text=$(if($state -eq 'NoDevice'){'KEIN GERÄT'}else{'USB UNTERBROCHEN'})+$suffix
            $ui.Badge.Foreground=$brushOrange; $ui.FrameStamp.Text='Nicht live'
            $ui.Footer.Text='Ein unterstütztes DS213 per USB anschließen und im normalen Messmodus starten.'
        }
    }
    if($state -ne 'Live' -and $script:lastFrame -ne [datetime]::MinValue){
        $ui.FrameStamp.Text='Letzte Kurve '+$script:lastFrame.ToString('HH:mm:ss')+' · nicht live'
    }
    $ui.PlotFoot.Text='ADC 0–255 · x-Achse: Abtastpunkte · keine kalibrierte Spannungsanzeige'
    if($scopeVs){$ui.PlotFoot.Text += $(if($isDemo){'  ·  *Demowert'}else{'  ·  *Vavg: Geräteanzeige, Genauigkeit nicht bestätigt'})}
    if($script:message){$ui.Footer.Text += '  ·  '+$script:message}
    if($inputAvailable){
        $ai=[int]$f.InputA.RangeIndex; $bi=[int]$f.InputB.RangeIndex
        $ac=[int]$f.InputA.CouplingCode; $bc=[int]$f.InputB.CouplingCode
        if($ai -in 0..9 -and $bi -in 0..9 -and $ac -in 0..4 -and $bc -in 0..4){
            $ui.InputInfo.Text='A '+@('aus','DC','AC','DC ×10','AC ×10')[$ac]+' '+$(if($ac -gt 2){$range10[$ai]}else{$range1[$ai]})+'  /  B '+@('aus','DC','AC','DC ×10','AC ×10')[$bc]+' '+$(if($bc -gt 2){$range10[$bi]}else{$range1[$bi]})
        }
    }else{$ui.InputInfo.Text=''}
    Draw-Plot
}
$ui.ReferenceBtn.Add_Click({
    if($script:reference){
        $script:reference=$null
        if($script:referenceShape){$ui.Plot.Children.Remove($script:referenceShape);$script:referenceShape=$null}
        $ui.ReferenceBtn.Content='Referenz merken'
    }elseif($script:curvesFresh){
        $script:reference=[pscustomobject]@{A=[byte[]]@($script:cachedA);Settings=(Reference-Settings $script:frame)}
        $ui.ReferenceBtn.Content='A-Referenz lösen'
    }
    Draw-Plot
})
$ui.Plot.Add_SizeChanged({ Draw-Plot })
$ui.ChannelBox.Add_SelectionChanged({ Sync-Input })
$ui.ProbeBox.Add_SelectionChanged({
    if($script:syncSelectors){return}
    $i=$ui.RangeBox.SelectedIndex
    $ui.RangeBox.ItemsSource=$(if($ui.ProbeBox.SelectedIndex -eq 1){,$range10}else{,$range1})
    $ui.RangeBox.SelectedIndex=[Math]::Max(0,$i)
})
$ui.RunBtn.Add_Click({ Request-Control Run @{} })
$ui.HoldBtn.Add_Click({ Request-Control Hold @{} })
$ui.TimeBtn.Add_Click({
    if($ui.TimeBox.SelectedIndex -in 0..21){ Request-Control Timebase @{Index=$ui.TimeBox.SelectedIndex} }
})
$ui.InputBtn.Add_Click({
    $ch=$ui.ChannelBox.SelectedIndex; $r=$ui.RangeBox.SelectedIndex
    $c=$ui.CouplingBox.SelectedIndex; $p=$ui.ProbeBox.SelectedIndex
    if($ch -notin 0,1 -or $r -notin 0..9 -or $c -notin 0,1 -or $p -notin 0,1){return}
    if(-not ($Demo -or $SelfTest)){
        $factor=if($p){'×10'}else{'×1'}
        $answer=[Windows.MessageBox]::Show($window,"Steht der mechanische Schalter am Tastkopf wirklich auf $factor?",'Tastkopffaktor bestätigen','YesNo','Question')
        if($answer -ne 'Yes'){return}
    }
    Request-Control Input @{Channel=$ch;RangeIndex=$r;CouplingCode=1+$c+2*$p;ProbeSwitchMatches=$true}
})
$ui.TriggerApply.Add_Click({
    if($ui.TriggerSource.SelectedIndex -in 0..3 -and $ui.TriggerEdge.SelectedIndex -in 0,1){
        Request-Control Trigger @{Source=$ui.TriggerSource.SelectedIndex;Edge=$ui.TriggerEdge.SelectedIndex}
    }else{$script:message='Quelle und Flanke auswählen.'}
})
$ui.PositionBtn.Add_Click({
    $num=0
    if([int]::TryParse($ui.PositionBox.Text,[ref]$num) -and $num -in 5..195){
        Request-Control Position @{Channel=$ui.ChannelBox.SelectedIndex;Position=$num}
    }else{$script:message='Position muss eine ganze Zahl von 5 bis 195 sein.'}
})

function Start-Analysis([string]$Path) {
    $psi=[Diagnostics.ProcessStartInfo]::new()
    $psi.FileName=(Get-Command pwsh).Source
    $psi.CreateNoWindow=$true
    foreach($a in '-NoProfile','-STA','-File',(Join-Path $PSScriptRoot 'DS213-Analyse.ps1')){$psi.ArgumentList.Add($a)}
    if($Path){$psi.ArgumentList.Add('-Path');$psi.ArgumentList.Add($Path)}
    $null=[Diagnostics.Process]::Start($psi)
}
function Capture-DemoFrame($f){
    $d=ConvertTo-Ds213Recording ([ordered]@{
        Format='ds213.raw-pair.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=$script:simTick
        Count=$f.A.Count;TimebaseIndex=$f.TimebaseIndex
        RangeA=$f.InputA.RangeIndex;CouplingA=$f.InputA.CouplingCode;RangeB=$f.InputB.RangeIndex;CouplingB=$f.InputB.CouplingCode
        PositionA=$f.PositionA;PositionB=$f.PositionB;A=$f.A;B=$f.B
    })
    $d
}
function Save-Capture($Data){
    $dlg=[Microsoft.Win32.SaveFileDialog]::new()
    $dlg.Filter='DS213-Aufnahme (*.ds213rec)|*.ds213rec';$dlg.DefaultExt='.ds213rec';$dlg.AddExtension=$true
    $dlg.FileName='DS213-'+[datetime]::Now.ToString('yyyyMMdd-HHmmss')
    if($dlg.ShowDialog($window)){
        Export-Ds213Recording $Data $dlg.FileName -Overwrite
        $script:message='Messblock gespeichert.'
        Start-Analysis $dlg.FileName
    }else{$script:message='Messblock nicht gespeichert.'}
}
$script:captureBusy=$false
$script:activeCapture=$false
$ui.UartCaptureBtn.Add_Click({
    try{
        $spec=[Diagnostics.ProcessStartInfo]::new()
        $spec.FileName=(Get-Command pwsh).Source
        $spec.CreateNoWindow=$true
        foreach($a in '-NoProfile','-STA','-File',(Join-Path $PSScriptRoot 'DS213-UartDialog.ps1')){$spec.ArgumentList.Add($a)}
        $proc=[Diagnostics.Process]::Start($spec)
        if($proc){$proc.Dispose()}
    }catch{$script:message='UART-Dialog ließ sich nicht öffnen.'}
})
$ui.AnalyseBtn.Add_Click({try{Start-Analysis}catch{$script:message='Offline-Analyse ließ sich nicht öffnen.'}})
$ui.CaptureBtn.Add_Click({
    if($script:captureBusy -or $script:pending){return}
    if($Demo){
        try{Save-Capture (Capture-DemoFrame $script:frame)}catch{$script:message='Demo konnte nicht gespeichert werden.'}
        return
    }
    if(!$script:frame.SupportsCapture -or !$script:frame.Running){return}
    $script:captureBusy=$true;$ui.CaptureBtn.IsEnabled=$false
    $script:pending=[pscustomobject]@{Kind='Capture';Arguments=@{}}
})

# USB calls can block on driver timeouts: use a single persistent background runspace.
# No networking, no background USB commands queued across disconnects or unlocks.
function Start-Worker([string]$path=(Join-Path $PSScriptRoot 'DS213-Transport.ps1')) {
    if(-not (Test-Path -LiteralPath $path -PathType Leaf)){throw 'DS213-Transport.ps1 fehlt. Für eine Vorschau -Demo verwenden.'}
    $script:workerRunspace=[runspacefactory]::CreateRunspace()
    $script:workerRunspace.Open()
    $script:worker=[PowerShell]::Create()
    $script:worker.Runspace=$script:workerRunspace
    $null=$script:worker.AddScript({
        param($Transport,$WorkerLogic)
        . $Transport
        . $WorkerLogic
        $script:device=$null
    }).AddArgument($path).AddArgument((Join-Path $PSScriptRoot 'DS213-UiWorker.ps1')).Invoke()
    if($script:worker.HadErrors){throw 'USB-Transport konnte nicht geladen werden.'}
    $script:worker.Commands.Clear()
}
function Take-LocalRequest {
    if(!$script:localServer){return}
    $r=$script:localServer.Take()
    if(!$r){return}
    try {
        $command=ConvertFrom-Ds213LocalCommand $r.Json
        [pscustomobject]@{Request=$r;Command=$command}
    } catch { $r.Complete('{"Ok":false,"Error":"Ungültiger lokaler Befehl."}') }
}
function Finish-LocalRequest($Pending,$Result,[bool]$Simulation=$false){
    if(!$Pending -or !$Pending.Request.Active){return}
    $response=[ordered]@{Ok=[bool]$Result.CommandOk;Demo=$Simulation;Frame=$Result.Frame}
    if($Result.Capture){$response.Capture=$Result.Capture}
    if(!$response.Ok){$response.Error=if($Result.CommandMessage){$Result.CommandMessage}else{'USB antwortet nicht.'}}
    $Pending.Request.Complete(($response | ConvertTo-Json -Depth 7 -Compress))
}
function Storage-Tick {
    if($Demo -or $SelfTest){
        if($script:pending){ Apply-SimulationControl $script:pending; $script:pending=$null; $script:message='Demo-Einstellung übernommen.' }
        $local=Take-LocalRequest
        if($local -and $local.Request.Active -and $local.Command.Kind -notin 'Frame','Capture'){ Apply-SimulationControl $local.Command }
        $f=Get-SimulationFrame
        Present-Frame $f
        $simCapture=if($local -and $local.Command.Kind -eq 'Capture' -and $f.Running){Capture-DemoFrame $f}
        Finish-LocalRequest $local ([pscustomobject]@{Frame=$f;CommandOk=(!$local -or $local.Command.Kind -ne 'Capture' -or !!$simCapture);Capture=$simCapture;CommandMessage='Demo-Messung angehalten.'}) $true
        return
    }
    if($script:job -and -not $script:job.IsCompleted){
        if($script:cycleAge.ElapsedMilliseconds -gt 1400 -and $script:current -ne 'Stale'){
            if($script:pending -and $script:pending.Kind -eq 'Capture'){$script:captureBusy=$false}
            $script:pending=$null
            Present-Frame ([pscustomobject]@{State='Stale'})
        }
        return
    }
    if($script:job){
        try {
            $items=@($script:worker.EndInvoke($script:job))
            if($items.Count -ne 1){throw 'Unerwartete Transportantwort'}
            $o=$items[0]
            if($o.CommandMessage){$script:message=$o.CommandMessage}
            if($script:activeCapture) {
                if($o.Capture){try{Save-Capture $o.Capture}catch{$script:message='Aufnahme konnte nicht gespeichert werden.'}}
                $script:captureBusy=$false;$script:activeCapture=$false
            }
            Present-Frame $o.Frame
            if($o.Frame.State -notin 'Live','Ready'){ if($script:pending -and $script:pending.Kind -eq 'Capture'){$script:captureBusy=$false}; $script:pending=$null }
            Finish-LocalRequest $script:activeLocal $o
        } catch {
            $script:captureBusy=$false;$script:activeCapture=$false
            $script:message='USB antwortet nicht.'
            $f=[pscustomobject]@{State='Error'}
            Present-Frame $f
            Finish-LocalRequest $script:activeLocal ([pscustomobject]@{Frame=$f;CommandOk=$false;CommandMessage=$script:message})
        }
        $script:activeLocal=$null
        $script:job=$null
        $script:worker.Commands.Clear()
        $script:worker.Streams.Error.Clear()
    }
    $c=$script:pending
    $script:activeCapture=($c -and $c.Kind -eq 'Capture')
    $script:pending=$null
    if(!$c){
        $script:activeLocal=Take-LocalRequest
        if($script:activeLocal){$c=$script:activeLocal.Command}
    }
    # A user action is sent at most once; never replayed on reconnection.
    $null=$script:worker.AddScript({
        param($Requested,$LocalRequest)
        Invoke-Ds213UiCycle ([ref]$script:device) $Requested $LocalRequest
    }).AddArgument($c).AddArgument($(if($script:activeLocal){$script:activeLocal.Request}else{$null}))
    $script:cycleAge=[Diagnostics.Stopwatch]::StartNew()
    $script:job=$script:worker.BeginInvoke()
}
if($SelfTest){
    $window.Content.Measure([Windows.Size]::new(1080,710));$window.Content.Arrange([Windows.Rect]::new(0,0,1080,710));$window.Content.UpdateLayout()
    Storage-Tick
    if($ui.Badge.Text -notmatch 'LIVE.*DEMO' -or $ui.ValueA.Text -notmatch '353' -or $ui.Plot.Children.Count -ne 22){throw "Erster Frame nicht vollständig: $($ui.Badge.Text), $($ui.ValueA.Text), $($ui.Plot.Children.Count)"}
    $clickArgs=[Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent)
    $ui.ReferenceBtn.RaiseEvent($clickArgs)
    if(!$script:referenceShape -or $script:referenceShape.Visibility -ne 'Visible' -or $ui.Plot.Children.Count -ne 23){throw 'Referenzkurve fehlt'}
    Request-Control Position @{Channel=0;Position=112};Storage-Tick
    if($script:referenceShape.Visibility -ne 'Collapsed'){throw 'Inkompatible Referenz angezeigt'}
    $ui.ReferenceBtn.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    if($script:referenceShape -or $ui.Plot.Children.Count -ne 22){throw 'Referenz nicht entfernt'}
    Present-Frame ([pscustomobject]@{State='Stale'})
    if($script:curvesFresh -or $ui.RunBtn.IsEnabled -or $ui.InputBtn.IsEnabled -or $ui.FrameStamp.Text -notmatch 'nicht live'){throw 'Stale USB state displayed as live or controllable'}
    Storage-Tick
    if($DemoScreenshot){
        $window.Content.UpdateLayout()
        $null=$window.Dispatcher.Invoke([Windows.Threading.DispatcherPriority]::Render,[action]{})
        $rt=[Windows.Media.Imaging.RenderTargetBitmap]::new(1080,710,96,96,[Windows.Media.PixelFormats]::Pbgra32)
        $rt.Render($window.Content)
        $encoder=[Windows.Media.Imaging.PngBitmapEncoder]::new()
        $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rt))
        $stream=[IO.File]::Open($DemoScreenshot,[IO.FileMode]::CreateNew)
        try {$encoder.Save($stream)}finally{$stream.Dispose()}
    }
    Request-Control Input @{Channel=0;RangeIndex=8;CouplingCode=1}
    Storage-Tick
    if($script:frame.InputA.RangeIndex -ne 8 -or $script:frame.InputB.RangeIndex -ne 6){throw 'Eingangssteuerung falsch'}
    Request-Control Position @{Channel=0;Position=124};Storage-Tick
    if($script:frame.PositionA -ne 124){throw 'Position falsch'}
    Request-Control Timebase @{Index=14};Storage-Tick
    if($script:frame.TimebaseIndex -ne 14){throw 'Zeitbasis falsch'}
    $ui.TriggerSource.SelectedIndex=3;$ui.TriggerEdge.SelectedIndex=0
    $ui.TriggerApply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    Storage-Tick
    if($script:frame.Trigger.Source -ne 3 -or $script:frame.Trigger.Type -ne 0 -or $ui.TriggerInfo.Text -notmatch 'CH D.*fallend'){throw 'Triggereditor falsch'}
    Request-Control Hold @{}; Storage-Tick
    if($script:frame.Running -or $ui.Badge.Text -notmatch 'ANGEHALTEN'){throw 'HOLD falsch'}
    Present-Frame ([pscustomobject]@{State='Locked'})
    if($ui.InputBtn.IsEnabled -or $ui.PositionBtn.IsEnabled -or $ui.FrameStamp.Text -notmatch 'nicht live'){throw 'Sperre/alte Kurve nicht korrekt'}
    $tmp=Join-Path ([IO.Path]::GetTempPath()) ('DS213-mock-'+[guid]::NewGuid().ToString('N')+'.ps1')
    try {
        $fake='function Open-Ds213 {[pscustomobject]@{Open=$true}}; function Read-Ds213Frame($Device){[pscustomobject]@{State="Ready";Open=$Device.Open}}; function Close-Ds213($Device){}'
        [IO.File]::WriteAllText($tmp,$fake)
        Start-Worker $tmp
        $result=$script:worker.AddScript({
            $d=Open-Ds213
            try {(Invoke-Ds213UiCycle ([ref]$d) $null $null).Frame} finally {Close-Ds213 -Device $d}
        }).Invoke()
        if($script:worker.HadErrors -or $result.Count -ne 1 -or $result[0].State -ne 'Ready' -or -not $result[0].Open){throw ('Runspace/Transportschnittstelle fehlerhaft: ' + ($result | ConvertTo-Json -Compress) + ($script:worker.Streams.Error | Out-String))}
    } finally {
        if($script:worker){$script:worker.Dispose()}; if($script:workerRunspace){$script:workerRunspace.Dispose()}
        if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp}
    }
    . (Join-Path $PSScriptRoot 'DS213-LocalProtocol.ps1')
    Add-Type -Path (Join-Path $PSScriptRoot 'Ds213LocalPipe.cs')
    $script:simRun=$true
    $script:localServer=[Ds213LocalPipe]::new()
    function Invoke-TestDashboardClient($Json) {
        $client=[PowerShell]::Create()
        try {
            $null=$client.AddScript({param($line) [Ds213LocalPipe]::Call($line)}).AddArgument($Json)
            $async=$client.BeginInvoke()
            for($k=0;$k -lt 100 -and !$async.IsCompleted;$k++){
                Storage-Tick
                [void]$async.AsyncWaitHandle.WaitOne(35)
            }
            if(!$async.IsCompleted){throw 'Lokaler Client hat keine Antwort erhalten.'}
            $output=@($client.EndInvoke($async))
            if($client.HadErrors -or $output.Count -ne 1){throw ('Lokaler Client fehlgeschlagen: '+($client.Streams.Error | Out-String))}
            $output[0] | ConvertFrom-Json
        }finally{$client.Dispose()}
    }
    try{
        $capture=Invoke-TestDashboardClient '{"Action":"capture","Arguments":{}}'
        if(!$capture.Ok -or !$capture.Demo -or $capture.Capture.Origin -ne 'demo' -or $capture.Capture.Count -ne 353 -or ($capture.Capture.A -join ',') -cne ($capture.Frame.A -join ',')){throw 'Demoaufnahme passt nicht zur Kurve'}
        $frame=Invoke-TestDashboardClient '{"Action":"frame","Arguments":{}}'
        if(!$frame.Ok -or !$frame.Demo -or $frame.Frame.State -ne 'Live'){throw 'Lokales Demo-Frame fehlt'}
        $position=Invoke-TestDashboardClient '{"Action":"position","Arguments":{"Channel":0,"Position":101}}'
        if(!$position.Ok -or $position.Frame.PositionA -ne 101){throw 'Lokale Demo-Position nicht bestätigt'}
        $invalid=Invoke-TestDashboardClient '{"Action":"position","Arguments":{"Channel":0,"Position":999}}'
        if($invalid.Ok){throw 'Ungültige lokale Position angenommen'}
        $trigger=Invoke-TestDashboardClient '{"Action":"trigger","Arguments":{"Source":2,"Edge":1}}'
        if(!$trigger.Ok -or $trigger.Frame.Trigger.Source -ne 2 -or $trigger.Frame.Trigger.Type -ne 1){throw 'Lokaler Demo-Trigger nicht bestätigt'}
        $unknown=Invoke-TestDashboardClient '{"Action":"shell","Arguments":{}}'
        if($unknown.Ok){throw 'Nicht unterstützte lokale Aktion angenommen'}
        $cli=[PowerShell]::Create()
        try {
            $null=$cli.AddScript({
                param($ScriptPath)
                $childOut=& pwsh -NoLogo -NoProfile -File $ScriptPath -ViaDashboard -Action frame
                if($LASTEXITCODE){throw ('CLI meldet Fehler: '+$childOut)}
                $childOut
            }).AddArgument((Join-Path $PSScriptRoot 'DS213-Cli.ps1'))
            $job=$cli.BeginInvoke()
            for($k=0;$k -lt 100 -and !$job.IsCompleted;$k++){
                Storage-Tick
                [void]$job.AsyncWaitHandle.WaitOne(35)
            }
            if(!$job.IsCompleted){throw 'CLI erhielt keine Antwort'}
            $o=@($cli.EndInvoke($job))
            if($cli.HadErrors -or $o.Count -ne 1){throw ('CLI-Test scheiterte: '+($cli.Streams.Error | Out-String))}
            $c=$o[0] | ConvertFrom-Json
            if(!$c.Ok -or !$c.Demo -or $c.Frame.PositionA -ne 101){throw 'CLI und Dashboard sehen nicht denselben Zustand'}
        }finally{$cli.Dispose()}
    }finally{
        $script:localServer.Dispose()
        $script:localServer=$null
    }
    'DS213_DASHBOARD_SELFTEST_OK'
    return
}
if(!$Demo){Start-Worker}
if($LocalInterface){
    . (Join-Path $PSScriptRoot 'DS213-LocalProtocol.ps1')
    Add-Type -Path (Join-Path $PSScriptRoot 'Ds213LocalPipe.cs')
    $script:localServer=[Ds213LocalPipe]::new()
    $window.Title += ' · lokale Schnittstelle aktiv'
}
$timer=[Windows.Threading.DispatcherTimer]::new()
$timer.Interval=[TimeSpan]::FromMilliseconds(50)
$timer.Add_Tick({try {Storage-Tick} catch {$script:message='Darstellungs- oder Verbindungsfehler.'}})
$window.Add_Closed({
    $timer.Stop()
    if($script:localServer){$script:localServer.Dispose()}
    if($script:worker){
        if($script:job){
            try{$script:worker.Stop()}catch{}
            try{$null=$script:worker.EndInvoke($script:job)}catch{}
            $script:worker.Commands.Clear()
        }
        try{$null=$script:worker.AddScript({if($script:device){Close-Ds213 -Device $script:device}}).Invoke()}catch{}
        $script:worker.Dispose()
        $script:workerRunspace.Dispose()
    }
})
$timer.Start()
$null=$window.ShowDialog()
