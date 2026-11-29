import CoreML
import Vision

nonisolated extension VNRequest {
    /// 模拟器没有神经网络引擎，Vision 会报「Could not create inference context」。只在模拟器里改用 CPU，真机不受影响。
    func useCPUOnSimulator() {
        #if targetEnvironment(simulator)
        guard #available(iOS 17.0, *) else { usesCPUOnly = true; return }
        guard let cpu = MLComputeDevice.allComputeDevices.first(where: { if case .cpu = $0 { true } else { false } }),
              let stages = try? supportedComputeStageDevices.keys else { return }
        for stage in stages { setComputeDevice(cpu, for: stage) }
        #endif
    }
}
