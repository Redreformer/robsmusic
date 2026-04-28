import Foundation

struct TrackCommand {
    let index: Int
    let trackName: String
    let shellCommand: String
}

struct TrackResult {
    let index: Int
    let trackName: String
    let success: Bool
    let errorMessage: String?
}

struct RobsmusicEngine {
    
    static let ytDlpPath = "/opt/homebrew/bin/yt-dlp"
    static let ffmpegPath = "/opt/homebrew/bin/ffmpeg"
    
    static func ytDlpExists() -> Bool {
        return FileManager.default.fileExists(atPath: ytDlpPath)
    }
    
    static func ffmpegExists() -> Bool {
        return FileManager.default.fileExists(atPath: ffmpegPath)
    }
    
    static func buildTrackCommands(pdfText: String) -> [TrackCommand] {
        let lines = pdfText.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        
        return lines.enumerated().map { (index, line) in
            let cleanQuery = line.replacingOccurrences(of: #"^\d+[\.\s\-]+"#, with: "", options: .regularExpression)
            
            let lowercased = cleanQuery.lowercased()
            let hasModifier = lowercased.contains("live") ||
                              lowercased.contains("visualiser") ||
                              lowercased.contains("visualizer") ||
                              lowercased.contains("remix") ||
                              lowercased.contains("acoustic")
            
            let finalQuery = hasModifier ? cleanQuery : "\(cleanQuery) (official music video | lyrics)"
            let trackName = cleanQuery
            
            return TrackCommand(
                index: index + 1,
                trackName: trackName,
                shellCommand: buildYTDLPCommand(from: finalQuery, index: index + 1)
            )
        }
    }

    private static func buildYTDLPCommand(from query: String, index: Int) -> String {
        let formattedNumber = String(format: "%02d", index)
        
        return "\(ytDlpPath) \"ytsearch1:\(query)\" --ffmpeg-location \(ffmpegPath) --no-playlist --add-metadata --no-write-thumbnail -x --audio-format mp3 -o \"\(formattedNumber) - %(title)s.%(ext)s\""
    }

    @discardableResult
    static func executeShell(command: String, directory: URL) -> TrackResult? {
        return executeShell(command: command, directory: directory, index: 0, trackName: "")
    }

    static func executeShell(command: String, directory: URL, index: Int, trackName: String) -> TrackResult {
        let process = Process()
        process.currentDirectoryURL = directory
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command]
        
        // Capture stderr
        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        
        // Also capture stdout to suppress it from terminal
        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        
        do {
            try process.run()
        } catch {
            return TrackResult(index: index, trackName: trackName, success: false, errorMessage: "Failed to start process: \(error.localizedDescription)")
        }
        
        process.waitUntilExit()
        
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrOutput = String(data: stderrData, encoding: .utf8) ?? ""
        
        if process.terminationStatus == 0 {
            return TrackResult(index: index, trackName: trackName, success: true, errorMessage: nil)
        } else {
            let errorMsg = stderrOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "yt-dlp exited with code \(process.terminationStatus)"
                : stderrOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            // Trim long error messages
            let trimmed = errorMsg.count > 200 ? String(errorMsg.prefix(200)) + "…" : errorMsg
            return TrackResult(index: index, trackName: trackName, success: false, errorMessage: trimmed)
        }
    }
    
    static func executeShellCancellable(command: String, directory: URL, processRef: inout Process?) -> (terminationStatus: Int32, stderr: String) {
        let process = Process()
        process.currentDirectoryURL = directory
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command]
        
        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        
        processRef = process
        
        do {
            try process.run()
        } catch {
            processRef = nil
            return (1, "Failed to start: \(error.localizedDescription)")
        }
        
        process.waitUntilExit()
        
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrOutput = String(data: stderrData, encoding: .utf8) ?? ""
        
        processRef = nil
        
        return (process.terminationStatus, stderrOutput)
    }
}