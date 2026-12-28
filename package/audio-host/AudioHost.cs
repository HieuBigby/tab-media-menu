// Chương trình phụ của Tab Media Menu: cho extension biết các app Windows đang phát tiếng.
// Chrome tự chạy nó khi menu mở và tắt khi menu đóng (native messaging: JSON qua stdin/stdout, 4 byte độ dài phía trước).
//   {"cmd":"list"}                          -> {"apps":[...]}
//   {"cmd":"volume","id":"...","value":0.5}    {"cmd":"mute","id":"...","value":true}
//   {"cmd":"play"|"pause"|"previous"|"next","id":"..."}    {"cmd":"seek","id":"...","value":giây}   (các lệnh này không trả lời)
//   {"cmd":"listen"}                        -> {"open":true} mỗi khi SoundShortcut.ahk báo có Win+Alt+Q (background.js giữ kết nối này suốt)
// Hai nguồn: Core Audio (âm lượng của mọi app) và SMTC (tên bài, dừng/phát; chỉ app nào có báo cho Windows).
// install.ps1 biên dịch bằng csc.exe có sẵn trong Windows, nên chỉ dùng cú pháp C# 5.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using Windows.Media.Control;
using Windows.Storage.Streams;

static class Program
{
    static readonly JavaScriptSerializer Json = new JavaScriptSerializer { MaxJsonLength = 1 << 24 };

    [MTAThread]
    static void Main()
    {
        Stream input = Console.OpenStandardInput(), output = Console.OpenStandardOutput();
        string browser = Processes.BrowserName();
        byte[] head = new byte[4];
        while (ReadFull(input, head))
        {
            int length = BitConverter.ToInt32(head, 0);
            if (length <= 0 || length > 1 << 20) return;
            byte[] body = new byte[length];
            if (!ReadFull(input, body)) return;
            try
            {
                var message = Json.Deserialize<Dictionary<string, object>>(Encoding.UTF8.GetString(body));
                string cmd = (string)message["cmd"];
                if (cmd == "listen") { Listen(output); continue; }
                List<App> apps = App.FindAll(browser);
                if (cmd == "list")
                {
                    Send(output, new Dictionary<string, object> { { "apps", apps.Select(a => a.ToJson()).ToList() } });
                    continue;
                }
                App app = apps.FirstOrDefault(a => a.Id == (string)message["id"]);
                if (app != null) app.Run(cmd, message.ContainsKey("value") ? message["value"] : null);
            }
            catch (Exception e)
            {
                Send(output, new Dictionary<string, object> { { "error", e.GetType().Name + ": " + e.Message } });
            }
        }
    }

    static void Listen(Stream output)
    {
        var signal = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\TabMediaMenu.Open");
        new Thread(() =>
        {
            try { while (signal.WaitOne()) Send(output, new Dictionary<string, object> { { "open", true } }); }
            catch (IOException) { } // Chrome đã đóng kết nối
        }) { IsBackground = true }.Start();
    }

    static bool ReadFull(Stream s, byte[] buffer)
    {
        for (int n = 0; n < buffer.Length; )
        {
            int got = s.Read(buffer, n, buffer.Length - n);
            if (got <= 0) return false;
            n += got;
        }
        return true;
    }

    static void Send(Stream s, object message)
    {
        byte[] body = Encoding.UTF8.GetBytes(Json.Serialize(message));
        s.Write(BitConverter.GetBytes(body.Length), 0, 4);
        s.Write(body, 0, body.Length);
        s.Flush();
    }
}

/// Một app: gộp mọi luồng âm thanh cùng tên tiến trình, kèm phiên media (nếu app có báo cho Windows).
class App
{
    public string Id;
    string name, icon = "";
    readonly List<AudioSession> audio = new List<AudioSession>();
    MediaSession media;

    public static List<App> FindAll(string browser)
    {
        var apps = new Dictionary<string, App>();
        foreach (AudioSession s in AudioSession.FindAll())
        {
            ProcessInfo p = Processes.Get(s.Pid);
            if (p == null || p.Key == browser) continue; // trình duyệt đã có phần thẻ theo tab
            App app;
            if (!apps.TryGetValue(p.Key, out app))
                apps[p.Key] = app = new App { Id = p.Key, name = p.Name, icon = p.Icon };
            app.audio.Add(s);
        }

        List<MediaSession> sessions;
        try { sessions = MediaSession.FindAll(); }
        catch (Exception) { sessions = new List<MediaSession>(); } // Windows trước bản 1809 không có SMTC
        foreach (MediaSession m in sessions)
        {
            if (m.Matches(browser, null)) continue;
            App app = apps.Values.FirstOrDefault(a => a.media == null && a.audio.Any(s => m.Matches(a.Id, Processes.Get(s.Pid))));
            if (app == null)
            {
                string id = "media:" + m.AppId;
                for (int n = 2; apps.ContainsKey(id); n++) id = "media:" + m.AppId + "#" + n;
                apps[id] = app = new App { Id = id, name = m.ShortName };
            }
            app.media = m;
        }
        return apps.Values.OrderBy(a => a.name, StringComparer.CurrentCultureIgnoreCase).ToList();
    }

    public Dictionary<string, object> ToJson()
    {
        var o = new Dictionary<string, object> {
            { "id", Id }, { "name", name }, { "icon", icon }, { "active", audio.Any(s => s.Active) }
        };
        if (audio.Count > 0)
        {
            o["volume"] = audio.Max(s => s.Volume);
            o["muted"] = audio.All(s => s.Muted);
        }
        if (media != null) o["media"] = media.ToJson();
        return o;
    }

    public void Run(string cmd, object value)
    {
        if (cmd == "volume")
        {
            float v = Math.Max(0f, Math.Min(1f, Convert.ToSingle(value)));
            foreach (AudioSession s in audio) s.Volume = v;
        }
        else if (cmd == "mute") foreach (AudioSession s in audio) s.Muted = (bool)value;
        else if (media != null) media.Run(cmd, value);
    }
}

// ===== Tiến trình: tên hiển thị, icon =====

class ProcessInfo { public string Key, Name, Icon, AppUserModelId; }

static class Processes
{
    static readonly Dictionary<uint, ProcessInfo> cache = new Dictionary<uint, ProcessInfo>();

    public static ProcessInfo Get(uint pid)
    {
        ProcessInfo info;
        if (pid == 0) return null; // âm thanh hệ thống
        if (cache.TryGetValue(pid, out info)) return info;
        string path = PathOf(pid);
        if (path != null)
        {
            string file = Path.GetFileNameWithoutExtension(path);
            info = new ProcessInfo { Key = file.ToLowerInvariant(), Name = file, Icon = "" };
            try
            {
                string description = (FileVersionInfo.GetVersionInfo(path).FileDescription ?? "").Trim();
                if (description != "") info.Name = description;
            }
            catch (Exception) { }
            try { using (Icon i = Icon.ExtractAssociatedIcon(path)) using (Bitmap b = i.ToBitmap()) info.Icon = Images.ToDataUrl(b, ImageFormat.Png); }
            catch (Exception) { }
            info.AppUserModelId = AppIdOf(pid);
        }
        cache[pid] = info;
        return info;
    }

    /// Trình duyệt đã mở chương trình này (có khi qua cmd.exe).
    public static string BrowserName()
    {
        uint pid = (uint)Process.GetCurrentProcess().Id;
        for (int i = 0; i < 3; i++)
        {
            pid = ParentOf(pid);
            string path = pid == 0 ? null : PathOf(pid);
            if (path == null) break;
            string name = Path.GetFileNameWithoutExtension(path).ToLowerInvariant();
            if (name != "cmd") return name;
        }
        return "chrome";
    }

    static T WithProcess<T>(uint pid, Func<IntPtr, T> read) where T : class
    {
        IntPtr h = OpenProcess(0x1000, false, pid); // chỉ xin quyền đọc thông tin cơ bản
        if (h == IntPtr.Zero) return null;
        try { return read(h); } finally { CloseHandle(h); }
    }

    static string PathOf(uint pid)
    {
        return WithProcess(pid, h => {
            var s = new StringBuilder(1024); int n = s.Capacity;
            return QueryFullProcessImageName(h, 0, s, ref n) ? s.ToString() : null;
        });
    }

    static string AppIdOf(uint pid)
    {
        return WithProcess(pid, h => {
            var s = new StringBuilder(256); int n = s.Capacity;
            return GetApplicationUserModelId(h, ref n, s) == 0 ? s.ToString() : null;
        });
    }

    static uint ParentOf(uint pid)
    {
        IntPtr[] info = WithProcess(pid, h => {
            var p = new IntPtr[6]; int n;
            return NtQueryInformationProcess(h, 0, p, p.Length * IntPtr.Size, out n) == 0 ? p : null;
        });
        return info == null ? 0 : (uint)info[5].ToInt64();
    }

    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(int access, bool inherit, uint pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr h, int flags, StringBuilder s, ref int size);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern int GetApplicationUserModelId(IntPtr h, ref int size, StringBuilder s);
    [DllImport("ntdll.dll")] static extern int NtQueryInformationProcess(IntPtr h, int kind, [Out] IntPtr[] info, int size, out int used);
}

static class Images
{
    public static string ToDataUrl(Image image, ImageFormat format)
    {
        using (var m = new MemoryStream())
        {
            image.Save(m, format);
            return "data:image/" + (format.Equals(ImageFormat.Png) ? "png" : "jpeg") + ";base64," + Convert.ToBase64String(m.ToArray());
        }
    }

    /// Thu nhỏ ảnh bìa: Chrome chỉ nhận tin nhắn tối đa 1 MB.
    public static string Thumbnail(Stream stream)
    {
        using (Image source = Image.FromStream(stream))
        {
            double scale = Math.Min(1.0, 160.0 / Math.Min(source.Width, source.Height));
            using (var small = new Bitmap(Math.Max(1, (int)(source.Width * scale)), Math.Max(1, (int)(source.Height * scale))))
            {
                using (Graphics g = Graphics.FromImage(small))
                {
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.DrawImage(source, 0, 0, small.Width, small.Height);
                }
                return ToDataUrl(small, ImageFormat.Jpeg);
            }
        }
    }
}

// ===== SMTC: phiên media mà app báo cho Windows =====

class MediaSession
{
    static GlobalSystemMediaTransportControlsSessionManager manager;
    static readonly Dictionary<string, string> artCache = new Dictionary<string, string>();

    GlobalSystemMediaTransportControlsSession session;
    public string AppId { get { return session.SourceAppUserModelId ?? ""; } }

    static T Wait<T>(Windows.Foundation.IAsyncOperation<T> operation)
    {
        // Không dùng AsTask(): hàm đó cần Windows SDK lúc biên dịch
        for (var clock = Stopwatch.StartNew(); operation.Status == Windows.Foundation.AsyncStatus.Started; Thread.Sleep(1))
            if (clock.ElapsedMilliseconds > 1500) return default(T);
        return operation.Status == Windows.Foundation.AsyncStatus.Completed ? operation.GetResults() : default(T);
    }

    static byte[] ReadAll(IRandomAccessStream stream)
    {
        byte[] bytes = new byte[stream.Size];
        using (var reader = new DataReader(stream.GetInputStreamAt(0)))
        {
            Wait(reader.LoadAsync((uint)bytes.Length));
            reader.ReadBytes(bytes);
        }
        return bytes;
    }

    public static List<MediaSession> FindAll()
    {
        if (manager == null) manager = Wait(GlobalSystemMediaTransportControlsSessionManager.RequestAsync());
        if (manager == null) return new List<MediaSession>();
        return manager.GetSessions().Select(s => new MediaSession { session = s }).ToList();
    }

    /// "mpv.exe" -> "mpv"; "SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify" -> "Spotify"
    public string ShortName
    {
        get
        {
            string s = AppId.Substring(AppId.LastIndexOf('!') + 1);
            s = s.Substring(s.LastIndexOf('\\') + 1);
            return s.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) ? s.Substring(0, s.Length - 4) : s;
        }
    }

    public bool Matches(string processName, ProcessInfo process)
    {
        if (process != null && process.AppUserModelId != null) return process.AppUserModelId == AppId;
        string s = ShortName.ToLowerInvariant();
        return s == processName || s.StartsWith(processName + ".") || s.EndsWith("." + processName) // "Chrome.UserData.Profile1", "com.squirrel.foo"
            || (processName == "msedge" && s.StartsWith("msedge"));
    }

    public Dictionary<string, object> ToJson()
    {
        var o = new Dictionary<string, object>();
        var playback = session.GetPlaybackInfo();
        bool playing = playback.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
        o["playing"] = playing;
        o["canToggle"] = playing ? playback.Controls.IsPauseEnabled : playback.Controls.IsPlayEnabled;
        o["canPrevious"] = playback.Controls.IsPreviousEnabled;
        o["canNext"] = playback.Controls.IsNextEnabled;

        var line = session.GetTimelineProperties();
        double start = line.StartTime.TotalSeconds, duration = line.EndTime.TotalSeconds - start;
        double time = line.Position.TotalSeconds - start;
        // Windows chỉ được báo vị trí thỉnh thoảng: tự cộng thêm thời gian đã trôi qua
        if (playing && line.LastUpdatedTime.Year > 2000)
            time += (DateTimeOffset.Now - line.LastUpdatedTime).TotalSeconds * (playback.PlaybackRate ?? 1.0);
        o["duration"] = Math.Max(0, duration);
        o["time"] = Math.Max(0, Math.Min(duration, time));
        o["canSeek"] = playback.Controls.IsPlaybackPositionEnabled && duration > 0;

        string title = "", artist = "", art = "";
        try
        {
            var p = Wait(session.TryGetMediaPropertiesAsync());
            if (p != null)
            {
                title = p.Title ?? "";
                artist = p.Artist ?? "";
                string key = AppId + "\n" + title + "\n" + artist + "\n" + p.AlbumTitle;
                if (p.Thumbnail != null && !artCache.TryGetValue(key, out art))
                {
                    using (var r = Wait(p.Thumbnail.OpenReadAsync())) art = Images.Thumbnail(new MemoryStream(ReadAll(r)));
                    artCache[key] = art; // ảnh lỗi thì không nhớ, lần sau thử lại
                }
            }
        }
        catch (Exception) { art = ""; }
        o["title"] = title; o["artist"] = artist; o["art"] = art ?? "";
        return o;
    }

    public void Run(string cmd, object value)
    {
        if (cmd == "play") Wait(session.TryPlayAsync());
        else if (cmd == "pause") Wait(session.TryPauseAsync());
        else if (cmd == "previous") Wait(session.TrySkipPreviousAsync());
        else if (cmd == "next") Wait(session.TrySkipNextAsync());
        else if (cmd == "seek")
            Wait(session.TryChangePlaybackPositionAsync(session.GetTimelineProperties().StartTime.Ticks + (long)(Convert.ToDouble(value) * TimeSpan.TicksPerSecond)));
    }
}

// ===== Core Audio: âm lượng từng app, như Volume Mixer =====

class AudioSession
{
    ISimpleAudioVolume volume;
    public uint Pid;
    public bool Active;
    static Guid context = Guid.Empty;

    public float Volume
    {
        get { float v; volume.GetMasterVolume(out v); return v; }
        set { volume.SetMasterVolume(value, ref context); }
    }

    public bool Muted
    {
        get { bool m; volume.GetMute(out m); return m; }
        set { volume.SetMute(value, ref context); }
    }

    /// Mọi thiết bị phát đang bật, không chỉ thiết bị mặc định (game có thể phát ra tai nghe khác).
    public static List<AudioSession> FindAll()
    {
        var found = new List<AudioSession>();
        IMMDeviceCollection devices;
        int count;
        if (((IMMDeviceEnumerator)new MMDeviceEnumerator()).EnumAudioEndpoints(0, 1, out devices) != 0) return found;
        devices.GetCount(out count);
        for (int d = 0; d < count; d++)
        {
            IMMDevice device;
            object o;
            IAudioSessionEnumerator list;
            int sessions;
            Guid iid = typeof(IAudioSessionManager2).GUID;
            if (devices.Item(d, out device) != 0 || device.Activate(ref iid, 23, IntPtr.Zero, out o) != 0) continue;
            if (((IAudioSessionManager2)o).GetSessionEnumerator(out list) != 0) continue;
            list.GetCount(out sessions);
            for (int i = 0; i < sessions; i++)
            {
                IAudioSessionControl2 control;
                int state;
                uint pid;
                if (list.GetSession(i, out control) != 0) continue;
                control.GetState(out state);
                control.GetProcessId(out pid);
                if (state == 2 || pid == 0) continue; // 2 = app đã đóng
                found.Add(new AudioSession { volume = (ISimpleAudioVolume)control, Pid = pid, Active = state == 1 });
            }
        }
        return found;
    }
}

[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumerator { }

[ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator { [PreserveSig] int EnumAudioEndpoints(int flow, int state, out IMMDeviceCollection devices); }

[ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceCollection { [PreserveSig] int GetCount(out int count); [PreserveSig] int Item(int i, out IMMDevice device); }

[ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice { [PreserveSig] int Activate(ref Guid iid, int context, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }

[ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionManager2 { void Skip1(); void Skip2(); [PreserveSig] int GetSessionEnumerator(out IAudioSessionEnumerator list); }

[ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionEnumerator { [PreserveSig] int GetCount(out int count); [PreserveSig] int GetSession(int i, out IAudioSessionControl2 session); }

[ComImport, Guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionControl2
{
    [PreserveSig] int GetState(out int state);
    void Skip1(); void Skip2(); void Skip3(); void Skip4(); void Skip5(); void Skip6(); void Skip7(); void Skip8(); void Skip9(); void Skip10();
    [PreserveSig] int GetProcessId(out uint pid);
}

[ComImport, Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ISimpleAudioVolume
{
    [PreserveSig] int SetMasterVolume(float level, ref Guid context);
    [PreserveSig] int GetMasterVolume(out float level);
    [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, ref Guid context);
    [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool mute);
}
