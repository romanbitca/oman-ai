import OmanCore
import SwiftUI

extension DictationPillView {
    /// One row in the pill's place: the words fixed after a dictation, with Learn and Cancel, or Undo once learned
    /// without asking.
    func learnOfferRow(_ offer: LearnOffer) -> some View {
        HStack(spacing: DictationPillMetrics.gap) {
            Image(systemName: offer.state == .asking ? "book" : "checkmark")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                .pillCircle(interactive: false)
                .accessibilityHidden(true)
            Text(offer.text)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 12)
                .frame(height: DictationPillMetrics.control)
                .liquidGlass(in: Capsule())
            Spacer(minLength: 0)
            switch offer.state {
            case .asking:
                learnButton(systemImage: "xmark", help: "Don't learn", label: "Cancel") {
                    controller.dismissLearnOffer()
                }
                learnButton(systemImage: "checkmark", help: "Write these words this way from now on", label: "Learn") {
                    controller.learnOfferedWords()
                }
            case .learnedUndoable:
                learnButton(systemImage: "arrow.uturn.backward", help: "Forget what was just learned", label: "Undo") {
                    controller.dismissLearnOffer()
                }
            case .learned:
                EmptyView()
            }
        }
        .onHover { controller.keepOfferOpen($0) }
        .accessibilityElement(children: .contain)
    }

    private func learnButton(
        systemImage: String, help: String, label: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                .contentShape(Circle())
        }
        .buttonStyle(LiquidPressStyle())
        .pillCircle()
        .help(help)
        .accessibilityLabel(label)
    }
}
