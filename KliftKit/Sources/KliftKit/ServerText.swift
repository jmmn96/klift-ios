import Foundation

/// Text the server writes in English, translated only when it is shown, never in what is stored. What isn't known stays English.
/// The server's words are in klift: `app/planner.py` (plans), `app/scoring.py` (scores), `app/limits.py` and `app/api.py` (refusals),
/// `app/importer.py` (import) and `app/race_lists.py` (series). A new or changed text there needs a line here.
public enum ServerText {
    private static var isSpanish: Bool { Language.current == .spanish }

    // MARK: Plans

    /// A title of a plan Klift made. Only for a plan whose `source` isn't "self".
    public static func planTitle(_ title: String) -> String {
        guard isSpanish else { return title }
        if title == "Half marathon" { return "Media maratón" }
        if title == "Marathon" { return "Maratón" }
        if let m = title.wholeMatch(of: #/Long run ([\d.]+) km, last ([\d.]+) at race pace/#) {
            return "Tirada larga de \(comma(m.1)) km, los últimos \(comma(m.2)) a ritmo de carrera"
        }
        if let m = title.wholeMatch(of: #/Long run ([\d.]+) km/#) { return "Tirada larga de \(comma(m.1)) km" }
        if let m = title.wholeMatch(of: #/Easy run ([\d.]+) km/#) { return "Carrera fácil de \(comma(m.1)) km" }
        if let m = title.wholeMatch(of: #/Tempo ([\d.]+) km/#) { return "Tempo de \(comma(m.1)) km" }
        if let m = title.wholeMatch(of: #/Race pace ([\d.]+) km/#) { return "\(comma(m.1)) km a ritmo de carrera" }
        if let m = title.wholeMatch(of: #/Race pace (\d+ × [\d.]+) km/#) { return "\(comma(m.1)) km a ritmo de carrera" }
        if let m = title.wholeMatch(of: #/([\d.]+) km race/#) { return "Carrera de \(comma(m.1)) km" }
        return title
    }

    private static let planNotes = [
        "Easy pace: you can talk the whole way.": "Ritmo fácil: puedes hablar todo el rato.",
        "Hold the pace of your race. It should feel under control.": "Mantén tu ritmo de carrera. Deberías sentir que lo controlas.",
        "The pace of your race, with 400 m easy in between.": "A tu ritmo de carrera, con 400 m fáciles entre medias.",
        "Comfortably hard: you can say a few words.": "Fuerte pero cómodo: puedes decir pocas palabras.",
        "Fast but even. Jog 200 m in between.": "Rápido pero constante. Trota 200 m entre medias.",
        "Easy until the last part. Then the pace of your race, if you feel good.": "Fácil hasta el último tramo. Después, a ritmo de carrera si te encuentras bien.",
    ]
    public static func planNote(_ note: String) -> String { isSpanish ? planNotes[note] ?? note : note }

    // MARK: Activities

    /// The app's own `HealthWorkout` titles and note, which are stored in English.
    private static let activities = [
        "Strength training": "Entrenamiento de fuerza", "HIIT": "HIIT", "Cross training": "Entrenamiento cruzado", "Core training": "Entrenamiento de core",
        "Rowing": "Remo", "Elliptical": "Elíptica", "Stairs": "Escaleras", "Hiking": "Senderismo", "Climbing": "Escalada", "Jump rope": "Comba",
        "Martial arts": "Artes marciales", "Tennis": "Tenis", "Soccer": "Fútbol", "Basketball": "Baloncesto", "Badminton": "Bádminton",
        "Volleyball": "Voleibol", "Golf": "Golf", "Dance": "Baile", "Skiing": "Esquí", "Snowboarding": "Snowboard", "Skating": "Patinaje",
        "Surfing": "Surf", "Paddling": "Remo con pala", "Workout": "Entrenamiento", "From Apple Health": "De Salud de Apple",
    ]
    /// An activity's title or note, such as the ones from Apple Health.
    public static func activity(_ text: String) -> String { isSpanish ? activities[text] ?? text : text }

    // MARK: Refusals

    private static let refusals = [
        "This exercise has logged sets; delete those first": "Este ejercicio tiene series apuntadas: bórralas primero",
        "This exercise is in a routine; take it out first": "Este ejercicio está en una rutina: quítalo primero",
        "The session can't end before it starts": "La sesión no puede terminar antes de empezar",
        "The privacy notice has changed. Reload and read the new one": "El aviso de privacidad ha cambiado. Vuelve a cargar y lee el nuevo",
        "Give the WOD a title": "Ponle un título al WOD",
        "Choose how the WOD is scored": "Elige cómo se puntúa el WOD",
        "A capped result needs the reps you finished": "Si no terminaste a tiempo, pon las reps que hiciste",
        "Enter your time": "Pon tu tiempo",
        "Enter rounds (and extra reps)": "Pon las rondas (y las reps extra)",
        "Enter total reps": "Pon el total de reps",
        "Enter the load in kg": "Pon la carga en kg",
        "Enter the amount": "Pon la cantidad",
        "Ask for today": "Pide la de hoy",
        "Try again": "Vuelve a intentarlo",
        "The front split needs the left side, the right side or both, and nothing else": "El spagat frontal necesita el lado izquierdo, el derecho o los dos, y nada más",
        "This goal needs one number of cm, without sides": "Este objetivo necesita una sola cifra en cm, sin lados",
        "Say first how many times a week you want to run": "Primero di cuántas veces por semana quieres correr",
        "Start the plan within 60 days of today": "El plan tiene que empezar en los próximos 60 días",
        // `app/consent.py`
        "Read the privacy notice and agree to it before Klift stores anything. Klift asks when you open it. If your app doesn't ask, update it or open Klift in the browser.":
            "Lee el aviso de privacidad y acéptalo antes de que Klift guarde nada. Klift te lo pide al abrirlo. Si tu app no lo pide, actualízala o abre Klift en el navegador.",
        "Read the new privacy notice and agree to it before Klift keeps a route: a route can show where you live. Klift asks when you add one. If your app doesn't ask, update it or open Klift in the browser.":
            "Lee el nuevo aviso de privacidad y acéptalo antes de que Klift guarde una ruta: una ruta puede mostrar dónde vives. Klift te lo pide al añadir una. Si tu app no lo pide, actualízala o abre Klift en el navegador.",
    ]

    /// What `app/limits.py` counts.
    private static let limited = [
        "custom exercises": "ejercicios propios", "WODs of your own": "WODs propios", "routines": "rutinas", "sessions": "sesiones",
        "lifts": "ejercicios apuntados", "WOD results": "resultados de WOD", "runs": "carreras", "activities": "actividades",
        "planned workouts": "entrenamientos planificados", "weigh-ins": "pesajes", "measurements": "mediciones",
    ]

    /// The `detail` of a 409 or 422. One Klift doesn't know is said to be a refusal, with the server's words under it.
    public static func refusal(_ detail: String) -> String {
        guard isSpanish else { return detail }
        return known(detail) ?? "Klift no lo ha aceptado.\n\(detail)"
    }

    private static func known(_ detail: String) -> String? {
        if let spanish = refusals[detail] { return spanish }
        if let m = detail.wholeMatch(of: #/'(.+)' already exists/#) { return "«\(m.1)» ya existe" }
        if let m = detail.wholeMatch(of: #/A WOD called '(.+)' already exists/#) { return "Ya existe un WOD llamado «\(m.1)»" }
        if let m = detail.wholeMatch(of: #/Your log holds ([\d,]+) (.+), and the most is ([\d,]+)/#), let noun = limited[String(m.2)] {
            return "Tu registro tiene \(thousands(m.1)) \(noun), y el máximo es \(thousands(m.3))"
        }
        // the whole CSV is refused with its first wrong row
        if let m = detail.wholeMatch(of: #/Row (\d+)(?:, (\w+))?: (.+?)(?: \((\d+) more errors\))?\. Nothing was imported/#) {
            let column = m.2.map { ", \($0)" } ?? "", more = m.4.map { " (\($0) errores más)" } ?? ""
            return "Fila \(m.1)\(column): \(importIssue(String(m.3)))\(more). No se ha importado nada"
        }
        if let m = detail.wholeMatch(of: #/Klift doesn't know (.+)\. Rename them in the file to Klift's names, or create them as custom exercises\. Nothing was imported/#) {
            return "Klift no conoce \(m.1). Cambia esos nombres en el archivo por los de Klift, o créalos como ejercicios propios. No se ha importado nada"
        }
        let issue = importIssue(detail) // a file that can't be read at all
        return issue == detail ? nil : issue
    }

    // MARK: Scores

    public static func score(_ text: String) -> String {
        guard isSpanish else { return text }
        if let m = text.wholeMatch(of: #/Capped, (\d+) reps/#) { return "Sin terminar, \(m.1) reps" }
        return text.wholeMatch(of: #/[\d.]+ (kg|m|cal)/#) == nil ? text : comma(text)
    }

    // MARK: Import

    private static let importIssues = [
        "Enter a date as YYYY-MM-DD": "Pon la fecha como AAAA-MM-DD",
        "Enter the exercise": "Pon el ejercicio",
        "The exercise name needs letters or digits": "El nombre del ejercicio necesita letras o números",
        "Enter whole reps from 1 to 1000": "Pon reps enteras de 1 a 1000",
        "The unit must be s for seconds, or empty for reps": "La unidad tiene que ser s para segundos, o vacía para reps",
        "The set number must be a whole number from 1": "El número de serie tiene que ser un número entero desde 1",
        "RPE must be from 1 to 10, or empty": "El RPE va de 1 a 10, o vacío",
        "Side must be L, R or empty": "El lado tiene que ser L, R o vacío",
        "Warm-up must be y or empty": "El calentamiento tiene que ser y o vacío",
        "The session ends before it starts": "La sesión termina antes de empezar",
        "The file is not UTF-8 text. Save it as \"CSV UTF-8\" and try again": "El archivo no es texto UTF-8. Guárdalo como «CSV UTF-8» y vuelve a intentarlo",
        "The file is empty": "El archivo está vacío",
        "The file has a header but no sets": "El archivo tiene cabecera, pero ninguna serie",
    ]

    /// Column names and what is typed in the file stay as they are: the server reads them.
    public static func importIssue(_ text: String) -> String {
        guard isSpanish else { return text }
        if let spanish = importIssues[text] { return spanish }
        if let m = text.wholeMatch(of: #/Unknown column (.+)\. Use these names: (.+)/#) { return "Columna desconocida: \(m.1). Usa estos nombres: \(m.2)" }
        if let m = text.wholeMatch(of: #/Column (.+) appears twice/#) { return "La columna \(m.1) aparece dos veces" }
        if let m = text.wholeMatch(of: #/Missing column (.+)\. Required: (.+)/#) { return "Falta la columna \(m.1). Obligatorias: \(m.2)" }
        if let m = text.wholeMatch(of: #/The file is larger than (\d+) MB: split it into smaller files/#) { return "El archivo pasa de \(m.1) MB: divídelo en archivos más pequeños" }
        if let m = text.wholeMatch(of: #/The file has more than ([\d,]+) sets: split it into smaller files/#) {
            return "El archivo tiene más de \(thousands(m.1)) series: divídelo en archivos más pequeños"
        }
        if let m = text.wholeMatch(of: #/The file is not valid CSV: (.+)/#) { return "El archivo no es un CSV válido: \(m.1)" }
        if let m = text.wholeMatch(of: #/'(.+)' is not a date as YYYY-MM-DD/#) { return "«\(m.1)» no es una fecha como AAAA-MM-DD" }
        if let m = text.wholeMatch(of: #/'(.+)' is not a real date/#) { return "«\(m.1)» no es una fecha que exista" }
        if let m = text.wholeMatch(of: #/(\S+) is in the future/#) { return "\(m.1) está en el futuro" }
        if let m = text.wholeMatch(of: #/(\S+) is before 1900/#) { return "\(m.1) es anterior a 1900" }
        if let m = text.wholeMatch(of: #/The exercise name is longer than (\d+) characters/#) { return "El nombre del ejercicio pasa de \(m.1) caracteres" }
        if let m = text.wholeMatch(of: #/Enter kg from 0 to (\d+)( \(0 for bodyweight\))?/#) {
            return "Pon kg de 0 a \(m.1)" + (m.2 == nil ? "" : " (0 si es con peso corporal)")
        }
        if let m = text.wholeMatch(of: #/Notes are longer than (\d+) characters/#) { return "Las notas pasan de \(m.1) caracteres" }
        if let m = text.wholeMatch(of: #/The session title is longer than (\d+) characters/#) { return "El título de la sesión pasa de \(m.1) caracteres" }
        if let m = text.wholeMatch(of: #/'(.+)' is not a time like (.+)/#) { return "«\(m.1)» no es una hora como \(m.2)" }
        if let m = text.wholeMatch(of: #/Add the UTC offset to '(.+)', e\.g\. (.+)/#) { return "Añade la diferencia con UTC a «\(m.1)», por ejemplo \(m.2)" }
        if let m = text.wholeMatch(of: #/(.+) on (\S+) has (\d+) sets; the most in one lift is (\d+)/#) {
            return "\(m.1) del \(m.2) tiene \(m.3) series; el máximo en un ejercicio es \(m.4)"
        }
        if let m = text.wholeMatch(of: #/Notes for (.+) on (\S+) are longer than (\d+) characters together/#) {
            return "Las notas de \(m.1) del \(m.2) pasan de \(m.3) caracteres en total"
        }
        return text
    }

    // MARK: Series

    private static let seriesNotes = [
        "Well-known marathons, chosen by Klift. There is no medal for this list.": "Maratones conocidas, elegidas por Klift. Esta lista no tiene medalla.",
        "Well-known half marathons, chosen by Klift. There is no medal for this list.": "Medias maratones conocidas, elegidas por Klift. Esta lista no tiene medalla.",
    ]
    public static func seriesNote(_ note: String) -> String { isSpanish ? seriesNotes[note] ?? note : note }

    // MARK: Numbers

    private static func comma(_ number: some StringProtocol) -> String { number.replacingOccurrences(of: ".", with: ",") }
    /// "60,000" → "60.000"
    private static func thousands(_ number: some StringProtocol) -> String { number.replacingOccurrences(of: ",", with: ".") }
}
