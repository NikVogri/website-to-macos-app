import AppKit
import WebKit

/// Saves downloads to the Downloads folder, with progress shown on the file in Finder.
@MainActor
final class DownloadManager: NSObject, WKDownloadDelegate {
    private var active: [ObjectIdentifier: (download: WKDownload, file: URL?)] = [:]

    var isActive: Bool { !active.isEmpty }

    func track(_ download: WKDownload) {
        download.delegate = self
        active[ObjectIdentifier(download)] = (download, nil)
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping @MainActor @Sendable (URL?) -> Void) {
        guard let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            return completionHandler(nil)
        }
        let file = Self.unusedURL(in: folder, filename: suggestedFilename)
        active[ObjectIdentifier(download)] = (download, file)
        download.progress.kind = .file
        download.progress.fileOperationKind = .downloading
        download.progress.fileURL = file
        download.progress.publish()
        completionHandler(file)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = finish(download) else { return }
        // Makes the Downloads stack in the Dock bounce, as it does for Safari.
        DistributedNotificationCenter.default().post(
            name: Notification.Name("com.apple.DownloadFileFinished"), object: file.path)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let file = finish(download)
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        let alert = NSAlert()
        alert.messageText = "Couldn't download \(file?.lastPathComponent ?? "the file")."
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

    private func finish(_ download: WKDownload) -> URL? {
        guard let entry = active.removeValue(forKey: ObjectIdentifier(download)) else { return nil }
        if entry.file != nil { download.progress.unpublish() }
        return entry.file
    }

    private static func unusedURL(in folder: URL, filename: String) -> URL {
        var name = filename.replacingOccurrences(of: "/", with: "-")
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty { name = "Download" }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var url = folder.appending(path: name)
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appending(path: ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)")
            number += 1
        }
        return url
    }
}
