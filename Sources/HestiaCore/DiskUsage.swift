import Darwin
import Foundation

public enum DiskUsage {
    /// Allocated bytes under `url`. Never follows symlinks or crosses volumes,
    /// and counts a hard-linked file once.
    public static func size(of url: URL) -> Int64 {
        var total: Int64 = 0
        var seen = Set<UInt64>()
        walk(url) { entry in
            guard Int32(entry.fts_info) != FTS_DP, let st = entry.fts_statp?.pointee else { return }
            if st.st_nlink > 1, (st.st_mode & S_IFMT) == S_IFREG,
               !seen.insert(UInt64(st.st_ino)).inserted { return }
            total += Int64(st.st_blocks) * 512
        }
        return total
    }

    /// Go marks module folders read-only, which blocks emptying the Trash later.
    static func makeDirectoriesWritable(_ url: URL) {
        walk(url) { entry in
            guard Int32(entry.fts_info) == FTS_D, let st = entry.fts_statp?.pointee,
                  st.st_mode & S_IWUSR == 0 else { return }
            chmod(entry.fts_accpath, (st.st_mode & 0o7777) | S_IWUSR)
        }
    }

    private static func walk(_ url: URL, _ visit: (FTSENT) -> Void) {
        guard let path = strdup(url.path) else { return }
        defer { free(path) }
        var argv: [UnsafeMutablePointer<CChar>?] = [path, nil]
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return }
        defer { fts_close(fts) }
        while let entry = fts_read(fts) {
            switch Int32(entry.pointee.fts_info) {
            case FTS_DNR, FTS_ERR, FTS_NS: continue
            default: visit(entry.pointee)
            }
        }
    }
}
