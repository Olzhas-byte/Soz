import ActivityKit
import AlarmKit
import EventKit
import SwiftData
import SwiftUI
import UserNotifications
import FactoryCore

/// Keeps notifications, alarms and calendar events in step with the tasks.
/// Each kind is off until the person turns it on, and only then iOS asks for the permission.
@MainActor
final class TaskReminders: NSObject, ObservableObject {
    enum Kind: String, CaseIterable {
        case notifications, alarms, calendar
    }

    @Published private(set) var enabled: Set<Kind> {
        didSet { defaults.set(enabled.map(\.rawValue), forKey: "taskReminders") }
    }
    /// How long before a task with an hour.
    @Published var minutesBefore: Int {
        didSet { defaults.set(minutesBefore, forKey: "reminderMinutesBefore") }
    }

    private let defaults = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()
    private lazy var events = EKEventStore()
    private var running: Task<Void, Never>?
    private let log = FactoryCore.Log(category: "reminders")

    override init() {
        enabled = Set((UserDefaults.standard.stringArray(forKey: "taskReminders") ?? []).compactMap(Kind.init(rawValue:)))
        minutesBefore = UserDefaults.standard.integer(forKey: "reminderMinutesBefore")
        super.init()
        center.delegate = self
    }

    /// Alarms that ring in silent mode came with iOS 26. Earlier an alarm is an ordinary notification.
    static var hasAlarms: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    /// False if the person did not give the permission.
    func set(_ kind: Kind, on isOn: Bool) async -> Bool {
        guard isOn else {
            enabled.remove(kind)
            return true
        }
        guard await isAllowed(kind) else { return false }
        enabled.insert(kind)
        return true
    }

    private func isAllowed(_ kind: Kind) async -> Bool {
        do {
            switch kind {
            case .notifications:
                return try await center.requestAuthorization(options: [.alert, .sound])
            case .alarms:
                guard #available(iOS 26.0, *) else { return false }
                return try await AlarmManager.shared.requestAuthorization() == .authorized
            case .calendar:
                return try await events.requestFullAccessToEvents()
            }
        } catch {
            log.error("no permission for \(kind.rawValue): \(error.localizedDescription)")
            return false
        }
    }

    /// Permissions can be taken back in the settings of iOS.
    private func dropWithdrawn() async {
        if enabled.contains(.notifications), await center.notificationSettings().authorizationStatus == .denied {
            enabled.remove(.notifications)
        }
        if enabled.contains(.calendar), EKEventStore.authorizationStatus(for: .event) != .fullAccess {
            enabled.remove(.calendar)
        }
        if #available(iOS 26.0, *), enabled.contains(.alarms), AlarmManager.shared.authorizationState == .denied {
            enabled.remove(.alarms)
        }
    }

    // MARK: - Keeping in step

    /// Calls run one after another, each with the tasks as they were when it was made.
    func sync(_ tasks: [TaskItem]) async {
        // The database did not open and looks empty: that is no reason to delete alarms and events.
        guard !Storage.isTemporary else { return }
        let plans = tasks.map(\.plan)
        let previous = running
        let next = Task {
            await previous?.value
            await apply(plans)
        }
        running = next
        await next.value
    }

    private func apply(_ plans: [TaskPlan]) async {
        await dropWithdrawn()
        if #available(iOS 26.0, *) { await setAlarms(plans) }
        await setNotifications(plans)
        if enabled.contains(.calendar) { writeEvents(plans) }
    }

    private func setNotifications(_ plans: [TaskPlan]) async {
        center.removeAllPendingNotificationRequests()
        center.removeDeliveredNotifications(withIdentifiers: plans.filter(\.isDone).map(\.id))
        guard enabled.contains(.notifications) else { return }
        let upcoming = plans
            .filter { !(enabled.contains(.alarms) && $0.alarm() != nil) }
            .compactMap { plan in plan.reminder(minutesBefore: minutesBefore).map { (plan, $0) } }
            .sorted { $0.1 < $1.1 }
        // iOS keeps at most 64; the rest are added when the app is opened again.
        for (plan, date) in upcoming.prefix(60) {
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = plan.dueHasTime
                ? plan.due?.formatted(date: .omitted, time: .shortened) ?? ""
                : String(localized: "Today")
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: plan.id, content: content, trigger: trigger))
            } catch {
                log.error("reminder not set: \(error.localizedDescription)")
            }
        }
    }

    @available(iOS 26.0, *)
    private func setAlarms(_ plans: [TaskPlan]) async {
        let key = "taskAlarms"
        let manager = AlarmManager.shared
        // What each alarm was set for, to see if the task has changed since.
        var set = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        guard enabled.contains(.alarms) || !set.isEmpty else { return }
        var wanted: [String: TaskPlan] = [:]
        if enabled.contains(.alarms) {
            for plan in plans where plan.alarm() != nil { wanted[plan.id] = plan }
        }
        for alarm in (try? manager.alarms) ?? [] {
            let id = alarm.id.uuidString
            if let plan = wanted[id], set[id] == plan.signature {
                wanted[id] = nil
            } else if alarm.state != .alerting {
                try? manager.cancel(id: alarm.id)
            }
        }
        set = set.filter { id, _ in plans.contains { $0.id == id && $0.alarm() != nil } && enabled.contains(.alarms) }
        for (id, plan) in wanted {
            guard let uuid = UUID(uuidString: id), let date = plan.alarm() else { continue }
            let alert = AlarmPresentation.Alert(
                title: "\(plan.title)",
                stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill")
            )
            let attributes = AlarmAttributes<TaskAlarm>(
                presentation: AlarmPresentation(alert: alert),
                metadata: TaskAlarm(),
                tintColor: AppContent.theme.accent
            )
            do {
                _ = try await manager.schedule(id: uuid, configuration: .alarm(schedule: .fixed(date), attributes: attributes, stopIntent: nil, secondaryIntent: nil, sound: .default))
                set[id] = plan.signature
            } catch {
                log.error("alarm not set: \(error.localizedDescription)")
            }
        }
        defaults.set(set, forKey: key)
    }

    /// Adds tasks with a date to the calendar, moves the events when the tasks change, removes them with the tasks.
    /// Touches only events that Soz has made: their identifiers are kept here.
    private func writeEvents(_ plans: [TaskPlan]) {
        let key = "taskEvents"
        var written = defaults.dictionary(forKey: key) as? [String: [String]] ?? [:]
        func saved(_ id: String) -> EKEvent? {
            written[id]?.first.flatMap { events.event(withIdentifier: $0) }
        }
        let today = Calendar.current.startOfDay(for: Date())
        let dated = Set(plans.filter { $0.due != nil }.map(\.id))
        do {
            for id in written.keys where !dated.contains(id) {
                if let event = saved(id) { try events.remove(event, span: .thisEvent, commit: true) }
                written[id] = nil
            }
            for plan in plans {
                guard let due = plan.due, written[plan.id]?.last != plan.signature else { continue }
                if written[plan.id] == nil, plan.isDone || due < today { continue }
                let event = saved(plan.id) ?? EKEvent(eventStore: events)
                event.title = plan.title
                event.isAllDay = !plan.dueHasTime
                event.startDate = due
                event.endDate = plan.dueHasTime ? due.addingTimeInterval(3600) : due
                if event.calendar == nil { event.calendar = events.defaultCalendarForNewEvents }
                try events.save(event, span: .thisEvent, commit: true)
                written[plan.id] = [event.eventIdentifier ?? "", plan.signature]
            }
        } catch {
            log.error("calendar not written: \(error.localizedDescription)")
        }
        defaults.set(written, forKey: key)
    }
}

@available(iOS 26.0, *)
private struct TaskAlarm: AlarmMetadata {}

extension TaskReminders: UNUserNotificationCenterDelegate {
    /// Also while Soz itself is on the screen.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// A tap on a reminder opens the tasks.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { UserDefaults.standard.set("tasks", forKey: "homeSection") }
    }
}

/// Watches the tasks wherever they are changed and brings the reminders in step.
struct TaskSync: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var reminders: TaskReminders
    @Query private var tasks: [TaskItem]

    private var state: Int {
        var hasher = Hasher()
        for task in tasks {
            hasher.combine(task.plan.signature)
            hasher.combine(task.isAlarm)
            hasher.combine(task.isDone)
        }
        hasher.combine(reminders.enabled)
        hasher.combine(reminders.minutesBefore)
        hasher.combine(scenePhase == .active)
        return hasher.finalize()
    }

    func body(content: Content) -> some View {
        content.task(id: state) {
            // Several changes at once make one update.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            for task in tasks where task.uid.isEmpty { task.uid = UUID().uuidString }
            await reminders.sync(tasks)
        }
    }
}
