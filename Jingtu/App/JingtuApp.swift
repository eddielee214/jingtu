import SwiftUI

@main
struct JingtuApp: App {
    @State private var model = AppModel()

    init() {
        // 上次没清掉的分享临时文件和「用其他应用打开」的副本，启动时一律删掉
        ImageExportService.clearShareDirectory()
        ImagePickerService.cleanInbox()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(model.settings)
                .tint(DS.Palette.accentInk)
                .onOpenURL { url in model.open(url: url) }
                #if DEBUG
                .task { await DebugLaunch.run(model) }
                #endif
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Namespace private var transition

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            HomeView(transition: transition)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .batch:
                        BatchView()
                            .zoomTransition(sourceID: model.importSourceID, in: transition)
                    case .editor(let id):
                        if let doc = model.document(id) {
                            EditorView(document: doc)
                                .zoomTransition(sourceID: model.importSourceID, in: transition)
                        } else {
                            ContentUnavailableView("图片已关闭", systemImage: "photo")
                        }
                    }
                }
        }
        .overlay(alignment: .top) { ToastView() }
    }
}

extension View {
    /// iOS 18 起用系统的缩放转场(从首页的导入卡片展开)，更早的系统用默认推入
    @ViewBuilder
    func zoomTransition(sourceID: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
    }

    @ViewBuilder
    func zoomSource(id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }
}
