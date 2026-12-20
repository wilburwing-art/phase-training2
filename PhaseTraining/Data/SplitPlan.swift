// SplitPlan.swift: which session template each lift day of a no-sport week is
// built from (PLAN-workout-generator.md, Templates in the first release).
//
// The template depends only on the days per week, the focus and the day's lift
// index. The planner keeps a moved day's lift index, so it keeps its template.
// Sport users keep `WorkoutFocus.lift` and `ComplementFocus.templateId`.

import Foundation

enum SplitPlan {

    /// Template id for one lift day, or nil for an endurance focus, which is
    /// served the written endurance circuits. Days per week outside 1 to 6 use
    /// the nearest week. A lift index past the week starts it again.
    static func templateId(daysPerWeek: Int, focus: TrainingGoal, liftIndex: Int) -> String? {
        guard let objective = TemplateObjective(focus: focus) else { return nil }
        let week = week(days: daysPerWeek)
        return "\(week[max(0, liftIndex) % week.count])-\(objective.rawValue)"
    }

    /// Template ids without their objective, in lift index order.
    private static func week(days: Int) -> [String] {
        switch days {
        case ...1: return ["full-body-a"]
        case 2:    return ["full-body-a", "full-body-b"]
        case 3:    return ["full-body-a", "full-body-b", "full-body-c"]
        case 4:    return ["upper-a", "lower-a", "upper-b", "lower-b"]
        case 5:    return ["upper-a", "lower-a", "upper-b", "lower-b", "full-body-c"]
        default:   return ["upper-a", "lower-a", "upper-b", "lower-b", "upper-a", "lower-a"]
        }
    }
}

extension TemplateObjective {
    /// The template version a training focus is built from. Sport performance
    /// is the default when no focus was picked, so it takes the general one.
    /// Endurance has no template.
    init?(focus: TrainingGoal) {
        switch focus {
        case .strength:         self = .strength
        case .size:             self = .size
        case .sportPerformance: self = .general
        case .endurance:        return nil
        }
    }
}
