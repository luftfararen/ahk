g_has_type_analyzer_impl := true

/**
 * タイピングログ（トリグラム頻度、打鍵間隔など）を記録・集計・保存するクラスです。
 */
class TypeAnalyzerImpl {
    /**
     * 各キー配列ログアイテムの統計情報を保持する構造体クラス。
     */
    class TAItem {
        count := 0
        count_d := 0
        duration12 := 0
        duration13 := 0
    }
    static IDLE_TIMEOUT := 3000     ; 3秒以上の打鍵間隔で履歴リセット
    static AUTOSAVE_INTERVAL := 300000 ; 5分ごとに自動保存
    static MAX_DURATION := 1000      ; 1秒以上の打鍵間隔は無効値として扱う
    static log_file := A_ScriptDir . "\log.txt"
    static is_logging_enabled := false
    static stats := Map()     ; 段階3: フル辞書 (長期保存用)
    static stats_mid := Map() ; 段階2: 中間辞書 (集計用)
    static stats_short := []  ; 段階1: リスト (事前確保バッファ)
    static stats_short_idx := 0 ; 現在の書き込み位置
    static stats_short_max := 1000 ; バッファの最大容量
    static hist_1 := "", hist_2 := "", hist_3 := ""
    static tick_1 := 0, tick_2 := 0, tick_3 := 0
    static last_key_time := 0
    static max_log := 5000
    static last_save_time := A_TickCount
    static total_log_time := 0
    static total_log_time2 := 0
    static freq := 0
    static MAX_LOG_TIME_MS := 50       ; 処理遅延判定閾値 (ms)
    static PAUSE_RECOVERY_MS := 3000   ; 遅延一時停止からの自動復帰試行間隔 (ms)
    static PAUSE_MAX_SKIPS := 20       ; 遅延一時停止からの最大スキップ打鍵数
    static is_warning_shown := false   ; 警告表示中フラグ
    static pause_time := 0             ; 一時停止開始時刻 (TickCount)
    static skip_count := 0             ; 一時停止中のスキップ回数
    static stroke_count := 0           ; 最大処理時間リセット用打鍵カウンタ
    /**
     * 設定ファイル (config.ini) からロギングおよびインジケータ設定を読み込みます。
     */
    static LoadConfig() {
        this.freq := QueryFrequency()
        try {
            val := ReadConfig("Settings", "LogEnabled", "0")
            TypeAnalyzer.is_logging_enabled := (val == "1")
        } catch {
            TypeAnalyzer.is_logging_enabled := false
        }
        try {
            TypeAnalyzer.max_log := Integer(ReadConfig("Settings", "MaxLog", "5000"))
        } catch {
            TypeAnalyzer.max_log := 2000
        }
    }
    /**
     * 現在のロギング設定を設定ファイル (config.ini) に書き込み保存します。
     */
    static SaveConfig() {
        try {
            WriteConfig(TypeAnalyzer.is_logging_enabled ? "1" : "0", "Settings", "LogEnabled")
            WriteConfig(String(TypeAnalyzer.max_log), "Settings", "MaxLog")
        } catch {
        }
    }
    /**
     * 高精度パフォーマンスカウンタの周波数を取得します。
     * @returns {Integer} カウンタ周波数 (Hz)
     */
    static _GetFreq() {
        if this.freq > 0
            return this.freq
        global g_freq
        if IsSet(g_freq) && g_freq > 0 {
            this.freq := g_freq
            return this.freq
        }
        this.freq := QueryFrequency()
        return this.freq
    }
    /**
     * 直近の打鍵履歴（3文字トリグラム追跡バッファ）をリセットします。
     */
    static ResetHistory() {
        this.hist_1 := "", this.hist_2 := "", this.hist_3 := ""
        this.tick_1 := 0, this.tick_2 := 0, this.tick_3 := 0
    }
    /**
     * キーロギングの有効/無効を切り替えます。
     */
    static ToggleLogging() {
        this.is_logging_enabled := !this.is_logging_enabled
        TypeAnalyzer.SaveConfig()
        ShowOSD("TypeAnalyzer: " . (this.is_logging_enabled ? "ON" : "OFF"))
    }
    /**
     * ログファイル (log.txt) から打鍵統計情報を読み込み、メモリ上に復元します。
     */
    static Load() {

        ; ログバッファを事前確保し、オブジェクトを再利用可能にする
        this.stats_short := Array()
        this.stats_short.Capacity := this.stats_short_max
        loop this.stats_short_max {
            this.stats_short.Push({ c: "", t: 0 })
        }
        this.stats_short_idx := 0

        ; --- ウォームアップ ---
        ; 初回呼び出し時のオーバーヘッド（DLLロードや静的変数初期化）を排除する
        this.is_logging_enabled := true ; 一時的に有効化
        this.Log("warmup")
        this.ResetTotalLogTime()
        this.stats_short_idx := 0
        TypeAnalyzer.LoadConfig() ; 本来の設定に戻す

        if !FileExist(this.log_file)
            return

        try {
            content := FileRead(this.log_file)
            current_sec := ""
            for line in StrSplit(content, "`n", "`r") {
                line := Trim(line)
                if line = ""
                    continue
                if SubStr(line, 1, 1) = "[" && SubStr(line, -1) = "]" {
                    current_sec := SubStr(line, 2, StrLen(line) - 2)
                    if !this.stats.Has(current_sec)
                        this.stats[current_sec] := Map()
                } else if current_sec != "" {
                    pos := InStr(line, " : ", false, -1)
                    if pos {
                        seq := SubStr(line, 1, pos - 1)
                        valStr := SubStr(line, pos + 3)
                        vals := StrSplit(valStr, " ")

                        item := TypeAnalyzer.TAItem()
                        item.count := Integer(vals[1])
                        if vals.Length >= 4 {
                            item.count_d := Integer(vals[2])
                            item.duration12 := Integer(vals[3]) * item.count_d
                            item.duration13 := Integer(vals[4]) * item.count_d
                        } else if vals.Length >= 3 {
                            item.count_d := item.count
                            item.duration12 := Integer(vals[2]) * item.count_d
                            item.duration13 := Integer(vals[3]) * item.count_d
                        }
                        this.stats[current_sec][seq] := item
                    }
                }
            }
        } catch {
        }
    }
    /**
     * ログ統計の総件数が上限（max_log）を超えた場合、出現頻度を半減・不要キーを削除して圧縮します。
     */
    static _Compaction() {
        for layout, stats_map in this.stats {
            total := 0
            for seq, item in stats_map
                total += item.count

            ; マップ全体を舐め終わった後に判定する
            if total > this.max_log {
                keysToDel := []
                for seq, item in stats_map {
                    item.count //= 2
                    if item.count == 0 {
                        keysToDel.Push(seq)
                    }
                }
                for seq in keysToDel
                    stats_map.Delete(seq)
            }
        }
    }
    /**
     * レイアウトを切り替え、それまでのログの統合・圧縮を行います。
     * @param {String} section - 新しいレイアウトセクション名
     */
    static ChangeLayout(section) {
        this._MergeShortTerm()
        this._Consolidate()
        this._Compaction()
    }
    /**
     * 短期バッファ（stats_short）のログデータを解析し、中間辞書（stats_mid）に集計・統合します。
     */
    static _MergeShortTerm() {
        if this.stats_short_idx == 0 {
            return
        }
        ; リスト (stats_short) を 中間辞書 (stats_mid) に集計
        layout := KeyLayout.current_layout
        if !this.stats_mid.Has(layout)
            this.stats_mid[layout] := Map()
        stats_map := this.stats_mid[layout]
        def_save := char_from_sc_map.Default
        loop this.stats_short_idx {
            entry := this.stats_short[A_Index]
            char := entry.c
            tick := entry.t

            ; {Blind} や {sc033} のような括弧付き文字列のパース
            if InStr(char, "{") {
                if SubStr(char, 1, 7) = "{Blind}"
                    char := SubStr(char, 8) ; {Blind} を除去
                char := DispStr(char, false)
                if InStr(char, "{") { ; さらに括弧が含まれるか ({Enter} 等)
                    char := " "
                }
            }
            if char = ""
                continue

            if (tick - this.last_key_time >= this.IDLE_TIMEOUT) {
                this.ResetHistory()
            }
            this.last_key_time := tick

            this.hist_1 := this.hist_2
            this.hist_2 := this.hist_3
            this.hist_3 := char

            this.tick_1 := this.tick_2
            this.tick_2 := this.tick_3
            this.tick_3 := tick

            ; 履歴が3文字に満たない場合はスキップ
            if this.hist_1 == ""
                continue
            if this.hist_1 == " "
                continue
            if this.hist_2 == " "
                continue

            seq := this.hist_1 . " " . this.hist_2 . " " . this.hist_3
            if !stats_map.Has(seq)
                stats_map[seq] := TypeAnalyzerImpl.TAItem()

            item := stats_map[seq]
            item.count += 1
            t := this.tick_3 - this.tick_1
            if t < this.MAX_DURATION {
                item.count_d += 1
                item.duration12 += (this.tick_2 - this.tick_1)
                item.duration13 += t
            }
        }
        char_from_sc_map.Default := def_save

        this.total_log_time2 := Max(this.total_log_time2, this.total_log_time)
        this.total_log_time := 0
        this.stats_short_idx := 0
    }
    /**
     * 中間辞書からフル辞書へデータを統合（Consolidate）します。
     */
    static _Consolidate() {
        if this.stats_mid.Count == 0
            return

        for layout, mid_map in this.stats_mid {
            if !this.stats.Has(layout)
                this.stats[layout] := Map()
            full_map := this.stats[layout]

            for seq, mid_item in mid_map {
                if !full_map.Has(seq)
                    full_map[seq] := TypeAnalyzerImpl.TAItem()
                full_item := full_map[seq]

                full_item.count += mid_item.count
                full_item.count_d += mid_item.count_d
                full_item.duration12 += mid_item.duration12
                full_item.duration13 += mid_item.duration13
            }
        }
        this.stats_mid := Map()
    }
    /**
     * キーロガーの最大処理時間を更新・リセットして一時的な遅延スパイクから復帰可能にします。
     */
    static ResetTotalLogTime() {
        if this.total_log_time > 0 {
            this.total_log_time2 := Max(this.total_log_time2, this.total_log_time)
            this.total_log_time := 0
        }
        this.pause_time := 0
        this.skip_count := 0
        this.is_warning_shown := false
    }
    /**
     * 指定されたアイドル時間に基づき、必要に応じてログデータを自動保存します。
     * @param {Integer} time - アイドル時間 (ms)
     */
    static SaveIfIdle(time) {
        Critical()
        ; アイドル時に遅延スパイク状態をリセットし、復帰可能にする
        if this.total_log_time > 0 || this.pause_time > 0 {
            this.ResetTotalLogTime()
        }

        if (time < 20000) {
            Critical("Off")
            return
        }
        if this.stats_short_idx == 0 {
            Critical("Off")
            return
        }

        ; 前回saveから指定時間経っていたら保存
        if (A_TickCount - this.last_save_time >= this.AUTOSAVE_INTERVAL && time >= 60000) {
            Critical("Off")
            this.Save()
            return
        }

        this._MergeShortTerm()
        Critical("Off")
    }
    /**
     * 現在の統計情報をファイルに書き込みます。
     * @param {Boolean} [sync=false] - 同期的に保存するかどうか
     */
    static Save(sync := false) {
        Critical()
        this._MergeShortTerm()
        this._Consolidate()
        Critical("Off")

        if this.stats.Count == 0
            return

        if sync {
            this._SaveAsync()
        } else {
            SetTimer(ObjBindMethod(this, "_SaveAsync"), -1)
        }
    }
    /**
     * 統計情報を非同期的にファイルに書き込みます。
     */
    static _SaveAsync() {
        this._Compaction()

        output := ""
        if (this.freq > 0) {
            max_us := (this.total_log_time2 * 1000000) / this.freq
            output .= Format("; Max Log Time: {:.3f} us `r`n`r`n", max_us)
        }

        for layout, stats_map in this.stats {
            output .= "[" . layout . "]`r`n"

            sortStr := ""
            for seq, item in stats_map {
                ; 頻度降順（カウントの反転値を0埋め10桁）とシーケンス（昇順）を連結してソート用文字列を作成
                sortStr .= Format("{:010}|{}", 9999999999 - item.count, seq) . "`n"
            }

            if sortStr != "" {
                sortStr := SubStr(sortStr, 1, -1) ; 末尾の改行を削除
                sortedStr := Sort(sortStr, "D`n") ; 昇順ソート（反転値が小さい＝元のカウントが大きい順になる）

                for line in StrSplit(sortedStr, "`n") {
                    if line = ""
                        continue
                    pos := InStr(line, "|")
                    if pos {
                        invCount := Integer(SubStr(line, 1, pos - 1))
                        count := 9999999999 - invCount
                        seq := SubStr(line, pos + 1)
                        item := stats_map[seq]
                        avg12 := item.count_d > 0 ? (item.duration12 // item.count_d) : 0
                        avg13 := item.count_d > 0 ? (item.duration13 // item.count_d) : 0
                        output .= seq . " : " . item.count . " " . item.count_d . " " . avg12 . " " . avg13 .
                            "`r`n"
                    }
                }
            }
            output .= "`r`n"
        }
        try {
            f := FileOpen(this.log_file, "w", "UTF-8")
            f.Write(output)
            f.Close()
        } catch {
        }
        this.last_save_time := A_TickCount
    }
    /**
     * 入力された文字をロガーに記録します。
     * @param {String} char - 記録対象の文字
     */
    static Log(char) {
        if !this.is_logging_enabled
            return
        if WinActive("ahk_group RemoteDesktops")
            return

        ; --- パフォーマンス保護と自動復帰ロジック ---
        freq := this._GetFreq()
        last_ms := freq > 0 ? (this.total_log_time * 1000.0) / freq : 0

        if (last_ms > this.MAX_LOG_TIME_MS) {
            now := A_TickCount
            ; 自動復帰判定: 一定時間経過(PAUSE_RECOVERY_MS) または 一定打鍵スキップ(PAUSE_MAX_SKIPS)
            if (this.pause_time > 0 && (now - this.pause_time >= this.PAUSE_RECOVERY_MS || this.skip_count >= this.PAUSE_MAX_SKIPS
            )) {
                ; 負荷低下のプローブ（テスト再開）のためにリセット
                this.ResetTotalLogTime()
            } else {
                if (!this.is_warning_shown) {
                    ToolTip("TypeAnalyzer: 処理遅延のため記録を一時停止")
                    SetTimer(() => ToolTip(), -3000)
                    this.is_warning_shown := true
                    this.pause_time := now
                    this.skip_count := 0
                    ; タイマーでも自動復帰を予約
                    SetTimer(ObjBindMethod(this, "ResetTotalLogTime"), -this.PAUSE_RECOVERY_MS)
                }
                this.skip_count += 1
                return ; パフォーマンス保護のため早期リターン
            }
        }

        if char = ""
            return
        if !ImeState.IsOn()
            return
        start_qpc := QueryCounter()
        if this.stats_short_idx < this.stats_short_max {
            this.stats_short_idx += 1
            entry := this.stats_short[this.stats_short_idx]
            entry.c := char
            entry.t := A_TickCount
        } else {
            return
        }
        end_qpc := QueryCounter()
        time_qpc := end_qpc - start_qpc
        this.total_log_time := Max(time_qpc, this.total_log_time)

        ; 定期的に最大処理時間をリセットし、単発スパイクによる永続的な遅延判定を防止
        this.stroke_count += 1
        if (this.stroke_count >= 100) {
            this.stroke_count := 0
            this.ResetTotalLogTime()
        }
    }
} ;class TypeAnalyzer
