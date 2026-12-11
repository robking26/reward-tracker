# 75 Hard: audit, product plan and implementation checklist

Planning date: Thursday 10 December 2026. This is the living plan for turning Vaultality into **75 Hard**. It records the decisions as they're made and the checklist as it's worked through. Nothing below has been built yet.

---

## 1. What the existing app is

About 24,600 lines of Swift: iOS 17, SwiftUI, SwiftData, `@Observable @MainActor` models, a widget extension, an Apple Watch app and 14 test files. It's built and tested on every push by GitHub Actions (Xcode 26.3). There's no local Mac toolchain, so CI is the only build.

| Area | What's there | Quality |
|---|---|---|
| Shell | 4 tabs (Vault, Day, Gym, Kitchen) and a Settings sheet | Good; easy to restructure |
| Design system | `Palette`, `Spacing` and `Radius` tokens; `surface()`, `HeroCard`, `RingGauge`, `StatTile`, `TileRow`, `Chip`, `PillTabs`, `CardHeader`, `NoticeBanner`; `Shared/ActivityRingsView` (Apple-style rings) | Good. Dark only (`.preferredColorScheme(.dark)` is forced) |
| HealthKit | Steps, exercise minutes, active energy, flights, workouts (strength, swim, run) deduplicated by UUID, body mass and body fat, swims, the activity summary, an observer query, and the background-delivery entitlement | Good. Water, sleep and walking workouts are missing |
| Gym | Exercise library (~70 exercises with form loops, swaps and knee-safe options), a Push/Pull/Legs generator, progression rules (`Progression`, `SessionAdaptation`), set logging, rest timer with a Live Activity, the Watch app, knee check-ins (`KneeStatus`, `SymptomLog`), knee-aware walking targets (7,000 rising to 12,500), a swim plan | Strong; the most reusable part |
| Routines | Morning and night routines, home and away, timed items, a streak, an 80% "done" rule, and reminders | Reusable as the habit backbone; its money penalty must go |
| Journal | Mood, feelings, free text, 30-day trend | Reusable almost as-is |
| Progress | Body trend, strength, workouts per week, walking, swim, knee, milestones, and progress photos (`ProgressPhotoStore`: local files, picker import only) | Good base; photos need a camera, comparison and protection |
| Day planner | Reads Apple, Outlook and Becky's calendars (EventKit), weather (Open-Meteo), travel times, fits the gym, swims, walks and chores into free time, and writes events to the calendar | Calendar-based, so it **conflicts with the spec**. The fitting logic and weather advisor are reusable ideas |
| Money | Starling (savings space, payments to Monzo), Trading 212 gold, reward engine, ledger, settlement, Life Battery, routine penalty that halves earnings | **Remove from the user-facing app** |
| Kitchen | 8-week meal cycle, Aldi lists, food log, barcode, teas and swipe | **Remove from the user-facing app** (meal planning is out of scope) |
| Widgets | Today (earnings and rings), Day (calendar), Transformation (battery); data passed through the App Group `group.com.robking.FitnessVault` as JSON snapshots; not interactive | The plumbing is reusable; the content changes |
| Persistence | One SwiftData store in the app sandbox, no `VersionedSchema`, and retired models kept so old stores open | Works. Adding new models is a safe lightweight migration |

Technical debt worth knowing: `AppModel` mixes Health sync with money; `DayView.swift` (1,041 lines) and `WorkoutViews.swift` (1,014 lines) are large; the store `fatalError`s if it can't open; dark mode is forced.

## 2. Retain, adapt, remove, introduce

**Retain:**
- Design tokens and components.
- HealthKit service and its deduplication.
- Gym logging, rest timer, Watch app and Live Activity.
- Exercise library and swaps.
- Knee and symptom logging.
- Swim records.
- Journal.
- Body trend and progress-photo storage.
- Reminder scheduler.
- App Group.
- Bundle ID `com.robking.FitnessVault` and the entitlements.
- CI.

**Adapt:**
- **Routines → morning and evening habit groups.** Remove the earnings penalty.
- **Gym → Train.** Add Rob's three full-body sessions and return-to-gym levels, Couch to 5K, IT band rehab and swims.
- **Walking targets → Move ring.** Use the phase target.
- **Progress photos.** Add camera capture, one per day, comparison and Face ID.
- **Journal.** Add 4 prompts, energy, and the Sunday review.
- **Widgets.** Rings, next action and interactive buttons.
- **Chores logic → project task estimates.**
- **Weather advisor → a manual "dry day?" toggle.** No weather API.

**Remove from what you see** (code kept dormant, data kept, nothing deleted):
- Vault tab, earnings, Starling, Trading 212, gold, Life Battery, reward-rate settings.
- Kitchen tab, teas, meal cycle, food log and barcode.
- Day tab calendar reading and writing (EventKit, Outlook, Becky's calendar), drive times and Open-Meteo.

Settlement, background payment checks and the 08:00 settlement task stop running. Saved bank tokens stay in the Keychain until you choose **Delete bank connections** in Settings. Nothing is sent to Starling again.

**Introduce:**
- Transformation timeline: phases and modes.
- Schedule constraints and day types.
- Habit engine with daily snapshots.
- Rings and points.
- Life Reset projects (tasks, dependencies, external dependencies, deadline risk).
- Laundry workflow.
- Daily planning engine.
- Challenge state machine.
- Water, alcohol-free tracking, calorie calculator.
- Interactive widgets.
- Notifications.
- Debug date simulator.

## 3. Product architecture

```
Domain (pure, tested, no SwiftUI)
  Timeline        phases, modes, milestones, challenge dates            (Europe/London)
  Schedule        DayType + overlays, seeded commitments, capacity per day
  Habits          HabitDefinition → HabitOccurrence (snapshotted per day) → HabitLog
  Scoring         rings + points from occurrences and logs (derived, never accumulated)
  Projects        Project, ProjectTask, dependencies, ExternalDependency, LaundryLoad
  Planner         DayPlan = f(date, phase, day type, habits, tasks, history, readiness, weather flag)
  Forecast        per-project simulated finish date → On track / At risk / Blocked / Waiting / Done
  Challenge       ChallengeAttempt, ChallengeDay state machine, workout separation rules
App (orchestration, @Observable @MainActor)
  TodayModel, LifeModel, ChallengeModel (+ existing TrainingModel, JournalModel, Health sync)
Persistence
  existing store (unchanged location) + NEW "Life" store in the App Group container
Widget extension
  reads the Life store and runs App Intents against it (same source of truth)
```

### Key decisions

- **D1: a second SwiftData store in the App Group container** holds everything new: habits, logs, water, projects, plans and challenge. The app and the widget's App Intents both open it, so a widget tap and an app tap write the same rows. The existing store doesn't move, so there's no risky file migration of gym history.
- **D2: everything takes a clock.** Every model takes `now: () -> Date` and a `Calendar` fixed to Europe/London. The debug simulator swaps the clock and uses an in-memory copy, so real records are never touched.
- **D3: daily snapshots.** Targets are snapshotted the first time a day is opened, or in reconciliation for missed days. Changing a target later never rewrites history.
- **D4: points are derived.** Points are recalculated from that day's snapshot and logs, then capped per category and at 100. There are no point transactions to duplicate.
- **D5: plans are generated once and pinned.** A day's plan is generated once. Afterwards only incomplete, future items are re-planned, and only when an input changes (a task is done, deferred or blocked, the day type or the weather flag changes). Ticking a habit never reshuffles the list.
- **D6: deterministic planner.** There's no AI and no network. The same inputs always give the same plan, which makes it testable.

## 4. Information architecture

Four tabs, with Settings in the toolbar:

| Tab | Contents |
|---|---|
| **Today** | Phase and countdown, three rings, points, Next up, Morning / Daytime / Evening checklist, today's Life Reset tasks, compact Life Reset strip |
| **Train** | Today's session(s), the gym plan (Sessions 1–3 with levels), Couch to 5K, swim, IT band rehab, symptom check-in, history |
| **Progress** | Journey timeline, challenge history, weekly points, consistency, photos and comparison, weight and body fat, alcohol-free streak, weekly reviews, achievements, calorie calculator |
| **Life** | Life Reset overview, the projects (House → Go to market → Viewings; Finances; Digital; Van; Laundry and home), schedule and day types, journal history |

The app opens on Today with no onboarding.

## 5. Today screen

From top to bottom:

1. **"Thursday 10 December · Reset"** and one countdown chip: the next hard deadline. "14 days to the Life Reset deadline" or "Day 23 of 75".
2. **Rings: Move, Train, Habits.** Concentric, using the existing ring style. Each has a remaining-amount label ("3,200 steps to go"). Tap one for its requirements sheet.
3. **Points.** "64 today · 412 / 700 this week", with last week shown faintly.
4. **Next up.** One large card with a single primary button (Start, Done, Add 500 ml, Take photo) and a small "Not now" menu: later today, tomorrow, blocked, delegate, skip.
5. **Checklist.** Grouped Morning / Daytime / Evening. One-tap rows; numeric rows have quick-add buttons; done rows recede and sink to the bottom of their group; undo comes as a snackbar.
6. **Today's Life Reset tasks.** At most 3, in one block per project.
7. **Life Reset strip.** Five small progress bars (House, Finances, Digital, Van, Laundry) with a status word each. Tap it to open Life.

States:
- A perfect day closes the rings with a success haptic and a short, quiet celebration.
- On recovery and away days the list is shorter and a label explains why.
- An at-risk project shows a single banner with its suggested action.
- During the challenge, the mandatory six come first and everything else is "supporting".

## 6. Life Reset

- **Overview:** days to Lloyds, overall percentage (tasks done ÷ tasks, weighted by hours), a card per project, at-risk projects first.
- **Project card:** progress bar, task count, remaining hours, status, next task, and forecast finish date against 22 and 24 January.
- **Task:** done, defer, blocked (with reason), waiting on someone (contractor stages: contacted → quoted → booked → confirmed → done → paid), needs a dry day, notes, materials checklist and subtasks.
- **Laundry:** one card showing "7 of 12 put away". The current load moves through Wash → Dry → Fold → Put away, one tap per stage. Only one load is active at a time; a second is suggested when the first is drying.
- **After a project finishes:** it collapses into "Completed" with its date and is never shown on Today again. House hands over to Go to market, which hands over to Viewing prep.
- **Overall completion:** only when every mandatory definition of done is ticked. Anything still waiting on an outside party is listed honestly ("Done except: mattress delivery, awaiting the supplier").

## 7. Preparation phase progression

Phase dates and targets are seeded from the spec as editable defaults:

| Dates | Steps | Activity |
|---|---|---|
| 10–21 Dec | 7,000 | 20–30 min |
| 22–31 Dec | 7,000–8,000 | 20–30 min |
| 1–3 Jan | 8,000 | 30 min |
| 4–10 Jan | 8,500 | 35–45 min |
| 11–17 Jan | 9,500 | 45 + 15–20 min |
| 18–24 Jan | 11,000 | 45 + 30 min |
| 25–31 Jan | up to 12,500 | up to 2 × 45 min |
| 1 Feb onwards | 12,500 | 2 × 45 min |

Reading is 5 pages, rising to 10 from 1 January. Alcohol-free tracking starts 1 January.

**Readiness gate.** A level only goes up on Monday if last week's movement and training reached at least 80% of target and the IT band check-ins were "none" or "mild" with no rise after activity. Otherwise it holds, with the reason shown. A "moderate" or worse check-in drops the step target back to the last tolerated level (`WalkingTargets` already does this) and swaps running for low-impact work. You can repeat a level, lower a target, pause progression, log a recovery day, or move the challenge start. The readiness score is labelled as preparation consistency, never medical clearance.

## 8. Daily planning engine

Inputs:
- Date and phase.
- Day type and overlays.
- Commitments.
- Habit definitions.
- History.
- Readiness.
- Projects and tasks (duration, dependencies, target date, lead time, waits, weather flag, needs Becky, delegated).
- Today's "dry day" flag.

Steps:

1. **Capacity.** Annual leave: 3 tasks or 3–5 hours. WFH: 1 small task. Office: maintenance only. Away: portable admin only. Weekend: 2 hours. Recovery or illness: 0. Then subtract the commitment windows. Evenings are kept for Becky, so project work fits around them.
2. **Habits.** Every habit that applies to this phase and day type becomes a snapshotted occurrence.
3. **Eligible tasks.** A task is eligible when its dependencies are done, no external wait is pending, it isn't a dry-day task on a wet day, and any "needs Becky" task is on a day marked with Becky.
4. **Score.**
   - **Slack** = latest start (from backward planning from 22 Jan) − today.
   - **Lead-time boost:** tasks that start an external clock (order, book, request) go first.
   - **Deferral penalty:** each deferral lowers priority a little; mandatory tasks never drop past their latest start.
   - Ties break on project rotation, so all four projects keep moving.
5. **Allocate.** Fill capacity in score order, grouped by project and location so related jobs sit together. Large tasks are split into steps of 2 hours or less.
6. **Next up.** The first not-done item that fits now. Time-of-day habits come first; the morning photo isn't suggested at 19:00.

**Backward planning.** Each project's remaining critical path (hours, drying and curing waits, lead times, Christmas closures from 24 Dec to 2 Jan) is laid out backwards from 22 January. That gives every task a latest start, and anything past it is flagged.

**Deferral.**
- A task done later today stays on today.
- A task moved to tomorrow is re-scored tomorrow.
- A task past its latest start turns the project At risk. It's never quietly moved past 24 January.
- Challenge habits can't be deferred.

## 9. Mandatory projects against 24 January

**Forecast.** Each evening, and whenever a task changes, the planner is simulated forward day by day to produce each project's forecast finish date.

| Status | Rule |
|---|---|
| On track | Forecast finish on or before 22 Jan |
| At risk | 23–24 Jan, or slack under 2 days |
| Off track | After 24 Jan |
| Blocked | Waiting on something you can't do |
| Waiting | An external dependency is pending |
| Done | Definition of done met |

At risk and Off track each come with one concrete suggestion from a fixed list:
- Delegate cleaning.
- Cut Drive scope.
- Bring outdoor work forward.
- Chase the supplier.
- Defer optional work.

### Honest capacity check

**Available focused hours** (3–5 hours on leave days, less on commitment days, admin only while away):

| Window | Days | Realistic hours |
|---|---|---|
| 10–21 Dec | 12 (6 with fixed commitments) | ~33 |
| 22 Dec–3 Jan (away) | 13 | ~4, admin only |
| 4–22 Jan | 19 (4 weekend days) | ~70 |
| 23–24 Jan (contingency, football on the 23rd) | 2 | ~5 |
| **Total before contingency** | | **~107** |

**Estimated work (Rob's own hours):**

| Project | All DIY | With cleaners for the attic, carpets and deep clean |
|---|---|---|
| House (12 jobs + materials) | ~64 h | ~44 h |
| Declutter | ~7 h | ~7 h |
| Laundry (12 loads, hands-on) | ~8 h | ~8 h |
| Finances (incl. ~4 h with Becky) | ~15 h | ~15 h |
| Digital (Drive time-boxed to 10 h, plus domains) | ~12 h | ~12 h |
| Van (Mum sews the curtains) | ~17 h | ~17 h |
| **Total** | **~123 h: doesn't fit** | **~103 h: fits, about 96% full** |

**Verdict.** The deadline is achievable only if:
- The attic, carpet and deep clean are delegated.
- Google Drive is time-boxed.
- Mum makes the curtains.
- Every long-lead item starts this week.

Even then there's almost no slack before the 23–24 January contingency. The app will show this as it is: House and Van will start **At risk** until the cleaners are booked and the mattress is ordered.

**Physical constraints the planner encodes:**
- Filler dries overnight before painting.
- Shower silicone needs about 24 hours before the shower is used.
- Mortar needs dry weather, above about 5 °C, with no frost for 2 days. January is the riskiest month for this, so paving is offered on any dry December day from now on.

**Suggested order exception (needs your OK).** Spec order puts carpet cleaning (job 2) before the decorating (jobs 3–8). Painting and sanding on freshly cleaned carpets risks drips and dust. The proposal is attic → decorating and repairs → carpets → deep clean. The other option is to keep the spec order and use dust sheets.

### Start now (10–14 December)

These have external clocks and should start before the app is ready:

1. **Van mattress.** Measure, find 2–3 suppliers, and ask each for a delivery date before 22 January (Christmas closures). Order by about 14 December.
2. **Curtains.** Measure the 3 windows and see Mum before 22 December. Buy the fabric before Christmas.
3. **Cleaners.** Get quotes for the attic (brick dust: professional, not DIY), carpets and an end-of-job deep clean (book about 20–21 January). January slots fill fast.
4. **Debt settlement figures.** Request them now; letters take 5–10 working days.
5. **Subscription audit.** Go through three months of bank statements.
6. **Physio.** Book the IT band assessment.
7. **Laundry.** Start load 1 today. 12 loads in 12 days only works at one completed load a day, every day.
8. **DIY materials.** Buy paint (colour-matched), filler, silicone, mortar, timber and vents for the boiler cover (check the boiler manual's clearances), and the kitchen backing, before Christmas.
9. **Paving.** Use the first dry, mild December day to jet wash and re-mortar.
10. **Becky.** Agree a first finances session (suggested Sun 20 Dec) and a payday review (24 Dec, morning).
11. **Estate agents.** Book valuations for about 23–30 January (they can value before it's finished).
12. **Alcohol.** Before 1 January, a short check: if there are morning shakes, sweats, anxiety or a need to drink to feel normal, speak to a GP before stopping. Stopping suddenly can be dangerous with physical dependence.

## 10. Challenge completion logic

`ChallengeAttempt(start, rules snapshot)` holds one `ChallengeDay` per date. The states are: upcoming, in progress, awaiting review, completed, incomplete, and interrupted (health).

**Requirements:**
- **Two workouts.** Both at least 45 minutes and non-overlapping. Workouts are merged from HealthKit and app logs, and a pair matching on time, type and source within ±5 minutes counts once. A single 90-minute workout counts as **one**. Walking workouts count; walking steps also count toward steps.
- **Water.** At or above the target, unless the target is medically suspended (recorded as such).
- **Reading.** 10 pages.
- **No alcohol.** Confirmed.
- **Steps.** 12,500, from HealthKit's aggregated statistics query (no summing raw samples across devices).
- **Photo.** One taken.

**Finalising a day.**
- A day stays *awaiting review* until 10:00 the next day, so late Health data can land, or until you confirm it.
- If everything was met by then, it's completed.
- If something wasn't, it's incomplete, naming what was missed. You can correct a logging or sync error.
- Then you choose:
  - **Restart:** a new attempt; Day 75 is recalculated.
  - **Continue with a modified plan:** labelled as modified, never shown as uninterrupted.
- A health interruption is a separate state with no streak shaming. Every record, photo and point stays.

The seeded dates are Day 1 Mon 1 Feb, Day 25 Thu 25 Feb, Day 50 Mon 22 Mar and Day 75 Fri 16 Apr, with the celebration meal on Sat 17 Apr at 18:00 (checked).

## 11. HealthKit and widgets

**HealthKit.** Add read access for dietary water, sleep analysis, walking and running distance, and all workout types. Add write access for water, so water logged in the app shows in Health. Steps come from `HKStatisticsCollectionQuery` (already aggregated). Data refreshes on foreground, every minute while open (as now), and through the observer query with background delivery (already entitled). Missing data shows as "No data from Health yet", never as 0. Imported and manual entries are labelled.

**Widgets** are iOS 17 App Intents widgets backed by the shared Life store:

| Widget | Shows |
|---|---|
| Small | Rings, percentage and remaining count |
| Medium | Rings, Next up with a Done button, a 3-row checklist and the countdown |
| Large | Rings, checklist with buttons, workout remaining, next project task, +250 / +500 ml |
| Lock Screen | Challenge day, remaining habits, steps and the countdown |

Widgets never show photos, journal text or finance tasks; finance tasks appear as "Life task". Every widget action calls the same intent code the app uses, then reloads the timelines.

## 12. Implementation plan

Each milestone is merged only when CI is green, and the app keeps working at every step.

| # | Milestone | Contents |
|---|---|---|
| M1 | Foundation | Rename to 75 Hard; 4 new tabs; hide money and kitchen; stop settlement; Life store in the App Group; Timeline, phases, milestones, seeded schedule and day types; clock injection; debug date simulator |
| M2 | Today | Habit engine, snapshots, rings, points, checklist, Next up (habits only), water, alcohol-free, reading, photo quick capture |
| M3 | Life Reset | Seed all 5 projects, about 70 tasks and the laundry loads; dependencies, external waits, dry-day flag; planner allocation; forecast and risk; Life tab; tasks on Today |
| M4 | Train | Rob's Sessions 1–3 with return-to-gym levels; Couch to 5K (Week 2 next); rehab entry; IT band check-in and readiness gate; swim logging; workout merging |
| M5 | Progress | Photos (camera, daily, compare, timeline, Face ID); weight and body fat weekly check-in in stone/lb and kg; calorie calculator; achievements; weekly points |
| M6 | System | Notifications with actions; interactive and Lock Screen widgets; journal prompts and Sunday review |
| M7 | Challenge | Challenge state machine and history; Go to market and viewings; Life Reset completion screen; Day 75 screen; maintenance mode |
| M8 | Polish | Light mode, motion, haptics, Dynamic Type, VoiceOver, edge cases |

M1 to M3 are the urgent ones, because the deadline work is happening now.

## 13. Testing

Unit tests run on CI with an injected clock and a fixed Europe/London calendar.

- **Timeline.** Phase for every date from 11 Dec to 30 Apr; 52 preparation days; days 1, 25, 50 and 75; restart dates; midnight; the clock change on 28 March 2027 (Day 56).
- **Challenge.** Missed requirement; health interruption; late Health data inside the review window; duplicate workout merge; two separate 45-minute workouts pass; one 90-minute workout fails; overlapping workouts; historical snapshot unchanged after a target edit.
- **Scoring.** Category caps and the 100 total; fractional points; undo; double tap (idempotent); suspended targets.
- **Planner and forecast.**
  - Laundry stages.
  - Dependency order.
  - Waits, dry-day deferral, contractor stages and lead times.
  - Office day capped at maintenance; away day carries no physical tasks.
  - "Needs Becky" tasks.
  - Optional projects hidden while anything is at risk.
  - Forecast statuses; honest state after 24 Jan; archiving finished projects.
- **System.** Store reopen; widget intent writing to the shared store; reconciliation for days the app wasn't opened.
- **Debug simulator.** Representative dates: 10 Dec, 25 Dec, 1 Jan, 4 Jan, 18 Jan, 24 Jan, 25 Jan, 31 Jan, 1 Feb, Day 25, Day 50, Day 75 and maintenance.

HealthKit, widgets, notifications and the camera can only be checked on your iPhone; each milestone lists what to try.

## 14. Risks and open decisions

**Risks:**
- **Capacity is about 96%** even with the cleaners delegated (section 9). Each lost day matters.
- **January weather** may block mortar work.
- **Supplier lead times** for the mattress over Christmas.
- **Device-only testing.** Builds are CI-only, so on-device behaviour (Health, widgets, camera, notifications) needs you to try each milestone.
- **App Group store.** It's new; the widget reading the store must be careful with concurrent writes.
- **iOS scheduling.** Background refresh and notification timing are best effort.

**Defaults taken unless you say otherwise:**
1. Kitchen, teas and money are hidden, not deleted, and settlement stops.
2. "Separate workouts" means non-overlapping, with no minimum gap (configurable).
3. Office days are unset until you choose them.
4. Water target is 2.5 l during preparation and 4 l from 1 Feb, adjustable or suspendable.
5. Light and dark mode both supported.
6. Carpets moved after the decorating (agreed).
7. Attic, carpets and deep clean marked "delegate: get quotes".

---

## Implementation checklist

- [x] M1 Foundation
- [x] M2 Today
- [x] M3 Life Reset
- [x] M4 Train

### Decisions made while building

- **D1.** Kitchen, teas, money and the calendar planner are hidden, not deleted; settlement and their reminders stop. Bank tokens can be deleted in Settings.
- **D2.** "Separate workouts" means not overlapping, with no minimum gap. Records of the same kind that start and end within 5 minutes of each other are one workout, and Apple Health's copy wins.
- **D3.** Office days stay unset until you choose them in Life → Schedule.
- **D4.** Water is 2.5 l during preparation and 4 l from 1 February, adjustable and suspendable in Settings.
- **D5.** The attic, carpet clean and deep clean default to delegated. A delegated task counts as half an hour of arranging until it's booked, and can be arranged before its dependencies are done.
- **D6.** The carpet clean now comes after the bedroom, office painting and dining room.
- **D7.** Fixed commitments are called `FixedCommitment` in code (an old stored model already uses `Commitment`).
- **D8.** Sessions 1–3 replace push, pull, legs as the suggested programme (the old sessions are still there to pick). The return-to-gym level starts at 1 and only moves up when you choose, after 3, 4 and 6 comfortable sessions at levels 1–3. First-time starting weights are 60% at level 1 and 80% at level 2.
- **D9.** Exercises added for the sessions (incline fly, chest-supported row, dumbbell curl, seated lateral raise, close-grip pulldown, low row, lying hamstring curl) reuse the nearest existing form photos.
- **D10.** IT band discomfort maps to the existing knee rules: mild 1–2, moderate 3–5 (holds progression), significant 6+ (flare). "Worse after activity" counts as moderate and "walking affected" as a flare. A flare drops the movement level one below the calendar's once; it doesn't keep falling.
- **D11.** The generic knee mobility routine stays, labelled "not physio-prescribed". The Rehab card only holds exercises you enter.
- **D12.** Couch to 5K uses the NHS nine-week intervals, needs a rest day between runs, pauses when the IT band isn't settled or the last run left moderate discomfort, and only offers the next week after three runs that didn't make it worse.
- **D13.** The planner plans backwards around real availability: a latest start moves back to a day the task can actually happen (Becky free, at home for physical work, enough time); a booked contractor's lead time is already running; outdoor jobs leave three days per day of work for the weather; tasks heading a lead-time chain get the same early push as orders. Conversations with Becky can run over two half-hour sittings.
- **D14.** Finances: allowances and savings are agreed straight after the salary split, and the budget is built around them (it was the other way round, which needed three separate weekends with Becky). The forecast now has finances and the van finishing on 24 January: honest, and shown as at risk.
- **D15.** Progress photos: one main front photo a day (side and back optional), stored only in the app with complete file protection. Retaking replaces that day's photo of the same view. Face ID lock is off by default and re-locks in the background. Export is per photo and explicit.
- **D16.** Weight is stored in kilograms and shown in stone and pounds by default. Your entry replaces Apple Health's for that day. The headline is a smoothed trend, with a note when a reading is within the normal 1 kg swing. The weekly weigh-in is an optional habit (Sunday by default).
- **D17.** Calories use Mifflin–St Jeor with an activity factor, cap the planned loss at 1% of body weight (up to 1 kg) a week, never go below resting energy or 1,500/1,200 kcal, and show every assumption.
- **D18.** Achievements are earned once and kept, with the day they were earned. Challenge milestones count complete days from Day 1 without a gap.
- **D19.** Widgets write straight to the same Life store as the app (it lives in the App Group) and update their own copy at once; the app recalculates rings and points when it next opens. A widget tick is ignored if that habit is already ticked today. Project tasks can't be completed from a widget: it opens the Life tab.
- **D20.** Reminders are planned from what's actually left and re-planned whenever something changes, so finished things drop out. Only today and tomorrow are scheduled, nothing before 7:00 or after 21:30, no nudges on days marked ill, and finance task titles never appear on the Lock Screen. Permission is asked in context from Today, not at first launch.
- **D21.** The journal habit opens a reflection with four optional prompts, mood and optional energy. Entries can be edited. The Sunday review shows counts and trends side by side with no claims about cause, and what you want to change shows on Today the following week.
- **D22.** Each 75 Hard day is decided from what was recorded: complete as soon as every rule is met; otherwise it stays open until 10:00 the next morning for late Apple Health data (or until you finalise it), then it's incomplete and names what was missed. Only water paused on medical advice is excused automatically; a health pause is something you choose.
- **D23.** After a missed or paused day you choose: correct a genuine logging or sync error (marked as corrected), continue with a modified plan (labelled as modified from then on, never as uninterrupted), or restart (a new attempt; Day 75 moves). Earlier attempts and every record stay. The celebration meal stays on 17 April whatever happens.
- **D24.** From 24 January the Life Reset summary shows what was done, project by project, and says plainly what's still open; it only says "complete" when every mandatory definition of done is met. Once the house is live, a viewing-day checklist replaces the house tasks.
- **D25.** After Day 75, maintenance targets apply (10,000 steps, one 45-minute session, 2.5 litres, ten pages by default), all editable in Settings. The Day 75 screen leads with behaviours; weight is shown as one measure among many, and the shareable summary is text only.
- **D26.** Light and dark mode both supported, following the system by default (Settings › Appearance can fix either). In light mode the accent becomes a deep green and every text colour meets WCAG AA on its background; rings and widgets follow too. Status is never shown by colour alone.
- **D27.** Big numbers scale with Dynamic Type up to one and a half times so the layout holds. Wall-clock times (reminders, the 10:00 review cut-off) are worked out on the UK clock, so they stay right when the clocks change, and the day's plan restarts at midnight even if the app stays open.
- **D28.** Today is a to-do list and nothing else: a one-line summary ("Day 3 of 75 · 4 of 13 done"), then what's left in the order you'd do it (morning, daytime, today's tasks, evening), with optional habits and finished items folded away underneath. One tap does the obvious thing: tick it, add a glass of water, take the photo, mark the reading done, open Train for workouts. Touch and hold to enter an exact amount; swipe a task to move it to tomorrow. Rings and points moved to Progress; risks and dry-day prompts to Life.
- **D29.** The plan starts on Friday 11 December 2026, not the 10th. Before then Today says when it starts and previews the first day's list; nothing is recorded, planned or reminded for the days before, and project forecasts count from the 11th.
- **D30.** Every to-do says its number ("Walk 7,000 steps", "Exercise for 20 minutes", "Read 5 pages", "Drink 2.5 litres of water"). Until 1 February, Today ends with "Road to 1 February": each target now against its Day 1 target, and every mandatory Life Reset project's progress, tappable. Before the start, the preview lists the first day's full list, Life Reset tasks included.
- **D31.** A job marked for a professional shows as the step due that day ("Get quotes: tidy the attic and clear the brick dust", a call or email), never as the whole job; every other task shows roughly how long it takes.
- **D32.** Knee rehab is a daily morning to-do: the rehab session already in Train, which the physio has signed off. Tapping it opens the session and finishing ticks it off; touch and hold marks it done without the app. Paused on illness days; not one of the 75 Hard rules.
- **D33.** Builds reach the iPhone through TestFlight, built and signed on GitHub's Mac runners with an App Store Connect API key held only in GitHub Secrets (docs/DEPLOY_FROM_PHONE.md). Every merge to main deploys; no Mac or Xcode needed. The app no longer forces dark mode in its Info.plist, so the "System" appearance follows the phone.
- **D34.** A Points tab shows a month calendar of Vitality activity points, worked out from Apple Health with Vitality UK's rules: steps 7,000/10,000/12,500 for 3/5/8; a workout of 30 minutes averaging 60% or 70% of the age-related maximum heart rate (220 − age) for 5/8, or 60 minutes at 60% for 8; only the best activity counts, capped at 8 a day and 40 a week (Monday to Sunday). Age comes from the date of birth in Health. Gym check-ins and parkrun are recorded by Vitality itself, so they aren't counted.
- **D35.** The Points calendar follows Vitality's points statement: a ring per day under its date, filled by points out of 8 with the number inside (8 is a full double ring), and a big weekly ring out of 40 with the week's day rings underneath. It uses 75 Hard's own colours. The app icon is now "75" inside a three-quarter lime ring on charcoal (scripts/make_app_icon.py), replacing the old "V".
- [x] M5 Progress
- [x] M6 System
- [x] M7 Challenge
- [x] M8 Polish
