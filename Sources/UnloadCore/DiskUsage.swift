import Foundation

/// Measures how much disk space files really take (allocated size, like Finder's "on disk").
enum DiskUsage {
    /// Allocated bytes, measured like `du`: low-level file info (lstat/fts) only.
    /// High-level URL APIs were ~30× slower here, because for iCloud and app-container files
    /// they wait on system services. Symlinks are never followed; hard-linked files count once;
    /// the walk stays on one disk.
    static func size(of url: URL) -> Int64 {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return 0 }
        switch st.st_mode & S_IFMT {
        case S_IFREG: return Int64(st.st_blocks) * 512
        case S_IFDIR: break
        default: return 0   // symlinks, devices, sockets
        }
        return url.path.withCString { cPath -> Int64 in
            guard let copy = strdup(cPath) else { return 0 }
            defer { free(copy) }
            var argv: [UnsafeMutablePointer<CChar>?] = [copy, nil]
            guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return 0 }
            defer { fts_close(fts) }
            var total: Int64 = 0
            var seenLinks = Set<UInt64>()
            while let entry = fts_read(fts) {
                guard Int32(entry.pointee.fts_info) == FTS_F, let s = entry.pointee.fts_statp?.pointee else { continue }
                if s.st_nlink > 1 && !seenLinks.insert(UInt64(s.st_ino)).inserted { continue }
                total += Int64(s.st_blocks) * 512
            }
            return total
        }
    }

    static func exists(_ url: URL) -> Bool {
        (try? url.checkResourceIsReachable()) == true
    }

    static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// Children of a folder, sorted by name so every run sees the same order.
    static func children(of url: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey], options: []
        )) ?? []
        return items.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func modificationDate(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    /// Removing something needs admin rights when its parent folder isn't writable by us.
    static func needsAdmin(_ url: URL) -> Bool {
        !FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path)
    }
}

public enum ByteFormat {
    /// Decimal units like Finder: 1 GB = 1,000,000,000 bytes. Locale-independent output.
    public static func string(_ bytes: Int64) -> String {
        let d = Double(bytes)
        if d >= 1e9 { return String(format: "%.1f GB", d / 1e9) }
        if d >= 1e6 { return String(format: "%.0f MB", d / 1e6) }
        return String(format: "%.0f KB", d / 1e3)
    }
}
