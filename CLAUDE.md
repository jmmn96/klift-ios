# Klift for iPhone: context for Claude

The SwiftUI app for Klift. The API, the web app, AWS and all decision records (ADRs) live in the
`klift` repo, normally checked out next to this one at `../klift`. Read its ADR 0026, 0029 to 0035, 0037, 0042, 0044, 0046, 0047, 0048, 0050, 0051, 0053 to 0070, 0073 to 0075, 0077, 0078, 0080 first.

## Rules

- Every change gets a GitHub issue first, and the PR closes it. Lasting decisions get an ADR in `../klift/docs/decisions`.
- The repo rules of `klift` hold here too: no personal data, team ids or tokens in the repo; never loosen security.
- Tokens live only in the Keychain (`KliftKit/Sources/KliftKit/TokenStore.swift`). The API gets the access token only.
  Sign-out clears the phone, then revokes the refresh token (ADR 0017).
- What is kept on the phone belongs to one person (`AppModel.owner`). When a sign-in ends by itself, the drafts wait for the same person; a sign-in
  by anyone else clears them first. Something new that is kept goes in `AppModel.clearPhone()`.
  One thing outlives a sign-out: `HealthChoice` (klift ADR 0066), for the same person only. Deleting the data or the account deletes it too.
- What the widgets show is outside the app: `GlanceStore`, a keychain group of its own. `Glance` has titles, numbers, days and the colour, and nothing else: no name, ids, notes or tokens.
  The app's own group stays the first in `Config/Klift.entitlements`: that is where the tokens go. `theWidgetsCannotReadTheTokens` checks it.
- Being offline or a server error never signs the user out. Only a refused refresh token does.
- Product rules come from `klift`: kg everywhere, records are real rep maxes, warm-up sets don't count.
- No third-party packages so far. Adding one needs a reason and an ADR.

## Screens

- The app does what the web app does, by the same rules (klift ADR 0029). When a rule changes there, change it here:
  `Records.swift` (`web/record.js`), `Plates.swift` (`plates.js`), `Muscles.swift` (`app/muscles.py`, `app.js`),
  `Plan.swift` (`routine.js`, `app.js`), `BodyMap.swift` (`body.js`).
- Red means: do this now, or work done on the body (klift ADR 0037). `mainAction()` is the one red button of a screen; a filled button
  that isn't it uses `filledAction()`, because the accent colour is white in dark mode. A list row that is a button needs a symbol.
- Say it once (klift ADR 0061): a `Note` stays only if it changes what you would do on that screen. How things are counted is on `CountingView` ("How Klift counts"): change it when a rule changes. Notes that always stay:
  privacy, Apple's model can be wrong, injury and illness, race dates, what sign-out deletes. No "my" on buttons and titles, no wand or sparkles: `LookTests` checks both.
- The new look (klift ADR 0067): dark is the platform on Today, the bar and the rest on the lock screen (`Color.rubber`, `.mat`); the list of a session and what you read are light (klift ADR 0069), and one set at a time is dark (klift ADR 0072). `Shared/Look.swift` has the grounds, `BigNumber`, `WeekBar` and `ThreeLights`, for the
  app and the widgets. Your colour (`YourColour`, never red) is on the lifter's suit and on days that are done, never on a button. `model.me` has it with your name: only on this phone, never sent.
- Every screen gets that look from `Page.swift` (#156): `Page` for what you read, with the one thing of the screen on its dark top and rows between thin lines on the sheet; `CardList` and `CardForm` for what asks
  you something, as cards on the same sheet. All three are a native list inside. Headings are `Section(titled:)` or `Heading`. A new screen uses these, never a bare `List` or `Form`; the older ones move over one by one.
- `Lifter` is drawn from `LifterData` and says something: bar on the floor = to do, a pull = going on, standing with it = done, hanging = pull-ups or a WOD. Never show it standing with the bar for a free day.
  `ThreeLights` are for a real record only, never as decoration.
- No brand names for a kind of training, on the screen or in the code (klift ADR 0073, 0075): the app says WOD and Functional fitness, `.wod` and `.functional` in Swift. Only the values in the API keep the old words (`crossfit`, `crossfit_days`, `hyrox`), for installed apps.
- Weights and other results are shown with `board("115 kg × 5")`, and errors with `Problem`. Plate colours are for weights only.
- An open session has two views, and you choose (klift ADR 0072): the list (`LiveSession`) and one set at a time (`OneAtATime`). The choice is `Me.sessionLook`: asked once (`SessionLookQuestion`), then in Settings and the "…" of a session;
  `SessionView` is the one place that picks. Both read `SessionSheet` and change it through the same calls of `AppModel`. `OneAtATime` has no saving, draft or queue of its own and never waits or is disabled by `isBusy`
  (that froze the app before): don't give it one. A forgotten session always shows as the list does it. What is new on one must work on the other; `LiftMenu` and `LiftSheets` are shared.
  In the one-set view the main button never moves and a tap right after the screen changed is not taken; a finished lift shows the next one with its own drawing, never the `Lifter`.
  The line under the main button (`StepRow`) leads back and on, by set and by lift (`SessionSheet.back`, `forward`), and says where to: the marks at the top and the cells do the same, but don't look like buttons (#137).
- The list (klift ADR 0069): `LiveSession` has a section per lift and a `SetRow` per set, ticked in any order. Rows never move on a tick; when a lift gets complete the next unfinished one comes to the top. A lift's name or picture opens how it is done.
  Each lift is a view of its own (`LiftSection`): typing in one must not redraw the others. `LiftEditor` is only for a lift of a session that is over, with the same `SetRow`.
- The list is `SessionSheet` (KliftKit), kept in a `KeptFile`: what is ticked or typed is there before the server has it. Change it through `AppModel` (`edit`, `toggleDone`, `removeLift`), which also queues and follows the lock screen.
  `AppModel.queueLifts` sends what is done, left for another lift, or saved already; finishing sends the rest. Nothing on the session screen waits for the server or is disabled by `isBusy`, except Add WOD and Edit session.
- A record shows at its set (`SessionSheet.Lift.record`), and in the one-set view in the rest and when the lift is done. The sheet (`RecordView`) is for the rest: a WOD, and a lift of a session that is over.
- WOD results, routines and new exercises: `WodDraft` (checks of `app/scoring.py`), `RoutineDraft` (`web/routine.js`),
  `NewExercise`. Drafts are `KeptFile`s and open again on launch. All saves go through `API.save`, which never makes a duplicate.
- A plan's sets come from `[PlannedSets].sets(for:lastTime:)`, the same rules as `planSets` in `web/routine.js`. A weight
  only follows from last time when that set had about as many reps (klift ADR 0047).
- On top of that comes the next step (klift ADR 0058): `NextStep.swift`. The web app doesn't have it. Fill in a lift with `Log.pick(_:planned:in:on:)` or `Log.planned`, never with
  `LiftDraft.pick` alone, or Today, the session and the lift show different numbers. `StepNote` keeps its line under "Last time" when it has nothing to say, so no row moves on a tick.
- A plan takes its numbers from the last session (six weeks) with about as many reps (klift ADR 0065), not always the last one: show it with `Log.source(of:before:)`, never `lastTime`.
  7 planned reps or fewer never get the weight of a much lighter set: it stays empty.
- `Log.toDo(on:)` and `upcoming` put a session for the legs (`isForLegs`: 4 working sets, the same rule as on the server) before an easy run; a long or hard run stays first (klift ADR 0064).
- Today (`TodayView`) is a dark top with one thing (`TodayCard`), and a light sheet under it (`HomeSections.swift`): the week as a bar, the session, the lift that grew most (`Log.bestTrend`), the muscles, what is
  coming up. `Log.firstCard` decides what is on top: an open session, else what is planned today (a run counts as much as the gym), else Klift's suggestion, but none on a day you trained. Its rules are
  tested in `TodayTests`. The main button is in view without scrolling, on an iPhone SE too. All else that can be started is behind "Swap".
  A planned WOD day (`.wod`) has two ways in: the red "Log WOD", and "Log session" for a class with strength first (#121). The plan is done when there is a WOD, not a lift.
- An open session has no tab bar. A running rest is `RestBar` at the bottom; "Finish session" is there only once every set is done, and "Finish" is always in the bar at the top and asks about sets that are not done.
  Elsewhere `LiveBar` leads back; a running rest timer takes its place. Finishing shows `SessionSummary` once. A sheet takes over the look of where it is opened: never open one inside the dark card.
- A session with nothing new for 3 hours is `Forgotten` (klift ADR 0042): Today, the session and `LiveBar` ask "Still training?", and the suggested end
  is the last lift, never now. Use `model.now` for what is open: it moves on when the app comes to the front.
- Text that matters less has `Color.quiet`, never `.secondary`: the system's grey is too light on white. A note under a list goes in `Note { }`, or it is as loud as a row.
- `CalendarView` (klift ADR 0037) shows `TrainingMonth`: a month, what is coming up, then the weeks with training. A filled day is done, an outlined
  one is planned, a red ring is today; `KindIcon` says what it was, never the colour alone. A run makes a trained day. The day you tap must be
  in view without scrolling, on an iPhone SE too: `testCalendar` checks it. `Log.headline` is the one line of a session; the search shows the sets.
- `WeekView` shows `TrainingWeek`: Monday to Sunday, day by day, then next to the week before, then six muscle groups; a set counts once per group, and a full bar is 15 sets (`Group.share`), as on the body.
  A day of the bar on Today opens in the Calendar with `AppModel.show(day:)`, which also leaves a screen that was open there.
- `ProgressTab` is one screen: the total, five lifts, the muscles, body weight and running. A lift opens `LiftRecordsView`. `Log.recordChange` compares the
  heaviest set with the best of at least as many reps ten weeks ago; `Log.work` is weight × reps per seven days (klift ADR 0044). The first is
  about strength and the second about how much you did: never mix them, and never call work a record.
- "Suggest a routine" (klift ADR 0047): `RoutineMaker.swift` makes it by fixed rules from `log.routineGroups`, the server's list. `RoutineMakerView` only shows
  it: Edit opens it in the routine editor, Start now saves it and opens the session. Nothing is saved before that. `last` in the list are muscles that go at the end.
  "Heavy legs" (klift ADR 0065) is a group with 5 reps, for people who run: `RoutineGroup.isHeavy`. Never for someone new, and never together with Legs.
  `RoutineMaker.choices` gives up to eight for the same answers (klift ADR 0050), always the same ones: `Dice`, never `shuffled()`. Open it with
  `model.isMakingRoutine`, from Today and from Library.
  `routine-groups.json` in the tests is that list: make it again when the list changes.
- `PlanEditor` can make the routine of a gym day (#109): "Suggest a routine" (`RoutineMakerView` with `onUse`: "Use this routine" saves it and starts nothing) and "New routine". The editor
  opens on top of the plan with `AppModel.writeForPlan`, never by setting `routineDraft`: the app behind it already shows a sheet. A run of Klift that becomes a gym day goes through
  `PlannedBody.change(to:saved:in:)`: it is `self` from then on, or the next run plan deletes it.
- Gym days repeat every week (klift ADR 0056). `Log.weekly(on:)` makes the days that have no row, with an id made from the date (`isWeekly`); `toDo(on:)` and `upcoming` have them in it.
  Saving one of them is always a POST with `weeklyOn`: only `AppModel.save` decides that. Ask `hasSchedule`, not `showsRuns`, for what is about planned days: "Weights only" has gym days too.
  `GymWeekPlan` makes a routine for each day with `RoutineMaker.choices` and one count of sets for the week.
- "Add lifting" (#127): `LiftingDayView`, opened with `model.liftingDay`, saves a gym day with one tap. It is offered only where `Log.canAddLifting`: after a run moved (`MovedLine`), on a day in the Run tab and the
  Calendar, first in "Coming up" (`nextDayForLifting`), and on Today under a run or stretching (`offersLiftingToday`).
- A run counts for the quads and calves, and half for the glutes and hamstrings (klift ADR 0051): 1 set for every 30 minutes, up to 3; a hard one 2, up to 4.
  `Log.sets(of:)` for a run, the same as `runSets` in `web/app.js`. The check-in doesn't count runs as leg work.
- A WOD counts as 3 to 6 sets for its muscles (klift ADR 0048), by `Log.sets(of:)`, the same as `wodSets` in `web/app.js`. `Log.work` turns lifts and WODs into `Work`, and everything that counts muscles uses it.
  Ask `Log.muscles(of:)` for a result: a named WOD has its own, a class WOD has them in its result. Nil = a server that doesn't know them.
- A typed WOD gets its muscles from its text (klift ADR 0059): `WodReader` is Apple's on-device model and only reads movements and reps; `WodMoves.swift` has the words, the normal sets and the rule for muscles. What is chosen by hand
  always wins (`WodDraft.isChosenByHand`), the text is never sent anywhere but to Klift with the WOD, and Save waits at most 8 seconds. After a change to the prompt, words or rules run `Scripts/wods.swift`
  on a Mac with Apple Intelligence. `catalogue.json` in the tests is klift's list: make it again when that changes.
- Some exercises are counted in seconds (klift ADR 0052): `Exercise.timed`, and the seconds are in `reps`. Show a number with `count`, `times` or `text` of the exercise, never with
  "reps" by hand. No 1RM, percentages or weight × seconds for them.
- Search by muscle (klift #123): `MuscleSearch.swift` has the words and the order, the same as `web/find.js`: change both. A name always goes before a muscle.
- A session becomes a routine from the summary, the "…" of Today's card, Library ("From a past session", `Log.sessionsForRoutines`), a past session and its menu, unless `Log.canBecomeRoutine` finds one with the same exercises (#69, #90).
- "Coming up" (Today and Calendar) lists plans only: `ComingUpHeader` has the menu, `PlanningRows` the two rows that ask for something. The timer and Settings are in the bar of Today, the timer in a session too.
- What moves (klift ADR 0061): plates in `BarView`, the weight in `OneAtATime`, the list to the next lift, the three lights once, the muscles in the summary once. All of it stops with Reduce Motion, and the picture to share is drawn finished.
- Your data (klift ADR 0015, 0041, 0060): `CSVView` exports everything (JSON) and lifts (CSV), and imports lifts. A file goes through `CheckedCSV` first, on the phone: hidden characters
  are taken out, and a file with text that reads like an instruction to an AI or a database is refused. Send its `data`, never the file. A new phrase needs ordinary notes in the test
  that it leaves alone. It misses some, so imported text is data: never put it in a model's instructions. `DeleteDataView` deletes the data and signs out.
  `DeleteAccountView` deletes the sign-in too (klift ADR 0062): a new sign-in first, whose token is never stored, then the data, then the sign-in at Cognito.
- `LibraryView` has the exercises, the routines and the WODs. Today starts a routine from the "…" menu of its card.
- Runs and the schedule (klift ADR 0033, 0034): `Runs.swift`, `Schedule.swift`. No profile = the card on Today asks. `HelpLevel.coach`
  is the AI level: never offered yet. The server plans; `RunPlanView` shows it and saves only what is accepted. A planned day is done
  when it is marked, or when there is a run, lift or WOD that day. `raceGap` warns when the longest run is under 60% of the race.
- Pilates, yoga, functional fitness and others are `Activity` (klift ADR 0046): a trained day, and nothing for records, muscles or kilometres. `ActivityDraft` makes the
  id, so saving twice stores one. The question about training days (`HelpForm`) has a line for each day; `TrainingProfile.otherDays` is nil when the
  server doesn't know it, and then it isn't sent. A log without `activities` still opens.
- Stretching (klift ADR 0068): `Stretching.swift` has the stretches, the stages and the rules. The last two measurements choose the stage, `nextHold` the seconds. Never say when someone will get there, and never work out a cm.
  Its days repeat like gym days, as a plan of kind `other` with the title "Stretching": ask `isStretching`. They go last on a day, and never take the card from a lift, a run or a suggestion on a day without a gym week.
  It is no trained day: ask `isTrained` for training, and `hasLog` for what the calendar shows. `Log.stretching` is nil with a server that doesn't know it: show nothing then (`knowsStretching`).
- Start shows the whole session as a list first (`StretchList`, `model.stretchToSee`); one under way opens in the player at once. `StretchPlayer` follows `StretchClock`, which counts from times and never from ticks. It is a `KeptFile`, and becomes the activity with the same id. The buttons must not move between two holds.
- `StretchPicture` draws `StretchData.swift`, which `Scripts/stretches.js` makes: change a pose there, look at all the frames, then make the file again. `side` turns a drawing around, so it shows the leg that is named.
  With `moves` it goes from a starting position into the hold and back (`StretchMotion`): on the list, the player and the page of one stretch. Elsewhere, and with Reduce Motion, it shows the hold.
  All frames of a stretch have the same layers and path commands, so points move straight between them (`StretchFrames`); the script and a test check it.
- `RunTab` (klift ADR 0053) has two parts. *Runs*: `RunStats` counts real runs; what is planned is always next to them and never in them. In `WeeksChart` the number is the
  height of the bar. It looks like Today (#152): a dark top with one thing, the week or the way to your race, and a light sheet under it. *Races* (`RacesView.swift`): `RaceList` is the server's list by hand (`GET /races`), kept as a `KeptFile` and asked for once a day. The city you choose
  stays on this phone (`raceCity`): never send it. One race a day in the plan: yours takes the place of Klift's (`Log.kliftRace`), and `Log.split` keeps it out of the next proposal.
- `RunWeekView` on the Run tab: `RunWeek` has the days, and you hold a planned run and drag it to another one. `AppModel.move` moves any plan: `moving` shows it on its new day at once, moves
  wait for each other, and `MovedNote` has Undo. `Log.canMove` says where it can go. Moving works from "…" (`PlanOptions`) and with VoiceOver's actions too: keep all three.
  A run stands as high as it is long (`RunWeek.height`). Filled is done, outlined is planned, red is today. The card under the week shows the day you tap, or `RunWeek.firstDay`; only the first run of today has the red button.
- `RaceTop` (`RacesView.swift`) has the days to go and `RaceRoad`, the weeks up to the race: real and planned km apart, and the race itself is in none of them. A race further than 20 weeks away leaves weeks out (`skipped`).
- Race lists (klift ADR 0057): `RaceSeries.swift` and `RaceListsView.swift`. `SeriesProgress` works it out from `Run.raceKey`; the lists come from `GET /races`. A key is only set by the person, or by a
  planned race of a list. `RunBody.raceKey` nil = the server keeps what it has, "" = none. No logos, no ranking between people, and say that Klift isn't connected to the series.
- The kind of a run from Apple Health comes from the server (klift ADR 0055): the app sends `easy` when no run was planned, and shows what comes back.
- In a chart, check the value inside the closure of `AxisMarks`: iOS 27 calls it for every category, whatever `values` says.
- Race reminders (klift ADR 0054): `RaceReminders.swift` has the rules, `RaceReminderViews.swift` the banner and `RaceAlerts`. A local notification a week before
  `closesOn` at 10:00, and the banner on Today until that day (the soonest above the card, others below: Start stays in view); never for a race that is full. Which races you follow is a `KeptFile`: never send it. Every
  new list goes through `AppModel.use`, which moves or drops them. In the background that only works while the iPhone is unlocked: the tokens can't be read otherwise.
  No day from the organiser = no reminder, and the app says so. `testRaceReminder` needs a race that closes within a week, or it is skipped.
- Race predictions (klift ADR 0074): `Predictions.swift` shows what `GET /runs/predictions` says, next to the goal; the server works it out, never the app. `AppModel.predictionBasis` decides when to ask again. Never show one as a record.
  `RunQuestion` asks about the newest run from a watch (`Log.runToRate`), for three days. `RunFeel` is `Run.feel`; `RunBody.feel` nil leaves it, 0 takes it off. Save an answer with `API.rate`, not with a `RunDraft`, which rounds the distance.
- A race is a `Run` of kind `race` with a `title`. `Log.races` has all of them: `runs` goes back 400 days, `olderRaces` has the ones from before. The scoreboard shows real times:
  the best is the fastest race within 3% of the distance (`RaceDistance`), never one worked out from another distance.
- Paces (klift ADR 0035) come from the server with the plan: a range in s/km on a run, or on its steps. `GoalCheck` is what they are based
  on, and warns when the goal time is too fast. Its estimate is for planning only: never show it as a record.
- The check-in ("How are you today?", klift ADR 0038): `CheckIn.swift` decides by fixed rules, and only for today's run. `FeelingReader` is Apple's
  on-device model: it only turns words into the answers one can tap, and the app lists them first. Sleep, answers and words are never stored or
  sent. Its first page is short on purpose: the rest is in "Sleep, gym and time". After a change it stays open and says what it did, with Undo.
  When it shortens or skips today's run, the runs after it follow (klift ADR 0077): `Log.nextRuns` in `NextRuns.swift`, with the limit for one run of `app/planner.py`. A hard run tomorrow waits for a free day or gets easy,
  and no run later in the plan grows from one that was missed. Weeks are not cut: the study behind the 10% found no link between their growth and injuries. Never add what was missed to another run, and never change a race or a run with source `self`.
  Send it with `AppModel.save(_:)`, one run at a time, never with `accept`: that makes all planned runs again. Undo goes back to the plan as it was when you tapped.
  Today asks once: `CheckedIn` keeps the day and the ids of the runs, and nothing else; after that it is "Check in again" in "…". After a change to its questions, run `Scripts/feelings.swift` on a Mac with Apple Intelligence.
- Routes of runs (klift ADR 0078): `Routes.swift` and `GPX.swift` in KliftKit; `RouteView`, `RouteDrawView`, `RouteSection` (run editor and Settings), `AppleWalks`, `WhereAmI`. Apple's line, and any distance worked out from it, is never kept or sent:
  corner points are, and the line is asked again. A suggestion starts where you are or at the pin. `WhereAmI` is only asked to ask from "Suggest a route". `AppleWalks` asks at most 45 a minute, and closing the sheet stops a search.
  Ask `model.keepingRoute` before a route is kept. Show nothing of routes when `!log.knowsRoutes`. No routes in the widgets, on the lock screen or in what is shared.
- Apple Health: `Health.swift` reads runs, and other workouts as activities (klift ADR 0070), each only after the user turns it on, and writes nothing. `HealthCard` on Today asks once on each iPhone;
  `readsWorkouts` nil = never asked about the others. `Log.missing` decides what comes in: once, not again after a delete (`deletedHealthRuns` has both), not from a second watch, and not next to the same
  thing typed in or logged as a session (`HealthWorkouts.swift`).
- The sets of a saved lift are cells (`SetCell`), in a past session and in the records. In the open session a set is a row: a planned one is faded until it is ticked or typed in (klift ADR 0021).
- `Drawings` keeps still pictures of the lifts, made once a day, and after an update, by the web app's drawing code. Every built-in exercise has one (klift ADR 0049). `LiftPicture` shows one, or nothing.
- The section "Muscles used" on Today shows the most worked muscles of the last 7 days (`MuscleWork.ranked`, at most four). `DueMuscles` (under 7.5 sets in 7 days, trained in the last 6 weeks) chooses the suggestion on the first card, and gives one line with at most two of them (klift ADR 0067). It is never shown as a list. The suggestion holds only what exists.
  The section opens `MuscleMapView`, the same screen as in Progress: the body, then `MuscleWork.ranked`; a muscle opens in place with what worked it. A lift there opens `ExerciseView`; a WOD or a run has no page.
- Four tabs: Today, Calendar, Progress, Library (klift ADR 0037), and Run between Calendar and Progress when `Log.showsRuns` (klift ADR 0053). The bar is full at five. System bars and buttons get Liquid Glass by themselves from iOS 26; iOS 18 is the oldest.
- Without a connection the app shows `LogCopy` (klift ADR 0023, 0032). `AppModel.run` waits for the fresh log before any change.
  Finishing and deleting a session and saving lifts don't wait (klift ADR 0042, 0069): `Unsent` keeps them, `Log.with` shows them, `AppModel.keepSending` sends them, in order.
  So get the log with `freshLog()`, never `api.log()`: it would bring back a session you just finished or deleted.
  A copy that misses the session you are in is not shown, or what is kept for it would be thrown away. Raise its version when `Log` changes.
- `MoveView` runs `/moves.js` of the live web app in a web view. It gets no token. A lift without a drawing shows nothing.
- `Log` is the whole `/bootstrap` answer. After a write, put the server's answer in it; a best that can go down is asked again.
- The app opens on the open session, if there is one. What is typed but not saved is a `KeptFile`, deleted at sign-out.

- The first day (klift ADR 0067): `FirstDay.swift`, when `Log.isFirstDay` is true for the fresh log, and once (`sawFirstDay`). Nothing is saved before its end, and it never keeps anyone there: a failure offers the way out.
- `MonthReview` is a month to look back on, from the Calendar; `Log.monthToOffer` puts it on Today in the first week of the next one, until it was opened (`sawMonth`). Only what was done is in it.
- What is shared (`Poster.swift`, `MonthPoster`) is drawn on the phone at once, without anything that moves. It has nothing in it that isn't on the screen, and your name if you gave one.
- App icons: `Scripts/icons.swift` draws them, `AppIcons.swift` shows them. A new one also goes in `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`.
- Widgets: `KliftWidgets/HomeWidgets.swift` only draws `Glance`. The app writes a new one after a change of the log or of `me` (`keepCopy`), and it holds fourteen days, so they move on at midnight without the app. The wide one is `PlanWidget` (its kind is still `today`), and shows the next seven days, or tomorrow with the switch in Edit Widget (a saved routine shows its exercises, from `Day.lines`).
  They never use the network. In a tinted or clear Home Screen only how see-through things are counts: `isFlat`. A tap sends `klift-widget://…`, which only chooses a screen.

## Languages: English and Spanish (klift ADR 0080)

- The phone's language decides. Spanish of Spain, informal "tú". Every new text needs its Spanish: `LanguageTests` fails without it.
- Words people say in English stay English: squat (every squat exercise), overhead, front rack, rear delt fly, Snatch, Clean, WOD. An easy run is "carrera fácil".
- The English text is the key. In the app and widgets: `Text("…")` or `String(localized:)`; in `Shared/` add `table: "Shared"`; in KliftKit `tr("…")`.
  After a build: `python3 Scripts/strings.py todo --derived <DerivedData>`, write the Spanish in the `.xcstrings` catalog, in Xcode or by hand.
- `Text(variable)` translates nothing. Counts use `counted`, lists `listed`, numbers on screen `shown` (a comma in Spanish) and `plain` only for what is kept or sent.
  Decimal fields bind with `.number`.
- What is stored, sent or compared stays English: `name` of an exercise, `apiTitle` and `apiName`. The screen shows `shownName` (`SpanishNames.swift`).
- Text of the server is translated when shown, in `ServerText.swift`; anything it doesn't know stays English.

## Rest timer and lock screen (klift ADR 0030)

- `RestClock` (in `Shared/`, built into the app and the widget) owns the timer, the notification and the Live Activity.
  Its changes run one after the other; keep it so, or an old alert comes back.
- Buttons on the Live Activity run in the app, which iOS may have to start for it: locked, without the log and without tokens.
  `AppModel.changeSheet` then ticks the kept `SessionSheet`, and it is sent when the app has the log (klift ADR 0069). The activity shows the current lift and goes when every set is done;
  its Save button is only on one an older version started.
- iOS redraws the activity at the end of a rest up to two minutes late. Every state must make sense at 0:00.
- `testRestTimer` kills the app before it taps the lock screen. Keep that: it is the normal case at the gym.

## Working here

- Logic goes in `KliftKit` with a test; `Klift/` holds screens and `AppModel`.
- Tests: `cd KliftKit && swift test`. Build: `xcodebuild -project Klift.xcodeproj -scheme Klift
  -destination 'generic/platform=iOS Simulator' build`.
- UI tests: README.md. Give every run a new `KLIFT_LOCAL_USER` (a kept draft opens again), seed, then run them against a local server when a screen or the editor changes, and look at its screenshots.
- The rules of the lift editor (klift ADR 0021) are in `LiftDraft.swift`; keep them the same as `web/app.js`.
- A new lift is POSTed once. `API.save` reads the log before any second try, so a lost answer never makes a duplicate.
- The database pauses after 5 idle minutes, so `API.write` wakes it with a read first.
- `Klift.xcodeproj` uses synchronized folders: adding a file to `Klift/` needs no project change.
- In an `.xcconfig`, `//` starts a comment, so `KLIFT_API_HOST` is a host without `https://`.
- The app target runs on the main actor by default; `KliftKit` does not.
