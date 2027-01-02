import Testing
@testable import KliftKit

/// The server's English, shown in Spanish. Tables in Swift, so they work under both build systems.
struct ServerTextTests {
    @Test func plansInSpanish() {
        Language.$override.withValue(.spanish) {
            #expect(ServerText.planTitle("Long run 12.5 km, last 3 at race pace") == "Tirada larga de 12,5 km, los últimos 3 a ritmo de carrera")
            #expect(ServerText.planTitle("Race pace 3 × 2 km") == "3 × 2 km a ritmo de carrera")
            #expect(ServerText.planTitle("6 × 400 m") == "6 × 400 m")
            #expect(ServerText.planNote("Easy pace: you can talk the whole way.") == "Ritmo fácil: puedes hablar todo el rato.")
            #expect(ServerText.score("102.5 kg") == "102,5 kg")
            #expect(ServerText.score("Capped, 42 reps") == "Sin terminar, 42 reps")
            #expect(ServerText.activity("Rowing") == "Remo")
        }
    }

    @Test func refusalsInSpanish() {
        Language.$override.withValue(.spanish) {
            #expect(ServerText.refusal("'Snatch' already exists") == "«Snatch» ya existe")
            #expect(ServerText.refusal("Your log holds 500 routines, and the most is 500") == "Tu registro tiene 500 rutinas, y el máximo es 500")
            #expect(ServerText.refusal("Row 3, reps: Enter whole reps from 1 to 1000 (2 more errors). Nothing was imported")
                    == "Fila 3, reps: Pon reps enteras de 1 a 1000 (2 errores más). No se ha importado nada")
            #expect(ServerText.refusal("The file is empty") == "El archivo está vacío")
            #expect(ServerText.refusal("Something new") == "Klift no lo ha aceptado.\nSomething new")
        }
    }

    @Test func englishStaysAsItIs() {
        Language.$override.withValue(.english) {
            #expect(ServerText.planTitle("Easy run 5 km") == "Easy run 5 km")
            #expect(ServerText.refusal("Something new") == "Something new")
        }
    }

    @Test func namesAndMusclesInSpanish() {
        Language.$override.withValue(.spanish) {
            #expect(shownExerciseName("Romanian deadlift") == "Peso muerto rumano")
            #expect(shownExerciseName("Snatch") == "Snatch")
            #expect(Muscle.triceps.name == "Tríceps")
            #expect(MuscleChoice.meant(by: "triceps")?.name == "Tríceps")
            #expect(MuscleChoice.meant(by: "isquios")?.name == "Isquiotibiales")
        }
        Language.$override.withValue(.english) {
            #expect(MuscleChoice.meant(by: "cuádriceps")?.name == "Quads")
        }
    }
}
