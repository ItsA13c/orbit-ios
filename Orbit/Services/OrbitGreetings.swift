import Foundation

enum OrbitGreetings {
    static let morning: [String] = [
        "Morning. What's the move?",
        "What are we building today?",
        "Good morning. Where do we start?",
        "Fresh tab, fresh coffee?",
        "What's first on the list?",
        "Ready when you are.",
        "What's on your mind this morning?",
        "Let's knock something out.",
        "Starting early or catching up?",
        "What are we diving into?",
        "Tell me what needs doing.",
        "Good morning. Shoot.",
        "Big plans today, or winging it?",
        "What's worth figuring out today?",
        "New day, what's the play?",
        "Up and running. What's next?",
        "Coffee first, or straight to it?",
        "What problem are we cracking?",
        "Morning. Got a question?",
        "Where should we pick up?",
        "What's cooking this morning?",
        "Alright, what are we tackling?",
        "Clear desk, clear head. Go.",
        "What can I take off your plate?",
        "How's the morning looking?",
        "Hit me with the first task.",
        "What are we curious about today?",
    ]

    static let afternoon: [String] = [
        "What can I help with?",
        "Afternoon. What's up?",
        "What are we working on?",
        "Need a second pair of eyes?",
        "What's next on your plate?",
        "Stuck on something?",
        "Lay it on me.",
        "What do you want to figure out?",
        "Midday check-in. What's going on?",
        "Let's keep the momentum going.",
        "What's the bottleneck right now?",
        "Got a quick one or a deep dive?",
        "Tell me what you're thinking.",
        "What should we look at?",
        "Anything I can speed up?",
        "Where are we at?",
        "Talk to me. What do you need?",
        "What's the afternoon project?",
        "Need to bounce an idea around?",
        "Break something, or fix something?",
        "What are we exploring?",
        "Drop a prompt whenever.",
        "Ready for round two?",
        "What's worth digging into?",
        "Pulling up a chair. What's up?",
        "What's taking up headspace?",
        "Quick question or rabbit hole?",
    ]

    static let evening: [String] = [
        "Evening. What's on your mind?",
        "Winding down or ramping up?",
        "What are we tinkering with tonight?",
        "Got one more thing to ship?",
        "What's the evening vibe?",
        "Thinking out loud?",
        "Tell me what you're up to.",
        "Long day? Let's make it easy.",
        "What's worth reading into tonight?",
        "Evening session. Where to?",
        "Anything fun on the radar?",
        "Still chasing that idea?",
        "What can I help wrap up?",
        "Let's untangle something.",
        "Relaxed chat or serious mode?",
        "What's tonight's side quest?",
        "Got a thought to test out?",
        "Evening. Fire away.",
        "Need a sanity check?",
        "What are we curious about tonight?",
        "Taking it slow or pushing through?",
        "What's left before you log off?",
        "Settle in. What's the topic?",
        "One last fix?",
        "What's catching your attention?",
        "Open floor. What's up?",
        "Ready whenever you are.",
    ]

    static let lateNight: [String] = [
        "Still up? What's the play?",
        "Late night tinkering?",
        "Can't sleep, or just locked in?",
        "Rabbit hole hours. Where to?",
        "It's quiet out. What's on your mind?",
        "One more prompt before bed?",
        "Burning the midnight oil?",
        "What's keeping you up tonight?",
        "Night owl mode. Shoot.",
        "3am thoughts or real work?",
        "No rush. What are we thinking?",
        "Just you, me, and the terminal.",
        "Late shift. What needs fixing?",
        "Still going strong?",
        "Tell me the weird question.",
        "Quiet hours. What's up?",
        "Deep dive o'clock?",
        "Promise this is the last one?",
        "Alright night owl, what's next?",
        "Half asleep or wide awake?",
        "Let's make this one count.",
        "After-hours brainstorming?",
        "What's rattling around up there?",
        "Don't forget water. What's up?",
        "Still chasing that bug?",
        "Late night. I'm listening.",
        "Say the word.",
    ]

    static func pick(date: Date = Date()) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        let pool: [String]
        switch hour {
        case 5..<12: pool = morning
        case 12..<17: pool = afternoon
        case 17..<22: pool = evening
        default: pool = lateNight
        }
        return pool.randomElement() ?? "What can I help with?"
    }
}
