//
//  YabaiError.swift
//  WindowSwitcher
//
//  Created by Matti Fischbach on 12.09.25.
//


import Foundation


public enum YabaiError: Error {
    case notFound
    case failed(Int32, Data)
    case decoding(Error)
}

public actor YabaiClient: WindowServiceProtocol {
    public let yabaiPath: URL
    
    public init(yabaiPath: String? = nil) {
        self.yabaiPath = yabaiPath.map { URL(fileURLWithPath: $0) } ?? ExecutableResolver.resolve("yabai")
    }
    
    private func run(arguments: [String]) throws -> Data {
        let result = try ProcessRunner.run(yabaiPath, arguments: arguments)
        guard result.status == 0 else { throw YabaiError.failed(result.status, result.stderr) }
        return result.stdout
    }
    
    public func queryWindows() async throws -> [Window] {
        do {
            let data = try run(arguments: ["-m", "query", "--windows"])
            let decoder = JSONDecoder()
            return try decoder.decode([Window].self, from: data)
        } catch let err as YabaiError {
            throw err
        } catch {
            throw YabaiError.decoding(error)
        }
    }
    
    public func focus(space: Int, windowId: String) async throws {
        // run space focus then window focus
        _ = try run(arguments: ["-m", "space", "--focus", "\(space)"])
        _ = try run(arguments: ["-m", "window", "--focus", windowId])
    }
    
    /// Fire-and-forget version of focus that does not block
    nonisolated public func focusFast(space: Int, windowId: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            // Focus space and window
            let task = Process()
            task.launchPath = self.yabaiPath.path
            task.arguments = ["-m", "space", "--focus", "\(space)"]
            try? task.run()
            task.waitUntilExit()  // optional, can also remove for true fire-and-forget
            
            let windowTask = Process()
            windowTask.launchPath = self.yabaiPath.path
            windowTask.arguments = ["-m", "window", "--focus", windowId]
            try? windowTask.run()
            // do not wait for exit for maximum speed
        }
    }
}
