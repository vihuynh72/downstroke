import SwiftUI

/// What the app shows while it listens: how to get back, because that is all that somebody wants here.
struct ListeningView: View {
    let recorder: Recorder, said: Line.Said
    private let ink = Color(red: 0.925, green: 0.910, blue: 0.875), muted = Color(red: 0.64, green: 0.62, blue: 0.58), raised = Color(white: 0.16)

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Label(isListening ? "Listening" : said.phase == .working ? "Writing" : "Paused", systemImage: isListening ? "mic.fill" : "pause.fill")
                .font(.system(size: 30, weight: .semibold)).padding(.top, 24)
            if isListening {
                Label("Swipe right along the bottom edge to go back to your app. It goes on listening in every app, until you tap Done on the keyboard",
                      systemImage: "arrow.uturn.backward").font(.system(size: 19)).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true)
            } else if !said.why.isEmpty {
                Text(said.why).font(.system(size: 19)).foregroundStyle(muted)
            }
            ScrollView {
                Text(said.words.isEmpty ? "Your words" : said.words).font(.system(size: 22)).foregroundStyle(said.words.isEmpty ? muted : ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.bottom)
            HStack(spacing: 4) { ForEach(recorder.levels.indices, id: \.self) { Capsule().frame(width: 4, height: 6 + 54 * Double(recorder.levels[$0])) } }
                .frame(height: 60).frame(maxWidth: .infinity).opacity(isListening ? 1 : 0).accessibilityHidden(true)
            HStack(spacing: 12) {
                button("Throw away", "xmark", isMain: false) { recorder.cancel() }
                button("Done", "checkmark", isMain: true) { recorder.done() }
            }
            .disabled(said.phase == .working)
        }
        .padding(.horizontal, 22).padding(.bottom, 12).foregroundStyle(ink).background(.black)
    }

    private var isListening: Bool { said.phase == .listening }

    private func button(_ name: String, _ icon: String, isMain: Bool, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Label(name, systemImage: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(isMain ? .black : ink)
                .frame(maxWidth: .infinity).frame(height: 58).background(isMain ? ink : raised, in: .rect(cornerRadius: 16))
        }
    }
}
