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
