import SwiftUI

struct DownloadSlot: View {
    let title: String
    @State private var pdfText: String = ""
    @State private var downloadFolder: URL?
    @State private var isDownloading: Bool = false
    @State private var isComplete: Bool = false
    @State private var isCancelled: Bool = false
    
    // Progress tracking
    @State private var currentTrackIndex: Int = 0
    @State private var totalTracks: Int = 0
    @State private var currentTrackName: String = ""
    @State private var completedCount: Int = 0
    @State private var failedCount: Int = 0
    
    // Errors
    @State private var failedTracks: [TrackResult] = []
    @State private var showErrors: Bool = false
    
    // Cancel support
    @State private var currentProcess: Process?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            
            HStack {
                Button(downloadFolder == nil ? "1. Select Folder" : "Folder Set ✓") {
                    selectFolder()
                }
                .foregroundColor(downloadFolder == nil ? .primary : .green)
                
                Spacer()
                
                if isDownloading {
                    Button("✕ Cancel") {
                        cancelBatch()
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .foregroundColor(.red)
                } else if isComplete || isCancelled {
                    Button("Reset") {
                        resetSlot()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else if !pdfText.isEmpty && downloadFolder != nil {
                    Button("GO") { startBatch() }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                }
            }
            
            TextEditor(text: $pdfText)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 180)
                .border(Color.gray.opacity(0.2))
                .onChange(of: pdfText) { oldValue, newValue in
                    isComplete = false
                    isCancelled = false
                    failedTracks = []
                }
            
            // Progress section
            if isDownloading {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView()
                        .controlSize(.small)
                    if !currentTrackName.isEmpty {
                        Text("Downloading \(currentTrackIndex)/\(totalTracks): \(currentTrackName)")
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else if totalTracks > 0 {
                        Text("Downloading \(currentTrackIndex)/\(totalTracks)...")
                            .font(.system(size: 11))
                    }
                }
            }
            
            // Completion summary
            if isComplete || isCancelled {
                VStack(alignment: .leading, spacing: 4) {
                    if isCancelled {
                        Text("CANCELLED — \(completedCount)/\(totalTracks) downloaded")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.orange)
                    } else if failedCount == 0 {
                        Text("COMPLETE ✓ — \(completedCount)/\(totalTracks) downloaded")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.green)
                    } else {
                        Text("\(completedCount)/\(totalTracks) downloaded, \(failedCount) failed")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.orange)
                    }
                    
                    if !failedTracks.isEmpty {
                        Button(showErrors ? "Hide errors ▲" : "Show \(failedTracks.count) error(s) ▼") {
                            showErrors.toggle()
                        }
                        .font(.system(size: 11))
                        .buttonStyle(.plain)
                        .foregroundColor(.red)
                        
                        if showErrors {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(failedTracks, id: \.index) { track in
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text("• \(track.trackName)")
                                                .font(.system(size: 10, weight: .medium))
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                            if let error = track.errorMessage {
                                                Text(error)
                                                    .font(.system(size: 9))
                                                    .foregroundColor(.red)
                                                    .lineLimit(2)
                                            }
                                        }
                                    }
                                }
                            }
                            .frame(maxHeight: 80)
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(Color.gray.opacity(0.05))
        .cornerRadius(10)
    }

    func selectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        if panel.runModal() == .OK {
            downloadFolder = panel.url
            isComplete = false
            isCancelled = false
        }
    }

    func startBatch() {
        guard let folder = downloadFolder else { return }
        
        guard folder.startAccessingSecurityScopedResource() else { return }
        defer { folder.stopAccessingSecurityScopedResource() }

        let commands = RobsmusicEngine.buildTrackCommands(pdfText: pdfText)
        guard !commands.isEmpty else { return }
        
        isDownloading = true
        isComplete = false
        isCancelled = false
        totalTracks = commands.count
        currentTrackIndex = 0
        currentTrackName = ""
        completedCount = 0
        failedCount = 0
        failedTracks = []
        showErrors = false
        
        DispatchQueue.global(qos: .userInitiated).async {
            for (i, cmd) in commands.enumerated() {
                // Check if cancelled
                if self.isCancelled { break }
                
                DispatchQueue.main.async {
                    self.currentTrackIndex = i + 1
                    self.currentTrackName = cmd.trackName
                }
                
                var processRef: Process?
                let result = RobsmusicEngine.executeShellCancellable(
                    command: cmd.shellCommand,
                    directory: folder,
                    processRef: &processRef
                )
                
                DispatchQueue.main.async {
                    self.currentProcess = processRef
                }
                
                // Check cancelled again after process finishes
                if self.isCancelled { break }
                
                let trackResult = TrackResult(
                    index: cmd.index,
                    trackName: cmd.trackName,
                    success: result.terminationStatus == 0,
                    errorMessage: result.terminationStatus != 0 ? result.stderr.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                )
                
                DispatchQueue.main.async {
                    if trackResult.success {
                        self.completedCount += 1
                    } else {
                        self.failedCount += 1
                        self.failedTracks.append(trackResult)
                    }
                }
            }
            
            DispatchQueue.main.async {
                self.isDownloading = false
                self.currentTrackName = ""
                self.currentProcess = nil
                
                if !self.isCancelled {
                    self.isComplete = true
                    self.saveAndNumberPlaylist(in: folder)
                }
            }
        }
    }

    func cancelBatch() {
        isCancelled = true
        currentProcess?.terminate()
        currentProcess = nil
    }
    
    func resetSlot() {
        isComplete = false
        isCancelled = false
        currentTrackIndex = 0
        totalTracks = 0
        currentTrackName = ""
        completedCount = 0
        failedCount = 0
        failedTracks = []
        showErrors = false
    }

    func saveAndNumberPlaylist(in folder: URL) {
        let txtURL = folder.appendingPathComponent("playlist.txt")
        let lines = pdfText.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        
        let numberedLines = lines.enumerated().map { (index, line) in
            let cleanLine = line.replacingOccurrences(of: #"^\d+[\.\s\-]+"#, with: "", options: .regularExpression)
            return "\(index + 1). \(cleanLine)"
        }
        
        let finalContent = numberedLines.joined(separator: "\n")
        try? finalContent.write(to: txtURL, atomically: true, encoding: .utf8)
        
        if let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path) {
            let mp3Files = files.filter { $0.hasSuffix(".mp3") }.sorted()
            let m3uContent = "#EXTM3U\n" + mp3Files.joined(separator: "\n")
            let m3uURL = folder.appendingPathComponent("playlist.m3u")
            try? m3uContent.write(to: m3uURL, atomically: true, encoding: .utf8)
        }
    }
}

struct ContentView: View {
    @State private var showYtDlpAlert: Bool = false
    @State private var ytDlpMissing: Bool = false
    @State private var ffmpegMissing: Bool = false
    
    let columns = [
        GridItem(.flexible(), spacing: 20),
        GridItem(.flexible(), spacing: 20)
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("Rob's 6-Slot Batcher").font(.title).bold()
                
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(1...6, id: \.self) { index in
                        DownloadSlot(title: "SLOT \(index)")
                    }
                }
            }
            .padding()
        }
        .frame(minWidth: 850, minHeight: 750)
        .alert("Missing Dependencies", isPresented: $showYtDlpAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(missingMessage())
        }
        .onAppear {
            checkDependencies()
        }
    }
    
    func checkDependencies() {
        ytDlpMissing = !RobsmusicEngine.ytDlpExists()
        ffmpegMissing = !RobsmusicEngine.ffmpegExists()
        if ytDlpMissing || ffmpegMissing {
            showYtDlpAlert = true
        }
    }
    
    func missingMessage() -> String {
        var missing: [String] = []
        if ytDlpMissing { missing.append("yt-dlp at /opt/homebrew/bin/yt-dlp") }
        if ffmpegMissing { missing.append("ffmpeg at /opt/homebrew/bin/ffmpeg") }
        return "Required tools not found:\n\n" + missing.joined(separator: "\n") + "\n\nInstall with: brew install yt-dlp ffmpeg"
    }
}