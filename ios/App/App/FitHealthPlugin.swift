import Foundation
import UIKit
import Capacitor
import HealthKit

/// Apple Zdravlje (HealthKit) → Fit Tracker. Samo čitanje: koraci, aktivne
/// kalorije (Move), vežbanje, stajanje, distanca, san, težina i treninzi,
/// sabrani po danu. JS strana (app.js, syncHealthKit) to upisuje istim
/// applyActivityImport kao uvoz iz Prečice.
@objc(FitHealthPlugin)
public class FitHealthPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "FitHealthPlugin"
    public let jsName = "FitHealth"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "isAvailable", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "requestAuthorization", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "readDays", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openSystem", returnType: CAPPluginReturnPromise)
    ]

    private let healthStore = HKHealthStore()

    // DateFormatter je bezbedan za čitanje iz više niti; namerno nije lazy.
    private let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>()
        let quantities: [HKQuantityTypeIdentifier] = [
            .stepCount, .activeEnergyBurned, .appleExerciseTime, .distanceWalkingRunning, .bodyMass
        ]
        for id in quantities {
            if let type = HKObjectType.quantityType(forIdentifier: id) {
                types.insert(type)
            }
        }
        let categories: [HKCategoryTypeIdentifier] = [.sleepAnalysis, .appleStandHour]
        for id in categories {
            if let type = HKObjectType.categoryType(forIdentifier: id) {
                types.insert(type)
            }
        }
        types.insert(HKObjectType.workoutType())
        return types
    }

    /// Otvara Podešavanja aplikacije (dozvole za obaveštenja) ili app Zdravlje.
    @objc func openSystem(_ call: CAPPluginCall) {
        let target = call.getString("target") ?? "settings"
        let address = target == "health" ? "x-apple-health://" : UIApplication.openSettingsURLString
        DispatchQueue.main.async {
            guard let url = URL(string: address) else {
                call.resolve(["opened": false])
                return
            }
            UIApplication.shared.open(url, options: [:]) { opened in
                call.resolve(["opened": opened])
            }
        }
    }

    @objc func isAvailable(_ call: CAPPluginCall) {
        call.resolve(["available": HKHealthStore.isHealthDataAvailable()])
    }

    @objc func requestAuthorization(_ call: CAPPluginCall) {
        guard HKHealthStore.isHealthDataAvailable() else {
            call.reject("Zdravlje nije dostupno na ovom uređaju.", "UNAVAILABLE")
            return
        }
        let types = readTypes
        // Prozor za dozvolu prikazuje sistem; poziv ide sa glavne niti, jer
        // Capacitor plugin metode inače stižu na pozadinskoj niti.
        DispatchQueue.main.async {
            self.healthStore.requestAuthorization(toShare: nil, read: types) { success, error in
                if let error = error {
                    call.reject(error.localizedDescription, "AUTHORIZATION", error)
                    return
                }
                call.resolve(["requested": success])
            }
        }
    }

    /// { days: 7 } → { days: [{ date, steps, moveKcal, exerciseMin, distanceKm,
    /// standHours, sleepHours, weightKg, workouts: [{ name, durationSec, kcal }] }] }
    /// iOS ne kaže da li je čitanje odbijeno; tada stižu prazni dani.
    @objc func readDays(_ call: CAPPluginCall) {
        guard HKHealthStore.isHealthDataAvailable() else {
            call.reject("Zdravlje nije dostupno na ovom uređaju.", "UNAVAILABLE")
            return
        }
        let dayCount = max(1, min(31, call.getInt("days", 7)))
        let calendar = Calendar.current
        let now = Date()
        let startOfToday = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -(dayCount - 1), to: startOfToday) else {
            call.reject("Neispravan opseg datuma.", "RANGE")
            return
        }

        // Upiti se završavaju na različitim nitima; rezultati idu u jedan
        // zaključan objekat (ne u zarobljene var-ove, zbog @Sendable closure-a).
        let collected = HealthCollector()
        let group = DispatchGroup()

        let cumulative: [(String, HKQuantityTypeIdentifier, HKUnit)] = [
            ("steps", .stepCount, HKUnit.count()),
            ("moveKcal", .activeEnergyBurned, HKUnit.kilocalorie()),
            ("exerciseMin", .appleExerciseTime, HKUnit.minute()),
            ("distanceKm", .distanceWalkingRunning, HKUnit.meterUnit(with: .kilo))
        ]
        for (field, id, unit) in cumulative {
            group.enter()
            dailySums(id, unit: unit, start: start, end: now) { result in
                collected.update { $0.sums[field] = result }
                group.leave()
            }
        }

        // Stajanje: broj sati u kojima je „stood“.
        if let standType = HKObjectType.categoryType(forIdentifier: .appleStandHour) {
            group.enter()
            samples(standType, start: start, end: now) { list in
                var counts: [String: Int] = [:]
                for case let sample as HKCategorySample in list where sample.value == HKCategoryValueAppleStandHour.stood.rawValue {
                    counts[self.dayFormatter.string(from: sample.startDate), default: 0] += 1
                }
                collected.update { $0.standHours = counts }
                group.leave()
            }
        }

        // San: spojeni intervali sna (Watch i iPhone se preklapaju), upisani na
        // dan buđenja. Vrednosti: 1 asleep/unspecified, 3 core, 4 deep, 5 REM.
        if let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            group.enter()
            let sleepStart = calendar.date(byAdding: .hour, value: -18, to: start) ?? start
            samples(sleepType, start: sleepStart, end: now) { list in
                var intervals: [String: [(Date, Date)]] = [:]
                let asleepValues: Set<Int> = [1, 3, 4, 5]
                for case let sample as HKCategorySample in list where asleepValues.contains(sample.value) {
                    guard sample.endDate >= start else { continue }
                    intervals[self.dayFormatter.string(from: sample.endDate), default: []].append((sample.startDate, sample.endDate))
                }
                var hours: [String: Double] = [:]
                for (day, ranges) in intervals {
                    let sorted = ranges.sorted { $0.0 < $1.0 }
                    var total: TimeInterval = 0
                    var current: (Date, Date)?
                    for range in sorted {
                        if let open = current, range.0 <= open.1 {
                            current = (open.0, max(open.1, range.1))
                        } else {
                            if let open = current {
                                total += open.1.timeIntervalSince(open.0)
                            }
                            current = range
                        }
                    }
                    if let open = current {
                        total += open.1.timeIntervalSince(open.0)
                    }
                    if total > 0 {
                        hours[day] = total / 3600
                    }
                }
                collected.update { $0.sleepHours = hours }
                group.leave()
            }
        }

        // Težina: poslednje merenje u danu.
        if let massType = HKObjectType.quantityType(forIdentifier: .bodyMass) {
            group.enter()
            samples(massType, start: start, end: now) { list in
                var latest: [String: (Date, Double)] = [:]
                for case let sample as HKQuantitySample in list {
                    let day = self.dayFormatter.string(from: sample.endDate)
                    let kg = sample.quantity.doubleValue(for: HKUnit.gramUnit(with: .kilo))
                    if let existing = latest[day], existing.0 > sample.endDate {
                        continue
                    }
                    latest[day] = (sample.endDate, kg)
                }
                let values = latest.mapValues { $0.1 }
                collected.update { $0.weights = values }
                group.leave()
            }
        }

        // Treninzi zabeleženi na satu ili telefonu.
        group.enter()
        samples(HKObjectType.workoutType(), start: start, end: now) { list in
            var byDay: [String: [[String: Any]]] = [:]
            for case let workout as HKWorkout in list {
                var item: [String: Any] = [
                    "name": FitHealthPlugin.workoutName(workout.workoutActivityType),
                    "durationSec": Int(workout.duration.rounded())
                ]
                if let kcal = FitHealthPlugin.workoutKcal(workout), kcal > 0 {
                    item["kcal"] = Int(kcal.rounded())
                }
                byDay[self.dayFormatter.string(from: workout.startDate), default: []].append(item)
            }
            collected.update { $0.workouts = byDay }
            group.leave()
        }

        let formatter = dayFormatter
        group.notify(queue: .global(qos: .userInitiated)) {
            let result = collected.snapshot()
            var days: [[String: Any]] = []
            for offset in 0..<dayCount {
                guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
                let key = formatter.string(from: date)
                var day: [String: Any] = ["date": key]
                for (field, values) in result.sums {
                    if let value = values[key], value > 0 {
                        day[field] = value
                    }
                }
                if let value = result.standHours[key], value > 0 { day["standHours"] = value }
                if let value = result.sleepHours[key], value > 0 { day["sleepHours"] = value }
                if let value = result.weights[key], value > 0 { day["weightKg"] = value }
                if let list = result.workouts[key], !list.isEmpty { day["workouts"] = list }
                days.append(day)
            }
            call.resolve(["days": days])
        }
    }

    private func dailySums(_ id: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date, completion: @escaping ([String: Double]) -> Void) {
        guard let type = HKObjectType.quantityType(forIdentifier: id) else {
            completion([:])
            return
        }
        var interval = DateComponents()
        interval.day = 1
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let query = HKStatisticsCollectionQuery(
            quantityType: type,
            quantitySamplePredicate: predicate,
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: interval
        )
        query.initialResultsHandler = { _, results, _ in
            var out: [String: Double] = [:]
            results?.enumerateStatistics(from: start, to: end) { statistics, _ in
                if let sum = statistics.sumQuantity() {
                    out[self.dayFormatter.string(from: statistics.startDate)] = sum.doubleValue(for: unit)
                }
            }
            completion(out)
        }
        healthStore.execute(query)
    }

    private func samples(_ type: HKSampleType, start: Date, end: Date, completion: @escaping ([HKSample]) -> Void) {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, results, _ in
            completion(results ?? [])
        }
        healthStore.execute(query)
    }

    private static func workoutKcal(_ workout: HKWorkout) -> Double? {
        if #available(iOS 16.0, *) {
            if let type = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
               let sum = workout.statistics(for: type)?.sumQuantity() {
                return sum.doubleValue(for: HKUnit.kilocalorie())
            }
        }
        return workout.totalEnergyBurned?.doubleValue(for: HKUnit.kilocalorie())
    }

    private static func workoutName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: return "Trčanje"
        case .walking: return "Hodanje"
        case .hiking: return "Planinarenje"
        case .cycling: return "Biciklizam"
        case .swimming: return "Plivanje"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Teretana"
        case .highIntensityIntervalTraining: return "HIIT"
        case .coreTraining: return "Core"
        case .yoga: return "Joga"
        case .pilates: return "Pilates"
        case .elliptical: return "Eliptični"
        case .rowing: return "Veslanje"
        case .stairClimbing, .stairs: return "Stepenice"
        case .dance, .cardioDance: return "Ples"
        case .soccer: return "Fudbal"
        case .basketball: return "Košarka"
        case .tennis: return "Tenis"
        case .boxing, .kickboxing: return "Boks"
        case .crossTraining, .mixedCardio: return "Kardio"
        case .flexibility, .cooldown: return "Istezanje"
        default: return "Trening"
        }
    }
}

/// Rezultati HealthKit upita, sabrani sa više niti pod bravom.
private final class HealthCollector {
    struct Values {
        var sums: [String: [String: Double]] = [:]
        var standHours: [String: Int] = [:]
        var sleepHours: [String: Double] = [:]
        var weights: [String: Double] = [:]
        var workouts: [String: [[String: Any]]] = [:]
    }

    private let lock = NSLock()
    private var values = Values()

    func update(_ change: (inout Values) -> Void) {
        lock.lock()
        change(&values)
        lock.unlock()
    }

    func snapshot() -> Values {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}
