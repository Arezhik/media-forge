import Foundation

/// How one activity-map change should hit the results table.
public struct ActivityRefreshPlan: Equatable {
    public var coalesce: Bool
    public var rowScoped: Bool
    public var recountHeader: Bool
    public var changedKeys: Set<String>

    public init(coalesce: Bool, rowScoped: Bool, recountHeader: Bool, changedKeys: Set<String>) {
        self.coalesce = coalesce
        self.rowScoped = rowScoped
        self.recountHeader = recountHeader
        self.changedKeys = changedKeys
    }
}

/// Decides refresh scope from the activity map before and after one assignment.
public enum ActivityRefreshPlanning {
    /// Ordinary progress redraws wait for the 100 ms coalescer. Terminal row updates do not.
    public static func coalesces(_ activity: OptimizeActivity) -> Bool {
        switch activity {
        case .optimizing, .verifying:
            return true
        case .waiting, .optimized, .failed:
            return false
        }
    }

    public static func plan(
        old: [String: OptimizeActivity],
        new: [String: OptimizeActivity]
    ) -> ActivityRefreshPlan {
        var changed: Set<String> = []
        changed.reserveCapacity(1)
        for key in Set(old.keys).union(new.keys) where old[key] != new[key] {
            changed.insert(key)
        }
        if changed.isEmpty {
            return ActivityRefreshPlan(coalesce: false, rowScoped: false, recountHeader: false, changedKeys: [])
        }
        if changed.count != 1 {
            let recount = changed.contains { key in
                if case .optimized = new[key] { return true }
                return false
            }
            return ActivityRefreshPlan(
                coalesce: false,
                rowScoped: false,
                recountHeader: recount,
                changedKeys: changed
            )
        }
        let key = changed.first ?? ""
        switch new[key] {
        case .optimizing, .verifying:
            return ActivityRefreshPlan(coalesce: true, rowScoped: true, recountHeader: false, changedKeys: changed)
        case .optimized:
            return ActivityRefreshPlan(coalesce: false, rowScoped: true, recountHeader: true, changedKeys: changed)
        case .failed, .waiting, nil:
            return ActivityRefreshPlan(coalesce: false, rowScoped: true, recountHeader: false, changedKeys: changed)
        }
    }
}

/// Collapses a synchronous burst of activity assignments into one notification.
public struct ActivityRefreshBurst: Equatable {
    public private(set) var notifications = 0
    public private(set) var coalesce = false
    public private(set) var recountHeader = false
    public private(set) var changedKeys: Set<String> = []
    public private(set) var needsDelivery = false

    private var queued = false
    private var sawImmediate = false
    private var sawProgress = false

    public init() {}

    /// Records one map assignment. True only for the first change in a burst.
    public mutating func note(
        old: [String: OptimizeActivity],
        new: [String: OptimizeActivity]
    ) -> Bool {
        let plan = ActivityRefreshPlanning.plan(old: old, new: new)
        if plan.changedKeys.isEmpty {
            return false
        }
        changedKeys.formUnion(plan.changedKeys)
        if plan.recountHeader {
            recountHeader = true
        }
        if plan.coalesce {
            sawProgress = true
        } else {
            sawImmediate = true
        }
        coalesce = sawProgress && !sawImmediate
        if queued {
            return false
        }
        queued = true
        needsDelivery = true
        notifications += 1
        return true
    }

    public var rowScoped: Bool { changedKeys.count == 1 }

    public mutating func delivered() {
        queued = false
        needsDelivery = false
        coalesce = false
        recountHeader = false
        changedKeys = []
        sawImmediate = false
        sawProgress = false
    }
}

/// The waiting column for a run, built off to the side so the table is assigned once.
public enum OptimizeActivityMap {
    public static func waiting(_ keys: [String]) -> [String: OptimizeActivity] {
        var map: [String: OptimizeActivity] = [:]
        map.reserveCapacity(keys.count)
        for key in keys {
            map[key] = .waiting
        }
        return map
    }
}
