//
//  ProcessRunner.swift
//  WindowSwitcher
//
//  Runs a command-line tool (yabai, AeroSpace) and collects what it prints.
//

import Foundation

enum ProcessRunner {
    struct Output {
        let status: Int32
        let stdout: Data
        let stderr: Data
    }

    /// Runs `executable` and waits for it. Both outputs are read while it runs: a pipe holds only
    /// 64 KB, and a tool that can't write the rest (a long window list) would never finish.
    static func run(_ executable: URL, arguments: [String]) throws -> Output {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try process.run()

        final class Box: @unchecked Sendable { var data = Data() }
        let stderr = Box()
        let stderrRead = DispatchGroup()
        stderrRead.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderr.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            stderrRead.leave()
        }
        let stdout = outPipe.fileHandleForReading.readDataToEndOfFile()
        stderrRead.wait()
        process.waitUntilExit()
        return Output(status: process.terminationStatus, stdout: stdout, stderr: stderr.data)
    }
}
