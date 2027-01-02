import AVFoundation
import Speech
import SwiftUI

/// The app sets the keyboard up, because a keyboard cannot ask for the microphone itself, and it listens for the keyboard.
@main
struct DownstrokeApp: App {
    private let recorder = Recorder.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ZStack {
                SetUp(recorder: recorder)
                if let said = recorder.said { ListeningView(recorder: recorder, said: said) }
            }
            .preferredColorScheme(.dark)
            // The keyboard has brought it here, and has said before what it wants.
            .onOpenURL { _ in recorder.look() }
            .onChange(of: phase) { if phase == .active { recorder.look() } }
        }
    }
}

private struct SetUp: View {
    let recorder: Recorder
    @Environment(\.scenePhase) private var phase
    @State private var mayListen = false
    @State private var hasKeyboard = false
    @State private var text = ""
    @State private var settings = Line.settings
    @FocusState private var isTrying: Bool
    private let ink = Color(red: 0.925, green: 0.910, blue: 0.875), muted = Color(red: 0.61, green: 0.59, blue: 0.55)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("Downstroke").font(.system(size: 34, weight: .semibold)).padding(.top, 24)
                step("mic", "Microphone and speech", "What you say is turned into text on this iPhone", isDone: mayListen, "Allow") { Task { await ask() } }
                step("keyboard", "Add the keyboard", "Settings, General, Keyboard, Keyboards, Add New Keyboard, Downstroke. Then tap Downstroke there and switch on Allow Full Access, or it gets no microphone",
                     isDone: hasKeyboard, "Open Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                if mayListen {
                    // What is said here stands ready for the next keyboard that opens.
                    button("Talk") { recorder.begin() }
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle(isOn: $settings.staysOn) { label("rectangle.on.rectangle", "Go on in other apps", "Talk opens Downstroke for a moment the first time. Then it listens in every app until you tap Done", isDone: false) }
                            .tint(muted)
                        if settings.staysOn {
                            HStack {
                                Text("Ready for the next time").font(.system(size: 18))
                                Spacer()
                                Picker("", selection: $settings.minutes) { Text("Off").tag(0); Text("10 minutes").tag(10); Text("1 hour").tag(60) }.tint(ink)
                            }
                            .padding(.leading, 42)
                            Text("For so long Talk works at once. The orange dot stays on, and nothing is kept").font(.system(size: 17)).foregroundStyle(muted).padding(.leading, 42)
                        }
                    }
                    .onChange(of: settings) { Line.settings = settings }
                    if let isThere = recorder.isMacThere {
                        label("desktopcomputer", isThere ? "Your Mac helps" : "Your Mac is not there", isThere ? "It hears better than this iPhone, so it writes down what you say" : "Until it is, this iPhone hears alone", isDone: isThere)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    label("globe", "Try it", "Tap here, hold the globe and choose Downstroke", isDone: false)
                    TextField("", text: $text, prompt: Text("Your words").foregroundStyle(muted), axis: .vertical)
                        .focused($isTrying).font(.system(size: 19)).lineLimit(3...8).padding(16)
                        .background(Color(red: 0.12, green: 0.115, blue: 0.1), in: .rect(cornerRadius: 14))
                }
            }
            .padding(.horizontal, 22)
        }
        .foregroundStyle(ink).background(.black).scrollDismissesKeyboard(.interactively)
        .onChange(of: phase, initial: true) {
            look()
            // Everything is ready, so the next thing is to talk.
            if phase == .active, mayListen, hasKeyboard, recorder.said == nil { isTrying = true }
        }
        .task(id: phase) { if phase == .active, mayListen { await recorder.greetMac() } }
        // Somebody who talks wants to see how to get back, and no keyboard over it.
        .onChange(of: recorder.said?.id) { if recorder.said != nil { isTrying = false } }
    }

    private func step(_ icon: String, _ title: String, _ why: String, isDone: Bool, _ button: String, act: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            label(icon, title, why, isDone: isDone)
            if !isDone {
                self.button(button, act: act)
            }
        }
    }

    private func button(_ name: String, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(name).font(.system(size: 18, weight: .semibold)).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 52).background(ink, in: .rect(cornerRadius: 14))
        }
    }

    private func label(_ icon: String, _ title: String, _ why: String, isDone: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: isDone ? "checkmark" : icon).font(.system(size: 20, weight: .medium)).frame(width: 28, height: 26)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 20, weight: .medium))
                Text(why).font(.system(size: 17)).foregroundStyle(muted)
            }
        }
        .accessibilityElement(children: .combine).accessibilityValue(isDone ? "done" : "")
    }

    private func look() {
        mayListen = AVAudioApplication.shared.recordPermission == .granted && SFSpeechRecognizer.authorizationStatus() == .authorized
        // iOS keeps the keyboards that are switched on where every app can read them.
        hasKeyboard = (UserDefaults.standard.stringArray(forKey: "AppleKeyboards") ?? []).contains { $0.hasPrefix(Bundle.main.bundleIdentifier!) }
    }

    private func ask() async {
        let hears = await AVAudioApplication.requestRecordPermission()
        let understands = await withCheckedContinuation { answer in SFSpeechRecognizer.requestAuthorization { answer.resume(returning: $0 == .authorized) } }
        // iOS asks only once. After a no, only Settings can change it.
        if !(hears && understands), let settings = URL(string: UIApplication.openSettingsURLString) { await UIApplication.shared.open(settings) }
        look()
    }
}
