import Foundation

let names = ["12":"Kimi ANTONELLI", "63":"George RUSSELL", "1":"Max VERSTAPPEN"]
let practice = BroadcastCue(lower: "George RUSSELL MERCEDES", upper: "P1 55:47")
precondition(practice.driver(in: names) == "63")
precondition(BroadcastCue(lower: "ANTONELLI RUSSELL", upper:"").driver(in:names) == nil)
precondition(BroadcastCue(lower: "ANT", upper:"RUSSELL").driver(in:names) == nil)
var align = CueAlignment()
precondition(align.correction(practice, video:1909, practice:true) { _ in nil } == nil)
let offset = align.correction(BroadcastCue(lower:"", upper:"P1 55:45"), video:1911, practice:true) { _ in nil }
precondition(offset == -1656)
let a = BroadcastCue(lower: "", upper:"LAP 34 / 58")
let b = BroadcastCue(lower: "", upper:"LAP 35 / 58")
precondition(align.correction(a, video:3434, practice:false) { _ in nil } == nil)
precondition(align.correction(b, video:3436, practice:false) { $0 == 35 ? 3297 : nil } == -138)
precondition(align.correction(a, video:3000, practice:false) { _ in 2999 } == nil)
print("Caption, ambiguity, practice, lap and reverse seek tests passed")
precondition(ScanPace.seconds(quiet:false, lowPower:false, heat:0) == 1.8)
precondition(ScanPace.seconds(quiet:true, lowPower:false, heat:0) == 3)
precondition(ScanPace.seconds(quiet:false, lowPower:true, heat:0) == 4.5)
precondition(ScanPace.seconds(quiet:false, lowPower:false, heat:3) == nil)
print("Scan pace tests passed")

let grid = ["12":"Kimi ANTONELLI", "63":"George RUSSELL", "1":"Max VERSTAPPEN", "81":"Oscar PIASTRI", "4":"Lando NORRIS",
            "16":"Charles LECLERC", "44":"Lewis HAMILTON", "55":"Carlos SAINZ", "87":"Oliver BEARMAN", "10":"Pierre GASLY",
            "27":"Nico HULKENBERG", "11":"Sergio PEREZ", "43":"Franco COLAPINTO", "23":"Alexander ALBON", "18":"Lance STROLL"]
func said(_ text: String) -> String? { CommentaryCue.latest(in: text, names: grid)?.driver }
precondition(said("and here comes Antonelli") == "12")
precondition(said("Anton Elly is closing on") == "12")
precondition(said("Verstappen goes round the outside of Russell") == "63")
precondition(said("ver stappen is catching him") == "1")
precondition(said("for stappen into the pits") == "1")
precondition(said("Russell's tyres are gone") == "63")
precondition(said("a pastry move down the inside") == "81")
precondition(said("Hülkenberg in the points") == "27")
precondition(said("Le Clerk locks up") == "16")
precondition(said("Max is flying") == "1")
precondition(said("he needs max power here") == nil)
precondition(said("the German Grand Prix was a saint of a race") == nil)
precondition(said("and it's a really long straight, the strong wind is making the car very hard to land on the throttle") == nil)
precondition(said("Antonelli " + String(repeating: "and so on ", count: 8)) == nil)
precondition(said("") == nil)
precondition(CommentaryCue.vocabulary(grid).contains("Kimi Antonelli"))
print("Commentary name tests passed")
