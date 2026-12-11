import SwiftUI

extension ContentView {
    func observingOpenDocumentChanges(_ content: some View, scenePhase: ScenePhase) -> some View {
        let targets = standaloneDocumentWatchTargets
        return content
            .task(id: DocumentWatchPlan(targets: targets, scenePhase: scenePhase)) {
                await watchStandaloneDocuments(targets)
            }
            .onDisappear {
                externalChangeScanGeneration.invalidate()
            }
    }

    struct DocumentWatchPlan: Equatable {
        let targets: [DocumentWatchTarget]
        let scenePhase: ScenePhase
    }

    struct DocumentWatchTarget: Hashable, Sendable {
        let sessionID: UUID
        let url: URL
    }

    var standaloneDocumentWatchTargets: [DocumentWatchTarget] {
        let folder = workspaceFolder?.url.standardizedFileURL.pathComponents
        return workspace.documents.compactMap { document in
            guard let url = document.fileURL else { return nil }
            // FSEvents already observes files under the current workspace.
            if let folder, url.standardizedFileURL.pathComponents.starts(with: folder) { return nil }
            return DocumentWatchTarget(sessionID: document.sessionID, url: url)
        }
    }

    func watchStandaloneDocuments(_ targets: [DocumentWatchTarget]) async {
        await withTaskGroup(of: Void.self) { group in
            for target in targets {
                group.addTask { await watchStandaloneDocument(target) }
            }
        }
    }

    private func watchStandaloneDocument(_ target: DocumentWatchTarget) async {
        var rearm: Bool
        repeat {
            guard !Task.isCancelled,
                  let live = workspace.documents.first(where: { $0.sessionID == target.sessionID }),
                  live.fileURL == target.url,
                  let watchURL = await documentAccessService.resolveFileWatchURL(for: live),
                  workspace.documents.contains(where: {
                      $0.sessionID == target.sessionID && $0.fileURL == target.url
                  }) else { return }
            rearm = false
            for await event in OpenDocumentFileWatch.events(at: watchURL) {
                if event != .ready {
                    // Coalesce a write burst. An atomic replacement also gets
                    // time to put the new file at the original path.
                    try? await Task.sleep(for: .milliseconds(120))
                }
                guard !Task.isCancelled else { return }
                checkForExternalFileChanges(sessionID: target.sessionID)
                rearm = event == .invalidated
            }
        } while rearm
    }
}
