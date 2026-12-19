import AppKit
import AVFoundation
import Carbon
import QuickNoteCore

extension AppDelegate {
    func updateAppendShortcut() {
        guard hotHandler != nil else { return }
        if !enabled(.clipboardAppend) {
            if let appendHotKey { UnregisterEventHotKey(appendHotKey) }
            appendHotKey = nil
            dismissFeedback()
            return
        }
        guard appendHotKey == nil else { return }
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_A), UInt32(cmdKey | shiftKey),
                                         EventHotKeyID(signature: 0x514e4f54, id: 2),
                                         GetApplicationEventTarget(), 0, &appendHotKey)
        if status != noErr {
            defaults.set(false, forKey: PaperPreference.clipboardAppend.rawValue)
            presentFeedback(.error("⌘⇧A 已被占用，请释放后重新开启"))
        }
    }

    func appendClipboard(from board: NSPasteboard = .general) {
        guard enabled(.clipboardAppend) else { return }
        switch ClipboardInput.read(board) {
        case .empty: presentFeedback(.error("剪贴板为空，请先按 ⌘C 复制文字"))
        case .image: presentFeedback(.error("暂仅支持追加纯文本（检测到图片）"))
        case .unsupported: presentFeedback(.error("暂仅支持追加纯文本"))
        case .text(let text):
            guard let edit = ClipboardAppend(text, previous: lastAppend, emptySheet: editor.string.isEmpty) else {
                presentFeedback(.duplicate)
                return
            }
            guard applyAppend(edit, removing: false) else { return }
            if enabled(.sound) { AppendSound.shared.play() }
            presentFeedback(.success(edit))
        }
    }

    // Commit before changing TextKit or the duplicate marker. Only the suffix changes,
    // so existing attachment offsets, fonts, list markers and selection remain valid.
    @discardableResult
    func applyAppend(_ edit: ClipboardAppend, removing: Bool) -> Bool {
        dismissFeedback()
        guard !tearing, !editor.isComposing, !inDialog, let storage = editor.textStorage, let store, !store.isBlocked else {
            presentFeedback(.error("草稿纸暂不可写，请稍后重试"))
            return false
        }
        let length = edit.suffix.utf16.count
        let start = storage.length - (removing ? length : 0)
        let next: String
        if removing {
            guard start >= 0, storage.string.utf16.suffix(length).elementsEqual(edit.suffix.utf16) else { return false }
            next = (storage.string as NSString).substring(to: start)
        } else {
            next = storage.string + edit.suffix
        }
        do {
            try store.save(next, fontSizes: editor.savedFontSizes, images: editor.savedImages, crossedItems: editor.savedCrossedItems)
        } catch {
            presentFeedback(.error("草稿保存失败，请检查本机存储"))
            return false
        }
        editor.breakUndoCoalescing()
        let selection = editor.selectedRanges
        if removing {
            storage.deleteCharacters(in: NSRange(location: start, length: length))
        } else {
            storage.append(NSAttributedString(string: edit.suffix, attributes: [
                .font: NSFont.systemFont(ofSize: editor.bodyFontSize), .foregroundColor: ink, .paragraphStyle: PaperDividers.body
            ]))
        }
        editor.selectedRanges = selection.map {
            let range = $0.rangeValue
            let location = min(range.location, storage.length)
            return NSValue(range: NSRange(location: location, length: min(range.length, storage.length-location)))
        }
        editor.refreshPaper()
        editor.undoManager?.registerUndo(withTarget: self) { $0.applyAppend(edit, removing: !removing) }
        editor.undoManager?.setActionName("剪贴板追加")
        lastAppend = removing ? edit.previous : edit.text
        placeholder.isHidden = storage.length > 0
        tearButton.isEnabled = storage.length > 0
        didSaveSheet()
        return true
    }

    func presentFeedback(_ state: AppendState) {
        dismissFeedback()
        handleView.showingFeedback = true
        feedback = AppendFeedback(state: state, app: self)
    }

    func dismissFeedback() {
        guard let feedback else { return }
        feedback.close()
        self.feedback = nil
        handleView.showingFeedback = false
    }

    func revealAppend() {
        showPanel()
        let end = NSRange(location: editor.string.utf16.count, length: 0)
        editor.setSelectedRange(end)
        editor.scrollRangeToVisible(end)
    }
}

/// Brief band-limited paper sound. The output engine rests between keystrokes.
private final class AppendSound {
    static let shared = AppendSound()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let buffer: AVAudioPCMBuffer
    private var stop: DispatchWorkItem?

    private init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4057)!
        buffer.frameLength = buffer.frameCapacity
        var low = 0.0, band = 0.0
        for i in 0..<Int(buffer.frameLength) {
            let t = Double(i)/Double(buffer.frameLength)
            low += 0.45 * band
            band += 0.45 * (Double.random(in: -1...1) - low - 0.85 * band)
            buffer.floatChannelData![0][i] = Float(0.08 * band * min(1, t*19) * pow(1-t, 1.7))
        }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
    }

    func play() {
        if !engine.isRunning { do { try engine.start() } catch { return } }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        player.play()
        stop?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.player.stop()
            self?.engine.stop()
        }
        stop = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
}
