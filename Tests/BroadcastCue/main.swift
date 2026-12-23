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

func P(_ n: String, _ name: String, _ team: String) -> CommentaryCue.Person { .init(number: n, name: name, team: team) }
let grid = CommentaryCue([P("1","Lando NORRIS","McLaren"), P("81","Oscar PIASTRI","McLaren"), P("3","Max VERSTAPPEN","Red Bull Racing"),
    P("6","Isack HADJAR","Red Bull Racing"), P("12","Kimi ANTONELLI","Mercedes"), P("63","George RUSSELL","Mercedes"),
    P("16","Charles LECLERC","Ferrari"), P("44","Lewis HAMILTON","Ferrari"), P("55","Carlos SAINZ","Williams"), P("23","Alexander ALBON","Williams"),
    P("87","Oliver BEARMAN","Haas F1 Team"), P("51","Rafael CAMARA","Haas F1 Team"), P("10","Pierre GASLY","Alpine"), P("43","Franco COLAPINTO","Alpine"),
    P("27","Nico HULKENBERG","Audi"), P("5","Gabriel BORTOLETO","Audi"), P("11","Sergio PEREZ","Cadillac"), P("77","Valtteri BOTTAS","Cadillac"),
    P("30","Liam LAWSON","Racing Bulls"), P("41","Arvid LINDBLAD","Racing Bulls"), P("14","Fernando ALONSO","Aston Martin"), P("18","Lance STROLL","Aston Martin")])
func check(_ text: String, _ want: [String], line: Int = #line) {
    let got = grid.latest(in: text)?.drivers ?? []
    if got != want { print("FAIL line \(line): \(text) -> \(got), wanted \(want)"); exit(1) }
}
for (text, n) in [("and Norris", "1"), ("nor is closes in", "1"), ("Morris on the inside", "1"), ("Norris's tyres", "1"), ("Lando", "1"), ("Lando Norris", "1"),
    ("and here comes Antonelli", "12"), ("Anton Elly is closing on", "12"), ("Kimi", "12"), ("Verstappen goes round the outside of Russell", "63"),
    ("ver stappen is catching him", "3"), ("for stappen into the pits", "3"), ("Russell's tyres are gone", "63"), ("a pastry move", "81"),
    ("Hülkenberg in the points", "27"), ("the Hulk", "27"), ("Le Clerk locks up", "16"), ("Max is flying", "3"), ("Checo", "11"), ("Ollie", "87"),
    ("Isaac", "6"), ("Alex", "23"), ("Fernando", "14"), ("cola pinto", "43"), ("Camara", "51")] { check(text, [n]) }
check("the two Ferraris", ["16", "44"])
check("Mercedes have a problem", ["12", "63"])
check("the Red Bull", ["3", "6"])
check("the Racing Bulls", ["30", "41"])
check("Red Bull Racing", ["3", "6"])
check("both Aston Martins", ["14", "18"])
check("the McLarens", ["1", "81"])
check("Haas", ["51", "87"])
check("Leclerc in the Ferrari", ["16"])
check("Russell's Mercedes", ["63"])
check("the Ferrari of Hamilton", ["44"])
check("Verstappen behind the Mercedes", ["12", "63"])
check("that Mercedes engine", [])
check("he needs max power here", [])
check("the onboard camera at the German Grand Prix was a saint of a race", [])
check("a really long straight, the strong wind is making the car very hard to land on the throttle", [])
check("Ricciardo", [])
check("Antonelli " + String(repeating: "and so on ", count: 8), [])
check("", [])
precondition(grid.latest(in: ["Antonelli and then noise", "Antonelli and then Norris"])?.drivers == ["1"])
precondition(grid.latest(in: ["Antonelli", "Norris"])?.drivers == ["12"])
precondition(grid.vocabulary.contains("Norris") && grid.vocabulary.contains("Lando Norris") && grid.vocabulary.contains("Ferrari"))
let past = CommentaryCue([P("24","ZHOU Guanyu","Alfa Romeo"), P("21","Nyck DE VRIES","AlphaTauri"), P("22","Yuki TSUNODA","AlphaTauri"), P("3","Daniel RICCIARDO","RB")])
precondition(past.latest(in: "Zhou")?.drivers == ["24"] && past.latest(in: "de Vries")?.drivers == ["21"])
precondition(past.latest(in: "Alpha Tauri")?.drivers == ["21", "22"] && past.latest(in: "Ricardo")?.drivers == ["3"])
print("Commentary name and team tests passed")

precondition(BroadcastCue(lower: "George RUSSELL MERCEDES 223 Kimi ANTONELLI", upper: "").drivers(in: names) == ["63", "12"])
precondition(BroadcastCue(lower: "ANTONELLI RUSSELL VERSTAPPEN", upper: "").drivers(in: names) == [])
var sync = CueAlignment()
let ten = BroadcastCue(lower: "", upper: "LAP 10 / 57")
let laps: (Int) -> Double? = { Double($0 - 1) * 90 + 200 }
precondition(sync.jump(ten, video: 2086, offset: 0, lapTime: laps) == nil)
precondition(sync.jump(ten, video: 2088, offset: 0, lapTime: laps) == 1055 - 2088)
precondition(sync.jump(ten, video: 2090, offset: 1055 - 2088, lapTime: laps) == nil)
precondition(sync.jump(BroadcastCue(lower: "", upper: "LAP 16 / 57"), video: 2092, offset: 1055 - 2088, lapTime: laps) == nil)
print("Battle caption and lap jump tests passed")

// Qatar 2026: real lap starts, and a recording whose clock starts 1067 s earlier.
let starts: (Int) -> Double? = { (1...57).contains($0) ? 213.5 + Double($0 - 1) * 88.4 + Double(($0 * 7) % 5) : nil }
func shows(_ video: Double, cut: Double = 0, blind: (Double) -> Bool = { _ in false }) -> Int? {
    let t = video - 1067 + (video > 4000 ? cut : 0)
    guard !blind(video), let first = starts(1), t >= first else { return nil }
    return (1...57).last { starts($0)! <= t }
}
var looks = 0
let clean = await LapFinder.offset(duration: 7799, laps: 57, lapTime: starts) { looks += 1; return shows($0) }
precondition(abs(clean! + 1067) <= 0.6 && looks <= 14, "\(clean!) \(looks)")
let patchy = await LapFinder.offset(duration: 7799, laps: 57, lapTime: starts) { t in shows(t, blind: { Int($0) % 11 == 0 }) }
precondition(patchy == nil || abs(patchy! + 1067) <= 1.5)
let edited = await LapFinder.offset(duration: 7799, laps: 57, lapTime: starts) { shows($0, cut: 300) }
precondition(edited == nil || abs(edited! + 1067) <= 0.6 || abs(edited! + 767) <= 0.6)
let nothing = await LapFinder.offset(duration: 7799, laps: 57, lapTime: starts) { _ in nil }
precondition(nothing == nil)
precondition(Focus.merge(onScreen: ["1"], heard: ["12"]) == ["1", "12"])
precondition(Focus.merge(onScreen: ["1"], heard: ["16", "44"]) == ["16", "44"])
precondition(Focus.merge(onScreen: ["63", "12"], heard: ["1"]) == ["63", "12"])
precondition(Focus.merge(onScreen: ["1"], heard: ["1"]) == ["1"] && Focus.merge(onScreen: [], heard: ["1"]) == ["1"])
precondition(ScanPace.seconds(quiet: true, lowPower: false, heat: 0, synced: true) == 2.2)
print("Lap finder (\(looks) looks) and focus tests passed")

let seenNames = ["55": "Carlos SAINZ", "1": "Lando NORRIS", "41": "Arvid LINDBLAD", "3": "Max VERSTAPPEN", "63": "George RUSSELL", "27": "Nico HULKENBERG", "31": "Esteban OCON"]
for (text, want) in [("Carlos SAIN2 WILLIAMS", ["55"]), ("Lando N0RRIS MCLAREN", ["1"]), ("ArvidLINDBLAD RACING BULLS", ["41"]), ("LINDBLAO", ["41"]),
    ("Max VERSTAPPFN", ["3"]), ("RUSSEL 223 VERSTAPPEN", ["63", "3"]), ("NORRISMCLAREN", ["1"]), ("Nico HÜLKENBERG", ["27"]),
    ("QATAR AIRWAYS ARAMCO 138 MPH", []), ("SECOND FALCON OCEAN", []), ("PIRELLI PIT STOP 2.5", [])] {
    let got = BroadcastCue(lower: text, upper: "").drivers(in: seenNames)
    precondition(got == want, "\(text) \(got)")
}
print("Caption misreading tests passed")

let box = CGRect(x: 100, y: 200, width: 320, height: 180)
let screen = CGRect(x: 8, y: 4, width: 740, height: 460)
let bigger = FloatMath.pinch(box, by: 1.5, at: CGPoint(x: 80, y: 90), widths: 170...700, ratio: 9.0 / 16)
// The point under the fingers must not move: a quarter across and halfway down.
precondition(abs(bigger.minX + bigger.width / 4 - 180) < 0.01 && abs(bigger.minY + bigger.height / 2 - 290) < 0.01 && bigger.width == 480)
let most = FloatMath.pinch(box, by: 9, at: CGPoint(x: 160, y: 90), widths: 170...700, ratio: 9.0 / 16)
precondition(most.width == 700 && abs(most.midX - box.midX) < 0.01)
precondition(FloatMath.settle(box, velocity: .zero, in: screen) == .here(box))
precondition(FloatMath.settle(box, velocity: CGPoint(x: 1200, y: -900), in: screen) == .here(CGRect(x: 428, y: 4, width: 320, height: 180)))
if case .offRight = FloatMath.settle(box.offsetBy(dx: 300, dy: 0), velocity: CGPoint(x: 2500, y: 0), in: screen) {} else { preconditionFailure() }
print("Floating window tests passed")

// Malaysia 2026 style: a four hour recording, a race an hour and a half late, a long red flag, no graphics before it.
let late: (Int) -> Double? = { lap in (1...56).contains(lap) ? 5600 + Double(lap - 1) * 111 + (lap > 14 ? 3300 : 0) : nil }
var lateLooks = 0
let malaysia = await LapFinder.offset(duration: 14752, laps: 56, lapTime: late) { video in
    lateLooks += 1
    let t = video - 420
    return t < 5600 ? nil : (1...56).last { late($0)! <= t }
}
precondition(abs((malaysia ?? 0) + 420) <= 0.6 && lateLooks <= 14, "\(String(describing: malaysia)) \(lateLooks)")
print("Late race found in \(lateLooks) looks")
