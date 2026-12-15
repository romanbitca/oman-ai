import OmanCore
import SwiftUI

/// Tidy what I say, in the pill: the tag over the words, its list, the line after the words went in, and the
/// tidied words waiting for Put in.
extension DictationPillView {
    /// The tag shows while the words are heard and tidied, for a dictation into another app.
    var showsTidyTag: Bool {
        guard controller.tidyOffer != nil, controller.field == nil, controller.purpose == .words else { return false }
        switch controller.phase {
        case .starting, .listening, .finishing: return controller.notice == nil
        case .idle, .holding, .reviewing: return false
        }
    }

    /// How the words will be tidied, in the words card's top-left corner. A click lists the other ways.
    var tidyTag: some View {
        Button {
            choosingTidy.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: controller.tidyOffer?.choice == .asSaid ? "text.quote" : "sparkles")
                    .font(.system(size: 10, weight: .semibold))
                Text(tidyTagText)
                    .lineLimit(1)
                if controller.offersTidyChoice {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .rotationEffect(.degrees(choosingTidy ? 180 : 0))
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!controller.offersTidyChoice)
        .help("How your words are tidied before they go in. Click to choose another way for this app.")
        .accessibilityLabel("Tidy, \(tidyTagText)")
        .accessibilityHint("Shows the other ways to tidy your words in this app")
    }

    private var tidyTagText: String {
        guard let offer = controller.tidyOffer else { return "" }
        guard controller.isTidying else { return offer.label }
        return offer.choice == .asWritten ? "Tidying…" : "Tidying in \(offer.label)…"
    }

    /// As said, As written and each style, the one chosen ticked. A choice closes the list and is kept for the app.
    var tidyList: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(controller.tidyOptions) { option in
                    Button {
                        choosingTidy = false
                        controller.chooseTidy(option.choice)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(option.title)
                                    .font(.system(size: 13, weight: .medium))
                                Text(option.detail)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if option.choice == controller.tidyOffer?.choice {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(LiquidPressStyle())
                    .accessibilityLabel("\(option.title), \(option.detail)")
                    .accessibilityAddTraits(option.choice == controller.tidyOffer?.choice ? .isSelected : [])
                }
            }
            .padding(6)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: DictationPillMetrics.wordsMaxHeight + 20)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: After the words went in

    /// The pill shrinks to one row for a moment: what happened, and As said while the tidy can be taken back.
    func tidyLineRow(_ line: TidyLine) -> some View {
        HStack(spacing: DictationPillMetrics.gap) {
            Image(systemName: line.heard != nil || line.text.hasPrefix("Put in as said") == false
                ? "checkmark" : "text.quote")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                .pillCircle(interactive: false)
                .accessibilityHidden(true)
            Text(line.text)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 12)
                .frame(height: DictationPillMetrics.control)
                .liquidGlass(in: Capsule())
            Spacer(minLength: 0)
            if line.heard != nil {
                asSaidButton { controller.takeBackTidy() }
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
            if controller.offersHearAgain, !controller.isHearingAgain {
                hearAgainChip.transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
    }

    func asSaidButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "arrow.uturn.backward")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                .contentShape(Circle())
        }
        .buttonStyle(LiquidPressStyle())
        .pillCircle()
        .help("Put in exactly what you said instead")
        .accessibilityLabel("As said")
    }

    // MARK: Waiting for Put in

    /// The tidied words with what the tidy changed marked, and ×, As said and Put in.
    func tidyReviewCard(_ review: TidyReview) -> some View {
        VStack(spacing: DictationPillMetrics.gap) {
            HStack(spacing: DictationPillMetrics.gap) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                    .pillCircle(interactive: false)
                    .accessibilityHidden(true)
                Text(review.label == "As written" ? "Tidied" : "Tidied in \(review.label)")
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.horizontal, 12)
                    .frame(height: DictationPillMetrics.control)
                    .liquidGlass(in: Capsule())
                Spacer(minLength: 0)
                cancelButton
                asSaidButton { controller.putInReviewed(asSaid: true) }
                Button {
                    controller.putInReviewed(asSaid: false)
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                        .contentShape(Circle())
                }
                .buttonStyle(LiquidPressStyle())
                .pillCircle()
                .help("Put the tidied words in")
                .accessibilityLabel("Put in")
            }
            ScrollView(.vertical) {
                let changes = review.changes
                Text(changes.marked(showingOldWords: true, underliningNewWords: differentiateWithoutColor))
                    .font(.system(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                    .accessibilityLabel(changes.spoken)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .frame(minHeight: 40, maxHeight: DictationPillMetrics.wordsMaxHeight + 20)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: DictationPillMetrics.width)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), reading: true)
        }
    }
}
