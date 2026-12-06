import BubbleCore
import SwiftUI

/// The two questions before anything is deleted, the same everywhere (Remove asks them in its card, Settings asks
/// them here): "Do you want to ...?" and then "Are you sure?". Cancel is the default answer of both, Return and Esc
/// cancel
struct TwoQuestions: ViewModifier {
    /// What is being asked; nil when nothing is. The first question shows as soon as it is set
    @Binding var question: Question?
    @State private var sure: Question?

    struct Question: Identifiable {
        let id = UUID()
        var title: String
        var detail: String
        var yes: String
        var action: () -> Void
    }

    func body(content: Content) -> some View {
        let asking = Binding(get: { question != nil }, set: { if !$0 { question = nil } })
        let confirming = Binding(get: { sure != nil }, set: { if !$0 { sure = nil } })
        return content
            .alert(question?.title ?? "", isPresented: asking, presenting: question) { asked in
                Button(tr("Cancel"), role: .cancel) {}.keyboardShortcut(.defaultAction)
                Button(asked.yes, role: .destructive) { sure = asked }
            } message: { asked in
                Text(asked.detail)
            }
            .alert(tr("Are you sure?"), isPresented: confirming, presenting: sure) { asked in
                Button(tr("Cancel"), role: .cancel) {}.keyboardShortcut(.defaultAction)
                Button(tr("Yes, I'm sure"), role: .destructive) { asked.action() }
            } message: { asked in
                Text(asked.detail)
            }
    }
}

extension View {
    func twoQuestions(_ question: Binding<TwoQuestions.Question?>) -> some View { modifier(TwoQuestions(question: question)) }
}
