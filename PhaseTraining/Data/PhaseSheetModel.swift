// PhaseSheetModel.swift: what the phase sheet shows for one season phase.
// Pure: the sheet passes in the phase, the memory and the date line, and
// this derives the objective and the focuses on offer. No stores.

import Foundation

struct PhaseSheetModel {
    let phase: SeasonPhase
    let dateLine: String?
    let objective: String
    /// Focuses with a routine that fits the athlete's equipment and level,
    /// plus the phase's stored focus when it is missing, in
    /// `TrainingGoal.allCases` order. A stored choice always shows as a row.
    let focuses: [TrainingGoal]
    /// Some focus has no fitting routine and is left out.
    let hidesSomeFocuses: Bool

    init(phase: SeasonPhase, memory: TrainingMemory, dateLine: String?) {
        self.init(phase: phase, memory: memory, dateLine: dateLine,
                  offered: AuthoredRoutineSelector.availableFocuses(
                    equipment: DemographicProfile.from(memory).allowedEquipmentSlugs,
                    experience: memory.experience))
    }

    /// `offered` is the selector's answer. Tests pass a restricted list: no
    /// equipment choice in `TrainingMemory` drops a focus today.
    init(phase: SeasonPhase, memory: TrainingMemory, dateLine: String?, offered: [TrainingGoal]) {
        self.phase = phase
        self.dateLine = dateLine
        self.objective = Self.objective(for: phase, memory: memory)
        let stored = memory.focus(for: phase)
        self.focuses = TrainingGoal.allCases.filter { offered.contains($0) || $0 == stored }
        self.hidesSomeFocuses = Set(offered).count < TrainingGoal.allCases.count
    }

    /// The sport's rule for the phase. With no primary sport, or General
    /// Fitness as the primary, the general table answers, and its off-season
    /// and pre-season lines name a sport the athlete does not have, so those
    /// two read differently here.
    private static func objective(for phase: SeasonPhase, memory: TrainingMemory) -> String {
        let slug = memory.primarySport?.slug ?? "general-fitness"
        if slug == "general-fitness" {
            switch phase {
            case .offSeason: return "Build strength with the most lifting of the year"
            case .preSeason: return "Hold the strength you built in the off-season"
            case .inSeason, .maintenance, .eventPrep: break
            }
        }
        return PhaseRule.resolve(
            sportSlug: slug,
            variant: memory.skiDiscipline ?? .inbounds,
            season: phase).objective
    }

    /// The current block when its phase matches, else the first block with
    /// that phase, else nil.
    static func dateLine(for phase: SeasonPhase, in model: YearCalendarModel) -> String? {
        let block = model.blocks.first { $0.isCurrent && $0.phase == phase }
            ?? model.blocks.first { $0.phase == phase }
        return block.map { model.dateLine(for: $0) }
    }
}
