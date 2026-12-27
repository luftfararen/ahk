#Requires AutoHotkey v2.0

; クリップボード履歴 (TextInputHost.exe) や PowerToys Advanced Paste などの
; 外部アプリからの貼り付け (Ctrl+V 等) がスクリプトのリマップ (*v) に横取りされないようパススルー
#HotIf !WinActive("ahk_group RemoteDesktops")
~^v:: {
}
#HotIf

; ============================================================================
; ホットキー定義（レイヤー）
; ============================================================================
;*** レイヤー（システム/アプリ制御） ***
#HotIf Layers.State(L_NAVI_CTRL)

sc029:: Send(C_EISU) ; Zen/Han -> Eisu
*Enter:: enter.SendLayerKey(L_NAVI_CTRL) ; Enter -> Ctrl+Enter

Esc:: {
    TypeAnalyzer.Save(true)
    SaveConfig()
    Reload()
}

q::#!space ; Win+Alt+Space
*e:: Send(B_ESC) ; Esc
r::+F3 ; Shift+F3
*s:: Send("{Blind}^s") ;
*d:: Send("{Blind}^{Space}") ; Ctrl+Space (IME toggle, etc.)
*f:: Send(B_TAB) ; Tab
g:: Send("^f") ; Find
; --- M1 保持中の IME 切り替え ---
F14:: ToggleImeState() ; F14/Enter
sc079:: ToggleImeState() ; Convert
;space:: ToggleImeState()
#f:: ToggleForceImeModeOn() ;Toggle Force IME Mode ON
#p:: OpenConfigEditor()
; --- レイアウト切り替え ---
#r:: ChangeFMIX14_FMIX14R_Layout()
#t:: ChangeTF_Minato_Layout()
#j:: ChangeTF2_1a_Minato_Layout()
#x:: ChangeTF2_1_Minato_Layout()
#s:: ChangeSTREAM1_5_Layout()
#m:: ChangeFMIX13f_Minato_Layout()
#q:: ChangeQwertyLayout()
#o:: ChangeOonishiLayout()
#c:: ChangeColemakLayout()
#0:: ShowLayoutList()
#sc033:: IMEIndicator.CycleImeIndicatorMode()
sc033:: IMEIndicator.CycleImeIndicatorMode()
#.:: TypeAnalyzer.ToggleLogging()
#h:: ShowHelp()

; --- マウス速度 ---
#up:: MouseSpeed.IncSpeed() ; Win+Up
#down:: MouseSpeed.DecSpeed() ; Win+Down
#HotIf

RegisterNaviCtrlNumberHotkeys() {
    HotIf((*) => Layers.State(L_NAVI_CTRL))
    loop 10 {
        slot := A_Index - 1
        Hotkey("^#" . slot, ((n, *) => LoadLayoutFromIni(n)).Bind(slot))
    }
    loop 9 {
        word_index := A_Index
        Hotkey("#" . word_index, ((n, *) => RegistWords.Send(n)).Bind(word_index))
    }
    HotIf()
}
RegisterNaviCtrlNumberHotkeys()

; ============================================================================
; グローバルホットキー (RKey / LKey バインド)
; ============================================================================
; これらのホットキーはレイヤーが押されていない時にアクティブになります。
; それぞれの RKey/LKey オブジェクトの Down() と Up() メソッドを呼び出し、
; リマップ、モディファイアのパススルー、および長押しのロジックを処理します。
RegisterRemapHotkeys() {
    global k1, k2, k3, k4, k5, k6, k7, k8, k9, k0, minus, hat, yen
    global q, w, e, r, t, y, u, i, o, p, at, openbracket
    global a, s, d, f, g, h, j, k, l, semicolon, colon, closebracket
    global z, x, c, v, b, n, m, comma, period, slash, backslash
    global enter, up, down, left, right, space, tab, f13, f14, conv, noconv

    HotIf (*) => !WinActive("ahk_group IgnoreWindows")
    for obj in [
        k1, k2, k3, k4, k5, k6, k7, k8, k9, k0, minus, hat, yen,
        q, w, e, r, t, y, u, i, o, p, at, openbracket,
        a, s, d, f, g, h, j, k, l, semicolon, colon, closebracket,
        z, x, c, v, b, n, m, comma, period, slash, backslash,
        enter, up, down, left, right, space, tab, f13, f14, conv, noconv
    ] {
        Hotkey("*" . obj.org_key_raw, ((target, *) => target.Down()).Bind(obj))
        Hotkey("*" . obj.org_key_raw . " up", ((target, *) => target.Up()).Bind(obj))
    }
    HotIf()
}
RegisterRemapHotkeys()

#HotIf !WinActive("ahk_group IgnoreWindows")
; ============================================================================
; その他のグローバルホットキー
; ============================================================================
+F15:: Send("{NumLock}") ; Shift+F15 で NumLock を送信
>+Up::_ ; RShift+Up -> _
; CapsLock 状態の修正
^+F13:: Send("+{CapsLock}")
; 標準 IME 切り替え (全角/半角キー)
+sc029:: Send(C_EISU) ; Shift + 全角/半角 -> 英数
sc029:: ToggleImeState() ; 全角/半角 -> IME 切り替え
#HotIf