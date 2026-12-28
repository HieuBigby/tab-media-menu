#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent

; ===== Phím tắt =====
; Phím mặc định ở đây; phím người dùng đổi (chuột phải vào icon > Đổi phím tắt…) nằm trong hotkeys.ini cùng thư mục.
; # = Win, ! = Alt, ^ = Ctrl, + = Shift. Để trống = tắt phím đó.

global Actions := [
    { id: "menu", label: "Mở menu tab nhạc", def: "#!q", run: (*) => OpenTabMenu() },
    { id: "up",   label: "Tăng âm lượng",    def: "#!w", run: (*) => Send("{Volume_Up}") },
    { id: "down", label: "Giảm âm lượng",    def: "#!s", run: (*) => Send("{Volume_Down}") }
]

; ===== Icon ở khay hệ thống =====

global AppFile := A_LineFile
global AppDir := RegExReplace(A_LineFile, "\\[^\\]+$")
global StartupLink := A_Startup "\SoundShortcut.lnk"
; Task Manager > Startup tắt app bằng giá trị này: byte đầu là số lẻ = đang bị tắt
global StartupKey := "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder"

global mToggle := "Bật phím tắt"
global mStartup := "Khởi động cùng Windows"
global mOpen := "Mở menu tab nhạc"
global mKeys := "Đổi phím tắt…"
global mUpdate := "Kiểm tra cập nhật…"
global mUninstall := "Gỡ cài đặt…"
global mExit := "Thoát"

global KeysFile := AppDir "\hotkeys.ini"
global KeysGui := 0

for a in Actions {
    a.key := IniRead(KeysFile, "keys", a.id, a.def)
    try {
        SetKey(a, a.key)
    } catch {                     ; hotkeys.ini bị sửa sai
        a.key := ""
        try SetKey(a, a.def)
    }
}
BuildTray()

BuildTray() {
    t := A_TrayMenu
    t.Delete()
    t.Add(mToggle, ToggleKeys)
    t.Add(mStartup, ToggleStartup)
    t.Add()
    t.Add(mOpen, (*) => OpenTabMenu())
    t.Add(mKeys, ShowKeys)
    t.Add()
    t.Add(mUpdate, RunUpdate)
    t.Add(mUninstall, RunUninstall)
    t.Add(mExit, (*) => ExitApp())
    t.Default := mToggle        ; nháy đúp vào icon = bật / tắt
    t.ClickCount := 2
    if !FileExist(AppDir "\uninstall.ps1")
        t.Disable(mUninstall)
    if !FileExist(AppDir "\update.ps1")
        t.Disable(mUpdate)
    OnMessage(0x404, OnTrayClick)
    RefreshTray()
}

; Chuột phải: đọc lại trạng thái trước khi menu hiện (có thể đã đổi trong Task Manager)
OnTrayClick(wParam, lParam, *) {
    if (lParam = 0x204 || lParam = 0x205)
        RefreshTray()
}

RefreshTray() {
    icon := AppDir (A_IsSuspended ? "\app-off.ico" : "\app.ico")
    if FileExist(icon)
        TraySetIcon(icon, , true)
    A_IconTip := "Tab Media Menu: " (A_IsSuspended ? "đang TẮT" : "đang bật")
        . (Actions[1].key = "" ? "" : "`nMenu: " KeyText(Actions[1].key))
    if A_IsSuspended
        A_TrayMenu.Uncheck(mToggle)
    else
        A_TrayMenu.Check(mToggle)
    if StartupOn()
        A_TrayMenu.Check(mStartup)
    else
        A_TrayMenu.Uncheck(mStartup)
}

ToggleKeys(*) {
    Suspend(-1)
    RefreshTray()
}

StartupOn() {
    if !FileExist(StartupLink)
        return false
    state := RegRead(StartupKey, "SoundShortcut.lnk", "")
    return state = "" || !(Integer("0x" SubStr(state, 1, 2)) & 1)
}

ToggleStartup(*) {
    try {
        if StartupOn()
            FileDelete(StartupLink)
        else {
            FileCreateShortcut(A_AhkPath, StartupLink, AppDir, '"' AppFile '"', "Tab Media Menu", AppDir "\app.ico")
            try RegDelete(StartupKey, "SoundShortcut.lnk")
        }
    } catch as e
        MsgBox("Không đổi được: " e.Message, "Tab Media Menu", "Icon!")
    RefreshTray()
}

; ===== Đổi phím tắt =====

; Gán phím mới cho một việc, bỏ phím cũ. Phím sai thì báo lỗi và giữ nguyên phím cũ.
SetKey(a, key) {
    if (key != "")
        Hotkey(key, a.run, "On")
    if (a.key != "" && a.key != key)
        Hotkey(a.key, "Off")
    a.key := key
}

; "#!q" -> "Win + Alt + Q"
KeyText(key) {
    text := ""
    for pair in ["#Win", "^Ctrl", "!Alt", "+Shift"]
        if InStr(SubStr(key, 1, -1), SubStr(pair, 1, 1))
            text .= SubStr(pair, 2) " + "
    k := RegExReplace(key, "^[#^!+]+(?=.)")
    return text (StrLen(k) = 1 ? StrUpper(k) : k)
}

ShowKeys(*) {
    global KeysGui
    if KeysGui
        return KeysGui.Show()
    wasOff := A_IsSuspended
    Suspend(true)                 ; để bấm thử phím cũ trong ô mà không bị chạy lệnh
    g := KeysGui := Gui("+AlwaysOnTop -MinimizeBox", "Tab Media Menu: đổi phím tắt")
    g.SetFont("s10", "Segoe UI")
    g.MarginX := 18, g.MarginY := 14
    g.AddText("xm w380", "Bấm vào ô rồi nhấn phím bạn muốn. Cần phím Win thì tích ô Win. Nhấn Backspace để trống ô là tắt phím đó.")
    rows := []
    for a in Actions {
        g.AddText("xm y+14 w150 h26 +0x200", a.label)
        win := g.AddCheckbox("x+6 yp w56 h26", "Win")
        box := g.AddHotkey("x+4 yp w164 h26")
        ; Đang giữ phím Win lúc nhấn thì tự tích ô Win
        box.OnEvent("Change", ((w, *) => (GetKeyState("LWin", "P") || GetKeyState("RWin", "P")) && (w.Value := 1)).Bind(win))
        rows.Push({ action: a, win: win, box: box })
    }
    Fill(which) {
        for r in rows {
            key := r.action.%which%
            r.win.Value := InStr(key, "#") = 1
            r.box.Value := LTrim(key, "#")
        }
    }
    Close(*) {
        global KeysGui := 0
        g.Destroy()
        Suspend(wasOff)
        RefreshTray()
    }
    Save(*) {
        keys := [], seen := Map()
        for r in rows {
            key := r.box.Value = "" ? "" : (r.win.Value ? "#" : "") r.box.Value
            if (problem := KeyProblem(key)) || (key != "" && seen.Has(StrLower(key)))
                return Warn(r.action.label ": " (problem || "trùng với phím ở dòng khác."))
            seen[StrLower(key)] := true
            keys.Push(key)
        }
        old := []
        for a in Actions
            old.Push(a.key)
        try {
            Apply(keys)
            for i, a in Actions
                IniWrite(keys[i], KeysFile, "keys", a.id)
        } catch as e {
            try Apply(old)
            return Warn("Không lưu được: " e.Message)
        }
        Close()
    }
    ; Bỏ hết phím cũ trước, để đổi chéo hai phím cho nhau vẫn đúng
    Apply(list) {
        for a in Actions
            SetKey(a, "")
        for i, a in Actions
            SetKey(a, list[i])
    }
    Warn(text) {
        g.Opt("+OwnDialogs")
        MsgBox(text, "Tab Media Menu", "Icon!")
    }
    Fill("key")
    g.AddButton("xm y+20 w120", "Về mặc định").OnEvent("Click", (*) => Fill("def"))
    g.AddButton("x+60 yp w96 Default", "Lưu").OnEvent("Click", Save)
    g.AddButton("x+8 yp w96", "Hủy").OnEvent("Click", Close)
    g.OnEvent("Close", Close)
    g.OnEvent("Escape", Close)
    g.Show()
    rows[1].box.Focus()
}

; Lý do không nên dùng phím này, hoặc "" nếu được
KeyProblem(key) {
    if (key = "")
        return ""
    if (key = "#l")
        return "Win + L là phím khóa máy của Windows, không đổi được."
    if RegExMatch(key, "[#^!].") || RegExMatch(key, "i)^\+?F\d+$")
        return ""
    return "cần có Win, Ctrl hoặc Alt, nếu không sẽ không gõ được phím đó nữa."
}

RunUpdate(*) {
    Run('powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' AppDir '\update.ps1" -Startup ' (StartupOn() ? "yes" : "no"), A_Temp, "Hide")
}

RunUninstall(*) {
    Run('powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' AppDir '\uninstall.ps1"', A_Temp, "Hide")
}

; Báo cho chương trình phụ (AudioHost.cs) để extension mở menu. Chương trình phụ không chạy thì gửi Ctrl+Shift+9 = phím tắt
; toàn cục của extension. Chrome cũng không giữ phím đó (gặp khi Chrome tự chạy ngầm lúc mở máy) thì mở thẳng trang menu.
OpenTabMenu() {
    if !ProcessExist("chrome.exe") {
        MenuFailed("Chrome chưa mở. Mở Chrome rồi bấm lại.")
        return
    }
    asked := true
    if signal := DllCall("OpenEvent", "UInt", 2, "Int", 0, "Str", "Local\TabMediaMenu.Open", "Ptr") {
        DllCall("AllowSetForegroundWindow", "UInt", 0xFFFFFFFF)   ; script vừa nhận phím nên có quyền này, nhường cho Chrome
        DllCall("SetEvent", "Ptr", signal)
        DllCall("CloseHandle", "Ptr", signal)
    } else if !MenuKeyFree()
        Send("^+9")
    else
        asked := false
    if asked && WinWait("Tab Media Menu ahk_exe chrome.exe", , 2) {
        WinActivate()
        return
    }
    if !OpenMenuDirect()
        MenuFailed("Kiểm tra Tab Media Menu đã cài và đang bật ở chrome://extensions, rồi tắt và bật lại nó.")
}

MenuFailed(reason) => TrayTip(reason, "Không mở được menu tab nhạc")

; Đăng ký thử Ctrl+Shift+9 (6 = Ctrl + Shift, 0x39 = phím 9): được nghĩa là Chrome chưa giữ phím này
MenuKeyFree() {
    if !DllCall("RegisterHotKey", "ptr", 0, "int", 0xBFFF, "uint", 6, "uint", 0x39)
        return false
    DllCall("UnregisterHotKey", "ptr", 0, "int", 0xBFFF)
    return true
}

; Mở menu.html bằng dòng lệnh của Chrome, trong đúng hồ sơ có cài extension
OpenMenuDirect() {
    try {
        if !RegExMatch(FileRead(AppDir "\audio-host.json", "UTF-8"), "chrome-extension://([a-p]{32})/", &id)
            return false
        profile := FindMenuProfile(id[1])
        if profile = ""
            return false
        Run('"' ProcessGetPath("chrome.exe") '" --profile-directory="' profile '" --app=chrome-extension://' id[1] '/menu.html#direct')
        if !RevealWhenReady(id[1])
            return false
        return true
    } catch
        return false
}

; Chrome mở cửa sổ kiểu này ở cỡ mặc định rất to rồi menu mới tự thu lại. Để không bị nháy: bắt cửa sổ ngay lúc
; Chrome vừa tạo (còn ẩn), đưa về đúng cỡ, giữ trong suốt tới khi menu báo đã chỉnh xong.
RevealWhenReady(id) {
    DetectHiddenWindows(true)
    SetWinDelay(-1)
    ; Tạm để giữa màn hình chính, bề ngang như background.js; menu.js sẽ đưa về chỗ đã nhớ
    width := Round(480 * A_ScreenDPI / 96)
    height := Round(420 * A_ScreenDPI / 96)
    MonitorGetWorkArea(MonitorGetPrimary(), &left, &top, &right, &bottom)
    x := left + (right - left - width) // 2
    y := top + (bottom - top - height) // 2
    hwnd := 0
    start := A_TickCount
    DllCall("winmm\timeBeginPeriod", "uint", 1)    ; để Sleep(1) đúng 1 ms
    try {
        ; Lúc mới tạo, tiêu đề cửa sổ là "<id>_/menu.html". FindWindow nhanh hơn WinExist nhiều, kịp trước khi cửa sổ hiện
        while !hwnd && A_TickCount - start < 4000 {
            hwnd := DllCall("FindWindow", "str", "Chrome_WidgetWin_1", "str", id "_/menu.html", "ptr")
                 || DllCall("FindWindow", "str", "Chrome_WidgetWin_1", "str", "Tab Media Menu", "ptr")
            if !hwnd
                Sleep(1)
        }
        if !hwnd
            return false
        WinSetTransparent(0, hwnd)
        WinMove(x, y, width, height, hwnd)
        ; menu.js thêm " ·" vào tiêu đề khi đã đúng cỡ và chỗ. Chờ lâu quá thì cứ hiện
        while WinGetTitle(hwnd) != "Tab Media Menu ·" && A_TickCount - start < 1500
            Sleep(5)
        if !InStr(WinGetTitle(hwnd), "Tab Media Menu")
            return false
        WinActivate(hwnd)
        return true
    } finally {
        DllCall("winmm\timeEndPeriod", "uint", 1)
        if hwnd
            try WinSetTransparent("Off", hwnd)
    }
}

FindMenuProfile(id) {
    root := EnvGet("LOCALAPPDATA") "\Google\Chrome\User Data"
    Loop Files root "\*", "D"
        for name in ["Secure Preferences", "Preferences"] {
            file := A_LoopFileFullPath "\" name
            if FileExist(file) && InStr(FileRead(file, "UTF-8"), '"' id '":{')
                return A_LoopFileName
        }
    return ""
}
