# 75 Hard

**A personal transformation app: Life Reset by 24 January, then 75 Hard from 1 February 2027.**

The app (formerly Vaultality) plans each day from 10 December to the end of the challenge and beyond. It runs in four modes: **Reset** (10 December–3 January), **Build** (4–31 January), **Execute** (75 Hard, 1 February–16 April) and **Maintain**. The full plan, audit and capacity check are in [`docs/75HARD_PLAN.md`](docs/75HARD_PLAN.md).

Four tabs, with Settings in the toolbar:

- **Today:** three rings (Move, Train, Habits), up to 100 points a day and 700 a week, today's checklist (morning, daytime, evening) with one-tap ticks, quick-adds and undo, the next thing to do, today's Life Reset tasks and the laundry, countdowns and the day type (annual leave, working from home, office, weekend, away, recovery, illness). During 75 Hard the Train ring needs **two separate workouts of 45 minutes or more**; one long workout counts once.
- **Train:** today's workouts, merged from Apple Health, gym sessions, runs, swims and anything added by hand (the same kind of workout within 5 minutes counts once, and overlapping ones count once). Your full-body **Sessions 1–3**, suggested in turn, at a **return-to-gym level** (1 Reintroduce, 2 Rebuild, 3 Full volume, 4 Full programme) that only moves up when you choose to. Also the **IT band check-in** (discomfort level, pain score, location, swelling, worse after activity, walking affected), **Couch to 5K** from Week 2 (rest days, pauses while the IT band isn't settled, never moves on by itself), **rehab** holding only the exercises your physio gives you, and a **swim log** (time, pool length, lengths, rests, pull buoy, effort). Persistent or worsening symptoms always point to a physio or GP. The app never diagnoses or pushes through pain to keep a streak.
- **Progress:** weekly points; daily progress photos (front, optional side and back) with a timeline by phase or week, side-by-side or slider comparisons and an optional Face ID lock; a weekly weigh-in in stone and pounds or kilograms with a smoothed trend and Apple Health smart-scale readings; an alcohol-free streak; achievements; a calorie calculator that shows its assumptions; and the journey's milestones.
- **Life:** the Life Reset projects (house, laundry, finances, digital, van, health, then market prep and stretch goals), each with a forecast (on track, at risk, off track), tasks with dependencies, waits, dry-day and "needs Becky" rules, and contractor stages for anything delegated. The attic, carpet clean (now after the decorating) and deep clean default to delegated. The **Schedule** sets office days, day types and fixed commitments.

Money rewards, the kitchen and the calendar planner are switched off and hidden. Their data is kept, and Settings can delete the stored bank tokens. Nothing in the app moves money.

**Widget:** **75 Hard** shows the rings, points, countdown and what's next (small, medium and three Lock Screen sizes). The old Vaultality widgets were removed, so add it again from the widget gallery.

**Trying dates:** Settings → Development → **Preview a date** shows Today as it will look on any date (for example 25 January or Day 50), without touching your real records.

> The original web tracker (`index.html`) is still in the repo so the existing site keeps working. The sections below about Starling, Trading 212 and month-end describe the retired money features.

## Requirements

- Xcode 16 or later (the project uses folder-synchronised groups)
- iOS 17 or later on a real iPhone. HealthKit has no real data in the Simulator.
- An Apple Developer team, for the HealthKit capability

## Getting started

1. In Xcode, choose **Integrate → Clone…**, paste `https://github.com/robking26/reward-tracker.git` and pick the `main` branch. To get updates later, use **Integrate → Pull…**.
2. Signing is preset to Rob's personal team (`P9VHAY42J5`) and the bundle identifier `com.robking.FitnessVault`. If you're signing with a different Apple ID, choose your team under **Signing & Capabilities**.
3. Run on your iPhone. On first launch, tap **Allow Access** to connect Apple Health.
4. To try the app without Health data or a bank, open **Settings → Development → Demo mode**. Demo mode uses generated activity and a pretend bank, and it can never move real money.
5. Run the tests with **⌘U**. They cover the timeline, scoring, planner and forecast, workout merging, Couch to 5K, rehab and the IT band rules, as well as the older reward and ledger maths.

## Connecting Starling (sandbox first)

1. In the [Starling developer portal](https://developer.starlingbank.com), create a **sandbox** personal access token with only the scopes this app needs: account, balance, savings goals and savings-goal transfers, payees, and local payments.
2. In the app, open **Settings → Starling**, keep **Sandbox** selected, paste the token and tap **Load Accounts**.
3. Choose your account, the Savings Space that holds the vault, and your existing Monzo payee.
4. Live use needs a separate production token, the **Live** environment, *and* switching on **Allow live transfers**. That toggle is off by default.

Tokens are stored only in the iPhone's Keychain, marked device-only. They are never written to the repo, `UserDefaults` or the app bundle.

## How money moves

| State | Meaning |
|---|---|
| Earned | Activity qualified for a reward. These are integer-pence ledger lines, capped at the month's allocation. |
| Released | Starling confirmed the transfer from the Savings Space to your main balance. |
| Awaiting approval | A payment order to Monzo exists and you need to approve it in the Starling app. |
| Processing | Approved, and Starling is still processing it. |
| Paid | Starling reported the payment as completed. |
| Rejected / Failed | Nothing left Starling. These earnings are included in the next payment. |
| Needs checking | The outcome is unknown. Nothing else is sent until you check it. |

- **Releases** are batched (at least £1) and use Starling's idempotent transfer UID, so retrying is safe.
- **Settlement** runs once a day after the settlement time (08:00 by default). It pays only finished days that were synced after they ended. It makes at most one payment, and never while another payment is unresolved.
- **Unearned money** stays in the Space. Next month the Vault tab shows how much carried forward, and suggests a top-up only for the shortfall.

## Reward rates (defaults)

| Activity | Reward |
|---|---|
| Steps | Nothing for the first 2,500 steps, then 1p per full 20 steps (2,520 = 1p), up to £10 a day |
| Swimming | 3p per 25 m |
| Strength training | 1p per 12 seconds (strength workouts only) |
| Running | 1p per 20 m (running workouts only) |
| Exercise minutes | 1p per 10 seconds (Apple Exercise minutes) |
| Active energy | 1p per 10 kcal |
| Flights climbed | 5p per flight |

Rewards come from Apple Health activity only; the app has no nutrition or meal logging. They are calculated from cumulative daily totals using whole intervals only. Days become final after 7 days, and after that they are never recalculated, even if the rates change.

## Project layout

```
FitnessVault/
  App/             App entry, tab shell, AppModel (orchestration)
  DesignSystem/    Colour, spacing, radius tokens and shared components
  Domain/          Pure, tested logic: Pence, reward engine, ledger, settlement
  Persistence/     SwiftData entities and settings
  Services/        Health (HealthKit + mock), Banking (Starling + mock), Platform
  Features/        Activity, Vault, Gym, Workout, Progress, Kitchen, Settings
  Preview Content/ Preview-only fixtures (DEBUG only)
FitnessVaultWidget/ Home-screen widget and Live Activities (rest timer, cooking countdown)
FitnessVaultWatch/ Apple Watch companion for gym sessions
Shared/           Code used by both the app and the widget
FitnessVaultTests/ Unit tests (money, training, kitchen)
Config/            Info.plist additions and entitlements
docs/              Architecture and roadmap
.github/workflows/     iOS build and tests
```

## Month-end and gold (Trading 212, switched off)

At month-end, Vaultality calculates `forfeited = max(0, allowance − earned)`. It closes the month on the 2nd, after a fresh Apple Health sync, so late activity still counts. From then on the month is locked. Gold investing is **switched off**, so the unearned amount just stays in the Starling Space and the Trading 212 settings are hidden. The rest of this section describes the dormant gold flow: when it's on, the forfeited amount becomes a **gold allocation** in **Settings → Money & Vault → Gold investment**. It's never added to a future allowance.

Each allocation moves through separate, explicit steps:

| Status | Meaning |
|---|---|
| Awaiting funding | Set aside; still in the Starling Savings Space |
| Funding processing | Moved out of the Space and sent to Trading 212. A Starling payment needs your approval in the Starling app |
| Cash available | Trading 212 shows the cash. Nothing bought yet |
| Order submitted / Partially filled | Trading 212 accepted the buy order |
| Purchased | Trading 212 reports it filled. Any remainder stays as cash in Trading 212 |
| Needs checking | An order request's outcome is unknown. Nothing else is sent until it's resolved |

**Setting up Trading 212:**

1. In Trading 212, use an Invest or Stocks ISA account and switch to **Practice** for the demo. Create an API key under Settings → API (Beta).
2. In Vaultality, open **Settings → Trading 212**, keep **Demo**, paste the key (and secret, if shown), then tap **Test Connection**.
3. Search for a physically backed gold ETC priced in GBP or GBX, then select and **confirm** it.
4. Optional: save Trading 212's bank details (with your deposit reference) as a payee in Starling, and choose it under **Funding from Starling**. Vaultality then prepares the transfer, and you approve it in Starling.
5. **Buy automatically** is off by default. **Allow live trading** appears only in the Live environment and needs a confirmed instrument.

Trading 212 market orders take a share quantity, not a £ amount. Vaultality keeps back 2% for price movement and fees, rounds down to 0.01 of a share, and never spends more than the allocation or the free cash. If you don't already hold the ETC, enter the current price shown in Trading 212 when buying, because the API has no price quote. The Trading 212 API is in beta, so check the whole flow in demo before going live.

## Home-screen widget

The widget comes in three sizes:

- **Small (2×2):** earned today, steps and mini rings.
- **Medium (4×2):** earned today and the top three inputs, with the Activity rings alongside.
- **Large (4×4):** earned today, the rings, up to six inputs that earned money (with their measurements) and this month's progress.
- **Lock Screen:** a circle (today's earnings inside a ring of the month's progress), a rectangle (earnings, steps and mini rings) or a single line above the clock. To add one, press and hold the Lock Screen, tap **Customise → Lock Screen**, tap the widget area and choose **Vaultality**.

- **Add it:** on the Home Screen, long-press an empty spot, tap **Edit → Add Widget**, search for **Vaultality**, swipe to the size you want and tap **Add Widget**.
- **How it updates:** the widget can't read Apple Health itself. It shows the numbers the app saved at its last sync, with the time of that sync, and refreshes whenever you open the app.
- **After midnight:** until the app syncs again, the widget asks you to open it rather than showing yesterday's numbers as today's.
- **Activity rings:** these need the Activity summary permission in Apple Health. Open the app and tap **Allow Access** when it asks.

## Automatic checks

Every push that touches the app is built and tested on GitHub's Macs. See the **Actions** tab, which needs no Apple account.

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for design decisions, platform limits and what is still to do.
