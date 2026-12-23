// WeeklySetBands.swift: weekly hard set range per muscle bucket, by training
// emphasis and experience. Counted the way `SetLedger` counts: 1 for a primary
// muscle, 0.5 for a secondary one. Over the ceiling is an error in a built
// week. Under the floor is reported, since a short week cannot reach them all.
//
// Sources
// - Size: the owner's ranges of 2026-12-16. ACSM's 2026 position stand
//   (doi 10.1249/MSS.0000000000003897) ties size to 10 or more sets a week,
//   which every one of these ranges reaches.
// - Strength: Ralston 2017 (doi 10.1007/s40279-017-0762-7) groups weekly sets
//   per exercise as low (5 or fewer), medium (5 to 9) and high (10 or more),
//   with medium for novices and medium or high above that. 6 to 12 starts over
//   the low group, and a beginner's scaled range is 5 to 9.
// - Strength sits under size because Pelland 2026 (doi
//   10.1007/s40279-025-02344-w) found returns fall off faster for strength. It
//   also found the 0.5 credit for indirect sets fit the evidence best.
// - Glutes for size end at 16 where the owner's range ended at 12. Squats,
//   hinges and lunges each tag the glutes, so mid-range quads and hamstrings
//   already bring 13 to 16. Pelland 2026 found size gains still rising with
//   volume, with diminishing returns.
// - General, core, forearms and the experience scale are starting values with
//   no source of their own. Forearms have no floor because no session slot
//   trains them directly.
// - Ceilings scale with lift days past three (owner, 2026-12-22), so a 4- to
//   6-day week can fill the minutes asked for. Floors do not.

import Foundation

enum WeeklySetBands {

    enum Emphasis: String, CaseIterable {
        case strength, size, general
    }

    static func band(_ bucket: MuscleBucket,
                     _ emphasis: Emphasis,
                     experience: ExperienceLevel,
                     liftDays: Int = 3) -> ClosedRange<Double> {
        let base = intermediate(bucket, emphasis)
        let scale = scale(for: experience)
        let floor = (Double(base.lowerBound) * scale).rounded()
        let ceiling = (Double(base.upperBound) * scale).rounded()
        return floor...(ceiling * Double(countedDays(liftDays)) / 3)
    }

    /// Ceilings scale by these over 3. No split has more than six days, so a
    /// seventh adds nothing.
    private static func countedDays(_ liftDays: Int) -> Int { min(6, max(3, liftDays)) }

    /// Applied to both ends, then rounded to a whole set.
    private static func scale(for experience: ExperienceLevel) -> Double {
        switch experience {
        case .beginner:     return 0.75
        case .intermediate: return 1
        case .advanced:     return 1.25
        }
    }

    private static func intermediate(_ bucket: MuscleBucket, _ emphasis: Emphasis) -> ClosedRange<Int> {
        switch (bucket, emphasis) {
        case (.chest, .size), (.quads, .size):             return 8...14
        case (.back, .size):                               return 10...16
        case (.hamstrings, .size), (.shoulders, .size):    return 6...12
        case (.glutes, .size):                             return 6...16
        case (.biceps, .size), (.triceps, .size),
             (.calves, .size):                             return 4...10
        case (.forearms, .size):                           return 0...10

        case (.chest, .strength), (.quads, .strength),
             (.hamstrings, .strength),
             (.shoulders, .strength):                      return 6...12
        case (.back, .strength):                           return 8...14
        case (.glutes, .strength):                         return 6...15
        case (.biceps, .strength), (.triceps, .strength),
             (.calves, .strength):                         return 2...8

        case (.chest, .general), (.quads, .general),
             (.hamstrings, .general),
             (.shoulders, .general):                       return 5...12
        case (.back, .general):                            return 6...14
        case (.glutes, .general):                          return 5...14
        case (.biceps, .general), (.triceps, .general),
             (.calves, .general):                          return 3...8

        case (.forearms, .strength), (.forearms, .general): return 0...8
        case (.core, _):                                    return 4...12
        }
    }
}

extension WeeklySetBands.Emphasis {
    /// The bands a template's week is held to.
    init(_ objective: TemplateObjective) {
        switch objective {
        case .strength: self = .strength
        case .size:     self = .size
        case .general:  self = .general
        }
    }
}
