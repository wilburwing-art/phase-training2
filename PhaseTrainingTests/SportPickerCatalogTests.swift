import XCTest
@testable import PhaseTraining

final class SportPickerCatalogTests: XCTestCase {
    private var allSports: [Sport] { SportPickerCatalog.sections.flatMap(\.sports) }

    func testEverySectionedSportIsPlannable() {
        XCTAssertFalse(allSports.isEmpty)
        for sport in allSports {
            XCTAssertTrue(SportCatalog.isPlannable(sport.slug), sport.slug)
        }
    }

    func testOldPickerSetIsSubset() {
        let slugs = Set(allSports.map(\.slug))
        for sport in Sport.catalog where SportCatalog.isPlannable(sport.slug) {
            XCTAssertTrue(slugs.contains(sport.slug), sport.slug)
        }
    }

    /// Backlog 2026-11e bucket A: the 36 sports that already had 2+ qualifying
    /// routines at b128f61. Item 2.1 spot-checked their routines; each one is
    /// offered in the onboarding and profile picker.
    func testBucketASportsAreInThePicker() {
        let bucketA = [
            "baseball-adult", "basketball", "bjj", "bjj-gi", "calisthenics",
            "comp-climbing", "cyclocross", "dragon-boat", "equestrian", "golf",
            "golf-amateur", "golf-traditional", "gravel-cycling", "gymnastics-adult",
            "judo", "kayaking", "marathon", "martial-arts", "mma", "parkour",
            "pickleball", "pilates", "powerlifting", "racquet-sports", "road-cycling",
            "road-running", "rowing", "rugby", "soccer", "squash",
            "strength-fitness-sports", "strongman", "tennis", "volleyball", "yoga",
            "yoga-movement",
        ]
        XCTAssertEqual(bucketA.count, 36)
        let slugs = Set(allSports.map(\.slug))
        for slug in bucketA {
            XCTAssertTrue(slugs.contains(slug), slug)
        }
    }

    /// Backlog 2026-11e 3.1: the surf family shares the MTI Surf Pre-Season V2
    /// routines (`scripts/db/distill_surf.py`). Bodysurfing and skimboarding
    /// had no routines before it.
    func testSurfFamilyIsInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        for slug in ["surf-wave-sports", "surfing", "bodyboarding", "bodysurfing", "skimboarding"] {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(sportSlug: slug, phaseLabels: ["build"]).count, 2, slug)
        }
    }

    /// Backlog 2026-11e 3.3: the MTI triathlon and adventure race plans
    /// (`scripts/db/distill_multisport.py`). None of the three had routines
    /// before it.
    func testMultiSportFamilyIsInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        for slug in ["multi-sport-endurance", "triathlon", "adventure-racing"] {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(sportSlug: slug, phaseLabels: ["build"]).count, 2, slug)
        }
        XCTAssertEqual(
            CoachDatabase.shared.authoredRoutineIds(sportSlug: "triathlon", phaseLabels: ["maintenance"]).count, 2)
    }

    /// Backlog 2026-11e 3.4: the hiking and mountaineering children share the
    /// MTI objective-plan routines (`scripts/db/distill_hike_mountain.py`).
    /// Seven of the eight had no routines before it.
    func testHikeAndMountainChildrenAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        for slug in [
            "day-hiking", "backpacking", "fastpacking", "international-trekking",
            "non-tech-mountaineering", "technical-mountaineering",
            "expedition-mountaineering", "scrambling",
        ] {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(sportSlug: slug, phaseLabels: ["build"]).count, 2, slug)
        }
    }

    func testRunningChildrenAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        for slug in [
            "mountain-running", "fell-running", "trail-ultra-100k", "trail-ultra-100mi",
            "obstacle-course-racing", "orienteering-foot",
        ] {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(sportSlug: slug, phaseLabels: ["build"]).count, 2, slug)
        }
    }

    func testNordicAndBackcountrySkiAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        for slug in ["xc-skiing", "backcountry-touring", "telemark-skiing"] {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(sportSlug: slug, phaseLabels: ["build"]).count, 2, slug)
        }
    }

    func testGrapplingChildrenAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        for slug in ["bjj", "bjj-gi", "bjj-nogi", "judo", "wrestling", "sambo"] {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(sportSlug: slug, phaseLabels: ["build"]).count, 2, slug)
        }
    }

    func testFootballAndRollerDerbyAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        let phases: [String: [String]] = [
            "flag-football": ["base", "build", "maintenance"],
            "roller-derby": ["build"],
        ]
        for (slug, labels) in phases {
            XCTAssertTrue(slugs.contains(slug), slug)
            for label in labels {
                XCTAssertGreaterThanOrEqual(
                    CoachDatabase.shared.authoredRoutineIds(sportSlug: slug, phaseLabels: [label]).count, 2,
                    "\(slug)/\(label)")
            }
        }
    }

    func testHuntingIsInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        for slug in ["fishing-hunting", "backcountry-hunting", "bow-hunting"] {
            XCTAssertTrue(slugs.contains(slug), slug)
            for label in ["base", "build"] {
                XCTAssertGreaterThanOrEqual(
                    CoachDatabase.shared.authoredRoutineIds(sportSlug: slug, phaseLabels: [label]).count, 2,
                    "\(slug)/\(label)")
            }
        }
    }

    func testStrengthSportsAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        for slug in ["bodybuilding", "kettlebell-sport"] {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(sportSlug: slug, phaseLabels: ["build"]).count, 2,
                "\(slug)/build")
        }
    }

    func testPaddleAndClimbingChildrenAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        for slug in ["canoeing", "rafting", "multi-pitch", "aid-climbing"] {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(sportSlug: slug, phaseLabels: ["build"]).count, 2,
                "\(slug)/build")
        }
    }

    func testParaglidingIsHiddenWhileUnderTheFloor() {
        // Paragliding's one routine is under the 25-minute floor. This flips
        // when 11e 4.5 distills paragliding routines.
        XCTAssertFalse(SportCatalog.isPlannable("paragliding"))
        XCTAssertTrue(SportPickerCatalog.sections(matching: "paragliding").isEmpty)
    }

    /// Backlog 2026-11e 4.1: the external-source pilot. Each sport has 2+
    /// qualifying routines from `scripts/db/distill_pilot_external.py`.
    func testExternalPilotSportsAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        for slug in ["boxing", "fencing", "dressage", "dinghy-sailing", "table-tennis"] {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertFalse(SportPickerCatalog.sections(matching: slug.replacingOccurrences(of: "-", with: " ")).isEmpty, slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(
                    sportSlug: slug, phaseLabels: AuthoredRoutineSelector.allPhaseLabels).count, 2,
                slug)
        }
    }

    /// Backlog 2026-11e 4.8: golf fitness and senior golf get the Lephart 2007
    /// and White 2026 routines (`scripts/db/distill_golf.py`). golf-fitness had
    /// none before it, and golf-senior's two were mobility and warm-up.
    func testGolfFitnessAndSeniorGolfAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        for slug in ["golf-fitness", "golf-senior"] {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertFalse(SportPickerCatalog.sections(matching: slug.replacingOccurrences(of: "-", with: " ")).isEmpty, slug)
            for phase in [["off_season", "base"], ["build"], ["maintenance"]] {
                XCTAssertFalse(
                    CoachDatabase.shared.authoredRoutineIds(sportSlug: slug, phaseLabels: phase).isEmpty,
                    "\(slug)/\(phase)")
            }
        }
    }

    /// Backlog 2026-11e 6.2: Topgolf / Range inherits golf's swing routines
    /// (`scripts/db/tag_family_children.py`). It had no routines before it.
    func testTopgolfInheritsGolfRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("topgolf"))
        XCTAssertTrue(SportCatalog.isPlannable("topgolf"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "topgolf", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [50, 54, 65])
    }

    /// Backlog 2026-11e 6.3: tennis-singles inherits the tennis set from
    /// `scripts/db/tag_family_children.py`.
    func testTennisSinglesInheritsTennisRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("tennis-singles"))
        XCTAssertTrue(SportCatalog.isPlannable("tennis-singles"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "tennis-singles", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [60, 64, 65, 216, 577])
    }

    /// Backlog 2026-11e 6.4: tennis-doubles inherits the tennis set from
    /// `scripts/db/tag_family_children.py`.
    func testTennisDoublesInheritsTennisRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("tennis-doubles"))
        XCTAssertTrue(SportCatalog.isPlannable("tennis-doubles"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "tennis-doubles", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [60, 64, 65, 216, 577])
    }

    /// Backlog 2026-11e 6.5: tennis-hard inherits the tennis set from
    /// `scripts/db/tag_family_children.py`.
    func testTennisHardInheritsTennisRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("tennis-hard"))
        XCTAssertTrue(SportCatalog.isPlannable("tennis-hard"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "tennis-hard", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [60, 64, 65, 216, 577])
    }

    /// Backlog 2026-11e 6.6: tennis-clay inherits the tennis set, 577
    /// included, from `scripts/db/tag_family_children.py`.
    func testTennisClayInheritsTennisRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("tennis-clay"))
        XCTAssertTrue(SportCatalog.isPlannable("tennis-clay"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "tennis-clay", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [60, 64, 65, 216, 577])
    }

    /// Backlog 2026-11e 6.13: alpine-downhill inherits the alpine-skiing set
    /// from `scripts/db/tag_family_children.py`.
    func testAlpineDownhillInheritsAlpineSkiingRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("alpine-downhill"))
        XCTAssertTrue(SportCatalog.isPlannable("alpine-downhill"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "alpine-downhill", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [70, 74])
    }

    /// Backlog 2026-11e 6.12: alpine-recreational inherits the alpine-skiing set
    /// from `scripts/db/tag_family_children.py`.
    func testAlpineRecreationalInheritsAlpineSkiingRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("alpine-recreational"))
        XCTAssertTrue(SportCatalog.isPlannable("alpine-recreational"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "alpine-recreational", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [70, 74])
    }

    /// Backlog 2026-11e 6.22: badminton-singles inherits the badminton set from
    /// `scripts/db/tag_family_children.py`. The prehab routine (61) and the
    /// 20-minute travel session (218) are tagged but are not full sessions.
    func testBadmintonSinglesInheritsBadmintonRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("badminton-singles"))
        XCTAssertTrue(SportCatalog.isPlannable("badminton-singles"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "badminton-singles", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [216, 502, 503, 504])
    }

    /// Backlog 2026-11e 6.21: badminton-doubles inherits the badminton set from
    /// `scripts/db/tag_family_children.py`. The prehab routine (61) and the
    /// 20-minute travel session (218) are tagged but are not full sessions.
    func testBadmintonDoublesInheritsBadmintonRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("badminton-doubles"))
        XCTAssertTrue(SportCatalog.isPlannable("badminton-doubles"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "badminton-doubles", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [216, 502, 503, 504])
    }

    /// Backlog 2026-11e 6.20: indoor-cycling inherits the road and gravel
    /// cyclist set from `scripts/db/tag_family_children.py`. The prehab
    /// routine (21) is tagged but is not a full session.
    func testIndoorCyclingInheritsCyclistRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("indoor-cycling"))
        XCTAssertTrue(SportCatalog.isPlannable("indoor-cycling"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "indoor-cycling", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [20, 24])
    }

    /// Backlog 2026-11e 6.25: the sailing-air-sports root inherits the dinghy
    /// blocks (462 base, 463 maintenance) and the F50 grinder strength block
    /// (541 build) from `scripts/db/tag_family_children.py`, one per season.
    /// The paragliding landing prep (285) is tagged but is not a full session.
    func testSailingAirSportsRootInheritsSailingRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("sailing-air-sports"))
        XCTAssertTrue(SportCatalog.isPlannable("sailing-air-sports"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "sailing-air-sports", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [462, 463, 541])
    }

    /// Backlog 2026-11e 6.27: the team-rec-sports root inherits the shared
    /// court and field set from `scripts/db/tag_family_children.py`: the team
    /// off-season foundation (250) and vertical jump block (237), the lacrosse
    /// explosive lower block (517, build) and the in-season maintenance (104).
    /// The three prehab routines (100, 235, 238) are tagged but are not full
    /// sessions.
    func testTeamRecSportsRootInheritsTeamRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("team-rec-sports"))
        XCTAssertTrue(SportCatalog.isPlannable("team-rec-sports"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "team-rec-sports", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [104, 237, 250, 517])
    }

    /// Backlog 2026-11e 6.26: racquetball inherits the racquet rotational
    /// power block (216) from `scripts/db/tag_family_children.py`, next to the
    /// squash circuit (213) it already carried. The travel session (218) is
    /// tagged but runs under 25 minutes, so it is not a full session.
    func testRacquetballInheritsRacquetRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("racquetball"))
        XCTAssertTrue(SportCatalog.isPlannable("racquetball"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "racquetball", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [213, 216])
    }

    /// Backlog 2026-11e 6.24: snowshoeing inherits the snow-sports set from
    /// `scripts/db/tag_family_children.py`. The knee prehab (71) and ACL prehab
    /// (100) are tagged but are not full sessions.
    func testSnowshoeingInheritsSnowSportsRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("snowshoeing"))
        XCTAssertTrue(SportCatalog.isPlannable("snowshoeing"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "snowshoeing", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [70, 74])
    }

    /// Backlog 2026-11e 6.23: bmx inherits the cyclist set plus the MTB upper-body
    /// and power blocks from `scripts/db/tag_family_children.py`. The glute and
    /// hamstring prehab (21) is tagged but is not a full session.
    func testBMXInheritsCyclistRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("bmx"))
        XCTAssertTrue(SportCatalog.isPlannable("bmx"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "bmx", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [20, 24, 25, 300])
    }

    /// Backlog 2026-11e 6.19: sport-top-rope inherits the sport-climbing set
    /// from `scripts/db/tag_family_children.py`. The 20-minute travel session
    /// (7) and the prehab routines (6, 12, 579) are tagged but are not full
    /// sessions.
    func testSportTopRopeInheritsSportClimbingRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("sport-top-rope"))
        XCTAssertTrue(SportCatalog.isPlannable("sport-top-rope"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "sport-top-rope", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [1, 2, 3, 306, 307, 308, 309])
    }

    /// Backlog 2026-11e 6.18: bouldering-indoor inherits the bouldering set
    /// from `scripts/db/tag_family_children.py`. The 20-minute travel session
    /// (7) and the prehab routines (6, 12) are tagged but are not full sessions.
    func testBoulderingIndoorInheritsBoulderingRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("bouldering-indoor"))
        XCTAssertTrue(SportCatalog.isPlannable("bouldering-indoor"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "bouldering-indoor", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [1, 2, 3, 10, 306, 307, 308, 309])
    }

    /// Backlog 2026-11e 6.17: fly-fishing inherits the hunting base blocks
    /// from `scripts/db/tag_family_children.py`.
    func testFlyFishingInheritsHuntingBaseRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("fly-fishing"))
        XCTAssertTrue(SportCatalog.isPlannable("fly-fishing"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "fly-fishing", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [404, 405, 406, 407])
    }

    /// Backlog 2026-11e 6.15: skeet-shooting inherits the archery-shooting set
    /// from `scripts/db/tag_family_children.py`.
    func testSkeetShootingInheritsArcheryShootingRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("skeet-shooting"))
        XCTAssertTrue(SportCatalog.isPlannable("skeet-shooting"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "skeet-shooting", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [570, 571])
    }

    /// Backlog 2026-11e 6.14: trap-shooting inherits the archery-shooting set
    /// from `scripts/db/tag_family_children.py`.
    func testTrapShootingInheritsArcheryShootingRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("trap-shooting"))
        XCTAssertTrue(SportCatalog.isPlannable("trap-shooting"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "trap-shooting", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [570, 571])
    }

    /// Backlog 2026-11e 6.11: sporting-clays inherits the archery-shooting set
    /// from `scripts/db/tag_family_children.py`.
    func testSportingClaysInheritsArcheryShootingRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("sporting-clays"))
        XCTAssertTrue(SportCatalog.isPlannable("sporting-clays"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "sporting-clays", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [570, 571])
    }

    /// Backlog 2026-11e 6.10: soccer-recreational inherits the soccer set
    /// from `scripts/db/tag_family_children.py`.
    func testSoccerRecreationalInheritsSoccerRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("soccer-recreational"))
        XCTAssertTrue(SportCatalog.isPlannable("soccer-recreational"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "soccer-recreational", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "soccer", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)))
    }

    /// Backlog 2026-11e 6.9: pickleball-singles inherits the pickleball set
    /// from `scripts/db/tag_family_children.py`.
    func testPickleballSinglesInheritsPickleballRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("pickleball-singles"))
        XCTAssertTrue(SportCatalog.isPlannable("pickleball-singles"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "pickleball-singles", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [60, 64, 216])
    }

    /// Backlog 2026-11e 6.8: pickleball-doubles inherits the pickleball set
    /// from `scripts/db/tag_family_children.py`.
    func testPickleballDoublesInheritsPickleballRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("pickleball-doubles"))
        XCTAssertTrue(SportCatalog.isPlannable("pickleball-doubles"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "pickleball-doubles", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [60, 64, 216])
    }

    /// Backlog 2026-11e 6.7: e-bike-road-gravel inherits the road and gravel
    /// cyclist set from `scripts/db/tag_family_children.py`.
    func testEBikeRoadGravelInheritsCyclistRoutines() {
        XCTAssertTrue(Set(allSports.map(\.slug)).contains("e-bike-road-gravel"))
        XCTAssertTrue(SportCatalog.isPlannable("e-bike-road-gravel"))
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "e-bike-road-gravel", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [20, 24])
    }

    /// Backlog 2026-11e 1.28: an unmapped child takes its family's tile symbol
    /// and Kettle pose through `sport_categories.parent_id`.
    func testInheritedChildrenTakeTheirFamilyArt() {
        let children: [(child: String, parent: String)] = [
            ("e-bike-road-gravel", "cycling"),
            ("gravel-cycling", "cycling"),
            ("tennis-singles", "tennis"),
            ("tennis-doubles", "tennis"),
            ("tennis-hard", "tennis"),
            ("tennis-clay", "tennis"),
            ("topgolf", "golf"),
        ]
        for (child, parent) in children {
            let childTile = WorkoutSportTile(slug: child, name: child, routineCount: 0)
            let parentTile = WorkoutSportTile(slug: parent, name: parent, routineCount: 0)
            XCTAssertEqual(childTile.symbol, parentTile.symbol, child)
            XCTAssertNotEqual(childTile.symbol, "figure.socialsports", child)
            XCTAssertEqual(KettlePose.forSport(child), KettlePose.forSport(parent), child)
        }
        XCTAssertEqual(KettlePose.forSport("e-bike-road-gravel"), .bike)
        XCTAssertEqual(KettlePose.forSport("gravel-cycling"), .bike)
        XCTAssertEqual(KettlePose.forSport(nil), .flex)
        XCTAssertEqual(WorkoutSportTile(slug: "no-such-sport", name: "", routineCount: 0).symbol,
                       "figure.socialsports")
    }

    /// Backlog 2026-11e 4.15: tennis gets lower-leg tendon work (577 from
    /// `scripts/db/distill_tennis_lower_leg.py`) and the three lower-limb
    /// injury rows it lacked.
    func testTennisCarriesLowerLegRoutineAndInjuries() {
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(
                sportSlug: "tennis", phaseLabels: AuthoredRoutineSelector.allPhaseLabels)),
            [60, 64, 65, 80, 216, 577])
        XCTAssertEqual(
            Set(CoachDatabase.shared.authoredRoutineIds(sportSlug: "tennis", phaseLabels: ["base"])),
            [577])
        let prevalence = CoachDatabase.shared.injuryPrevalence(forSportSlugs: ["tennis"])
        XCTAssertEqual(prevalence["ankle-sprain-lateral"]?.first?.level, .common)
        XCTAssertEqual(prevalence["achilles-tendinopathy"]?.first?.level, .occasional)
        XCTAssertEqual(prevalence["patellar-tendinopathy"]?.first?.level, .occasional)
    }

    /// Backlog 2026-11e 4.16: 577 carries adductor work for the clay slide
    /// (`scripts/db/distill_tennis_adductor.py`), so all five tennis sports
    /// get it, and tennis gains its adductor-strain row.
    func testTennisCarriesAdductorWorkAndInjury() {
        let ids = Set(CoachDatabase.shared.exercises(forRoutineId: 577).map(\.exerciseId))
        XCTAssertTrue([550, 227, 237].allSatisfy(ids.contains), "577 holds \(ids.sorted())")
        for slug in ["tennis", "tennis-singles", "tennis-doubles", "tennis-clay", "tennis-hard"] {
            XCTAssertTrue(
                CoachDatabase.shared.authoredRoutineIds(
                    sportSlug: slug, phaseLabels: AuthoredRoutineSelector.allPhaseLabels).contains(577),
                slug)
        }
        let prevalence = CoachDatabase.shared.injuryPrevalence(forSportSlugs: ["tennis"])
        XCTAssertEqual(prevalence["adductor-strain"]?.first?.level, .common)
    }

    /// Backlog 2026-11e 4.2: combat sports from `scripts/db/distill_combat.py`.
    /// Six reach 2+ qualifying routines; capoeira and kendo have one each and
    /// show in the picker on it. Krav maga, aikido and iaido moved to bucket D.
    func testCombatSportsAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        let covered = ["muay-thai", "kickboxing", "karate", "taekwondo", "kung-fu", "hema"]
        for slug in covered + ["capoeira", "kendo"] {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertTrue(SportCatalog.isPlannable(slug), slug)
        }
        for slug in covered {
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(
                    sportSlug: slug, phaseLabels: AuthoredRoutineSelector.allPhaseLabels).count, 2,
                slug)
        }
    }

    /// Backlog 2026-11e 4.3. Seven racquet and team sports reach 2+ qualifying
    /// routines from external sources. Racquetball, disc golf and ultimate
    /// moved to bucket D.
    func testRacquetAndTeamSportsAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        let covered = ["padel", "badminton", "softball", "hockey", "lacrosse", "cricket", "team-handball"]
        for slug in covered {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertTrue(SportCatalog.isPlannable(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(
                    sportSlug: slug, phaseLabels: AuthoredRoutineSelector.allPhaseLabels).count, 2,
                slug)
        }
    }

    /// Backlog 2026-11e 4.4. Five water and wind sports reach 2+ qualifying
    /// routines from external sources. Wing foiling, hydrofoiling, spearfishing
    /// and swimrun moved to bucket D; water polo and artistic swimming wait on 11e Phase 6.
    func testWaterAndWindSportsAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        let covered = ["windsurfing", "kitesurfing", "wakeboarding", "wakesurfing", "freediving"]
        for slug in covered {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertTrue(SportCatalog.isPlannable(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(
                    sportSlug: slug, phaseLabels: AuthoredRoutineSelector.allPhaseLabels).count, 2,
                slug)
        }
    }

    func testSnowWheelsAndAirSportsAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        let covered = ["skateboarding", "inline-skating", "catamaran-sailing"]
        for slug in covered {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertTrue(SportCatalog.isPlannable(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(
                    sportSlug: slug, phaseLabels: AuthoredRoutineSelector.allPhaseLabels).count, 2,
                slug)
        }
    }

    func testMovementStrengthAndDanceSportsAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        let covered = ["tai-chi-qigong", "movement-culture", "pole-fitness", "crossfit", "olympic-weightlifting",
                       "dance-fitness", "contemporary-dance", "hip-hop-dance"]
        for slug in covered {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertTrue(SportCatalog.isPlannable(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(
                    sportSlug: slug, phaseLabels: AuthoredRoutineSelector.allPhaseLabels).count, 2,
                slug)
        }
    }

    func testEquestrianArcheryAndRestSportsAreInThePicker() {
        let slugs = Set(allSports.map(\.slug))
        let covered = ["equestrian-trail", "equestrian-endurance", "equestrian-eventing", "show-jumping", "polo",
                       "archery"]
        for slug in covered {
            XCTAssertTrue(slugs.contains(slug), slug)
            XCTAssertTrue(SportCatalog.isPlannable(slug), slug)
            XCTAssertGreaterThanOrEqual(
                CoachDatabase.shared.authoredRoutineIds(
                    sportSlug: slug, phaseLabels: AuthoredRoutineSelector.allPhaseLabels).count, 2,
                slug)
        }
    }

    func testSearchIsCaseAndWhitespaceInsensitive() {
        let a = SportPickerCatalog.sections(matching: "tennis")
        let b = SportPickerCatalog.sections(matching: "TENNIS ")
        XCTAssertTrue(a.flatMap(\.sports).contains { $0.slug == "tennis" })
        XCTAssertEqual(a.map(\.id), b.map(\.id))
        XCTAssertEqual(a.flatMap(\.sports).map(\.slug), b.flatMap(\.sports).map(\.slug))
    }

    func testEmptyQueryReturnsAllSections() {
        XCTAssertEqual(SportPickerCatalog.sections(matching: "  ").map(\.id),
                       SportPickerCatalog.sections.map(\.id))
    }

    func testDisplayNames() {
        XCTAssertEqual(SportPickerCatalog.sport(slug: "bjj")?.name, "Brazilian Jiu-Jitsu")
        let outside = allSports.first { s in !Sport.catalog.contains { $0.slug == s.slug } }
        XCTAssertNotNil(outside, "expected a plannable sport outside Sport.catalog")
        if let outside {
            let dbName = CoachDatabase.shared.sportCategoryRows().first { $0.slug == outside.slug }?.name
            XCTAssertEqual(outside.name, dbName)
            XCTAssertEqual(Sport.resolve(slug: outside.slug).name, dbName)
        }
    }

    func testSectionIdsAndSlugsAreUnique() {
        let ids = SportPickerCatalog.sections.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
        let slugs = allSports.map(\.slug)
        XCTAssertEqual(slugs.count, Set(slugs).count)
    }

    func testRootListedFirstInOwnSection() {
        for section in SportPickerCatalog.sections
        where section.sports.contains(where: { $0.slug == section.root.slug }) {
            XCTAssertEqual(section.sports.first?.slug, section.root.slug)
        }
    }

}
