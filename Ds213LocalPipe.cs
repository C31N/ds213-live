using System;
using System.ComponentModel;
using System.IO;
using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;

public sealed class Ds213LocalPipe : IDisposable {
    public const string Name = "DS213-Live-Local-v1";
    const int RequestMax = 1024, ReplyMax = 32768, TimeoutMs = 4500;
    static readonly UTF8Encoding Utf8 = new UTF8Encoding(false, true);
    readonly CancellationTokenSource stop = new CancellationTokenSource();
    readonly Task loop;
    readonly object gate = new object();
    readonly string sid;
    Request pending;
    int disposed;
    [StructLayout(LayoutKind.Sequential)] struct SecurityAttributes {
        public int Size;
        public IntPtr Descriptor;
        public int Inherit;
    }
    [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern bool ConvertStringSecurityDescriptorToSecurityDescriptor(
      string sddl,uint revision,out IntPtr desc,out uint size);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern SafePipeHandle CreateNamedPipe(
      string name,uint openMode,uint pipeMode,uint maxInstances,uint outBuffer,uint inBuffer,uint defaultTimeout,ref SecurityAttributes attrs);
    [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr h);

    public sealed class Request {
        public string Json { get; private set; }
        internal readonly CancellationToken Token;
        internal readonly TaskCompletionSource<string> Result = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
        internal Request(string json, CancellationToken token) { Json=json; Token=token; }
        public bool Active { get { return !Token.IsCancellationRequested; } }
        public void Complete(string json) { if (Active) Result.TrySetResult(json); }
    }

    public Ds213LocalPipe() {
        using(var id=WindowsIdentity.GetCurrent()) sid=id.User.Value;
        // Fail synchronously if the name is already in use; never run two servers.
        var first=CreateLocalServer();
        loop=Task.Run(()=>Serve(first));
    }

    NamedPipeServerStream CreateLocalServer(){
        IntPtr d;
        uint n;
        // Protected ACL: only the current Windows identity receives full access.
        if(!ConvertStringSecurityDescriptorToSecurityDescriptor("O:"+sid+"D:P(A;;GA;;;"+sid+")",1,out d,out n))
            throw new Win32Exception(Marshal.GetLastWin32Error(),"Named pipe ACL");
        try{
            var attrs=new SecurityAttributes{Size=Marshal.SizeOf<SecurityAttributes>(),Descriptor=d,Inherit=0};
            const uint DuplexOverlappedFirst=3u|0x40000000u|0x80000u;
            const uint RejectRemoteClients=8u;
            var handle=CreateNamedPipe(@"\\.\pipe\"+Name,DuplexOverlappedFirst,RejectRemoteClients,1,ReplyMax,RequestMax,TimeoutMs,ref attrs);
            if(handle.IsInvalid){var e=Marshal.GetLastWin32Error();handle.Dispose();throw new Win32Exception(e,"Local named pipe");}
            try{return new NamedPipeServerStream(PipeDirection.InOut,true,false,handle);}
            catch{handle.Dispose();throw;}
        }finally{LocalFree(d);}
    }

    public Request Take() {
        lock(gate) {
            var next=pending;
            pending=null;
            return next != null && next.Active ? next : null;
        }
    }

    async Task Serve(NamedPipeServerStream pipe) {
        using(pipe) {
            while(!stop.IsCancellationRequested) {
                try {
                    await pipe.WaitForConnectionAsync(stop.Token).ConfigureAwait(false);
                    using(var timeout=CancellationTokenSource.CreateLinkedTokenSource(stop.Token)) {
                        timeout.CancelAfter(TimeoutMs);
                        var token=timeout.Token;
                        var req=new Request(await Read(pipe,RequestMax,token).ConfigureAwait(false),token);
                        using(token.Register(()=>req.Result.TrySetCanceled())) {
                            lock(gate) { pending=req; }
                            var json=await req.Result.Task.ConfigureAwait(false);
                            await Write(pipe,json,ReplyMax,token).ConfigureAwait(false);
                            // Disconnect can discard unread Windows pipe buffers; require a bounded receipt.
                            var ack=new byte[1];
                            await ReadFull(pipe,ack,token).ConfigureAwait(false);
                            if(ack[0]!=6)throw new InvalidDataException("Invalid local IPC receipt");
                        }
                    }
                } catch(OperationCanceledException) { }
                  catch(EndOfStreamException) { }
                  catch(InvalidDataException) { }
                  catch(DecoderFallbackException) { }
                  catch(IOException) { if(!pipe.IsConnected) return; }
                finally{if(pipe.IsConnected){try{pipe.Disconnect();}catch(IOException){}catch(InvalidOperationException){}}}
            }
        }
    }

    public static string Call(string json) {return CallCore(json).GetAwaiter().GetResult();}

    static async Task<string> CallCore(string json) {
        using(var timeout=new CancellationTokenSource(TimeoutMs))
        using(var pipe=new NamedPipeClientStream(".",Name,PipeDirection.InOut,PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly)) {
            var token=timeout.Token;
            await pipe.ConnectAsync(1300,token).ConfigureAwait(false);
            await Write(pipe,json,RequestMax,token).ConfigureAwait(false);
            var answer=await Read(pipe,ReplyMax,token).ConfigureAwait(false);
            var ack=new byte[]{6};
            await pipe.WriteAsync(ack,0,1,token).ConfigureAwait(false);
            return answer;
        }
    }

    static async Task ReadFull(Stream stream,byte[] bytes,CancellationToken token) {
        int position=0;
        while(position<bytes.Length) {
            int read=await stream.ReadAsync(bytes,position,bytes.Length-position,token).ConfigureAwait(false);
            if(read==0) throw new EndOfStreamException();
            position+=read;
        }
    }

    static async Task<string> Read(Stream stream,int max,CancellationToken token) {
        var prefix=new byte[4];
        await ReadFull(stream,prefix,token).ConfigureAwait(false);
        int size=BitConverter.ToInt32(prefix,0);
        if(size<2||size>max)throw new InvalidDataException("Invalid local IPC message length");
        var data=new byte[size];
        await ReadFull(stream,data,token).ConfigureAwait(false);
        return Utf8.GetString(data);
    }

    static async Task Write(Stream stream,string json,int max,CancellationToken token) {
        var data=Utf8.GetBytes(json);
        if(data.Length<2||data.Length>max)throw new InvalidDataException("Invalid local IPC message length");
        var prefix=BitConverter.GetBytes(data.Length);
        await stream.WriteAsync(prefix,0,prefix.Length,token).ConfigureAwait(false);
        await stream.WriteAsync(data,0,data.Length,token).ConfigureAwait(false);
        await stream.FlushAsync(token).ConfigureAwait(false);
    }

    public void Dispose() {
        if(Interlocked.Exchange(ref disposed,1)!=0)return;
        stop.Cancel();
        try { loop.Wait(1500); } catch(AggregateException) { }
        stop.Dispose();
    }
}
