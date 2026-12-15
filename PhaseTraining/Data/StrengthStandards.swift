// StrengthStandards.swift — pure logic backing the Progress strength-ratio
// card. Given a list of saved sessions, surfaces a row per canonical lift
// (Bench, Squat, Deadlift, Overhead Press, Pull-Up) with:
//   - the user's best estimated 1RM (Epley formula)
//   - that 1RM as a multiple of bodyweight
//   - a tier label when gender is known
//
// All math is value-typed and gender thresholds live in a static table so
// the rest of the app can render a row without touching the formula.
//
// Tier thresholds are commonly-cited multiples of bodyweight at a 1RM,
// rounded for legibility. Sources vary slightly — these are intentionally
// conservative middle-of-the-road numbers, not a clinical claim. They're a
// directional signal, not a diagnosis.

import Foundation

enum StrengthStandards {

    // MARK: - Canonical lifts

    /// The lifts we surface tier labels for. The "matches" function does a
    /// permissive name match so generated workouts (which sometimes title
    /// variations like "Back Squat" or "Pause Bench Press") still find a home.
    enum CanonicalLift: String, CaseIterable, Hashable, Codable, Sendable {
        case bench, squat, deadlift, ohp, pullup

        var label: String {
            switch self {
            case .bench:    return "Bench Press"
            case .squat:    return "Back Squat"
            case .deadlift: return "Deadlift"
            case .ohp:      return "Overhead Press"
            case .pullup:   return "Pull-Up"
            }
        }

        /// Lower-cased name fragments that count as this lift. Order doesn't
        /// matter; first match wins via `matches(name:)`.
        var nameFragments: [String] {
            switch self {
            case .bench:
                // Avoid matching "Incline Bench Row" by also requiring "bench"
                // AND "press" OR a bare "bench press" pattern. Negative match:
                // any name containing "row" disqualifies (incline bench row).
                return ["bench press"]
            case .squat:
                // No LEADING SPACE on the bare fragment. " squat" could never
                // match a name that *begins* with the word — and the shipped
                // catalog's plain barbell squat was "Squat (Barbell)" (now an
                // alias of Barbell Back Squat, and still in logged history), so a
                // user whose program used it got no Squat row on the card at all.
                return ["back squat", "barbell squat", "squat"]
            case .deadlift:
                return ["deadlift"]
            case .ohp:
                return ["overhead press", "ohp", "military press", "strict press"]
            case .pullup:
                return ["pull-up", "pull up", "pullup", "chin-up", "chinup", "chin up", "weighted pull"]
            }
        }

        /// Disqualifying fragments — block lifts that share keywords with
        /// the canonical name but aren't the canonical movement (e.g. "bench
        /// row" shouldn't count as a bench press).
        var disqualifiers: [String] {
            switch self {
            // Bench previously disqualified only "row", so "Dumbbell Bench
            // Press", "Incline Barbell Bench Press", "Decline Bench Press",
            // "Close-Grip Bench Press" and the Smith/cable variants all
            // resolved to the flat-barbell standard. Dumbbell loads are logged
            // PER HAND, so 80x8 dumbbells produced a ~101 lb "Bench Press" 1RM
            // and a bogus tier. OHP already filtered exactly this class of
            // variant ("dumbbell", "seated") — bench simply never did.
            case .bench:    return ["row", "dumbbell", "incline", "decline",
                                    "close-grip", "close grip", "wide grip", "wide-grip",
                                    "reverse-grip", "reverse grip", "floor",
                                    "machine", "cable", "smith"]
            // The bare "squat" fragment above matches broadly, so the
            // disqualifier list carries the weight. Without hack/front/box a
            // 400 lb hack squat at 180 lb bodyweight scored 2.2x BW and
            // labelled the user ELITE at a lift they have never performed.
            case .squat:    return ["jump", "split", "goblet", "bulgarian", "pistol",
                                    "hack", "front", "box", "belt", "safety",
                                    "landmine", "zercher", "overhead", "sissy",
                                    "bodyweight", "band", "wall", "machine", "smith"]
            case .deadlift: return ["romanian", "stiff", "single-leg", "single leg"]
            case .ohp:      return ["seated", "dumbbell", "kettlebell"]
            case .pullup:   return []
            }
        }

        /// True when `name` looks like this canonical lift. Case-insensitive,
        /// fragment-based — see nameFragments / disqualifiers.
        func matches(name: String) -> Bool {
            let lower = name.lowercased()
            if disqualifiers.contains(where: lower.contains) { return false }
            return nameFragments.contains(where: lower.contains)
        }

        /// True if pull-ups should add bodyweight to the lifted weight.
        var addsBodyweight: Bool { self == .pullup }
    }

    // MARK: - Epley 1RM

    /// Epley formula. Returns 1RM-equivalent weight in the same unit as
    /// input. At 1 rep this is a no-op. Above ~10 reps the formula loses
    /// accuracy quickly — for our use (tier comparison) that's acceptable.
    static func epley1RM(weight: Double, reps: Int) -> Double {
        guard reps > 0, weight > 0 else { return 0 }
        if reps == 1 { return weight }
        return weight * (1 + Double(reps) / 30.0)
    }

    // MARK: - Tier thresholds

    /// Tier of a lift expressed as how the user's 1RM-to-bodyweight ratio
    /// compares to commonly-cited consensus levels. Order is the strength
    /// axis: novice → elite.
    enum Tier: String, CaseIterable, Hashable {
        case novice, beginner, intermediate, advanced, elite

        var label: String {
            switch self {
            case .novice:       return "NOVICE"
            case .beginner:     return "BEGINNER"
            case .intermediate: return "INTERMEDIATE"
            case .advanced:     return "ADVANCED"
            case .elite:        return "ELITE"
            }
        }
    }

    /// Map (lift, gender) → ascending tier thresholds. Each array is FIVE
    /// values: minimum ratio for [novice, beginner, intermediate, advanced,
    /// elite]. Values < first threshold map to nil (no tier).
    ///
    /// Sources: commonly-cited middle of strengthlevel.com / Symmetric
    /// Strength tables, rounded for readability. Conservative side.
    private static let maleThresholds: [CanonicalLift: [Double]] = [
        .bench:    [0.50, 0.75, 1.25, 1.75, 2.25],
        .squat:    [0.75, 1.25, 1.75, 2.50, 3.00],
        .deadlift: [1.00, 1.50, 2.25, 2.75, 3.25],
        .ohp:      [0.35, 0.55, 0.90, 1.20, 1.50],
        .pullup:   [0.80, 1.00, 1.25, 1.50, 1.75],
    ]

    private static let femaleThresholds: [CanonicalLift: [Double]] = [
        .bench:    [0.25, 0.50, 0.75, 1.00, 1.50],
        .squat:    [0.50, 0.75, 1.25, 1.75, 2.25],
        .deadlift: [0.75, 1.00, 1.50, 2.00, 2.50],
        .ohp:      [0.20, 0.35, 0.55, 0.75, 1.00],
        .pullup:   [0.60, 0.80, 1.00, 1.25, 1.50],
    ]

    /// Which published curve a gender is scored against.
    ///
    /// Only two curves exist in the source tables, so `.nonbinary` and
    /// `.preferNotToSay` are routed to the female thresholds. That routing is
    /// user-visible: the Progress strength-ratios card says so in its
    /// disclosure copy rather than labelling someone ELITE off a curve it
    /// never named. Exposed (rather than inlined in `tier`) so the copy and
    /// the routing can be asserted against one source of truth — see
    /// ProgressGenderDisclosureTests.
    enum Curve: Hashable {
        case male, female
    }

    static func curve(for gender: Gender) -> Curve {
        switch gender {
        case .male:                             return .male
        case .female, .nonbinary, .preferNotToSay: return .female
        }
    }

    /// Resolve the tier for a given (lift, ratio, gender). Returns nil when:
    /// - gender is nil (we don't pick a curve without consent)
    /// - the ratio is below the novice threshold for the curve
    static func tier(for lift: CanonicalLift, ratio: Double, gender: Gender?) -> Tier? {
        guard let gender else { return nil }
        let curve: [CanonicalLift: [Double]]
        switch Self.curve(for: gender) {
        case .male:   curve = maleThresholds
        case .female: curve = femaleThresholds
        }
        guard let thresholds = curve[lift], thresholds.count == Tier.allCases.count else {
            return nil
        }
        var resolved: Tier? = nil
        for (idx, threshold) in thresholds.enumerated() {
            if ratio >= threshold {
                resolved = Tier.allCases[idx]
            } else {
                break
            }
        }
        return resolved
    }

    // MARK: - Row computation

    /// One row's worth of strength-ratio data, ready for the Progress card.
    struct LiftRow: Identifiable, Equatable {
        var id: String { lift.rawValue }
        let lift: CanonicalLift
        /// Estimated 1RM in lb. Always lb for display simplicity — the card
        /// renders in the user's preferred unit at the boundary.
        let oneRepMaxLb: Double
        /// 1RM ÷ bodyweight (matching units).
        let ratio: Double
        /// Best (weight, reps) actually logged — for the "from your 145×5"
        /// subtitle.
        let bestWeightLb: Double
        let bestReps: Int
        let tier: Tier?
        /// Best estimated 1RM (lb) using only sessions on or before the
        /// `priorThrough` date passed to `rows`; nil when no earlier session
        /// trained this lift, or when no cutoff was asked for. The card reads
        /// `oneRepMaxLb - priorOneRepMaxLb` as "change since", a comparison
        /// against the user's own past rather than the tier table.
        var priorOneRepMaxLb: Double? = nil

        /// Signed change in est 1RM (lb) against the prior best, nil without one.
        var deltaLb: Double? { priorOneRepMaxLb.map { oneRepMaxLb - $0 } }
    }

    /// Walk completed sets across all saved sessions; for each canonical
    /// lift, find the (weight, reps) pair with the highest estimated 1RM,
    /// then compute the ratio against bodyweight. Returns one row per lift
    /// with data, in the order CanonicalLift.allCases declares.
    ///
    /// `bodyweightKg` and `unitImperial`: bodyweight comes from
    /// TrainingMemory.weightKg; the card calls in metric and the function
    /// works in lb. Each row's logged weight converts through
    /// `LoggedExercise.lbPerUnit` (a `kg` row from an import becomes lb) and
    /// bodyweight is converted to lb here for the ratio math.
    ///
    /// `addPullupBodyweight`: when true (default), pull-up rows treat the
    /// loaded weight as ADDITIONAL to bodyweight — bodyweight pull-ups still
    /// produce a ratio of 1.0, weighted pull-ups produce >1.0.
    static func rows(from sessions: [SavedSession],
                     bodyweightKg: Double?,
                     gender: Gender?,
                     addPullupBodyweight: Bool = true,
                     priorThrough: Date? = nil) -> [LiftRow] {
        guard let bodyweightKg, bodyweightKg > 0 else { return [] }
        let bodyweightLb = BodyMetrics.kgToLb(bodyweightKg)

        // For each canonical lift, find the (weight, reps) maximising
        // estimated 1RM across all completed sets. `priorBest` repeats the
        // walk over sessions that started on or before `priorThrough`, so
        // the row can say how far the number moved since then.
        var bestPerLift: [CanonicalLift: (weight: Double, reps: Int, oneRm: Double)] = [:]
        var priorBest: [CanonicalLift: Double] = [:]

        for session in sessions {
            let countsAsPrior = priorThrough.map { session.startTime <= $0 } ?? false
            for ex in session.exercises {
                guard let lift = CanonicalLift.allCases.first(where: { $0.matches(name: ex.name) }) else {
                    continue
                }
                // Warmup and drop sets excluded — Epley 1RM estimation must only see
                // working sets. A 95-lb warmup at 5 reps would otherwise
                // tank a 225-lb working top set's tier label.
                for set in ex.sets where set.done && set.countsForStrength {
                    let reps = set.repsValue ?? 0
                    let weight = (set.weightValue ?? 0) * ex.lbPerUnit
                    guard reps > 0 else { continue }
                    let effectiveWeight = (lift.addsBodyweight && addPullupBodyweight)
                        ? weight + bodyweightLb
                        : weight
                    guard effectiveWeight > 0 else { continue }
                    let oneRm = epley1RM(weight: effectiveWeight, reps: reps)
                    if countsAsPrior, oneRm > (priorBest[lift] ?? 0) {
                        priorBest[lift] = oneRm
                    }
                    if oneRm > (bestPerLift[lift]?.oneRm ?? 0) {
                        // Keep the LOGGED weight for display alongside the
                        // effective one used for the estimate. Storing only
                        // effectiveWeight made the "from your 145 × 5" subtitle
                        // render a number the user never entered: log "+20 × 8"
                        // at 180 lb bodyweight and the card read "from 200 × 8",
                        // presenting an internal quantity as user data.
                        bestPerLift[lift] = (weight, reps, oneRm)
                    }
                }
            }
        }

        return CanonicalLift.allCases.compactMap { lift in
            guard let best = bestPerLift[lift] else { return nil }
            let ratio = best.oneRm / bodyweightLb
            return LiftRow(
                lift: lift,
                oneRepMaxLb: best.oneRm,
                ratio: ratio,
                bestWeightLb: best.weight,
                bestReps: best.reps,
                tier: tier(for: lift, ratio: ratio, gender: gender),
                priorOneRepMaxLb: priorBest[lift]
            )
        }
    }
}
