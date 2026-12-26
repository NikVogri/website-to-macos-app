import Foundation

struct CommandError: LocalizedError {
    let tool: String
    let output: String
    var errorDescription: String? { "\(tool) failed: \(output)" }
}

enum Command {
    static func run(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CommandError(tool: (path as NSString).lastPathComponent,
                               output: String(decoding: output, as: UTF8.self))
        }
    }
}
