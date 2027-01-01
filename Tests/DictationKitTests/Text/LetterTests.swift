@testable import DictationKit
import Testing

@Suite struct LetterTests {
    @Test(arguments: [
        ("Hi Sam, I hope you are well. Could you send me the slides? Best regards, Kim Lee.", "Hi Sam,\n\nI hope you are well. Could you send me the slides?\n\nBest regards,\nKim Lee"),
        ("Dear Ms. Lee. Thank you for your help.", "Dear Ms. Lee,\n\nThank you for your help."), ("Good morning everyone, the room has changed. Thank you!", "Good morning everyone,\n\nThe room has changed.\n\nThank you!"),
        ("Hi Sam and Kim I have a question.", "Hi Sam and Kim,\n\nI have a question."), ("Hey, did you see it? Cheers. Jo", "Hey,\n\nDid you see it?\n\nCheers,\nJo"), ("It works. Best regards.", "It works.\n\nBest regards,"),
        ("Hi Sam, it works. Thanks, Sam.", "Hi Sam,\n\nIt works.\n\nThanks, Sam."), ("It works. Thanks Sam!", "It works.\n\nThanks Sam!"),
        // Nobody has greeted anybody, or said goodbye.
        ("Good evening was had by all.", "Good evening was had by all."), ("Hi.", "Hi,"), ("Thanks for the slides. They are the best.", "Thanks for the slides. They are the best."), ("", ""),
    ]) func greetingAndClosingStandForThemselves(said: String, written: String) { #expect(Letter.laidOut(said) == written) }

    @Test func aLongMailGetsParagraphs() {
        let talk = "The talk went well and about forty people came. Most of them stayed until the end and had many questions about the project. Somebody even asked whether we could come again."
        let room = "Also, the room was too small. Next time we should ask for the one on the second floor, because it has more chairs and a better screen."
        #expect(Letter.laidOut("Hi Sam, \(talk) \(room) Let me know what you think.") == "Hi Sam,\n\n\(talk)\n\n\(room)\n\nLet me know what you think.")
        let long = Array(repeating: "This sentence has ten words and says nothing at all.", count: 12)
        #expect(Letter.laidOut(long.joined(separator: " ")).split(separator: "\n\n").map { $0.split(separator: " ").count } == [70, 50])
    }
}
