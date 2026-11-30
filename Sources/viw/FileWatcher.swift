import Foundation

/// Watches a single file via kqueue (DispatchSource) and calls back on the main queue.
/// Survives atomic saves (rename over the original) by reopening the path.
///
/// It reports a change of content only. The events also come when nothing was written:
/// reading a file can touch its attributes (PDFKit moves the access time of a PDF it opens),
/// and a reload answered by another event would never stop. So an event counts only when
/// the file is another file, or its size or modification time moved.
final class FileWatcher {
    private let path: String
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    /// The content the owner knows about; nil while the file is not there.
    private var known: Signature?

    /// What tells one version of the file from the next.
    private struct Signature: Equatable {
        let inode: UInt64
        let size: Int64
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int

        init?(path: String) {
            var st = stat()
            guard stat(path, &st) == 0 else { return nil }
            inode = UInt64(st.st_ino)
            size = Int64(st.st_size)
            modifiedSeconds = Int(st.st_mtimespec.tv_sec)
            modifiedNanoseconds = Int(st.st_mtimespec.tv_nsec)
        }
    }

    /// How long to wait before looking again for a file that is not there: short for a
    /// document mid-save, longer for a file that may never exist (the config).
    private let retryInterval: TimeInterval
    private var sawMissing = false

    init(path: String, retryInterval: TimeInterval = 0.3, onChange: @escaping () -> Void) {
        self.path = path
        self.retryInterval = retryInterval
        self.onChange = onChange
        known = Signature(path: path)
        start()
    }

    deinit { source?.cancel() }

    private func start() {
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else {
            sawMissing = true
            // File missing (mid atomic save, or not created yet) — look again shortly.
            DispatchQueue.main.asyncAfter(deadline: .now() + retryInterval) { [weak self] in self?.start() }
            return
        }
        // A file that turns up where there was none is a change too (a config just created).
        if sawMissing { debounce() }
        sawMissing = false
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .delete, .rename, .attrib],
            queue: .main
        )
        src.setEventHandler { [weak self] in
            guard let self else { return }
            let flags = src.data
            self.debounce()
            if flags.contains(.delete) || flags.contains(.rename) {
                src.cancel()
                self.source = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.start() }
            }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
        // Reopened after a save that replaced the file, or the file is back: what is there
        // now may not be what the owner last saw.
        debounce()
    }

    private func debounce() {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.report() }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: item)
    }

    /// Tell the owner, if the content is not what it knows.
    private func report() {
        let now = Signature(path: path)
        guard now != known else { return }
        known = now
        onChange()
    }
}
