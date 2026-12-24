# Nur im Test: erfundene Habits und Workout-Tage, wenn noch keine da sind
import sys
f = sys.argv[1]; s = open(f).read()
for alt, neu in [
    ('Self.laden("gymHabits.gym") ?? []', 'Self.laden("gymHabits.gym") ?? [GymTag(name: "Push", uebungen: ["Bankdrücken", "Dips", "Schulterdrücken"].enumerated().map { GymUebung(name: $1, gewicht: "20 kg", erledigtAm: $0 < 2 ? Date() : nil) }), GymTag(name: "Beine", uebungen: [GymUebung(name: "Kniebeuge", gewicht: "50 kg")])]'),
    ('Self.laden("gymHabits.habits") ?? []', 'Self.laden("gymHabits.habits") ?? ["Lesen", "Wasser trinken", "Dehnen", "Spazieren", "Tagebuch"].enumerated().map { Habit(name: $1, farbe: $0) }'),
]:
    assert s.count(alt) == 1, alt
    s = s.replace(alt, neu)
open(f, "w").write(s)
f = "App/FitbitTimer.swift"; s = open(f).read(); a = "    static var laufend: [FitbitTimerEintrag] {\n"
assert s.count(a) == 1
s = s.replace(a, a + '        if CommandLine.arguments.contains("--laeuft") { return [FitbitTimerEintrag(id: 1, faellig: Date().addingTimeInterval(700), hour: 0, minute: 0)] }\n        return echte\n    }\n    static var echte: [FitbitTimerEintrag] {\n')
open(f, "w").write(s)
