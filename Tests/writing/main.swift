import AppKit
// Types each line a character at a time, as the app does, and compares the result.
let suite = "swiftoffice.tests.\(ProcessInfo.processInfo.processIdentifier)", store = UserDefaults(suiteName: suite)!
var bad = 0, times: [Double] = []
func type(_ s: String, _ w: Writing) -> String {
    var t = ""
    for ch in s { t.append(ch); let a = CFAbsoluteTimeGetCurrent(); let f = w.fix(t); let d = CFAbsoluteTimeGetCurrent() - a; times.append(d * 1000); if let f { precondition(t.hasSuffix(f.old), "\(t) \(f)"); t = String(t.dropLast(f.old.count)) + f.new } }
    return t
}
func expect(_ a: String, _ b: String) { let r = type(a, Writing(store: store)); if r != b { bad += 1; print("WRONG  \(a)\n   got  \(r)\n   want \(b)") } }
expect("teh cat sat. it was happy. ", "The cat sat. It was happy. ")
expect("I recieve alot of mail on monday and in january. ", "I receive a lot of mail on Monday and in January. ")
expect("We definately need seperate rooms. ", "We definitely need separate rooms. ")
expect("THe report is ready, hELLO there. ", "The report is ready, Hello there. ")
expect("She said \"yes\" and it's fine. ", "She said “yes” and it’s fine. ")
expect("You should of called. You could of course wait. ", "You should have called. You could of course wait. ")
expect("They should of recieved it. ", "They should have received it. ")
expect("Put it in the the box. He had had enough. ", "Put it in the box. He had had enough. ")
expect("Wait... it is done--really. Copyright (c) 2026 ", "Wait… it is done—really. Copyright © 2026 ")
expect("Bring fruit, e.g. apples, and see Dr. smith today. ", "Bring fruit, e.g. apples, and see Dr. smith today. ")
expect("NASA and iPhone and JavaScript and PCs stay. ", "NASA and iPhone and JavaScript and PCs stay. ")
expect("Mail bob@exmaple.com or see /usr/lcoal/bin and foo_bar x86. ", "Mail bob@exmaple.com or see /usr/lcoal/bin and foo_bar x86. ")
expect("Ask Zbigniew Kowalczyk about it. ", "Ask Zbigniew Kowalczyk about it. ")
expect("A 27\" screen, 6'2\" tall, add 1/2 cup. ", "A 27\" screen, 6'2\" tall, add ½ cup. ")
expect("i think i'm right becuase tehy left. ", "I think I’m right because they left. ")
expect("Their going to the store. Good luck. ", "Their going to the store. Good luck. ")
expect("Ich habe gestern einen langen Brief geschreiben. ", "Ich habe gestern einen langen Brief geschrieben. ")
expect("Nous avons une réunion demain matin avec toute l'équipe. ", "Nous avons une réunion demain matin avec toute l’équipe. ")
expect("Thier dog wont stop barking at teh nieghbor's cat. ", "Their dog won’t stop barking at the neighbor’s cat. ")
expect("Goverment enviroment accomodate occured untill tommorow. ", "Government environment accommodate occurred until tomorrow. ")
expect("The kubectl and nginx configs are in the repo. ", "The kubectl and nginx configs are in the repo. ")
expect("Dont worry, im sure they wont mind. ", "Don’t worry, I’m sure they won’t mind. ")
expect("El informe está listo para la reunión de mañana. ", "El informe está listo para la reunión de mañana. ")
expect("Het rapport is klaar voor de vergadering van morgen. ", "Het rapport is klaar voor de vergadering van morgen. ")
// Undoing a correction teaches it.
let w = Writing(store: store); _ = w.fix("A teh "); w.undone()
if type("We say teh again. ", w) != "We say teh again. " { bad += 1; print("WRONG  a rejected correction came back") }
if type("We say teh again. ", Writing(store: store)) != "We say teh again. " { bad += 1; print("WRONG  rejection was not remembered") }
times.sort(); print("\(bad) wrong; per keystroke: median \(String(format: "%.3f", times[times.count / 2])) ms, 99% under \(String(format: "%.1f", times[times.count * 99 / 100])) ms, slowest \(String(format: "%.1f", times.last!)) ms")
store.removePersistentDomain(forName: suite)
exit(bad == 0 ? 0 : 1)
