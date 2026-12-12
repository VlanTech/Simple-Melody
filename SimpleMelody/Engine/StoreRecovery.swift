// 作品库启动状态。打开失败时保留文件，只有显式重试才再次打开同一个持久库。

import Foundation
import Combine
import SwiftData

struct StoreOpenFailure {
    let description: String

    init(_ error: Error) {
        let error = error as NSError
        var lines = [error.localizedDescription]
        if let reason = error.localizedFailureReason, !lines.contains(reason) {
            lines.append(reason)
        }
        lines.append("\(error.domain) (\(error.code))")
        description = lines.joined(separator: "\n")
    }
}

@MainActor
final class StoreRecoveryController: ObservableObject {
    enum State {
        case opening
        case ready(ModelContainer)
        case failed(StoreOpenFailure)
    }

    typealias OpenStore = (Schema, ModelConfiguration) throws -> ModelContainer

    @Published private(set) var state: State = .opening
    @Published private(set) var viewRevision = 0
    let storeURL: URL
    private var lastRestoreToken: UUID?

    private let schema: Schema
    private let configuration: ModelConfiguration
    private let openStore: OpenStore
    private let onOpen: (ModelContainer) -> Void

    init(
        schema: Schema,
        configuration: ModelConfiguration,
        openStore: @escaping OpenStore = { schema, configuration in
            try ModelContainer(for: schema, configurations: [configuration])
        },
        onOpen: @escaping (ModelContainer) -> Void = { _ in }
    ) {
        self.schema = schema
        self.configuration = configuration
        storeURL = configuration.url
        self.openStore = openStore
        self.onOpen = onOpen
        retry()
    }

    /// 成功后保留这一个容器；失败后只重试原配置，不删除文件，也不换成临时库。
    func retry() {
        if case .ready = state { return }
        state = .opening
        do {
            let container = try openStore(schema, configuration)
            onOpen(container)
            state = .ready(container)
        } catch {
            state = .failed(StoreOpenFailure(error))
        }
    }

    /// 仅在显式恢复成功后重开；多窗口收到同一通知也只重开一次。
    func reloadAfterRestore(token: UUID) {
        guard token != lastRestoreToken else { return }
        lastRestoreToken = token
        state = .opening
        viewRevision += 1
        retry()
    }
}
