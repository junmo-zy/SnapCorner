import Foundation

// MARK: - Language

enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case system
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en
    case ja
    case ko
    case fr
    case de
    case es

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return LM.t("LANG_SYSTEM", "Follow system")
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .fr: return "Français"
        case .de: return "Deutsch"
        case .es: return "Español"
        }
    }

    /// Index into the eight translation columns of L10nTable.
    var column: Int? {
        switch self {
        case .system: return nil
        case .zhHans: return 0
        case .zhHant: return 1
        case .en: return 2
        case .ja: return 3
        case .ko: return 4
        case .fr: return 5
        case .de: return 6
        case .es: return 7
        }
    }
}

enum L {
    static var language: AppLanguage = .system

    static var effective: AppLanguage {
        if language != .system { return language }
        let preferred = Locale.preferredLanguages.first ?? "en"
        if preferred.hasPrefix("zh-Hant") || preferred.hasPrefix("zh-TW") || preferred.hasPrefix("zh-HK") {
            return .zhHant
        }
        if preferred.hasPrefix("zh") { return .zhHans }
        if preferred.hasPrefix("ja") { return .ja }
        if preferred.hasPrefix("ko") { return .ko }
        if preferred.hasPrefix("fr") { return .fr }
        if preferred.hasPrefix("de") { return .de }
        if preferred.hasPrefix("es") { return .es }
        return .en
    }

    static func t(_ key: String, _ args: CVarArg...) -> String {
        let column = effective.column ?? 2
        guard let values = L10nTable.table[key], values.count > column else { return key }
        var string = values[column]
        if string.isEmpty, values.count > 2 { string = values[2] }
        string = string.replacingOccurrences(of: "sniplite", with: "SnapCorner")
        if args.isEmpty { return string }
        string = string.replacingOccurrences(of: "%s", with: "%@")
        return String(format: string, arguments: args)
    }

    /// A shortcut label written with Windows conventions, made natural on macOS.
    static func shortcut(_ text: String) -> String {
        text
            .replacingOccurrences(of: "Ctrl+Shift+", with: "⇧⌘")
            .replacingOccurrences(of: "Ctrl+", with: "⌘")
            .replacingOccurrences(of: "Shift+", with: "⇧")
            .replacingOccurrences(of: "Alt+", with: "⌥")
            .replacingOccurrences(of: "Ctrl", with: "⌃")
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

// Extra strings used only by this macOS port.
enum LM {
    static func t(_ key: String, _ fallback: String) -> String {
        let column = L.effective.column ?? 2
        guard let values = ExtraStrings.table[key], values.count > column else { return fallback }
        let value = values[column]
        return value.isEmpty ? fallback : value
    }

    static func tf(_ key: String, _ fallback: String, _ args: CVarArg...) -> String {
        let value = t(key, fallback).replacingOccurrences(of: "%s", with: "%@")
        return String(format: value, arguments: args)
    }
}

enum ExtraStrings {
    static let table: [String: [String]] = [
        "HISTORY": ["截图历史", "截圖歷史", "Capture history", "撮影履歴", "캡처 기록", "Historique des captures", "Aufnahmeverlauf", "Historial de capturas"],
        "REPEAT_REGION": ["截取上次区域", "截取上次區域", "Capture last region", "前回の範囲を撮影", "마지막 영역 캡처", "Capturer la dernière zone", "Letzten Bereich aufnehmen", "Capturar la última región"],
        "REGION_MISSING": ["上次选区所在的显示器或布局已变化，请重新框选。", "上次選區所在的顯示器或佈局已變更，請重新框選。", "The previous display or layout has changed. Select a new region.", "画面構成が変わりました。範囲を選び直してください。", "디스플레이 구성이 변경되었습니다. 영역을 다시 선택하세요.", "La disposition des écrans a changé. Sélectionnez une nouvelle zone.", "Die Anzeigeanordnung hat sich geändert. Bitte einen neuen Bereich auswählen.", "La disposición de las pantallas ha cambiado. Selecciona otra región."],
        "HOTKEY_BUSY": ["快捷键已被占用或不可用，请重新录入。", "快速鍵已被佔用或無法使用，請重新設定。", "Unavailable. Choose another shortcut.", "使用できません。別のショートカットを設定してください。", "사용할 수 없습니다. 다른 단축키를 선택하세요.", "Indisponible. Choisissez un autre raccourci.", "Nicht verfügbar. Anderes Tastenkürzel wählen.", "No disponible. Elige otro atajo."],
        "KEEP_HISTORY": ["保留本地截图历史（最近 100 条）", "保留本機截圖歷史（最近 100 筆）", "Keep local capture history (latest 100)", "履歴をこのMacに保存（直近100件）", "로컬 캡처 기록 저장(최근 100개)", "Conserver les 100 dernières captures sur ce Mac", "Letzte 100 Aufnahmen lokal speichern", "Guardar las últimas 100 capturas en este Mac"],
        "EMPTY_HISTORY": ["暂无截图历史", "暫無截圖歷史", "No capture history yet", "撮影履歴はありません", "아직 캡처 기록이 없습니다", "Aucune capture dans l’historique", "Noch keine Aufnahmen", "Aún no hay capturas"],
        "DELETE_HISTORY": ["删除这条记录", "刪除這筆記錄", "Delete this entry", "この項目を削除", "이 기록 삭제", "Supprimer cette entrée", "Eintrag löschen", "Eliminar esta entrada"],
        "HISTORY_ERROR": ["无法保存截图历史", "無法儲存截圖歷史", "Could not save capture history", "撮影履歴を更新できませんでした", "캡처 기록을 갱신할 수 없습니다", "Impossible de mettre à jour l’historique", "Verlauf konnte nicht aktualisiert werden", "No se pudo actualizar el historial"],
        "MORE_MARKUP": ["更多标注工具", "更多標示工具", "More markup tools", "その他のマークアップツール", "추가 마크업 도구", "Autres outils d’annotation", "Weitere Markierungswerkzeuge", "Más herramientas de marcado"],
        "APP_NAME": ["SnapCorner", "SnapCorner", "SnapCorner", "SnapCorner", "SnapCorner", "SnapCorner", "SnapCorner", "SnapCorner"],
        "LANG_SYSTEM": ["跟随系统", "跟隨系統", "Follow system", "システムに従う", "시스템 설정", "Suivre le système", "Systemeinstellung", "Seguir el sistema"],
        "OK": ["好", "好", "OK", "OK", "확인", "OK", "OK", "Aceptar"],
        "CANCEL": ["取消", "取消", "Cancel", "キャンセル", "취소", "Annuler", "Abbrechen", "Cancelar"],
        "SAVE": ["保存", "儲存", "Save", "保存", "저장", "Enregistrer", "Speichern", "Guardar"],
        "COPY": ["复制", "複製", "Copy", "コピー", "복사", "Copier", "Kopieren", "Copiar"],
        "CLOSE": ["关闭", "關閉", "Close", "閉じる", "닫기", "Fermer", "Schließen", "Cerrar"],
        "DELETE": ["删除", "刪除", "Delete", "削除", "삭제", "Supprimer", "Löschen", "Eliminar"],
        "RESET": ["恢复默认", "還原預設值", "Reset", "既定に戻す", "기본값 복원", "Réinitialiser", "Zurücksetzen", "Restablecer"],
        "CHANGE": ["更改…", "變更…", "Change…", "変更…", "변경…", "Changer…", "Ändern…", "Cambiar…"],
        "OPEN": ["打开", "開啟", "Open", "開く", "열기", "Ouvrir", "Öffnen", "Abrir"],
        "DONE": ["完成", "完成", "Done", "完了", "완료", "Terminé", "Fertig", "Listo"],
        "START": ["开始", "開始", "Start", "開始", "시작", "Démarrer", "Starten", "Iniciar"],
        "STOP": ["停止", "停止", "Stop", "停止", "중지", "Arrêter", "Stoppen", "Detener"],
        "PAUSE": ["暂停", "暫停", "Pause", "一時停止", "일시정지", "Pause", "Pause", "Pausa"],
        "RESUME": ["继续", "繼續", "Resume", "再開", "재개", "Reprendre", "Fortsetzen", "Reanudar"],
        "DISCARD": ["放弃", "放棄", "Discard", "破棄", "버리기", "Abandonner", "Verwerfen", "Descartar"],
        "CANCELLED": ["已取消", "已取消", "Cancelled", "キャンセルしました", "취소됨", "Annulé", "Abgebrochen", "Cancelado"],
        "COPIED": ["已复制", "已複製", "Copied", "コピーしました", "복사됨", "Copié", "Kopiert", "Copiado"],
        "SAVED": ["已保存", "已儲存", "Saved", "保存しました", "저장됨", "Enregistré", "Gespeichert", "Guardado"],
        "FAILED": ["操作失败", "操作失敗", "Something went wrong", "失敗しました", "실패", "Échec", "Fehlgeschlagen", "Error"],
        "SCREEN_PERMISSION_TITLE": ["需要屏幕录制权限", "需要螢幕錄製權限", "Screen Recording permission needed", "画面収録の権限が必要です", "화면 기록 권한 필요", "Autorisation d’enregistrement de l’écran requise", "Bildschirmaufnahme-Berechtigung nötig", "Se necesita permiso de grabación de pantalla"],
        "SCREEN_PERMISSION_BODY": ["请在“系统设置 → 隐私与安全性 → 屏幕录制”中允许 SnapCorner，然后重新启动它。", "請在「系統設定 → 隱私權與安全性 → 螢幕錄製」中允許 SnapCorner，然後重新啟動它。", "Allow SnapCorner in System Settings → Privacy & Security → Screen Recording, then restart it.", "システム設定 → プライバシーとセキュリティ → 画面収録 で SnapCorner を許可し、再起動してください。", "시스템 설정 → 개인정보 보호 및 보안 → 화면 기록에서 SnapCorner를 허용한 뒤 다시 실행하세요.", "Autorisez SnapCorner dans Réglages Système → Confidentialité et sécurité → Enregistrement de l’écran, puis relancez-le.", "Erlauben Sie SnapCorner in Systemeinstellungen → Datenschutz & Sicherheit → Bildschirmaufnahme und starten Sie es neu.", "Permite SnapCorner en Ajustes del Sistema → Privacidad y seguridad → Grabación de pantalla y reinícialo."],
        "OPEN_SETTINGS": ["打开系统设置", "開啟系統設定", "Open System Settings", "システム設定を開く", "시스템 설정 열기", "Ouvrir Réglages Système", "Systemeinstellungen öffnen", "Abrir Ajustes del Sistema"],
        "ACCESSIBILITY_PERMISSION": ["识别界面元素需要辅助功能权限。窗口识别仍可使用。", "辨識介面元素需要輔助使用權限。視窗辨識仍可使用。", "Recognizing UI elements needs Accessibility permission. Window detection still works.", "UI 要素の認識にはアクセシビリティ権限が必要です。ウィンドウ検出は利用できます。", "UI 요소 인식에는 손쉬운 사용 권한이 필요합니다. 창 감지는 계속 작동합니다.", "La reconnaissance des éléments d’interface nécessite l’autorisation Accessibilité. La détection de fenêtres fonctionne toujours.", "Für UI-Elemente wird die Bedienungshilfen-Berechtigung benötigt. Fenstererkennung funktioniert weiterhin.", "Reconocer elementos de interfaz requiere permiso de Accesibilidad. La detección de ventanas sigue funcionando."],
        "CAPTURE_AND_COPY": ["截屏并复制", "截圖並複製", "Capture and copy", "キャプチャしてコピー", "캡처 후 복사", "Capturer et copier", "Aufnehmen und kopieren", "Capturar y copiar"],
        "QUICK_CAPTURE": ["快速截屏", "快速截圖", "Quick capture", "クイック撮影", "빠른 캡처", "Capture rapide", "Schnellaufnahme", "Captura rápida"],
        "PIN_CLIPBOARD": ["贴图剪贴板", "貼圖剪貼簿", "Pin clipboard", "クリップボードをピン留め", "클립보드 고정", "Épingler le presse-papiers", "Zwischenablage anheften", "Fijar portapapeles"],
        "TOGGLE_PINS": ["隐藏/显示所有贴图", "隱藏/顯示所有貼圖", "Hide/show pins", "ピンの表示切替", "고정 표시/숨김", "Masquer/afficher les images", "Pins ein-/ausblenden", "Ocultar/mostrar fijados"],
        "PICK_COLOR": ["取色器", "取色器", "Color picker", "スポイト", "색상 추출", "Pipette", "Farbpipette", "Cuentagotas"],
        "SETTINGS": ["设置…", "設定…", "Settings…", "設定…", "설정…", "Réglages…", "Einstellungen…", "Ajustes…"],
        "ABOUT": ["关于 SnapCorner", "關於 SnapCorner", "About SnapCorner", "SnapCorner について", "SnapCorner 정보", "À propos de SnapCorner", "Über SnapCorner", "Acerca de SnapCorner"],
        "QUIT": ["退出 SnapCorner", "結束 SnapCorner", "Quit SnapCorner", "SnapCorner を終了", "SnapCorner 종료", "Quitter SnapCorner", "SnapCorner beenden", "Salir de SnapCorner"],
        "CHECK_UPDATES": ["检查更新…", "檢查更新…", "Check for updates…", "アップデートを確認…", "업데이트 확인…", "Rechercher les mises à jour…", "Nach Updates suchen…", "Buscar actualizaciones…"],
        "SELECT_REGION": ["选择截取区域", "選擇截取區域", "Select an area", "範囲を選択", "영역 선택", "Sélectionnez une zone", "Bereich auswählen", "Selecciona un área"],
        "NO_PIN_IMAGE": ["剪贴板里没有图片。", "剪貼簿裡沒有圖片。", "There is no image on the clipboard.", "クリップボードに画像がありません。", "클립보드에 이미지가 없습니다.", "Le presse-papiers ne contient pas d’image.", "Die Zwischenablage enthält kein Bild.", "No hay ninguna imagen en el portapapeles."],
        "OCR_EMPTY": ["没有识别到文字。", "沒有辨識到文字。", "No text was found.", "テキストが見つかりませんでした。", "텍스트를 찾지 못했습니다.", "Aucun texte trouvé.", "Kein Text gefunden.", "No se encontró texto."],
        "RECOGNIZE_TEXT": ["识别文字", "辨識文字", "Recognize text", "テキストを認識", "텍스트 인식", "Reconnaître le texte", "Text erkennen", "Reconocer texto"],
        "COPY_TEXT": ["复制文字", "複製文字", "Copy text", "テキストをコピー", "텍스트 복사", "Copier le texte", "Text kopieren", "Copiar texto"],
        "LONG_CAPTURE": ["长截图", "長截圖", "Scrolling capture", "スクロールキャプチャ", "스크롤 캡처", "Capture défilante", "Scrollaufnahme", "Captura con desplazamiento"],
        "RECORD": ["录屏", "螢幕錄影", "Record", "画面録画", "화면 녹화", "Enregistrer l’écran", "Bildschirm aufnehmen", "Grabar pantalla"],
        "RECORD_GIF": ["录制 GIF", "錄製 GIF", "Record GIF", "GIF 録画", "GIF 녹화", "Enregistrer en GIF", "GIF aufnehmen", "Grabar GIF"],
        "PIN_TO_SCREEN": ["贴到屏幕", "貼到螢幕", "Pin to screen", "画面にピン留め", "화면에 고정", "Épingler à l’écran", "Anheften", "Fijar en pantalla"],
        "MORE_ACTIONS": ["更多操作", "更多操作", "More actions", "その他の操作", "추가 작업", "Autres actions", "Weitere Aktionen", "Más acciones"],
        "RECT_INPUT": ["输入位置和大小", "輸入位置和大小", "Position and size", "位置とサイズ", "위치 및 크기", "Position et taille", "Position und Größe", "Posición y tamaño"],
        "TOOL_RECT": ["矩形", "矩形", "Rectangle", "四角形", "사각형", "Rectangle", "Rechteck", "Rectángulo"],
        "TOOL_ELLIPSE": ["椭圆", "橢圓", "Ellipse", "楕円", "타원", "Ellipse", "Ellipse", "Elipse"],
        "TOOL_LINE": ["直线", "直線", "Line", "直線", "직선", "Ligne", "Linie", "Línea"],
        "TOOL_ARROW": ["箭头", "箭頭", "Arrow", "矢印", "화살표", "Flèche", "Pfeil", "Flecha"],
        "TOOL_PEN": ["画笔", "畫筆", "Pen", "ペン", "펜", "Crayon", "Stift", "Lápiz"],
        "TOOL_MARKER": ["记号笔", "螢光筆", "Marker", "マーカー", "형광펜", "Surligneur", "Textmarker", "Resaltador"],
        "TOOL_MOSAIC": ["马赛克", "馬賽克", "Mosaic", "モザイク", "모자이크", "Mosaïque", "Verpixeln", "Mosaico"],
        "TOOL_TEXT": ["文字", "文字", "Text", "テキスト", "텍스트", "Texte", "Text", "Texto"],
        "TOOL_NUMBER": ["序号", "序號", "Number", "番号", "번호", "Numéro", "Nummer", "Número"],
        "TOOL_SPOT": ["聚光灯", "聚光燈", "Spotlight", "スポットライト", "스포트라이트", "Projecteur", "Spotlight", "Foco"],
        "TOOL_LENS": ["放大镜", "放大鏡", "Magnifier", "拡大鏡", "돋보기", "Loupe", "Lupe", "Lupa"],
        "UNDO": ["撤销", "復原", "Undo", "元に戻す", "실행 취소", "Annuler", "Rückgängig", "Deshacer"],
        "REDO": ["重做", "重做", "Redo", "やり直し", "다시 실행", "Rétablir", "Wiederholen", "Rehacer"],
        "OUTLINE": ["描边", "描邊", "Outline", "枠線", "윤곽선", "Contour", "Kontur", "Contorno"],
        "FILL": ["填充", "填滿", "Fill", "塗りつぶし", "채우기", "Remplir", "Füllen", "Relleno"],
        "THIN": ["细", "細", "Thin", "細い", "가늘게", "Fin", "Dünn", "Fino"],
        "MEDIUM": ["中", "中", "Medium", "普通", "보통", "Moyen", "Mittel", "Medio"],
        "THICK": ["粗", "粗", "Thick", "太い", "굵게", "Épais", "Dick", "Grueso"],
        "SOLID": ["实线", "實線", "Solid", "実線", "실선", "Trait plein", "Durchgezogen", "Sólida"],
        "DASHED": ["虚线", "虛線", "Dashed", "破線", "파선", "Pointillés", "Gestrichelt", "Discontinua"],
        "ARROW_END": ["单向箭头", "單向箭頭", "One arrow", "片側矢印", "한쪽 화살표", "Une flèche", "Ein Pfeil", "Una flecha"],
        "ARROW_BOTH": ["双向箭头", "雙向箭頭", "Two arrows", "両側矢印", "양쪽 화살표", "Deux flèches", "Zwei Pfeile", "Dos flechas"],
        "BRING_FRONT": ["置于顶层", "移到最上層", "Bring to front", "最前面へ", "맨 앞으로", "Au premier plan", "Nach vorne", "Traer al frente"],
        "SEND_BACK": ["置于底层", "移到最下層", "Send to back", "最背面へ", "맨 뒤로", "À l’arrière-plan", "Nach hinten", "Enviar al fondo"],
        "PIN_MENU_COPY": ["复制", "複製", "Copy", "コピー", "복사", "Copier", "Kopieren", "Copiar"],
        "PIN_MENU_SAVE": ["另存为…", "另存新檔…", "Save as…", "名前を付けて保存…", "다른 이름으로 저장…", "Enregistrer sous…", "Sichern unter…", "Guardar como…"],
        "PIN_MENU_EDIT": ["编辑图片", "編輯圖片", "Edit image", "画像を編集", "이미지 편집", "Modifier l’image", "Bild bearbeiten", "Editar imagen"],
        "PIN_MENU_ORIGINAL": ["恢复原始大小", "原始大小", "Original size", "元のサイズ", "원래 크기", "Taille d’origine", "Originalgröße", "Tamaño original"],
        "PIN_MENU_TOP": ["置顶这个贴图", "置頂這張貼圖", "This pin on top", "このピンを手前に", "이 고정 이미지를 위에", "Cette image au premier plan", "Diesen Pin nach vorne", "Este fijado al frente"],
        "PIN_MENU_TOP_ALL": ["贴图默认置顶", "貼圖預設置頂", "Keep pins on top by default", "ピンを既定で手前に", "고정 이미지를 기본으로 위에", "Toujours au premier plan", "Pins standardmäßig oben", "Fijados siempre al frente"],
        "PIN_MENU_CLOSE": ["关闭", "關閉", "Close", "閉じる", "닫기", "Fermer", "Schließen", "Cerrar"],
        "PIN_MENU_CLOSE_ALL": ["关闭所有贴图", "關閉所有貼圖", "Close all pins", "すべてのピンを閉じる", "모든 고정 닫기", "Fermer toutes les images", "Alle Pins schließen", "Cerrar todos los fijados"],
        "PIN_MENU_SETTINGS": ["设置…", "設定…", "Settings…", "設定…", "설정…", "Réglages…", "Einstellungen…", "Ajustes…"],
        "OCR_TITLE": ["文字识别", "文字辨識", "Recognize text", "テキスト認識", "텍스트 인식", "Reconnaissance de texte", "Texterkennung", "Reconocimiento de texto"],
        "OCR_TEXT_TAB": ["文字", "文字", "Text", "テキスト", "텍스트", "Texte", "Text", "Texto"],
        "OCR_TABLE_TAB": ["表格", "表格", "Table", "表", "표", "Tableau", "Tabelle", "Tabla"],
        "OCR_MARKDOWN": ["Markdown", "Markdown", "Markdown", "Markdown", "Markdown", "Markdown", "Markdown", "Markdown"],
        "OCR_COPY_ALL": ["全部复制", "全部複製", "Copy all", "すべてコピー", "전체 복사", "Tout copier", "Alles kopieren", "Copiar todo"],
        "OCR_RECOGNIZING": ["正在识别…", "正在辨識…", "Recognizing…", "認識中…", "인식 중…", "Reconnaissance…", "Erkennung…", "Reconociendo…"],
        "LONG_TITLE": ["长截图", "長截圖", "Scrolling capture", "スクロールキャプチャ", "스크롤 캡처", "Capture défilante", "Scrollaufnahme", "Captura con desplazamiento"],
        "LONG_STATUS": ["正在拼接… 点击暂停", "正在拼接… 點擊暫停", "Stitching… click to pause", "結合中… クリックで一時停止", "결합 중… 클릭하여 일시정지", "Assemblage… cliquez pour pause", "Zusammensetzen… Klick pausiert", "Uniendo… clic para pausar"],
        "LONG_DONE": ["长截图完成", "長截圖完成", "Scrolling capture ready", "スクロールキャプチャ完了", "스크롤 캡처 완료", "Capture défilante prête", "Scrollaufnahme fertig", "Captura lista"],
        "LONG_HINT": ["按 Enter 复制，Esc 取消，也可以保存、贴图或识别文字。", "按 Enter 複製，Esc 取消，也可以儲存、貼圖或辨識文字。", "Enter copies, Esc cancels; you can also save, pin or read the text.", "Enter でコピー、Esc でキャンセル。保存・ピン留め・文字認識もできます。", "Enter 복사, Esc 취소. 저장, 고정, 텍스트 인식도 가능합니다.", "Entrée copie, Échap annule. Vous pouvez aussi enregistrer, épingler ou lire le texte.", "Eingabe kopiert, Esc bricht ab. Speichern, anheften oder Text erkennen ist ebenfalls möglich.", "Intro copia, Esc cancela. También puedes guardar, fijar o leer el texto."],
        "REC_SETTINGS": ["录制格式", "錄影格式", "Recording format", "録画形式", "녹화 형식", "Format vidéo", "Videoformat", "Formato de vídeo"],
        "REC_FORMAT_MP4": ["MP4（H.264）", "MP4（H.264）", "MP4 (H.264)", "MP4（H.264）", "MP4(H.264)", "MP4 (H.264)", "MP4 (H.264)", "MP4 (H.264)"],
        "REC_FORMAT_GIF": ["GIF", "GIF", "GIF", "GIF", "GIF", "GIF", "GIF", "GIF"],
        "REC_AUDIO": ["声音", "聲音", "Audio", "音声", "오디오", "Audio", "Audio", "Audio"],
        "REC_AUDIO_OFF": ["关闭", "關閉", "Off", "オフ", "끔", "Désactivé", "Aus", "Desactivado"],
        "REC_AUDIO_SYSTEM": ["系统", "系統", "System", "システム", "시스템", "Système", "System", "Sistema"],
        "REC_AUDIO_MIC": ["麦克风", "麥克風", "Microphone", "マイク", "마이크", "Microphone", "Mikrofon", "Micrófono"],
        "REC_AUDIO_BOTH": ["系统 + 麦克风", "系統 + 麥克風", "System + mic", "システム + マイク", "시스템 + 마이크", "Système + micro", "System + Mikrofon", "Sistema + micrófono"],
        "REC_FPS": ["帧率", "影格率", "Frame rate", "フレームレート", "프레임 속도", "Images/s", "Bildrate", "Fotogramas/s"],
        "REC_CURSOR": ["录制鼠标指针", "錄製滑鼠指標", "Record the pointer", "ポインターを録画", "포인터 기록", "Enregistrer le pointeur", "Mauszeiger aufnehmen", "Grabar el puntero"],
        "REC_CLICKS": ["高亮鼠标点击", "突顯滑鼠點擊", "Highlight clicks", "クリックを強調", "클릭 강조", "Surligner les clics", "Klicks hervorheben", "Resaltar clics"],
        "REC_COUNTDOWN": ["开始前倒计时", "開始前倒數", "Countdown before starting", "開始前のカウントダウン", "시작 전 카운트다운", "Compte à rebours", "Countdown vor dem Start", "Cuenta atrás"],
        "REC_BORDER": ["显示录屏边框", "顯示錄影邊框", "Show the recording border", "録画範囲の枠を表示", "녹화 영역 테두리 표시", "Afficher le cadre", "Aufnahmerahmen anzeigen", "Mostrar el borde"],
        "REC_SAVE_DIR": ["录屏保存位置", "錄影儲存位置", "Recording save location", "録画の保存先", "녹화 저장 위치", "Dossier des enregistrements", "Speicherort für Aufnahmen", "Carpeta de grabaciones"],
        "REC_SAME_AS_DEFAULT": ["（同默认保存位置）", "（同預設儲存位置）", "(same as the default)", "（既定の保存先と同じ）", "(기본 저장 위치와 같음)", "(comme le dossier par défaut)", "(wie der Standardspeicherort)", "(igual que la carpeta predeterminada)"],
        "CONFIG_PATH": ["配置文件", "設定檔", "Settings file", "設定ファイル", "설정 파일", "Fichier de réglages", "Einstellungsdatei", "Archivo de ajustes"],
        "OPEN_FOLDER": ["打开所在文件夹", "開啟資料夾", "Open folder", "フォルダーを開く", "폴더 열기", "Ouvrir le dossier", "Ordner öffnen", "Abrir carpeta"],
        "VERSION": ["版本 %@", "版本 %@", "Version %@", "バージョン %@", "버전 %@", "Version %@", "Version %@", "Versión %@"],
        "PERMISSIONS": ["权限", "權限", "Permissions", "権限", "권한", "Autorisations", "Berechtigungen", "Permisos"],
        "SCREEN_RECORDING": ["屏幕录制", "螢幕錄製", "Screen Recording", "画面収録", "화면 기록", "Enregistrement de l’écran", "Bildschirmaufnahme", "Grabación de pantalla"],
        "ACCESSIBILITY": ["辅助功能", "輔助使用", "Accessibility", "アクセシビリティ", "손쉬운 사용", "Accessibilité", "Bedienungshilfen", "Accesibilidad"],
        "MICROPHONE": ["麦克风", "麥克風", "Microphone", "マイク", "마이크", "Microphone", "Mikrofon", "Micrófono"],
        "GRANTED": ["已允许", "已允許", "Allowed", "許可済み", "허용됨", "Autorisé", "Erlaubt", "Permitido"],
        "NOT_GRANTED": ["未允许", "未允許", "Not allowed", "未許可", "허용 안 됨", "Non autorisé", "Nicht erlaubt", "No permitido"],
        "REQUEST": ["请求", "請求", "Request", "許可を求める", "요청", "Demander", "Anfragen", "Solicitar"],
        "HOTKEYS": ["全局快捷键", "全域快速鍵", "Global shortcuts", "グローバルショートカット", "전역 단축키", "Raccourcis globaux", "Globale Tastenkürzel", "Atajos globales"],
        "BUILTIN": ["内置快捷键", "內建快速鍵", "Built-in shortcuts", "内蔵ショートカット", "내장 단축키", "Raccourcis intégrés", "Integrierte Tastenkürzel", "Atajos integrados"],
        "HOTKEY_HINT": ["点击后按下新的组合键。Esc 或 Delete 清除。", "點擊後按下新的組合鍵。Esc 或 Delete 清除。", "Click, then press a new combination. Esc or Delete clears it.", "クリックして新しい組み合わせを押します。Esc または Delete で解除。", "클릭한 뒤 새 조합을 누르세요. Esc 또는 Delete로 지웁니다.", "Cliquez puis appuyez sur une combinaison. Échap ou Suppr efface.", "Klicken, dann neue Kombination drücken. Esc oder Entf löscht.", "Haz clic y pulsa una combinación. Esc o Supr borra."],
        "SHORTCUT_CONFLICT": ["这个组合已被其他操作使用。", "這個組合已被其他操作使用。", "Another action uses this shortcut.", "他の操作で使用中です。", "다른 작업에서 사용 중입니다.", "Ce raccourci est déjà utilisé.", "Dieses Kürzel ist bereits belegt.", "Otro comando usa este atajo."],
        "CAPTURE": ["截屏", "截圖", "Capture", "キャプチャ", "캡처", "Capturer", "Aufnehmen", "Capturar"],
        "QUICK": ["快速截屏", "快速截圖", "Quick capture", "クイック撮影", "빠른 캡처", "Capture rapide", "Schnellaufnahme", "Captura rápida"],
        "PIN": ["贴图", "貼圖", "Pin", "ピン留め", "고정", "Épingler", "Anheften", "Fijar"],
        "TOGGLE": ["隐藏/显示贴图", "隱藏/顯示貼圖", "Hide/show pins", "ピン表示切替", "고정 표시/숨김", "Masquer/afficher", "Pins ein/aus", "Ocultar/mostrar"],
        "PICK": ["取色器", "取色器", "Color picker", "スポイト", "색상 추출", "Pipette", "Farbpipette", "Cuentagotas"],
        "CAPTURE_MODE": ["截屏方式", "截圖方式", "Mode", "方式", "방식", "Mode", "Modus", "Modo"],
        "FAST": ["极速", "極速", "Fast", "高速", "고속", "Rapide", "Schnell", "Rápido"],
        "LOW_MEMORY": ["省内存", "省記憶體", "Low memory", "省メモリ", "메모리 절약", "Économe", "Sparsam", "Ligero"],
        "TOOL_MOVE": ["选择与移动", "選取與移動", "Select and move", "選択と移動", "선택 및 이동", "Sélectionner et déplacer", "Auswählen und verschieben", "Seleccionar y mover"],
        "MARKUP_CONTEXT_HINT": ["右键点击以选择工具", "按右鍵選擇工具", "Right-click to choose a tool", "右クリックでツールを選択", "오른쪽 클릭하여 도구 선택", "Clic droit pour choisir un outil", "Rechtsklick zur Werkzeugauswahl", "Haz clic derecho para elegir una herramienta"],
        "SELECTION_MODE": ["默认选区", "預設選取", "Default selection", "既定の選択", "기본 선택", "Sélection par défaut", "Standardauswahl", "Selección predeterminada"],
        "SELECT_RECT": ["矩形框选", "矩形框選", "Rectangle", "矩形", "사각형", "Rectangle", "Rechteck", "Rectángulo"],
        "SELECTION_WINDOW_MODE": ["窗口选择", "視窗選取", "Window", "ウインドウ", "윈도우", "Fenêtre", "Fenster", "Ventana"],
        "SWITCH_SELECTION_KEY": ["空格切换", "空白鍵切換", "Space", "スペース", "스페이스", "Espace", "Leertaste", "Espacio"],
        "SWITCH_SELECTION": ["开始选择前可按空格键切换模式。", "開始選取前可按空白鍵切換模式。", "Press Space before selecting to switch modes.", "選択前にスペースキーで切り替えられます。", "선택하기 전에 스페이스 바를 눌러 모드를 전환하세요.", "Appuyez sur Espace avant de sélectionner pour changer de mode.", "Vor der Auswahl mit der Leertaste den Modus wechseln.", "Pulsa Espacio antes de seleccionar para cambiar de modo."],
        "DETECT": ["自动识别", "自動辨識", "Detect", "自動検出", "자동 감지", "Détection", "Erkennen", "Detección"],
        "DETECT_CONTROLS": ["窗口和控件", "視窗和控制項", "Windows and controls", "ウィンドウとコントロール", "창과 컨트롤", "Fenêtres et contrôles", "Fenster und Steuerelemente", "Ventanas y controles"],
        "DETECT_WINDOWS": ["仅窗口", "僅視窗", "Windows only", "ウィンドウのみ", "창만", "Fenêtres seulement", "Nur Fenster", "Solo ventanas"],
        "DETECT_ELEMENTS": ["窗口和界面元素", "視窗和介面元素", "Windows and UI elements", "ウィンドウと UI 要素", "창과 UI 요소", "Fenêtres et éléments d’interface", "Fenster und Oberflächenelemente", "Ventanas y elementos de interfaz"],
        "EXIT_CONFIRM": ["退出截图时确认", "結束截圖時確認", "Confirm when leaving capture", "キャプチャ終了時に確認", "캡처 종료 시 확인", "Confirmer en quittant", "Beim Verlassen bestätigen", "Confirmar al salir"],
        "ASK_ALWAYS": ["始终确认", "一律確認", "Always", "常に確認", "항상", "Toujours", "Immer", "Siempre"],
        "ASK_ESC": ["仅 Esc", "僅 Esc", "Esc only", "Esc のみ", "Esc만", "Échap seulement", "Nur Esc", "Solo Esc"],
        "ASK_RIGHT": ["仅右键", "僅右鍵", "Right click only", "右クリックのみ", "오른쪽 클릭만", "Clic droit seulement", "Nur Rechtsklick", "Solo clic derecho"],
        "ASK_OFF": ["关闭", "關閉", "Off", "オフ", "끔", "Désactivé", "Aus", "Desactivado"],
        "SAVE_LOCATION": ["默认保存位置", "預設儲存位置", "Default save location", "既定の保存先", "기본 저장 위치", "Dossier par défaut", "Standardspeicherort", "Carpeta predeterminada"],
        "FILE_NAME_FORMAT": ["文件名格式", "檔案名稱格式", "File name format", "ファイル名の形式", "파일 이름 형식", "Format du nom", "Dateinamenformat", "Formato del nombre"],
        "START_NAME_WITH": ["文件名前加上", "檔案名稱前加上", "Start the file name with", "ファイル名の先頭に", "파일 이름 앞에", "Commencer par", "Namen beginnen mit", "Empezar por"],
        "PROGRAM_NAME": ["程序名", "程式名稱", "the program's name", "プログラム名", "프로그램 이름", "le nom du programme", "dem Programmnamen", "el nombre del programa"],
        "WINDOW_TITLE": ["窗口标题", "視窗標題", "the window's title", "ウィンドウのタイトル", "창 제목", "le titre de la fenêtre", "dem Fenstertitel", "el título de la ventana"],
        "ALSO_SAVE": ["复制或贴图时同时保存", "複製或貼圖時同時儲存", "Save a file when copying or pinning", "コピーやピン留め時にも保存", "복사/고정 시 파일로 저장", "Enregistrer aussi lors de la copie", "Beim Kopieren auch speichern", "Guardar también al copiar"],
        "LANGUAGE": ["语言", "語言", "Language", "言語", "언어", "Langue", "Sprache", "Idioma"],
        "APPEARANCE": ["外观", "外觀", "Appearance", "外観", "모양", "Apparence", "Darstellung", "Apariencia"],
        "THEME_AUTO": ["跟随系统", "跟隨系統", "Follow system", "システムに従う", "시스템 설정", "Suivre le système", "Systemeinstellung", "Seguir el sistema"],
        "THEME_LIGHT": ["浅色", "淺色", "Light", "ライト", "밝게", "Clair", "Hell", "Claro"],
        "THEME_DARK": ["深色", "深色", "Dark", "ダーク", "어둡게", "Sombre", "Dunkel", "Oscuro"],
        "STARTUP": ["启动与托盘", "啟動與系統匣", "Startup and tray", "起動とトレイ", "시작 및 트레이", "Démarrage et zone de notification", "Start und Infobereich", "Inicio y bandeja"],
        "OPEN_CAPTURE_ON_LAUNCH": ["启动时直接截屏，完成后退出", "啟動時直接截圖，完成後結束", "Capture on opening, quit when done", "起動時にキャプチャし、終了する", "실행 시 캡처하고 끝나면 종료", "Capturer à l’ouverture puis quitter", "Beim Öffnen aufnehmen, dann beenden", "Capturar al abrir y salir al terminar"],
        "PIN_TEXT": ["允许贴图文字", "允許貼圖文字", "Pin text too", "テキストもピン留め", "텍스트도 고정", "Épingler aussi le texte", "Auch Text anheften", "Fijar texto también"],
        "PINS_ON_TOP": ["贴图默认置顶", "貼圖預設置頂", "Keep pins on top by default", "ピンを既定で手前に", "고정 이미지 기본 위에", "Images toujours au premier plan", "Pins standardmäßig oben", "Fijados siempre al frente"],
        "AUTO_UPDATE": ["每天检查更新", "每天檢查更新", "Check for updates daily", "毎日更新を確認", "매일 업데이트 확인", "Vérifier les mises à jour", "Täglich nach Updates suchen", "Buscar actualizaciones a diario"],
        "BLOCK_FULLSCREEN": ["全屏程序在前台时让出快捷键", "全螢幕程式在前景時讓出快速鍵", "Leave hotkeys to full-screen apps", "全画面アプリにホットキーを譲る", "전체 화면 앱에 단축키 양보", "Céder les raccourcis aux apps plein écran", "Vollbild-Apps die Kürzel überlassen", "Ceder atajos a apps a pantalla completa"],
        "ADVANCED": ["高级", "進階", "Advanced", "詳細設定", "고급", "Avancé", "Erweitert", "Avanzado"],
        "ABOUT_TEXT": ["一个快速、轻巧的截屏与贴图工具。macOS 版使用 Swift 和 SwiftUI 重写。", "一個快速、輕巧的截圖與貼圖工具。macOS 版使用 Swift 和 SwiftUI 重寫。", "A tiny, fast screenshot and pin tool. This macOS edition is written in Swift and SwiftUI.", "高速で軽量なスクリーンショット兼ピン留めツール。macOS 版は Swift と SwiftUI で書き直しました。", "빠르고 가벼운 캡처 및 고정 도구. macOS 버전은 Swift와 SwiftUI로 작성되었습니다.", "Un outil de capture et d’épinglage petit et rapide. Cette édition macOS est écrite en Swift et SwiftUI.", "Ein winziges, schnelles Screenshot- und Pin-Tool. Die macOS-Edition ist in Swift und SwiftUI geschrieben.", "Una herramienta pequeña y rápida de captura y fijado. La edición para macOS está escrita en Swift y SwiftUI."],
        "HIDE_MENU_ICON": ["显示菜单栏图标", "顯示選單列圖示", "Show the menu bar icon", "メニューバーに表示", "메뉴 막대 아이콘 표시", "Afficher l’icône dans la barre des menus", "Symbol in der Menüleiste anzeigen", "Mostrar el icono en la barra de menús"],
        "PALETTE": ["标注颜色", "標註顏色", "Annotation colors", "注釈の色", "주석 색상", "Couleurs d’annotation", "Anmerkungsfarben", "Colores de anotación"],
        "PALETTE_HINT": ["右键色块可以更换颜色。", "右鍵色塊可以更換顏色。", "Right-click a swatch to change its color.", "色を右クリックして変更できます。", "색상을 오른쪽 클릭하여 변경하세요.", "Clic droit sur une couleur pour la changer.", "Rechtsklick auf eine Farbe ändert sie.", "Haz clic derecho en un color para cambiarlo."],
        "RESET_PALETTE": ["恢复默认颜色", "還原預設顏色", "Reset colors", "色を既定に戻す", "색상 초기화", "Couleurs par défaut", "Farben zurücksetzen", "Restablecer colores"],
        "NEW_VERSION": ["有新版本可用", "有新版本可用", "A new version is available", "新しいバージョンがあります", "새 버전이 있습니다", "Une nouvelle version est disponible", "Eine neue Version ist verfügbar", "Hay una versión nueva"],
        "COPY_AS": ["复制格式", "複製格式", "Copy format", "コピー形式", "복사 형식", "Format de copie", "Kopierformat", "Formato de copia"],
        "COPY_PNG": ["PNG", "PNG", "PNG", "PNG", "PNG", "PNG", "PNG", "PNG"],
        "COPY_FILE": ["文件", "檔案", "File", "ファイル", "파일", "Fichier", "Datei", "Archivo"],
        "COPY_TEXT_ONLY": ["文字", "文字", "Text", "テキスト", "텍스트", "Texte", "Text", "Texto"],
        "SIZE_TOO_SMALL": ["选区太小。", "選區太小。", "The selection is too small.", "選択範囲が小さすぎます。", "선택 영역이 너무 작습니다.", "La sélection est trop petite.", "Die Auswahl ist zu klein.", "La selección es demasiado pequeña."],
        "LENS_NO_ROOM": ["空间不足", "空間不足", "No room", "空きなし", "공간 부족", "Pas de place", "Kein Platz", "Sin espacio"],
        "SPOTLIGHT": ["聚光灯", "聚光燈", "Spotlight", "スポットライト", "스포트라이트", "Projecteur", "Spotlight", "Foco"],
        "DRAG_TO_MOVE": ["拖动移动，滚轮缩放", "拖曳移動，滾輪縮放", "Drag to move, wheel to zoom", "ドラッグで移動、ホイールで拡大", "드래그 이동, 휠 확대", "Glisser pour déplacer, molette pour zoomer", "Ziehen zum Bewegen, Rad zum Zoomen", "Arrastra para mover, rueda para ampliar"],
        "RECORDING": ["录屏", "錄影", "Recording", "画面録画", "화면 녹화", "Enregistrement", "Aufnahme", "Grabación"],
        "GIF_MODE": ["GIF", "GIF", "GIF", "GIF", "GIF", "GIF", "GIF", "GIF"],
        "RECORDING_SAVED": ["录屏已保存：%@", "錄影已儲存：%@", "Recording saved: %@", "録画を保存しました：%@", "녹화 저장됨: %@", "Enregistrement enregistré : %@", "Aufnahme gespeichert: %@", "Grabación guardada: %@"],
        "RECORDING_FAILED": ["录屏失败：%@", "錄影失敗：%@", "Recording failed: %@", "録画に失敗しました：%@", "녹화 실패: %@", "Échec de l’enregistrement : %@", "Aufnahme fehlgeschlagen: %@", "Error al grabar: %@"],
        "SCROLL_HINT": ["把鼠标放在要滚动的页面上。可以自己滚动，也可以点“暂停”。", "把滑鼠放在要捲動的頁面上。可以自己捲動，也可以點「暫停」。", "Keep the pointer over the page to scroll. You can scroll yourself, or pause.", "スクロールするページにポインターを置きます。自分でスクロールするか一時停止できます。", "스크롤할 페이지 위에 포인터를 두세요. 직접 스크롤하거나 일시정지할 수 있습니다.", "Gardez le pointeur sur la page. Vous pouvez défiler vous-même ou mettre en pause.", "Zeiger über der Seite lassen. Selbst scrollen oder pausieren.", "Mantén el puntero sobre la página. Puedes desplazarte tú o pausar."],
        "STITCHING": ["拼接中", "拼接中", "Stitching", "結合中", "결합 중", "Assemblage", "Zusammensetzen", "Uniendo"],
        "RESULT": ["结果", "結果", "Result", "結果", "결과", "Résultat", "Ergebnis", "Resultado"],
        "WINDOW_SAVE": ["快存当前窗口", "快存目前視窗", "Save the active window", "現在のウインドウを保存", "현재 창 저장", "Enregistrer la fenêtre active", "Aktives Fenster speichern", "Guardar la ventana activa"],
        "TAB_GENERAL": ["常规", "一般", "General", "一般", "일반", "Général", "Allgemein", "General"],
        "TAB_CAPTURE": ["截图", "截圖", "Capture", "キャプチャ", "캡처", "Capture", "Aufnahme", "Captura"],
        "TAB_HOTKEYS": ["快捷键", "快速鍵", "Shortcuts", "ショートカット", "단축키", "Raccourcis", "Tastenkürzel", "Atajos"],
        "TAB_RECORDING": ["录屏", "錄影", "Recording", "録画", "녹화", "Enregistrement", "Aufnahme", "Grabación"],
        "TAB_OCR": ["文字识别", "文字辨識", "OCR", "文字認識", "텍스트 인식", "OCR", "OCR", "OCR"],
        "TAB_ADVANCED": ["高级", "進階", "Advanced", "詳細設定", "고급", "Avancé", "Erweitert", "Avanzado"],
        "OCR_ENGINE": ["识别引擎", "辨識引擎", "Recognition engine", "認識エンジン", "인식 엔진", "Moteur de reconnaissance", "Erkennungsmodul", "Motor de reconocimiento"],
        "OCR_ENGINE_TEXT": ["使用 macOS 内置的 Vision 框架，完全在本机运行，支持中文、英文、日文、韩文等语言。", "使用 macOS 內建的 Vision 框架，完全在本機執行，支援中文、英文、日文、韓文等語言。", "Uses the built-in macOS Vision framework, entirely on this Mac. It recognizes Chinese, English, Japanese, Korean and more.", "macOS 内蔵の Vision フレームワークを使用し、すべてこの Mac 上で動作します。中国語、英語、日本語、韓国語などに対応します。", "macOS 내장 Vision 프레임워크를 사용하며 전부 이 Mac에서 실행됩니다. 중국어, 영어, 일본어, 한국어 등을 인식합니다.", "Utilise le cadre Vision intégré à macOS, entièrement sur ce Mac. Il reconnaît le chinois, l’anglais, le japonais, le coréen et plus encore.", "Verwendet das in macOS integrierte Vision-Framework, vollständig lokal. Es erkennt Chinesisch, Englisch, Japanisch, Koreanisch und mehr.", "Usa el marco Vision integrado de macOS, totalmente local. Reconoce chino, inglés, japonés, coreano y más."],
        "OCR_TABLE_MARKDOWN": ["表格复制为 Markdown", "表格複製為 Markdown", "Copy tables as Markdown", "表を Markdown でコピー", "표를 Markdown으로 복사", "Copier les tableaux en Markdown", "Tabellen als Markdown kopieren", "Copiar tablas como Markdown"],
        "OCR_LANGUAGES": ["识别语言", "辨識語言", "Recognition languages", "認識言語", "인식 언어", "Langues reconnues", "Erkennungssprachen", "Idiomas reconocidos"],
        "PERMISSION_RESTART": ["更改权限后需要重新启动 SnapCorner 才能生效。", "變更權限後需要重新啟動 SnapCorner 才能生效。", "Restart SnapCorner after changing a permission for it to take effect.", "権限を変更した後は SnapCorner を再起動してください。", "권한을 변경한 뒤 SnapCorner를 다시 실행해야 합니다.", "Redémarrez SnapCorner après avoir modifié une autorisation.", "Starten Sie SnapCorner nach einer Berechtigungsänderung neu.", "Reinicia SnapCorner después de cambiar un permiso."],
        "TITLE_CAPTURE": ["截屏", "截圖", "Capture", "キャプチャ", "캡처", "Capturer", "Aufnehmen", "Capturar"],
        "TITLE_PICK": ["取色", "取色", "Pick a color", "色を取得", "색상 추출", "Prendre une couleur", "Farbe wählen", "Elegir color"],
        "CLICK_TO_COPY": ["单击复制，Esc 退出", "點一下複製，Esc 離開", "Click to copy, Esc exits", "クリックでコピー、Esc で終了", "클릭하여 복사, Esc 종료", "Cliquez pour copier, Échap quitte", "Klicken kopiert, Esc beendet", "Clic para copiar, Esc para salir"],
        "HEX": ["十六进制", "十六進位", "Hex", "16 進数", "16진수", "Hex", "Hex", "Hex"],
        "RGB": ["RGB", "RGB", "RGB", "RGB", "RGB", "RVB", "RGB", "RGB"],
        "SWATCH": ["颜色", "顏色", "Color", "色", "색상", "Couleur", "Farbe", "Color"],
        "PIXEL": ["像素", "像素", "Pixel", "ピクセル", "픽셀", "Pixel", "Pixel", "Píxel"],
        "SELECT_WINDOW": ["单击选择窗口，滚轮切换", "點一下選擇視窗，滾輪切換", "Click a window, wheel cycles", "クリックで選択、ホイールで切替", "클릭 선택, 휠 전환", "Cliquez sur une fenêtre, molette pour changer", "Klicken wählt, Rad wechselt", "Clic para elegir, rueda para cambiar"],
        "OK_COPY": ["复制", "複製", "Copy", "コピー", "복사", "Copier", "Kopieren", "Copiar"],
        "TOOLBAR": ["工具栏", "工具列", "Toolbar", "ツールバー", "도구 모음", "Barre d’outils", "Werkzeugleiste", "Barra de herramientas"],
        "RECT_PRESETS": ["预设大小", "預設大小", "Preset sizes", "プリセットサイズ", "사전 설정 크기", "Tailles prédéfinies", "Vorgaben", "Tamaños predefinidos"],
        "APPLY": ["应用", "套用", "Apply", "適用", "적용", "Appliquer", "Übernehmen", "Aplicar"],
        "WIDTH": ["宽", "寬", "Width", "幅", "너비", "Largeur", "Breite", "Ancho"],
        "HEIGHT": ["高", "高", "Height", "高さ", "높이", "Hauteur", "Höhe", "Alto"],
        "X": ["X", "X", "X", "X", "X", "X", "X", "X"],
        "Y": ["Y", "Y", "Y", "Y", "Y", "Y", "Y", "Y"],
        "PIXELS": ["像素", "像素", "px", "px", "px", "px", "px", "px"],
        "RESTORE": ["恢复", "還原", "Restore", "復元", "복원", "Restaurer", "Wiederherstellen", "Restaurar"],
        "MINIMIZE_TO_TRAY": ["关闭窗口时留在菜单栏", "關閉視窗時留在選單列", "Stay in the menu bar when closed", "閉じてもメニューバーに残す", "닫아도 메뉴 막대 유지", "Rester dans la barre des menus", "In der Menüleiste bleiben", "Quedar en la barra de menús"],
        "QUIT_AFTER": ["完成截图后退出", "完成截圖後結束", "Quit when the capture is done", "キャプチャ後に終了", "캡처 후 종료", "Quitter après la capture", "Nach Aufnahme beenden", "Salir al terminar la captura"],
        "ALSO_SAVE_HINT": ["复制或贴图时，同时保存一份文件。", "複製或貼圖時，同時儲存一份檔案。", "Keep a file as well when copying or pinning.", "コピーやピン留め時にもファイルを保存します。", "복사하거나 고정할 때 파일로도 저장합니다.", "Enregistrer aussi un fichier lors de la copie.", "Beim Kopieren zusätzlich als Datei speichern.", "Guardar también un archivo al copiar."],
        "DEFAULTS_HINT": ["恢复默认设置不会删除已保存的截图。", "還原預設設定不會刪除已儲存的截圖。", "Resetting does not delete saved screenshots.", "リセットしても保存済みの画像は削除されません。", "초기화해도 저장된 스크린샷은 삭제되지 않습니다.", "La réinitialisation ne supprime pas vos captures.", "Zurücksetzen löscht keine gespeicherten Bilder.", "Restablecer no elimina las capturas guardadas."],
        "PERMISSIONS_HINT": ["第一次截屏时 macOS 会请求屏幕录制权限。", "第一次截圖時 macOS 會請求螢幕錄製權限。", "macOS asks for Screen Recording permission the first time you capture.", "初回のキャプチャ時に macOS が画面収録の許可を求めます。", "처음 캡처할 때 macOS가 화면 기록 권한을 요청합니다.", "macOS demande l’autorisation d’enregistrement à la première capture.", "macOS fragt bei der ersten Aufnahme nach der Bildschirmaufnahme-Berechtigung.", "macOS pide permiso de grabación la primera vez."],
        "TOOLTIP_NONE": ["没有选中工具：拖动图标可以移动标注。", "沒有選取工具：拖曳圖示可以移動標註。", "No tool selected: drag an annotation to move it.", "ツール未選択：注釈をドラッグして移動できます。", "도구 미선택: 주석을 드래그하여 이동합니다.", "Aucun outil : faites glisser une annotation pour la déplacer.", "Kein Werkzeug: Anmerkung ziehen, um sie zu verschieben.", "Sin herramienta: arrastra una anotación para moverla."],
        "TEXT_PLACEHOLDER": ["输入文字", "輸入文字", "Type text", "テキストを入力", "텍스트 입력", "Saisir le texte", "Text eingeben", "Escribe el texto"],
        "MOVE": ["移动", "移動", "Move", "移動", "이동", "Déplacer", "Bewegen", "Mover"],
        "SELECT": ["选择", "選取", "Select", "選択", "선택", "Sélectionner", "Auswählen", "Seleccionar"],
        "NO_ROOM": ["选区太小，放不下。", "選區太小，放不下。", "The selection is too small for this.", "選択範囲が小さすぎます。", "선택 영역이 너무 작습니다.", "La sélection est trop petite.", "Die Auswahl ist zu klein.", "La selección es demasiado pequeña."],
        "PICKER_GROUP": ["取色器", "取色器", "Color picker", "スポイト", "색상 추출", "Pipette", "Farbpipette", "Cuentagotas"],
        "LINES": ["行", "行", "lines", "行", "줄", "lignes", "Zeilen", "líneas"],
        "HOTKEY_NEEDS_MODIFIER": ["请加上 ⌘、⌥ 或 ⌃。", "請加上 ⌘、⌥ 或 ⌃。", "Add ⌘, ⌥ or ⌃.", "⌘、⌥、⌃ のいずれかを追加してください。", "⌘, ⌥ 또는 ⌃를 추가하세요.", "Ajoutez ⌘, ⌥ ou ⌃.", "⌘, ⌥ oder ⌃ hinzufügen.", "Añade ⌘, ⌥ o ⌃."],
        "CLEAR": ["清除", "清除", "Clear", "解除", "지우기", "Effacer", "Löschen", "Borrar"],
        "OPACITY": ["不透明度", "不透明度", "Opacity", "不透明度", "불투명도", "Opacité", "Deckkraft", "Opacidad"],
        "TEXT": ["文字", "文字", "Text", "テキスト", "텍스트", "Texte", "Text", "Texto"],
        "SETTINGS_TITLE": ["SnapCorner 设置", "SnapCorner 設定", "SnapCorner settings", "SnapCorner 設定", "SnapCorner 설정", "Réglages de SnapCorner", "SnapCorner-Einstellungen", "Ajustes de SnapCorner"],
        "IMAGE_EDITING": ["正在编辑图片", "正在編輯圖片", "Editing image", "画像を編集中", "이미지 편집 중", "Modification de l’image", "Bild bearbeiten", "Editando imagen"],
        "SAVE_AS": ["另存为…", "另存新檔…", "Save as…", "名前を付けて保存…", "다른 이름으로 저장…", "Enregistrer sous…", "Sichern unter…", "Guardar como…"],
        "LAUNCH_AT_LOGIN": ["登录时打开", "登入時開啟", "Open at login", "ログイン時に開く", "로그인 시 열기", "Ouvrir à la connexion", "Bei Anmeldung öffnen", "Abrir al iniciar sesión"],
        "FINE_SIZE": ["拖动或滚轮调节", "拖曳或滾輪調整", "Drag or scroll to adjust", "ドラッグまたはホイールで調整", "드래그 또는 휠로 조절", "Glisser ou défiler", "Ziehen oder scrollen", "Arrastra o gira la rueda"],
        "FIT": ["适应宽度", "符合寬度", "Fit width", "幅に合わせる", "너비에 맞춤", "Ajuster à la largeur", "An Breite anpassen", "Ajustar al ancho"],
        "WMV_NOTE": ["WMV 是 Windows 编码，macOS 不支持；这里使用 MP4（H.264）和 GIF。", "WMV 是 Windows 編碼，macOS 不支援；這裡使用 MP4（H.264）和 GIF。", "WMV is a Windows codec and is not available on macOS; MP4 (H.264) and GIF are.", "WMV は Windows のコーデックで macOS では使えません。MP4（H.264）と GIF を使用します。", "WMV는 Windows 코덱이라 macOS에서 사용할 수 없습니다. MP4(H.264)와 GIF를 사용합니다.", "WMV est un codec Windows indisponible sur macOS ; utilisez MP4 (H.264) ou GIF.", "WMV ist ein Windows-Codec und unter macOS nicht verfügbar; verwenden Sie MP4 (H.264) oder GIF.", "WMV es un códec de Windows no disponible en macOS; usa MP4 (H.264) o GIF."]
    ]
}
