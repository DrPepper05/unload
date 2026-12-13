import Darwin
import Foundation

enum Term {
    static var isInteractive: Bool { isatty(STDIN_FILENO) == 1 && isatty(STDOUT_FILENO) == 1 }

    static func size() -> (cols: Int, rows: Int) {
        var w = winsize()
        if ioctl(STDOUT_FILENO, UInt(0x4008_7468), &w) == 0, w.ws_col > 0, w.ws_row > 0 {   // TIOCGWINSZ
            return (Int(w.ws_col), Int(w.ws_row))
        }
        return (100, 30)
    }

    static func write(_ s: String) {
        FileHandle.standardOutput.write(Data(s.utf8))
    }

    /// Draws a full frame without flicker: overwrite from the top, clear each line's end and below.
    static func frame(_ lines: [String]) {
        write("\u{1B}[H" + lines.map { $0 + "\u{1B}[K" }.joined(separator: "\r\n") + "\u{1B}[J")
    }
}

/// Raw keyboard + alternate screen. Reads time out every 0.1 s so the screen can animate and follow
/// window resizes. Ctrl-C arrives as a key, so the terminal is always restored.
final class RawMode {
    private var original = termios()

    init() {
        tcgetattr(STDIN_FILENO, &original)
        var raw = original
        raw.c_lflag &= ~tcflag_t(ECHO | ICANON | ISIG)
        raw.c_iflag &= ~tcflag_t(ICRNL | IXON)
        withUnsafeMutablePointer(to: &raw.c_cc) {
            $0.withMemoryRebound(to: cc_t.self, capacity: Int(NCCS)) { cc in
                cc[Int(VMIN)] = 0
                cc[Int(VTIME)] = 1
            }
        }
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw)
        Term.write("\u{1B}[?1049h\u{1B}[?25l\u{1B}[H\u{1B}[2J")   // alternate screen, hide cursor
    }

    func restore() {
        Term.write("\u{1B}[?25h\u{1B}[?1049l")
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &original)
    }
}

enum Key: Equatable {
    case none, up, down, pageUp, pageDown, home, end, space, enter, escape, backspace, interrupt
    case char(Character)

    /// Waits up to 0.1 s and returns every key that arrived (fast typing or paste can bring several at once).
    static func readAll() -> [Key] {
        var buf = [UInt8](repeating: 0, count: 64)
        let n = Darwin.read(STDIN_FILENO, &buf, buf.count)
        guard n > 0 else { return [] }
        return parse(Array(buf[0..<n]))
    }

    static func parse(_ bytes: [UInt8]) -> [Key] {
        var keys: [Key] = [], i = 0
        let sequences: [([UInt8], Key)] = [
            ([27, 91, 53, 126], .pageUp), ([27, 91, 54, 126], .pageDown),
            ([27, 91, 65], .up), ([27, 79, 65], .up), ([27, 91, 66], .down), ([27, 79, 66], .down),
            ([27, 91, 72], .home), ([27, 79, 72], .home), ([27, 91, 70], .end), ([27, 79, 70], .end),
        ]
        while i < bytes.count {
            let rest = Array(bytes[i...])
            if let (seq, key) = sequences.first(where: { rest.starts(with: $0.0) }) {
                keys.append(key); i += seq.count; continue
            }
            let b = bytes[i]
            switch b {
            case 27:
                // A lone Esc, or an escape sequence we don't use: skip the whole sequence.
                if rest.count > 1 && (rest[1] == 91 || rest[1] == 79) {
                    var j = 2
                    while j < rest.count && !(64...126).contains(rest[j]) { j += 1 }
                    i += min(j + 1, rest.count)
                } else { keys.append(.escape); i += 1 }
                continue
            case 3: keys.append(.interrupt)
            case 32: keys.append(.space)
            case 13, 10: keys.append(.enter)
            case 127, 8: keys.append(.backspace)
            default:
                // One UTF-8 character (1–4 bytes).
                let len = b < 0x80 ? 1 : b >= 0xF0 ? 4 : b >= 0xE0 ? 3 : b >= 0xC0 ? 2 : 1
                let chunk = Array(bytes[i..<min(i + len, bytes.count)])
                if let c = String(bytes: chunk, encoding: .utf8)?.first, b >= 32 { keys.append(.char(c)) }
                i += len
                continue
            }
            i += 1
        }
        return keys
    }
}
