import Foundation
import HealthKit

/// Reads only Apple Watch active energy written to the Health app. Resting/basal energy is
/// deliberately excluded because it is already represented by the daily calorie target.
final class HealthKitManager {
    static let shared = HealthKitManager()

    private let store = HKHealthStore()
    private let activeEnergy = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)!

    func requestAuthorization(completion: @escaping (Result<Void, Error>) -> Void) {
        guard HKHealthStore.isHealthDataAvailable() else {
            let error = NSError(domain: "YuFanHealth", code: 1, userInfo: [NSLocalizedDescriptionKey: "此设备不支持 Apple 健康"])
            DispatchQueue.main.async { completion(.failure(error)) }
            return
        }
        let readTypes: Set<HKObjectType> = [activeEnergy]
        store.requestAuthorization(toShare: Set<HKSampleType>(), read: readTypes) { success, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(error))
                } else if success {
                    completion(.success(()))
                } else {
                    let e = NSError(domain: "YuFanHealth", code: 2, userInfo: [NSLocalizedDescriptionKey: "未能获得 Apple 健康读取权限"])
                    completion(.failure(e))
                }
            }
        }
    }

    /// Returns (active energy kcal from Apple Watch samples, number of Watch samples).
    func fetchTodayWatchActiveEnergy(completion: @escaping (Result<(kcal: Double, samples: Int), Error>) -> Void) {
        guard HKHealthStore.isHealthDataAvailable() else {
            let error = NSError(domain: "YuFanHealth", code: 1, userInfo: [NSLocalizedDescriptionKey: "此设备不支持 Apple 健康"])
            DispatchQueue.main.async { completion(.failure(error)) }
            return
        }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let query = HKSampleQuery(sampleType: activeEnergy, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { [weak self] _, samples, error in
            guard self != nil else { return }
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            var total = 0.0
            var watchSamples = 0
            for case let sample as HKQuantitySample in (samples ?? []) {
                let sourceName = sample.sourceRevision.source.name.lowercased()
                let productType = (sample.sourceRevision.productType ?? "").lowercased()
                let deviceName = (sample.device?.name ?? "").lowercased()
                let deviceModel = (sample.device?.model ?? "").lowercased()
                let isWatch = sourceName.contains("watch")
                    || productType.contains("watch")
                    || deviceName.contains("watch")
                    || deviceModel.contains("watch")
                if isWatch {
                    total += sample.quantity.doubleValue(for: .kilocalorie())
                    watchSamples += 1
                }
            }
            DispatchQueue.main.async { completion(.success((total, watchSamples))) }
        }
        store.execute(query)
    }
}
