using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.IO;
using System.Text;

namespace Ds213.Protocol {
 public sealed class SignalEvent {
  public string Protocol {get;set;}
  public string Channel {get;set;}
  public string Status {get;set;}
  public bool Valid {get;set;}
  public int Start {get;set;}
  public int EndExclusive {get;set;}
  public double SamplesPerBit {get;set;}
  public double? TimeSeconds {get;set;}
  public double? DurationSeconds {get;set;}
  public string DataHex {get;set;}
  public int? Value {get;set;}
  public bool? ParityOk {get;set;}
  public int? Identifier {get;set;}
  public string IdentifierHex {get;set;}
  public bool? Extended {get;set;}
  public bool? Remote {get;set;}
  public int? Dlc {get;set;}
  public int? PayloadLength {get;set;}
  public int? CrcReceived {get;set;}
  public int? CrcCalculated {get;set;}
  public bool? CrcOk {get;set;}
  public bool? Ack {get;set;}
  public int? StuffBits {get;set;}
 }
 public sealed class TimingCandidate {
  public double SamplesPerBit {get;set;}
  public int MatchingIntervals {get;set;}
  public int ObservedIntervals {get;set;}
  public int OneBitIntervals {get;set;}
  public double MeanResidualSamples {get;set;}
 }
 public sealed class TimingAdvisoryCandidate {
  public int SamplesPerBitTenths {get;set;}
  public int MatchingIntervals {get;set;}
  public int ObservedIntervals {get;set;}
  public int OneBitIntervals {get;set;}
  public int ResidualTenths {get;set;}
  public double SamplesPerBit {get{return SamplesPerBitTenths/10.0;}}
  public double MeanResidualSamples {get{return MatchingIntervals>0?ResidualTenths/10.0/MatchingIntervals:0;}}
 }
 public sealed class TimingAdvisoryGrid {
  public int ObservedIntervals {get;set;}
  public string Quality {get;set;}
  public TimingAdvisoryCandidate[] Candidates {get;set;}
 }
 public sealed class TimingAdvisoryResult {
  public string Format {get;set;}
  public int RawSampleCount {get;set;}
  public int ExcludedIsolatedPulseSamples {get;set;}
  public bool CaptureModified {get{return false;}}
  public bool UsedForDecode {get{return false;}}
  public bool ProtocolIdentified {get{return false;}}
  public TimingAdvisoryGrid RawGrid {get;set;}
  public TimingAdvisoryGrid IsolatedPulseGrid {get;set;}
  public bool PulseClusterFallbackEligible {get;set;}
  public int PulseClusterCollapsedEdges {get;set;}
  public int PulseClusterRawEdges {get;set;}
  public TimingAdvisoryGrid PulseClusterFallbackGrid {get;set;}
  public bool PulseClusterFallbackSupported {get{return PulseClusterFallbackGrid!=null&&PulseClusterFallbackGrid.Quality=="timing_hypothesis_supported";}}
 }
 public sealed class LogicCapture {
  public byte[] A {get;set;}
  public byte[] B {get;set;}
  public string FirmwareCsvHeader {get;set;}
  public byte[] C {get;set;}
  public byte[] D {get;set;}
  public int Count {get{return C?.Length ?? A?.Length ?? 0;}}
 }
 public sealed class SignalBucket {
  public int Start {get;set;}
  public int EndExclusive {get;set;}
  public byte Min {get;set;}
  public byte Max {get;set;}
  public byte First {get;set;}
  public byte Last {get;set;}
 }
 public sealed class SignalOverviewLane {
  public string Channel {get;set;}
  public bool Digital {get;set;}
  public SignalBucket[] Buckets {get;set;}
 }
 public static class Decoder {
  // Raw sample export; the caller must supply a verified physical rate. No inferred volts or protocol frames.
  // Shared UI/export timing preflight: use the same decimal round-trip
  // conversion and checked signed 64-bit picosecond range in both places.
  static decimal VcdRate(double sampleRate){
   if(!double.IsFinite(sampleRate)||sampleRate<=0||sampleRate>1e12)throw new ArgumentException("Verifizierte Abtastrate in Hz (groesser 0, hoechstens 1 THz) erforderlich.");
   decimal rate;try{rate=decimal.Parse(sampleRate.ToString("R",CultureInfo.InvariantCulture),NumberStyles.Float,CultureInfo.InvariantCulture);}catch(OverflowException){throw new ArgumentException("Abtastrate ausserhalb des darstellbaren Bereichs.");}
   if(rate<=0)throw new ArgumentException("Abtastrate ausserhalb des darstellbaren Bereichs.");
   return rate;
  }
  static long VcdTick(int index,decimal rate){try{return checked((long)decimal.Round((decimal)index*1000000000000m/rate,0,MidpointRounding.ToEven));}catch(OverflowException){throw new ArgumentException("Zeitachse ist ausserhalb des darstellbaren 64-Bit-Pikosekundenbereichs.");}}
  public static long VcdLastTick(int count,double sampleRate){
   if(count<1||count>2000000)throw new ArgumentException("Samplezahl ausserhalb 1..2000000.");
   return VcdTick(count-1,VcdRate(sampleRate));
  }
  public static long ExportVcd(string path,byte[] a,byte[] b,byte[] c,byte[] d,int count,double sampleRate,string sourceSha256) {
   if(count<1||count>2000000)throw new ArgumentException("Samplezahl ausserhalb 1..2000000.");
   if(!double.IsFinite(sampleRate)||sampleRate<=0||sampleRate>1e12)throw new ArgumentException("Verifizierte Abtastrate in Hz (groesser 0, hoechstens 1 THz) erforderlich.");
   if(string.IsNullOrEmpty(sourceSha256)||sourceSha256.Length!=64||sourceSha256.Any(x=>!Uri.IsHexDigit(x)))throw new ArgumentException("Aufnahme-SHA256 fehlt oder ist ungueltig.");
   byte[][] lanes={a,b,c,d};string[] ids={"A","B","C","D"};string[] names={"a_adc_count","b_adc_count","c_logic","d_logic"};
   if(lanes.All(x=>x==null))throw new ArgumentException("Keine beobachteten Spuren.");
   for(int lane=0;lane<4;lane++)if(lanes[lane]!=null){if(lanes[lane].Length!=count)throw new ArgumentException("Spurlaenge stimmt nicht mit Samplezahl ueberein.");if(lane>=2&&lanes[lane].Any(x=>x>1))throw new ArgumentException("Digitale Rohspur enthaelt Werte ausserhalb 0/1.");}
   string suppliedRate=sampleRate.ToString("R",CultureInfo.InvariantCulture);decimal rate=VcdRate(sampleRate);
   long last=VcdTick(count-1,rate);
   string full=Path.GetFullPath(path);if(!string.Equals(Path.GetExtension(full),".vcd",StringComparison.OrdinalIgnoreCase))throw new ArgumentException("VCD-Zieldatei mit .vcd-Endung erforderlich.");
   if(File.Exists(full)||Directory.Exists(full))throw new IOException("VCD-Ziel existiert bereits.");
   string parent=Path.GetDirectoryName(full);if(!Directory.Exists(parent))throw new DirectoryNotFoundException("VCD-Zielordner fehlt.");
   string temp=Path.Combine(parent,".ds213-vcd-"+Guid.NewGuid().ToString("N")+".tmp");bool created=false;
   try{
    using(var fs=new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){created=true;
     using(var w=new StreamWriter(fs,new UTF8Encoding(false),65536)){
      w.NewLine="\n";w.WriteLine("$version DS213 Signalstudio raw observed samples $end");
      w.WriteLine("$comment sample_count "+count.ToString(CultureInfo.InvariantCulture)+"; supplied_sample_rate_hz "+suppliedRate+"; source_sha256 "+sourceSha256.ToLowerInvariant()+"; ADC counts not volts; index zero is relative time zero; timing rounded to nearest ps $end");
      w.WriteLine("$timescale 1 ps $end");w.WriteLine("$scope module ds213 $end");
      for(int lane=0;lane<4;lane++)if(lanes[lane]!=null)w.WriteLine("$var wire "+(lane<2?"8":"1")+" "+ids[lane]+" "+names[lane]+" $end");
      w.WriteLine("$upscope $end");w.WriteLine("$enddefinitions $end");w.WriteLine("#0");w.WriteLine("$dumpvars");
      void Value(int lane,int index){byte v=lanes[lane][index];if(lane<2)w.WriteLine("b"+Convert.ToString(v,2).PadLeft(8,'0')+" "+ids[lane]);else w.WriteLine((v==0?"0":"1")+ids[lane]);}
      for(int lane=0;lane<4;lane++)if(lanes[lane]!=null)Value(lane,0);w.WriteLine("$end");
      long written=0;
      for(int i=1;i<count;i++){
       bool changed=false;for(int lane=0;lane<4;lane++)if(lanes[lane]!=null&&lanes[lane][i]!=lanes[lane][i-1]){changed=true;break;}
       if(!changed)continue;long t=VcdTick(i,rate);if(t<=written)throw new ArgumentException("Zeitpunkte sind nach Rundung nicht eindeutig.");w.WriteLine("#"+t.ToString(CultureInfo.InvariantCulture));written=t;
       for(int lane=0;lane<4;lane++)if(lanes[lane]!=null&&lanes[lane][i]!=lanes[lane][i-1])Value(lane,i);
      }
      if(last>written)w.WriteLine("#"+last.ToString(CultureInfo.InvariantCulture));
     }
    }
    // Same-directory atomic finalization, never replace an existing destination.
    File.Move(temp,full);created=false;return last;
   }finally{if(created&&File.Exists(temp))File.Delete(temp);}
  }

  // The display is a lossless min/max envelope per bucket, never averaged
  // samples. Decoding continues to consume the untouched source arrays.
  public static SignalOverviewLane[] Overview(byte[] a,byte[] b,byte[] c,byte[] d,int start,int endExclusive,int bucketCount){
   byte[][] channels={a,b,c,d}; string[] names={"A","B","C","D"};
   var present=channels.Where(x=>x!=null).ToArray();
   if(present.Length==0)throw new ArgumentException("Keine Rohspuren vorhanden.");
   int count=present[0].Length;
   if(count<1||count>2000000||present.Any(x=>x.Length!=count)||start<0||endExclusive>count||endExclusive<=start||bucketCount<1||bucketCount>1600)
    throw new ArgumentException("Ungueltiger Vorschaufensterbereich.");
   int span=endExclusive-start, n=Math.Min(span,bucketCount);
   var result=new List<SignalOverviewLane>();
   for(int channel=0;channel<4;channel++){
    byte[] values=channels[channel]; if(values==null)continue;
    var buckets=new SignalBucket[n];
    for(int i=0;i<n;i++){
     int f=start+(int)((long)i*span/n), e=start+(int)((long)(i+1)*span/n);
     byte min=values[f], max=min;
     for(int j=f;j<e;j++){
      byte v=values[j]; if(channel>=2&&v>1)throw new ArgumentException("Ungueltige Logikspur.");
      if(v<min)min=v; if(v>max)max=v;
     }
     buckets[i]=new SignalBucket{Start=f,EndExclusive=e,Min=min,Max=max,First=values[f],Last=values[e-1]};
    }
    result.Add(new SignalOverviewLane{Channel=names[channel],Digital=channel>=2,Buckets=buckets});
   }
   return result.ToArray();
  }

  public static LogicCapture ImportCsv(string path){
   var info=new FileInfo(path);
   if(!info.Exists||info.Length>64L*1024*1024)throw new ArgumentException("CSV fehlt oder ist größer als 64 MiB.");
   var c=new List<byte>();var d=new List<byte>();var a=new List<byte>();var b=new List<byte>();
   using(var reader=new StreamReader(info.FullName)){
    string header=reader.ReadLine();
    if(header!=null && header.StartsWith("CH_A",StringComparison.Ordinal))return ImportEchoCsv(info.FullName);
    bool mixed=header=="sample_index,a_adc_count,b_adc_count,c_logic,d_logic";
    bool analogOnly=header=="sample_index,a_adc_count,b_adc_count";
    bool analog=mixed||analogOnly, digital=!analogOnly;
    if(!mixed&&!analogOnly&&header!="sample_index,c_logic,d_logic")throw new ArgumentException("CSV-Kopf: sample_index,c_logic,d_logic oder sample_index,a_adc_count,b_adc_count (oder DS213-Mischformat).");
    string line;int row=0;
    while((line=reader.ReadLine())!=null){
     if(++row>2000000)throw new ArgumentException("CSV enthält mehr als zwei Millionen Samples.");
     string[] f=line.Split(',');int index,ac=0,bc=0;int pos=mixed?3:1;
     if(line.IndexOf('\0')>=0||f.Length!=(mixed?5:3)||!int.TryParse(f[0],NumberStyles.None,CultureInfo.InvariantCulture,out index)||index!=row-1
         ||(digital&&((f[pos]!="0"&&f[pos]!="1")||(f[pos+1]!="0"&&f[pos+1]!="1")))
         ||(analog&&(!int.TryParse(f[1],NumberStyles.None,CultureInfo.InvariantCulture,out ac)||ac<0||ac>255||!int.TryParse(f[2],NumberStyles.None,CultureInfo.InvariantCulture,out bc)||bc<0||bc>255)))
      throw new ArgumentException("CSV-Lücke, ungültiger Index oder Pegel an Datenzeile "+row+". Keine Fenster zusammenfügen.");
     if(digital){c.Add((byte)(f[pos][0]-'0'));d.Add((byte)(f[pos+1][0]-'0'));}
     if(analog){a.Add((byte)ac);b.Add((byte)bc);}
    }
   }
   if(Math.Max(a.Count,c.Count)<2)throw new ArgumentException("CSV enthält zu wenige Samples.");
   return new LogicCapture{A=a.Count>0?a.ToArray():null,B=b.Count>0?b.ToArray():null,C=c.Count>0?c.ToArray():null,D=d.Count>0?d.ToArray():null};
  }
  // DS213_ECHO-compatible SaveCsv layout, as emitted by the supplied local
  // File.c: one header, 4096 full samples, four zero-padded numeric columns
  // plus a trailing comma, CRLF and optional zero padding to a 4 KiB sector.
  static LogicCapture ImportEchoCsv(string path){
   var info=new FileInfo(path);
   if(info.Length>128*1024)throw new ArgumentException("ECHO CSV ist zu gross.");
   byte[] raw=File.ReadAllBytes(path);
   if(raw.Length!=info.Length||raw.Any(x=>x>127))throw new ArgumentException("ECHO CSV: kein vollstaendiges ASCII-Fenster.");
   int end=raw.Length;while(end>0&&raw[end-1]==0)end--;
   if(raw.Length-end>4095||(end<raw.Length&&raw.Length%4096!=0))throw new ArgumentException("ECHO CSV: ungueltige Sektorauffuellung.");
   if(raw.Take(end).Any(x=>x==0))throw new ArgumentException("ECHO CSV: Nullbyte im Datenbereich.");
   string[] lines=Encoding.ASCII.GetString(raw,0,end).Split(new[]{"\r\n"},StringSplitOptions.None);
   if((lines.Length!=4098&&lines.Length!=4099)||lines.Skip(4097).Any(x=>x!=""))
    throw new ArgumentException("ECHO CSV: exakt 4096 vollstaendige Proben plus Zeilenende erforderlich.");
   string[] h=lines[0].Split(',');
   string[] bases={" 1S  ","500mS","200mS","100mS","50mS ","20mS ","10mS "," 5mS "," 2mS "," 1mS ","500uS","200uS","100uS","50uS ","20uS ","10uS "," 5uS "," 2uS "," 1uS ","500nS","200nS","100nS"};
   if(h.Length!=5||!EchoHeaderChannel(h[0],"CH_A")||!EchoHeaderChannel(h[1],"CH_B")
       ||h[2]!="CH_C"||h[3]!="CH_D"||h[4].Length!=12||!h[4].StartsWith("T_BASE ",StringComparison.Ordinal)||!bases.Contains(h[4].Substring(7)))
    throw new ArgumentException("ECHO CSV: unbekannter Firmware-Kopf.");
   var result=new LogicCapture{A=new byte[4096],B=new byte[4096],C=new byte[4096],D=new byte[4096],FirmwareCsvHeader=lines[0]};
   for(int i=0;i<4096;i++){
    string[] f=lines[i+1].Split(',');
    byte a,b;
    if(f.Length!=5||f[4]!=""||!EchoByte(f[0],out a)||!EchoByte(f[1],out b)
       ||(f[2]!="000"&&f[2]!="001")||(f[3]!="000"&&f[3]!="001"))
     throw new ArgumentException("ECHO CSV: ungueltige Datenzeile "+(i+1));
    result.A[i]=a;result.B[i]=b;result.C[i]=(byte)(f[2][2]-'0');result.D[i]=(byte)(f[3][2]-'0');
   }
   return result;
  }
  static bool EchoByte(string value,out byte result){
   result=0;
   return value.Length==3&&value.All(c=>c>='0'&&c<='9')&&byte.TryParse(value,NumberStyles.None,CultureInfo.InvariantCulture,out result);
  }
  static bool EchoHeaderChannel(string value,string prefix){
   if(value.Length!=12||!value.StartsWith(prefix,StringComparison.Ordinal))return false;
   string coupling=value.Substring(4,4),range=value.Substring(8,4);
   string[] normal={"10mV","20mV","50mV","0.1V","0.2V","0.5V"," 1V "," 2V "," 5V ","10V "};
   string[] times10={"0.1V","0.2V","0.5V"," 1V "," 2V "," 5V ","10V ","20V ","50V ","100V"};
   if(coupling==" DC@"||coupling==" AC@")return times10.Contains(range);
   return (coupling==" -- "||coupling=="!!DC"||coupling=="!!AC")&&normal.Contains(range);
  }
  static void Validate(byte[] bits,double spb,double sampleRate,double minimum) {
   if(bits==null || bits.Length<2 || bits.Length>2000000 || bits.Any(x=>x>1)) throw new ArgumentException("Ungültige Logikspur (2 bis 2.000.000 Samples, nur 0/1).");
   if(double.IsNaN(spb)||double.IsInfinity(spb)||spb<minimum||spb>512) throw new ArgumentException("Samples/Bit außerhalb des unterstützten Bereichs.");
   if(double.IsNaN(sampleRate)||double.IsInfinity(sampleRate)||sampleRate<0) throw new ArgumentException("Abtastrate ungültig.");
   if(sampleRate>0 && double.IsInfinity(bits.Length/sampleRate)) throw new ArgumentException("Abtastrate zu klein fuer endliche Zeitwerte.");
  }
  // Edge distances supply hypotheses, not a measured baud rate. Never choose for the operator.
  public static TimingCandidate[] Timing(byte[] bits,double minimum){
   Validate(bits,minimum,0,minimum);
   var gaps=new List<int>();int previous=-1;
   for(int i=1;i<bits.Length;i++)if(bits[i]!=bits[i-1]){
    if(previous>=0 && i-previous<=8192)gaps.Add(i-previous);
    previous=i;
   }
   if(gaps.Count<4)return new TimingCandidate[0];
   // Bounded work even for long CSVs: collect at most 512 representative intervals.
   var observed=gaps.Count<=512?gaps:Enumerable.Range(0,512).Select(i=>gaps[(int)((long)i*gaps.Count/512)]).ToList();
   var possible=new HashSet<int>();
   foreach(int gap in observed.Distinct())
    for(int n=1;n<=12;n++){
     double s=(double)gap/n;
     if(s>=minimum&&s<=512)possible.Add((int)Math.Round(s*10));
    }
   var output=new List<TimingCandidate>();
   foreach(int raw in possible){
    double s=raw/10.0,tolerance=Math.Max(1.0,.12*s),sum=0;int valid=0,one=0;
    foreach(int gap in observed){
     int count=(int)Math.Round(gap/s); if(count<1||count>16)continue;
     double residual=Math.Abs(gap-count*s);
     if(residual<=tolerance){valid++;sum+=residual;if(count==1)one++;}
    }
    if(valid>=4&&valid*4>=observed.Count*3&&one>0)
     output.Add(new TimingCandidate{SamplesPerBit=s,MatchingIntervals=valid,ObservedIntervals=observed.Count,OneBitIntervals=one,MeanResidualSamples=sum/valid});
   }
   // Collapse nearby hypotheses but leave genuinely different timing candidates visible.
   var ranked=output.OrderByDescending(x=>x.MatchingIntervals).ThenBy(x=>x.MeanResidualSamples).ThenByDescending(x=>x.OneBitIntervals);
   var selected=new List<TimingCandidate>();
   foreach(var c in ranked){
    if(selected.Any(x=>Math.Abs(x.SamplesPerBit-c.SamplesPerBit)<=Math.Max(.2,x.SamplesPerBit*.08)))continue;
    selected.Add(c);if(selected.Count==5)break;
   }
   return selected.ToArray();
  }
  // Optional analysis only. The existing Timing(), raw waveform, decoder and supplied bit period stay unchanged.
  static bool IsIsolatedPulseCandidate(byte[] bits,int i) {
   return i>0&&i<bits.Length-1&&bits[i-1]==bits[i+1]&&bits[i]!=bits[i-1];
  }
  static byte[] AdvisoryCopy(byte[] bits,out int excluded) {
   var copy=(byte[])bits.Clone();excluded=0;
   for(int i=1;i<bits.Length-1;i++) {
    // Use original neighbors only. Alternating one-sample sequences are not isolated pulses.
    if(IsIsolatedPulseCandidate(bits,i)&&!IsIsolatedPulseCandidate(bits,i-1)&&!IsIsolatedPulseCandidate(bits,i+1)) {
     copy[i]=bits[i-1];excluded++;
    }
   }
   return copy;
  }
  static int[] AdvisoryGaps(byte[] bits) {
   // Two linear scans; never store an unbounded interval list. Same ordinal representative sampling as Timing.
   int previous=-1,total=0;
   for(int i=1;i<bits.Length;i++)if(bits[i]!=bits[i-1]) {if(previous>=0&&i-previous<=8192)total++;previous=i;}
   int size=Math.Min(total,512);var observed=new int[size];if(size==0)return observed;
   int ordinal=0,index=0;previous=-1;
   for(int i=1;i<bits.Length&&index<size;i++)if(bits[i]!=bits[i-1]) {
    if(previous>=0&&i-previous<=8192) {if(ordinal==(int)((long)index*total/size)){observed[index]=i-previous;index++;}ordinal++;}
    previous=i;
   }
   return observed;
  }
  // Synthetic-calibrated secondary hypothesis: group adjacent (one-sample spaced) edges.
  // Long chatter clusters are retained verbatim; short even clusters cancel, odd retain their median edge.
  // Reconstruct edge positions only, not a decoded waveform. Iterate without storing an unbounded edge list.
  static IEnumerable<int> ClusterEdges(byte[] bits) {
   int first=-1,last=-1,count=0;
   for(int i=1;i<=bits.Length;i++) {
    if(i<bits.Length&&bits[i]==bits[i-1])continue;
    if(count>0&&(i==bits.Length||i-last>1)) {
     if(count==1||count>5){for(int j=first;j<=last;j++)yield return j;}
     else if((count&1)==1)yield return first+count/2;
     count=0;
    }
    if(i<bits.Length){if(count==0)first=i;last=i;count++;}
   }
  }
  static int[] ClusterGaps(byte[] bits,out int rawEdges,out int collapsedEdges) {
   rawEdges=0;for(int i=1;i<bits.Length;i++)if(bits[i]!=bits[i-1])rawEdges++;
   int kept=0,total=0,previous=-1;
   foreach(int edge in ClusterEdges(bits)){kept++;if(previous>=0&&edge-previous<=8192)total++;previous=edge;}
   collapsedEdges=rawEdges-kept;int size=Math.Min(total,512);var observed=new int[size];if(size==0)return observed;
   int ordinal=0,index=0;previous=-1;
   foreach(int edge in ClusterEdges(bits)){
    if(previous>=0&&edge-previous<=8192){if(ordinal==(int)((long)index*total/size)){observed[index]=edge-previous;index++;if(index==size)break;}ordinal++;}previous=edge;
   }
   return observed;
  }
  static TimingAdvisoryCandidate AdvisoryScore(int[] gaps,int raw) {
   int valid=0,one=0,sum=0;
   foreach(int gap in gaps) {
    int g=gap*10,q=g/raw,rem=g%raw;
    // Nearest bit count, ties-to-even, exact tenths and matching tolerance as calibrated.
    int n=q+((2*rem>raw||(2*rem==raw&&(q&1)==1))?1:0);
    if(n<1||n>16)continue;
    int residual=Math.Abs(g-n*raw);
    if(residual*100<=Math.Max(1000,12*raw)){valid++;sum+=residual;if(n==1)one++;}
   }
   return new TimingAdvisoryCandidate{SamplesPerBitTenths=raw,MatchingIntervals=valid,ObservedIntervals=gaps.Length,OneBitIntervals=one,ResidualTenths=sum};
  }
  static int CompareAdvisory(TimingAdvisoryCandidate a,TimingAdvisoryCandidate b) {
   int c=b.MatchingIntervals.CompareTo(a.MatchingIntervals);if(c!=0)return c;
   c=((long)a.ResidualTenths*b.MatchingIntervals).CompareTo((long)b.ResidualTenths*a.MatchingIntervals);if(c!=0)return c;
   c=b.OneBitIntervals.CompareTo(a.OneBitIntervals);if(c!=0)return c;
   return a.SamplesPerBitTenths.CompareTo(b.SamplesPerBitTenths);
  }
  static string AdvisoryQuality(List<TimingAdvisoryCandidate> candidates,int observed) {
   if(candidates.Count==0||observed<8)return "insufficient_or_noise";
   var x=candidates[0];long xd=(long)x.MatchingIntervals*x.SamplesPerBitTenths;
   if(100*x.MatchingIntervals<85*observed||x.OneBitIntervals<3||100L*x.ResidualTenths>11*xd)return "weak_or_mixed";
   if(10*x.OneBitIntervals>=9*x.MatchingIntervals)return "periodic_only";
   foreach(var y in candidates.Skip(1)) {
    long yd=(long)y.MatchingIntervals*y.SamplesPerBitTenths;
    if(100*(x.MatchingIntervals-y.MatchingIntervals)<=4*observed&&40L*(y.ResidualTenths*xd-x.ResidualTenths*yd)<=xd*yd)return "ambiguous";
   }
   return "timing_hypothesis_supported";
  }
  static TimingAdvisoryGrid AdvisoryGrid(int[] gaps,int minimum) {
   var ranked=new List<TimingAdvisoryCandidate>();
   if(gaps.Length>=4)for(int raw=minimum*10;raw<=5120;raw++) {
    var c=AdvisoryScore(gaps,raw);
    if(c.MatchingIntervals>=4&&c.MatchingIntervals*4>=gaps.Length*3&&c.OneBitIntervals>0)ranked.Add(c);
   }
   ranked.Sort(CompareAdvisory);var selected=new List<TimingAdvisoryCandidate>();
   foreach(var c in ranked) {
    if(selected.Any(x=>100*Math.Abs(x.SamplesPerBitTenths-c.SamplesPerBitTenths)<=Math.Max(200,8*x.SamplesPerBitTenths)))continue;
    selected.Add(c);if(selected.Count==5)break;
   }
   return new TimingAdvisoryGrid{ObservedIntervals=gaps.Length,Quality=AdvisoryQuality(selected,gaps.Length),Candidates=selected.ToArray()};
  }
  public static TimingAdvisoryResult TimingAdvisory(byte[] bits,int minimum) {
   if(minimum!=4&&minimum!=8)throw new ArgumentException("Timing advisory supports only minimum 4 or 8 samples/bit.");
   Validate(bits,minimum,0,minimum);int excluded;
   var copy=AdvisoryCopy(bits,out excluded);
   var result=new TimingAdvisoryResult{Format="ds213.timing-advisory.v1",RawSampleCount=bits.Length,ExcludedIsolatedPulseSamples=excluded,
    RawGrid=AdvisoryGrid(AdvisoryGaps(bits),minimum),IsolatedPulseGrid=AdvisoryGrid(AdvisoryGaps(copy),minimum)};
   // Only an empty primary advisory can trigger fallback; never replace an existing candidate or alter decode.
   if(result.IsolatedPulseGrid.Candidates.Length==0){
    int rawEdges,collapsed;var cluster=ClusterGaps(bits,out rawEdges,out collapsed);
    result.PulseClusterRawEdges=rawEdges;result.PulseClusterCollapsedEdges=collapsed;
    result.PulseClusterFallbackEligible=collapsed>0&&rawEdges>0&&100L*collapsed<=65L*rawEdges&&cluster.Length>=8;
    if(result.PulseClusterFallbackEligible)result.PulseClusterFallbackGrid=AdvisoryGrid(cluster,Math.Max(8,minimum));
   }
   return result;
  }
  static int Level(byte[] b,int at,bool invert){return b[at]^(invert?1:0);}
  static SignalEvent Event(string p,string ch,string status,int start,int end,double spb,double fs) {
   return new SignalEvent{Protocol=p,Channel=ch,Status=status,Start=start,EndExclusive=end,SamplesPerBit=spb,
    TimeSeconds=fs>0?(double?)start/fs:null,DurationSeconds=fs>0?(double?)(end-start)/fs:null};
  }
  public static SignalEvent[] Uart(byte[] bits,double spb,int dataBits,string parity,int stopBits,bool invert,string channel,double sampleRate) {
   Validate(bits,spb,sampleRate,8);
   if(dataBits<5||dataBits>9||stopBits<1||stopBits>2||!(parity=="None"||parity=="Even"||parity=="Odd")) throw new ArgumentException("UART-Format ungültig.");
   var events=new List<SignalEvent>();
   int parityBits=parity=="None"?0:1, span=1+dataBits+parityBits+stopBits;
   int idle=Level(bits,0,invert)==1?1:0; bool recovering=false;
   for(int i=1;i<bits.Length;i++){
    int x=Level(bits,i,invert);
    if(x==1){idle++;continue;}
    bool falling=Level(bits,i-1,invert)==1;
    int prior=idle; idle=0;
    int idleNeeded=recovering?(int)Math.Ceiling(span*spb):Math.Max(2,(int)Math.Floor(.75*spb));
    if(!falling||prior<idleNeeded)continue;
    // If the start-bit centre was actually observed high, this is a
    // rejected short pulse even when the remaining window cannot hold
    // a full character. Do not stop scanning before a later real start.
    // If the centre itself is outside the window, retain Partial evidence.
    int startCentre=i+(int)Math.Floor(.5*spb);
    if(startCentre<bits.Length && Level(bits,startCentre,invert)!=0)continue;
    int end=(int)Math.Ceiling(i+span*spb);
    if(end>bits.Length){events.Add(Event("UART",channel,"Partial",i,bits.Length,spb,sampleRate));break;}
    recovering=false; // only an observed full idle and a valid start may restore phase
    int value=0,ones=0;
    for(int k=0;k<dataBits;k++){int b=Level(bits,i+(int)Math.Floor((k+1.5)*spb),invert);value|=b<<k;ones+=b;}
    bool? parityOk=null;
    if(parityBits==1){
     int actual=Level(bits,i+(int)Math.Floor((1.5+dataBits)*spb),invert);
     parityOk=((ones+actual)&1)==(parity=="Odd"?1:0);
    }
    bool framing=true;
    for(int k=0;k<stopBits;k++)if(Level(bits,i+(int)Math.Floor((1.5+dataBits+parityBits+k)*spb),invert)!=1)framing=false;
    string status=!framing?"FramingError":parityOk==false?"ParityError":"Frame";
    var e=Event("UART",channel,status,i,end,spb,sampleRate);e.ParityOk=parityOk;e.Valid=framing&&parityOk!=false;
    if(e.Valid){e.Value=value;e.DataHex=value.ToString(dataBits==9?"X3":"X2",CultureInfo.InvariantCulture);}
    events.Add(e);
    // After a framing error discard the rest of that frame and require
    // a full-character observed idle before attempting another start.
    if(!framing){recovering=true;i=end-1;idle=0;continue;}
    i=i+(int)Math.Floor((span-.5)*spb);
    idle=0;
    for(int k=i;k>=0 && Level(bits,k,invert)==1;k--)idle++; // observed stop/idle samples
   }
   return events.ToArray();
  }
  sealed class CanProblem:Exception {public string State;public CanProblem(string s){State=s;}}
  sealed class Reader {
   readonly byte[] b;readonly double spb;readonly bool invert;
   double boundary;int rawCount,last=-1,run=0;
   public int StuffCount {get;private set;}
   public int End {get{return Math.Min(b.Length,(int)Math.Ceiling(boundary));}}
   public readonly List<int> InputBits=new List<int>();
   public Reader(byte[] bits,int start,double samples,bool inv){b=bits;boundary=start;spb=samples;invert=inv;}
   int Raw(){
    // Small falling-edge correction around the nominal boundary only; CRC confirms a decoded frame.
    if(rawCount>0){
     int centre=(int)Math.Round(boundary),tol=(int)Math.Floor(spb*.20);
     int nearest=-1;double distance=double.MaxValue;
     for(int k=Math.Max(1,centre-tol);k<=Math.Min(b.Length-1,centre+tol);k++){
      if(Level(b,k-1,invert)==1&&Level(b,k,invert)==0 && Math.Abs(k-boundary)<distance){
       nearest=k;distance=Math.Abs(k-boundary);
      }
     }
     if(nearest>=0 && distance<=spb*.20)boundary=nearest;
    }
    if(boundary+spb>b.Length+.0000001)throw new CanProblem("Partial");
    int at=(int)Math.Floor(boundary+spb*.70);
    if(at<0||at>=b.Length)throw new CanProblem("Partial");
    int v=Level(b,at,invert);boundary+=spb;rawCount++;
    return v;
   }
   void Observe(int x){if(x==last)run++;else{last=x;run=1;}}
   void RemoveStuff(){
    if(run==5){
     int x=Raw();if(x==last)throw new CanProblem("StuffError");
     Observe(x);StuffCount++;
    }
   }
   public int Stuffed(bool crcInput){
    RemoveStuff();int x=Raw();Observe(x);if(crcInput)InputBits.Add(x);return x;
   }
   public int Field(int n,bool crcInput=true){int v=0;for(int i=0;i<n;i++)v=(v<<1)|Stuffed(crcInput);return v;}
   public void FinishStuffing(){RemoveStuff();}
   public int Plain(){return Raw();}
  }
  // Bosch CAN 2.0 CRC-15: x^15+x^14+x^10+x^8+x^7+x^4+x^3+1.
  static int Crc15(IEnumerable<int> bits){int crc=0;foreach(int b in bits){int top=((crc>>14)&1)^b;crc=(crc<<1)&0x7fff;if(top!=0)crc^=0x4599;}return crc;}
  public static SignalEvent[] Can(byte[] bits,double spb,bool invert,string channel,double sampleRate) {
   Validate(bits,spb,sampleRate,4);
   var output=new List<SignalEvent>();int idle=Level(bits,0,invert)==1?1:0; bool initialIdle=idle==1;
   for(int i=1;i<bits.Length;i++){
    int v=Level(bits,i,invert);
    if(v==1){idle++;continue;}
    int prior=idle;idle=0;
    bool initial=initialIdle;initialIdle=false;
    if(Level(bits,i-1,invert)!=1||prior<Math.Ceiling((initial?3:10)*spb))continue;
    var rr=new Reader(bits,i,spb,invert);
    SignalEvent e=Event("CAN",channel,"Partial",i,i,spb,sampleRate);
    try{
     if(rr.Stuffed(true)!=0)throw new CanProblem("FormError");
     int id=rr.Field(11);int rtrOrSrr=rr.Field(1);int ide=rr.Field(1);
     bool extended=ide==1; int rtr;
     if(extended){
      if(rtrOrSrr!=1)throw new CanProblem("FormError");
      id=(id<<18)|rr.Field(18);rtr=rr.Field(1);
      if(rr.Field(1)!=0)throw new CanProblem("UnsupportedFdOrReserved");
      if(rr.Field(1)!=0)throw new CanProblem("FormError");
     }else{
      rtr=rtrOrSrr;if(rr.Field(1)!=0)throw new CanProblem("UnsupportedFdOrReserved");
     }
     e.Identifier=id;e.IdentifierHex=id.ToString(extended?"X8":"X3",CultureInfo.InvariantCulture);
     e.Extended=extended;e.Remote=rtr==1;
     int dlc=rr.Field(4);e.Dlc=dlc;
     // Classical CAN retains the four-bit DLC on the wire. Codes 9-15
     // correspond to eight data bytes; FD was rejected before this point.
     int payloadLength=rtr==0?Math.Min(dlc,8):0;
     var bytes=new List<int>();for(int k=0;k<payloadLength;k++)bytes.Add(rr.Field(8));
     int calc=Crc15(rr.InputBits);int rx=rr.Field(15,false);
     e.CrcCalculated=calc;e.CrcReceived=rx;e.CrcOk=calc==rx;
     rr.FinishStuffing();e.StuffBits=rr.StuffCount;
     if(rr.Plain()!=1)throw new CanProblem("FormError");
     e.Ack=rr.Plain()==0;if(rr.Plain()!=1)throw new CanProblem("FormError");
     for(int k=0;k<7;k++)if(rr.Plain()!=1)throw new CanProblem("FormError");
     e.PayloadLength=payloadLength;
     e.Status=calc!=rx?"CrcError":e.Ack==true?"Frame":"NoAck";
     e.Valid=calc==rx&&e.Ack==true;
     // Only a CRC-correct complete frame exposes its payload; NoAck remains visibly unconfirmed.
     if(calc==rx)e.DataHex=string.Join(" ",bytes.Select(x=>x.ToString("X2",CultureInfo.InvariantCulture)));
    }catch(CanProblem ex){e.Status=ex.State;e.Valid=false;e.DataHex=null;}
    e.EndExclusive=rr.End;e.StuffBits=rr.StuffCount;
    if(sampleRate>0)e.DurationSeconds=(double)(e.EndExclusive-e.Start)/sampleRate;
    output.Add(e); if(e.Status=="Partial")break;
    // Resume before the recessive EOF+intermission to establish a genuine idle run.
    if(e.Status=="Frame"||e.Status=="NoAck"||e.Status=="CrcError"){
     i=Math.Max(i,e.EndExclusive-(int)Math.Ceiling(8*spb)-1);
     idle=0;
    }else{i=Math.Max(i,rr.End-1);idle=0;}
   }
   return output.ToArray();
  }
 }
}
