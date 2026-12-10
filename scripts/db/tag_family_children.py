#!/usr/bin/env python3
"""Tag a sport with routines it inherits from its family, as `routine_sports` rows only.

Backlog 2026-11e Phase 6: a sport with no program of its own inherits one when the research for its item finds the
family's routines fit its main movements, energy systems and injury sites. A family root inherits its children's
routines; a child inherits its parent's. Each row below names the routine ids by hand, with the reason, so a routine
added to a child later is not passed up or down without a review.

The script adds missing `routine_sports` rows and changes nothing else. Running it twice adds nothing the second time.
Run `python3 scripts/db/build_db.py` afterwards.
"""

import json
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

# (sport slug, routine ids, backlog item, why the routines fit)
INHERITS = [
    ("archery-shooting", (570, 571), "6.1",
     "Family root. Archery (Ahmad et al. 2024, 4.7) is the only child with routines. Its two blocks train pressing, "
     "upright rows, inverted rows and a squat for holding a fixed stance and a loaded arm still for many repetitions, "
     "which is what the shotgun children ask of the shoulders and trunk too."),
    ("topgolf", (50, 53, 54, 65), "6.2",
     "Child of golf. A range session is the full golf swing repeated a bucket at a time with no walking between "
     "shots, so it asks for golf's rotational power and hip and trunk strength (50, 54, 65) and its elbow and lead-shoulder prehab (53) for the epicondylitis that high ball counts "
     "bring on. The same golf-specific set golf-traditional and golf-amateur carry, plus the build block 65; "
     "the general hybrid-athlete routines tagged to golf (80 to 84) are left off."),
    ("tennis-singles", (60, 61, 64, 65, 216, 218), "6.3",
     "Child of tennis. Singles plays the same strokes on the same court with one player covering it, so rallies run "
     "longer and each point asks for more lateral starts and stops; the strokes, the energy systems and the injury "
     "sites (shoulder, lateral elbow, wrist, knee, ankle, low back) are tennis's. The tennis set covers it: "
     "unilateral leg and rotational strength (60, 64), rotational power (65, 216), shoulder, elbow and wrist prehab "
     "(61) and the travel session (218). The extra court coverage is conditioning "
     "done on court. The general routines tagged to tennis (80 to 84) and the over-50 pickleball routine 217 are "
     "left off."),
    ("tennis-doubles", (60, 61, 64, 65, 216, 218), "6.4",
     "Child of tennis. Doubles plays the same strokes on the same court with two players a side, so each player "
     "covers about half the width, points are shorter, and more of them end at the net on volleys and overheads "
     "after short forward and lateral bursts. The strokes, the alactic energy system and the injury sites "
     "(shoulder, lateral elbow, wrist, knee, ankle, low back) are tennis's; the extra overheads load the shoulder "
     "that the prehab routine (61) covers. The tennis set covers it: unilateral leg and rotational strength (60, "
     "64), rotational power (65, 216), shoulder, elbow and wrist prehab (61) and the "
     "travel session (218). Net reaction and first-step speed are practised on court. The general routines tagged "
     "to tennis (80 to 84) and the over-50 pickleball routine 217 are left off."),
    ("tennis-hard", (60, 61, 64, 65, 216, 218), "6.5",
     "Child of tennis. Hard court plays tennis's strokes on an acrylic surface with no slide, so the ball comes "
     "through faster, points are shorter, and each stop is a hard plant that the knee and ankle absorb. The "
     "strokes, the alactic energy system and the injury sites (shoulder, lateral elbow, wrist, knee, ankle, low "
     "back) are tennis's, with more impact on the lower limb. The tennis set covers it: unilateral leg and "
     "rotational strength (60, 64), rotational power (65, 216), shoulder, elbow and wrist prehab (61) and "
     "the travel session (218). The set has no calf, Achilles or patellar tendon "
     "work, a gap for every tennis sport that backlog 11e 4.15 holds. The general routines tagged to tennis (80 to 84) "
     "and the over-50 pickleball routine 217 are left off."),
    ("tennis-clay", (60, 61, 64, 65, 216, 218, 577), "6.6",
     "Child of tennis. Clay plays tennis's strokes on loose crushed brick or Har-Tru, so the ball bounces slower "
     "and higher, rallies run longer, and players slide into wide stances to stop. The strokes, the alactic and "
     "glycolytic energy systems and the injury sites (shoulder, lateral elbow, wrist, knee, ankle, low back) are "
     "tennis's, with lower impact per stop than hard court and more time spent braking in a lunge. The tennis set "
     "covers it: unilateral leg and rotational strength (60, 64), rotational power (65, 216), shoulder, elbow and "
     "wrist prehab (61), the travel session (218) and the lower-leg tendon routine "
     "(577, 4.15). The set has no adductor work for the slide; backlog 11e 4.16 holds that. The general routines "
     "tagged to tennis (80 to 84) and the over-50 pickleball routine 217 are left off."),
    ("e-bike-road-gravel", (20, 21, 24), "6.7",
     "Child of cycling. A road or gravel e-bike is ridden in the road or gravel position with the same pedal "
     "stroke; the motor lowers the power the rider holds, and the bike is heavier and ridden faster. The movement, "
     "the aerobic energy system and the injury sites (knee, low back, hip flexors, neck) are road and gravel "
     "cycling's. The set road-cycling and gravel-cycling carry covers it: the off-season strength block with "
     "unilateral leg and hip work (20), the glute and hamstring prehab for the flexed riding posture (21) and the "
     "in-season maintenance block (24). The MTB race-plan blocks (318, 319) and the general routines tagged to "
     "cycling (80 to 84) are left off; the MTI in-season endurance blocks (325 to 327) stay with the root, as they "
     "do for road and gravel."),
    ("pickleball-doubles", (60, 61, 64, 216, 217, 218), "6.8",
     "Child of pickleball. Doubles is the format most recreational and older players play: the same strokes on "
     "the same court, with two players a side, so each covers half the width and most rallies are dinks and "
     "volleys at the kitchen line, with short lateral shuffles, split steps and lunges from a low crouch. The "
     "strokes, the alactic energy system and the injury sites (Achilles and calf, knee, shoulder, lateral elbow, "
     "wrist, low back) are pickleball's. The set pickleball carries covers it: unilateral leg and rotational "
     "strength (60, 64), rotational power (216), shoulder, elbow and wrist prehab (61), the travel session "
     "(218) and the over-50 joint health routine (217), which fits the format's "
     "older players. That is every routine tagged to pickleball. Hand speed and dink control are practised on "
     "court."),
    ("pickleball-singles", (60, 61, 64, 216, 217, 218), "6.9",
     "Child of pickleball. Singles plays the same strokes on the same court with one player covering its full "
     "20 ft width, so more points are won from the baseline with drives and passing shots, the player sprints "
     "forward to the kitchen line and back, and lateral starts and stops come more often than in doubles. The "
     "strokes, the alactic and glycolytic energy systems and the injury sites (Achilles and calf, knee, ankle, "
     "shoulder, lateral elbow, wrist, low back) are pickleball's, with more load on the lower leg. The set "
     "pickleball carries covers it: unilateral leg and rotational strength (60, 64), rotational power (216), "
     "shoulder, elbow and wrist prehab (61), the travel session (218) and the over-50 "
     "joint health routine (217), kept because sanctioned singles runs 50+ age brackets. That is every routine "
     "tagged to pickleball. The extra court coverage is conditioning done on court."),
    ("soccer-recreational", (99, 100, 101, 104, 235, 236, 245, 246, 250, 251), "6.10",
     "Child of soccer. Adult league and pickup soccer plays the same game, often small-sided or on a short field, "
     "once or twice a week with little training between games. The movements (sprints, cuts, decelerations, "
     "kicking, jumping for headers), the intermittent alactic and aerobic energy systems and the injury sites "
     "(ankle sprain, non-contact ACL, hamstring, adductor, calf) are soccer's; the weekend player's low training "
     "volume makes the hamstring and calf strains more common, which the prehab routines target. Already tagged "
     "to the off-season block (99); the rest of the soccer set covers it: ACL and adductor prehab (100, 235), the "
     "Nordic hamstring progression (236), the two pre-game warm-ups (101, 246), in-season maintenance (104), the "
     "off-season foundation (250), the travel session (251) and the over-40 rec soccer joint health routine (245), "
     "which was written for this population. That is every routine tagged to soccer."),
    ("sporting-clays", (570, 571), "6.11",
     "Child of archery-shooting. A sporting clays round walks a course of stations and fires a shotgun at targets "
     "thrown on varied paths, often starting with the gun below the shoulder, so each shot is a mount, a swing that "
     "turns the hips and trunk to follow the target, and a recoil into the shoulder. Holding a stable stance and a "
     "loaded arm and shoulder steady over many repetitions is the root's demand. The root's set covers it: the "
     "archery strength and strength endurance blocks (570, 571) with pressing, upright rows, inverted rows and a "
     "squat. The set has no trunk rotation work for the swing; backlog 11e 4.17 holds that."),
    ("alpine-recreational", (70, 71, 74), "6.12",
     "Child of alpine-skiing. A recreational skier rides the same lifts and links the same carved and skidded turns "
     "on groomed runs, so the demand is the root's: long isometric and eccentric quadriceps work in a flexed knee, "
     "hip and trunk control over the edges, and repeated runs of a minute or two with rest on the lift. The injury "
     "sites are the root's too (ACL and MCL sprains from twisting falls). The root's full set covers it: the "
     "pre-season strength block (70), the eccentric strength day (74) and the knee prehab (71). "
     "Routine 74 is written for steeps and moguls; its eccentric squat, single-leg box squat and wall "
     "sit train the same flexed-knee quadriceps work at any level, and the split squat jump is its only plyometric."),
    ("alpine-downhill", (70, 71, 74), "6.13",
     "Child of alpine-skiing. Downhill skiing is the root's sport under its common US name, and as a race discipline "
     "it is the fastest one: longer turns at higher speed, a held tuck between them, and runs of up to two minutes. "
     "The demand is the root's with more of it: long isometric and eccentric quadriceps work in a flexed knee and "
     "hip, hip and trunk control over the edges, and landings off rolls and jumps. The injury sites are the root's "
     "(ACL and MCL sprains from twisting falls), with harder falls at speed. The root's full set covers it: the "
     "pre-season strength block (70), the eccentric strength day (74) for the braking load and the knee prehab (71); "
     "the wall sit in 70 and 74 trains the held tuck, and the split squat "
     "jump in 74 is the only landing work."),
    ("trap-shooting", (570, 571), "6.14",
     "Child of archery-shooting. A trap round fires a shotgun from five stations in a line at targets thrown away "
     "from the shooter at angles the shooter does not know in advance, with the gun mounted before the call, so each "
     "shot is a short swing of the hips and trunk onto a rising, going-away target and a recoil into the shoulder, "
     "25 shots a round and often several rounds a day. Holding a stable stance and a mounted, loaded shoulder steady "
     "over many repetitions is the root's demand, with less swing than sporting clays. The root's set covers it: the "
     "archery strength and strength endurance blocks (570, 571). Backlog 11e 4.17 found no source at the 4.x "
     "standard for trunk rotation work in clay shooting, so the set stays as it is."),
    ("skeet-shooting", (570, 571), "6.15",
     "Child of archery-shooting. A skeet round fires a shotgun from eight stations on a half circle between a high "
     "and a low trap house, at targets that cross in front of the shooter on fixed paths, as singles and doubles, "
     "25 shots a round and often several rounds a day. Each shot is a mount (from a low gun in international skeet), "
     "a swing of the hips and trunk across the target's path, and a recoil into the shoulder, so the swing is wider "
     "than in trap. Holding a stable stance and a mounted, loaded shoulder steady over many repetitions is the "
     "root's demand. The root's set covers it: the archery strength and strength endurance blocks (570, 571). "
     "Backlog 11e 4.17 found no source at the 4.x standard for trunk rotation work in clay shooting, so the set "
     "stays as it is."),
    ("skating-wheeled", (537, 538, 539, 540), "6.16",
     "Family root. Every child rides a rolling base: a skateboard deck or a line of wheels under each foot. The "
     "shared demand is a one-leg push off a sideways-turned foot, balance over a moving base, and jumps and falls "
     "landed on the ankle and wrist. Skateboarding, the largest child, gives its gym circuit and jump and hip "
     "session (537, 538); inline skating gives its stride strength and jump blocks (539, 540). With the inline and "
     "roller derby blocks already tagged here (262, 263) the root has a routine in every phase. The roller derby "
     "MTI blocks (400 to 403) train contact and the roller-skiing block (536) trains double poling, so neither "
     "is passed up."),
    ("fly-fishing", (404, 405, 406, 407), "6.17",
     "Child of fishing-hunting. A fly fisher stands and wades for hours in current on a rocky, uneven bed, walks "
     "the banks with gear, and casts thousands of times a day with a shoulder-elbow-wrist sequence (Kuhn and Kuhn, "
     "Orthop J Sports Med 2020). Anglers report low back pain most, then hand and wrist, shoulder, knee and elbow "
     "pain (Berend, Duke 2001). The hunting base blocks fit the standing and wading: bodyweight squat, lunge and "
     "jump circuits for leg endurance, push-ups and pull-ups for the shoulder girdle, and good mornings and back "
     "extensions for the low back (404 to 407). The build and preseason blocks (408 to 423) train packing a heavy "
     "load out of the backcountry, which fly fishing does not ask for, so they stay with hunting. The set has no "
     "elbow or wrist work for the casting arm: backlog 11e 4.35."),
    ("bouldering-indoor", (1, 2, 3, 6, 7, 10, 12, 306, 307, 308, 309), "6.18",
     "Child of bouldering. Indoor bouldering is bouldering on a padded gym wall: short, hard problems of a few "
     "moves climbed without a rope, with crimps, dynos and heel hooks, and every attempt ends in a fall or a "
     "jump onto the mat. In a 12-month prospective cohort of indoor boulderers, 63% of injuries were to the upper "
     "extremity (fingers, shoulder, elbow), and the lower-extremity injuries from falls and landings were the more "
     "severe (Auer, Schoffl et al., Wilderness Environ Med 2021). The bouldering set covers the climbing demand: "
     "hangboard and campus finger strength and power (2, 10, 309), pulling, grip and antagonist strength (1, 3, "
     "306 to 308), the bodyweight travel session (7), and shoulder and elbow prehab (6, 12). Landing from falls "
     "is practised on the mat. The general routines tagged to climbing (80 to 82, 298) are left off."),
    ("sport-top-rope", (1, 2, 3, 6, 7, 12, 306, 307, 308, 309, 579), "6.19",
     "Child of sport-climbing. Top roping climbs the same routes, mostly on gym walls, with the rope anchored "
     "above the climber, so a fall is a short drop onto the rope and a hard move can be tried again from where "
     "the climber hangs. The demand is sport climbing's: sustained finger, forearm and pulling endurance over a "
     "route of a few minutes, with rest between climbs while belaying. The injury sites are the parent's: "
     "finger pulley, elbow and shoulder. The sport-climbing set covers it: hangboard finger strength (2, 309), "
     "pulling, grip and antagonist strength (1, 3, 306 to 308), the bodyweight travel session (7), shoulder and "
     "elbow prehab (6, 12) and the finger pulley prehab (579; its depth landings matter less with a rope, but the "
     "routine is the set's only finger pulley prehab). Sport climbing carries no campus power block, so 10 stays "
     "with bouldering. The general routines tagged to climbing (80 to 82, 298) are left off."),
    ("indoor-cycling", (20, 21, 24), "6.20",
     "Child of cycling. Indoor cycling is ridden on a fixed stationary bike, mostly in 45 to 60 minute group "
     "classes of seated and standing climbs, cadence drills and intervals, with no steering, balance, braking or "
     "descending. The pedal stroke, the flexed hip and trunk position, the aerobic energy system with anaerobic "
     "intervals, and the injury sites (knee from saddle height and resistance, low back, hip flexors, neck) are "
     "road cycling's. The set road-cycling and gravel-cycling carry covers it: the off-season strength block with "
     "unilateral leg and hip work (20), the glute and hamstring prehab for the flexed riding posture (21) and the "
     "in-season maintenance block (24). The MTB upper-body and grip block (25) is for handling a bike on trails "
     "and is left off, as are the pre-season blocks (318, 319) and the general routines tagged to cycling "
     "(80 to 82); the MTI in-season endurance blocks (325 to 327) stay with the root, as they do for road and "
     "gravel."),
    ("badminton-doubles", (61, 216, 218, 502, 503, 504), "6.21",
     "Child of badminton. Doubles plays badminton's strokes on the full-width court with two players a side, so "
     "each player covers a front or back half in rotation, the shuttle travels flatter and faster, and more rallies "
     "end on a jump smash from the rear or a kill at the net after a split step and a lunge. The strokes, the "
     "alactic energy system with short recoveries, and the injury sites (shoulder from repeated overheads, Achilles "
     "and patellar tendon from jumps and lunges, ankle, knee, low back) are badminton's. The whole badminton set "
     "covers it: the lower-body resistance block (502), the complex pair and French contrast power blocks for jump "
     "and lunge power (503, 504), the racquet rotational power block (216), the shoulder and elbow prehab for the "
     "overhead strokes (61) and the travel session (218). Rotation and net reaction are practised on court."),
    ("badminton-singles", (61, 216, 218, 502, 503, 504), "6.22",
     "Child of badminton. Singles plays badminton's strokes on the long narrow court with one player covering all "
     "four corners, so rallies run longer and more of them are built from clears, drops and lunges to the net before "
     "a smash. The work stays intermittent: short maximal efforts of lunges, split steps and jumps with short "
     "recoveries, on the injury sites badminton has (shoulder from repeated overheads, Achilles and patellar tendon "
     "from jumps and lunges, ankle, knee, low back). The whole badminton set covers it: the lower-body resistance "
     "block with its tendon and ankle work (502), the complex pair and French contrast power blocks for lunge and "
     "jump power (503, 504), the racquet rotational power block (216), the shoulder and elbow prehab for the "
     "overhead strokes (61) and the travel session (218). The longer-rally repeat-effort capacity is trained on "
     "court with multi-shuttle and shadow footwork drills."),
    ("bmx", (20, 21, 24, 25, 300), "6.23",
     "Child of cycling. A BMX race is a 30 to 45 second maximal effort ridden out of the saddle: a gate start, "
     "pedal sprints, pumping rollers and jumps, with the arms pulling the bars against each pedal stroke. It asks "
     "for maximal leg strength and power, upper-body pulling strength and grip, and a trunk that holds the bike "
     "through landings. Its injuries are mostly crash trauma (hand and clavicle fractures, shoulder dislocations, "
     "contusions; Olympic cycling and BMX scoping reviews), which no routine prevents, plus the cycling root's knee "
     "pain. The cycling set covers it: the off-season strength block with squat, hinge and unilateral leg work (20), "
     "the glute and hamstring prehab for patellofemoral pain (21), the in-season maintenance block (24), the MTB "
     "upper-body and grip block for pulling the bars (25) and the MTB power and hinge block with broad jumps (300). "
     "The MTB leg-endurance circuit for long climbs (299), Easy Strength (298), the MTI race-plan and in-season "
     "endurance blocks (318, 319, 325 to 327) and the general routines (80 to 82) are left off."),
    ("snowshoeing", (70, 71, 74, 100), "6.24",
     "Child of snow-sports. Snowshoeing is walking and climbing on snow with a long, wide shoe on each foot, often "
     "with poles: each step lifts the shoe clear of the snow with more hip and knee flexion than overground walking "
     "(Kurtz, Colorado State thesis, lower extremity kinematics with snowshoes), at about twice the metabolic cost, "
     "and steep descents load the quadriceps eccentrically. The demand is leg strength and endurance with knee "
     "control on uneven, sliding footing, and the knee is the family's injury site. The root's set covers it: the "
     "pre-season block with squats, single-leg squats, Nordic curls and a wall sit (70), the eccentric strength "
     "block for descents (74), the knee prehab with tibialis raises for lifting the shoe tip and eccentric heel drops "
     "for climbing (71) and the ACL prehab for a twisting fall with the foot bound to the shoe (100). The general "
     "routines on the root (80 to 82) are left off."),
    ("sailing-air-sports", (462, 463, 541), "6.25",
     "Family root. Sailing is the largest child (4.1M, Outdoor Foundation 2023). A dinghy sailor hikes out over the "
     "side with the feet under a strap, holding the trunk and quadriceps in a long isometric, and trims sheets "
     "with the arms and back; keelboat and catamaran crews add repeated pushing and cranking on winches. The "
     "dinghy blocks carry that demand: the hiking strength template with front squats, leg curls, pull-ups and "
     "trunk flexion and side bends (462, base) and the bodyweight and bungee circuit of rows, push-ups and squats "
     "(463, maintenance). The F50 grinder strength block of presses, rows and dips (541, build) covers the pre-season "
     "phase the dinghy set lacks. The grinder anywhere circuit (542) and AMRAP blocks (543), with 100 to 150 "
     "repetition sets, stay with catamaran sailing. The paragliding landing prep (285) is already on the root."),
    ("racquetball", (213, 216, 218), "6.26",
     "Child of racquet-sports. Racquetball is played in a closed four-wall court with a short racquet and a "
     "hollow rubber ball that rebounds off every wall and the ceiling. Rallies are short, intermittent and fast, "
     "built from a low ready stance, lateral shuffles, crossover steps, pivots and lunges into sidearm forehand "
     "and backhand drives, and the strokes load the shoulder, elbow, wrist and low back through rotation. That is "
     "squash's demand, and the root carries the set squash has: the agility and conditioning circuit (213), the "
     "racquet rotational power block with lunging, split-squat and med ball throws (216) and the travel session "
     "(218). The over-50 pickleball joint health routine (217) is left off."),
    ("team-rec-sports", (250, 237, 517, 104, 100, 238, 235), "6.27",
     "Family root. Its largest children (basketball, soccer, volleyball, softball, flag football) are court and "
     "field games of repeated sprints, jumps, decelerations and cuts, separated by walking or standing, and their "
     "common injuries are the lateral ankle sprain, the non-contact ACL tear, patellar tendinopathy and, in the "
     "kicking games, the adductor strain. The "
     "routines that basketball, soccer and volleyball already share carry that demand: the team sport off-season "
     "foundation with front squat, trap bar deadlift, presses and rows (250, off-season), the vertical jump block "
     "of drop landings, squats and countermovement jumps (237, off-season), the in-season maintenance with split "
     "squats and Nordic curls (104), the ACL prehab (100), the ankle and knee prehab (238) and the soccer ACL and "
     "adductor prehab with the Copenhagen adductor lift (235). The lacrosse "
     "explosive lower block of hang cleans, jump squats and broad jumps (517) fills the pre-season build phase "
     "the shared set lacks. The sport-specific blocks (football, hockey, cricket, team handball, softball, the "
     "shoulder and neck prehab for throwers and collision sports) stay with their sports; the 20-minute travel "
     "session (251) and the pre-game warm-ups are left off."),
]


def load(name):
    return json.load((SOURCE / f"{name}.json").open())


def main():
    sports = {s["slug"]: s["id"] for s in load("sport_categories")}
    routine_ids = {r["id"] for r in load("routines")}
    rows = load("routine_sports")
    have = {(r["routine_id"], r["sport_id"]) for r in rows}
    # A routine inherited from its source sport keeps a row there. One with no row outside the sports this script
    # tags was retired from every sport (11e 4.30 kept the routine row and removed its links), so re-adding it here
    # would undo the retirement.
    inheritors = {sports[slug] for slug, *_ in INHERITS if slug in sports}
    sourced = {r["routine_id"] for r in rows if r["sport_id"] not in inheritors}

    added = 0
    for slug, rids, item, _why in INHERITS:
        if slug not in sports:
            sys.exit(f"{item}: unknown sport slug {slug}")
        for rid in rids:
            if rid not in routine_ids:
                sys.exit(f"{item}: unknown routine id {rid}")
            if rid not in sourced:
                sys.exit(f"{item}: routine {rid} has no sport outside this script, so it was retired; drop it")
            key = (rid, sports[slug])
            if key not in have:
                rows.append({"routine_id": rid, "sport_id": sports[slug]})
                have.add(key)
                added += 1

    with (SOURCE / "routine_sports.json").open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"routine_sports rows added: {added}")


if __name__ == "__main__":
    main()
