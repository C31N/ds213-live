using System;
namespace Ds213.Analog
{
    // Bounded 8-bit, single published block only. No sample-rate or protocol inference.
    public sealed class QualityResult
    {
        public int Count { get; internal set; }
        public double RailFraction { get; internal set; }
        public string Label { get; internal set; }
        public string FitStatus { get; internal set; }
        public double? Cycles { get; internal set; }
        public double? SamplesPerCycle { get; internal set; }
        public double? AmplitudeCodes { get; internal set; }
        public double? TrainRelativeRmse { get; internal set; }
        public double? HoldoutRelativeRmse { get; internal set; }
        public double? LocalRelativeRmse { get; internal set; }
    }
    public static class Advisory
    {
        private struct Fit
        {
            public double Cycles, A, B, Dc, TrainMse;
        }
        // Equivalent independent mean-centered least squares for sin/cos/DC.
        // On accepted rows compare a deterministic reference grid, not a calibrated time axis.
        private static Fit Evaluate(byte[] raw, int train, double cycles)
        {
            double w = 2.0 * Math.PI * cycles / raw.Length;
            double s=0,c=0,y=0,ss=0,cc=0,sc=0,sy=0,cy=0;
            for (int i=0;i<train;i++)
            {
                double sn=Math.Sin(w*i), cs=Math.Cos(w*i), v=raw[i];
                s+=sn;c+=cs;y+=v;ss+=sn*sn;cc+=cs*cs;sc+=sn*cs;sy+=sn*v;cy+=cs*v;
            }
            double m=train;
            ss-=s*s/m;cc-=c*c/m;sc-=s*c/m;sy-=s*y/m;cy-=c*y/m;
            double det=ss*cc-sc*sc;
            if (!(det>1e-12)) throw new InvalidOperationException("Singulaeres Analogmodell.");
            double a=(sy*cc-cy*sc)/det,b=(cy*ss-sy*sc)/det,dc=(y-a*s-b*c)/m;
            double e2=0;
            for(int i=0;i<train;i++) { double e=a*Math.Sin(w*i)+b*Math.Cos(w*i)+dc-raw[i];e2+=e*e; }
            return new Fit{Cycles=cycles,A=a,B=b,Dc=dc,TrainMse=e2/m};
        }
        public static QualityResult Analyze(byte[] raw)
        {
            if(raw==null || raw.Length<16 || raw.Length>512) throw new ArgumentException("16 bis 512 ADC-Codes erforderlich.");
            int n=raw.Length,train=(65*n)/100,rail=0,lo=255,hi=0;
            for(int i=0;i<n;i++) { int v=raw[i];if(v==0||v==255)rail++;if(i<train){lo=Math.Min(lo,v);hi=Math.Max(hi,v);} }
            var result=new QualityResult{Count=n,RailFraction=(double)rail/n};
            if(n<96){result.Label="short_block";result.FitStatus="short_no_fit";return result;}
            if(lo==hi)
            {
                result.Label=result.RailFraction>=.015?"rail_occupancy":"low_fitted_amplitude";
                result.FitStatus="constant_training_no_fit";return result;
            }
            // All grids and thresholds frozen in the synthetic GPU V2 experiment.
            Fit best=Evaluate(raw,train,2.5);
            for(int j=1;j<=116;j++){Fit f=Evaluate(raw,train,2.5+j*.125);if(f.TrainMse<best.TrainMse)best=f;}
            double center=best.Cycles;
            best=Evaluate(raw,train,Math.Max(2.5,center-.125));
            for(int j=1;j<=20;j++)
            {
                double candidate=Math.Max(2.5,Math.Min(17.0,center-.125+j*.0125));
                Fit f=Evaluate(raw,train,candidate);if(f.TrainMse<best.TrainMse)best=f;
            }
            double amp=Math.Sqrt(best.A*best.A+best.B*best.B),den=Math.Max(amp,1.0),w=2*Math.PI*best.Cycles/n,e2=0;
            // Frozen synthetic local-artifact holdout: maximum residual RMS over four consecutive samples.
            // Use the same fitted sine; no new model fit, no physical fault or frequency inference.
            double r0=0,r1=0,r2=0,maxLocalE2=0;
            for(int i=0;i<n;i++)
            {
                double e=best.A*Math.Sin(w*i)+best.B*Math.Cos(w*i)+best.Dc-raw[i],sq=e*e;
                if(i>=train)e2+=sq;
                if(i>=3)maxLocalE2=Math.Max(maxLocalE2,(r0+r1+r2+sq)/4.0);
                r0=r1;r1=r2;r2=sq;
            }
            double tr=Math.Sqrt(best.TrainMse)/den,ho=Math.Sqrt(e2/(n-train))/den,local=Math.Sqrt(maxLocalE2)/den;
            result.FitStatus="fitted";result.AmplitudeCodes=amp;result.TrainRelativeRmse=tr;result.HoldoutRelativeRmse=ho;result.LocalRelativeRmse=local;
            if(result.RailFraction>=.015)result.Label="rail_occupancy";
            else if(amp<12)result.Label="low_fitted_amplitude";
            else if(tr>.23||ho>.25||local>.50)result.Label="single_tone_prediction_not_supported";
            else {result.Label="stable_single_tone_hypothesis";result.Cycles=best.Cycles;result.SamplesPerCycle=n/best.Cycles;}
            return result;
        }
    }
}
