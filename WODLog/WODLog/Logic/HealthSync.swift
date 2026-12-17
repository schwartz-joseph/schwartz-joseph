import Foundation
import HealthKit
import SwiftData

/// Saves logged workouts to Apple Health as Cross Training workouts (when turned on in Progress → Settings).
enum HealthSync {
    static let enabledKey = "healthEnabled"
    static let classMinutesKey = "healthClassMinutes"

    static let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static var classMinutes: Int {
        let v = UserDefaults.standard.integer(forKey: classMinutesKey)
        return v > 0 ? v : 60
    }

    static func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
            return store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
        } catch {
            return false
        }
    }

    /// Writes the workout once; edits don't create duplicates.
    @MainActor
    static func saveIfEnabled(_ log: WorkoutLog) {
        guard isEnabled, isAvailable, log.healthWorkoutID == nil else { return }
        guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { return }

        let duration = TimeInterval(classMinutes * 60)
        // Today's workouts end now; past-dated ones end at the logged date.
        let end = Calendar.current.isDateInToday(log.date) ? Date() : log.date
        let start = end.addingTimeInterval(-duration)
        let title = log.benchmarkName ?? log.title

        Task {
            do {
                let config = HKWorkoutConfiguration()
                config.activityType = .crossTraining
                config.locationType = .indoor
                let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
                try await builder.beginCollection(at: start)
                try await builder.addMetadata([HKMetadataKeyWorkoutBrandName: "WOD Log: \(title)"])
                try await builder.endCollection(at: end)
                if let workout = try await builder.finishWorkout() {
                    await MainActor.run {
                        log.healthWorkoutID = workout.uuid.uuidString
                        try? log.modelContext?.save()
                    }
                }
            } catch {
                // Health is optional; ignore failures (e.g. permission revoked).
            }
        }
    }
}
