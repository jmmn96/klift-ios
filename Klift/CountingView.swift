import KliftKit
import SwiftUI

/// How sets, records and runs are counted, in one place (klift ADR 0061). A screen links here instead of explaining itself. The rules are those of `Muscles.swift`,
/// `Progress.swift`, `Runs.swift`, `NextRuns.swift` and `Stretching.swift`: when one changes, change it here too.
struct CountingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            part("Muscles", [
                "A working set counts 1 for the main muscles and ½ for those that help. A set on one side counts ½. Warm-ups don't count.",
                "In a group such as Back, a set counts once, also when it works two of its muscles.",
                "A WOD counts as 3 to 6 sets: more when it is long or hard.",
                "A run counts for the legs, 1 set for every 30 minutes. A hard run counts more.",
                "Full red is \(plain(MuscleWork.weeklyTarget)) sets a week or more.",
            ])
            part("Records", [
                "A record is a weight you lifted, never an estimate. Warm-ups don't count.",
                "The change in \(Log.progressWeeks) weeks compares your heaviest set with your best back then, for at least as many reps.",
                "Work per week is weight × reps, added up. It says how much you did, not how strong you are.",
            ])
            part("Running", [
                "A best time is your fastest race within 3% of the distance. It is never worked out from another distance.",
                "A predicted time comes from your best race of the last six weeks. Without a race it comes from the middle one of your easy runs, three at least. It is an estimate, never a record.",
                "An easy run with RPE 7 or more isn't read as easy, and a tempo run with RPE 4 or less is. Runs that felt weak are left out when there are three others.",
                "A planned week grows by 10% at most, and a long run from 10 km on by 7%. Every fourth week is lighter. Hard runs stay away from WOD days when they can.",
                "When the check-in shortens or skips a run, the next long runs grow from what you really run. What you miss is never added to another run.",
                "One race counts in every race list that has it.",
            ])
            if model.log?.knowsStretching == true {
                part("Stretching", [
                    "Stretching is not a trained day. It counts for no muscles and no records.",
                    "The better of your last two measurements chooses the stretches, so one stiff day doesn't put you back.",
                    "After an easy session, or two good ones, a hold gets 10 seconds longer, up to 60. After too much it gets 10 shorter. After three weeks without stretching you start at 30 again.",
                ])
            }
            part("Suggestions", ["Routines, run plans and the check-in follow fixed rules. The same answers give the same result."])
        }
        .navigationTitle("How Klift counts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func part(_ title: String, _ rules: [String]) -> some View {
        Section(title) { ForEach(rules, id: \.self) { Text($0) } }
    }
}

/// The way there, under a list of muscles.
struct CountingLink: View {
    var body: some View { Section { NavigationLink("How Klift counts", value: Route.counting) } }
}
