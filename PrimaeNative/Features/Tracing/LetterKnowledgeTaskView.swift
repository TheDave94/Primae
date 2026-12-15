// LetterKnowledgeTaskView.swift
// PrimaeNative
//
// The letter-knowledge task screen (protocol r40, David 2026-12-14), shown in
// the Schule world in place of the canvas until the proctor ends (or skips)
// the task. The decisions are `LetterKnowledgeRecord`'s and the view model's;
// this view replays them.
//
// CHILD-FACING: five large tiles, the study letters drawn by the app's letter
// renderer, in the child's fixed shuffled order. A tap selects a tile (it
// lifts and gains a soft brand outline). No sound, no text to read, no
// verdict: a tile looks the same whether the adult judged it right or wrong.
// The adult gives the instruction aloud.
//
// PROCTOR-FACING, kept unobtrusive: small grey marks in the bottom-right
// corner, shown only after a tap, judge the tile tapped last (tap a tile
// again to re-judge it): ✓ right name, ✗ wrong name, – no name. The end mark
// (top-right, grey) appears once every tapped tile is judged and ends the
// task on a LONG press, so a child's stray tap cannot end it.

import SwiftUI

struct LetterKnowledgeTaskView: View {
    @Environment(TracingViewModel.self) private var vm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Tile side, points (fixed; the row scales down as a whole on a small
    /// scene, like the session end screen).
    static let tileSide: CGFloat = 176
    static let tileSpacing: CGFloat = 28
    /// The proctor marks: small, grey, at the screen edge.
    static let markSide: CGFloat = 40

    var body: some View {
        ZStack {
            WorldPalette.background(for: .schule)
                .ignoresSafeArea()

            GeometryReader { geo in
                let entries = vm.letterKnowledge?.entries ?? []
                let width = CGFloat(entries.count) * Self.tileSide
                    + CGFloat(max(0, entries.count - 1)) * Self.tileSpacing
                let scale = min(1, max(0.1, (geo.size.width - 48) / max(1, width)))
                HStack(spacing: Self.tileSpacing) {
                    ForEach(entries, id: \.letter) { entry in
                        tile(entry)
                    }
                }
                .scaleEffect(scale)
                .frame(width: geo.size.width, height: geo.size.height)
            }

            proctorMarks
            endMark
        }
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.65),
                   value: vm.letterKnowledge)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: vm.letterKnowledgeFocus)
        // A container keeps its children: without `.contain` the identifier is pushed down onto every tile and mark,
        // replacing theirs (measured on the iPad: no `letterKnowledgeTile-*` was found).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("letterKnowledgeTask")
        .onAppear { vm.letterKnowledgeTaskAppeared() }
    }

    // MARK: - Child: the tiles

    private func tile(_ entry: LetterKnowledgeEntry) -> some View {
        let selected = entry.tapped
        return Button {
            vm.letterKnowledgeTileTapped(entry.letter)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: Radii.xl, style: .continuous)
                    .fill(Color.paper)
                RoundedRectangle(cornerRadius: Radii.xl, style: .continuous)
                    .stroke(selected ? Color.brand : Color.paperEdge, lineWidth: selected ? 6 : 1)
                glyph(entry.letter)
            }
            .frame(width: Self.tileSide, height: Self.tileSide)
            .shadow(color: (selected ? Color.brand : Color.ink).opacity(selected ? 0.35 : 0.10),
                    radius: selected ? 18 : 10, y: selected ? 8 : 4)
            .scaleEffect(selected ? 1.08 : 1)
            .offset(y: selected ? -10 : 0)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Buchstabe \(entry.letter)")
        .accessibilityValue(selected ? "ausgewählt" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("letterKnowledgeTile-\(entry.letter)")
    }

    /// The letter as the app draws it (`PrimaeLetterRenderer`), filled in ink;
    /// the display font only if the renderer returns nothing.
    @ViewBuilder
    private func glyph(_ letter: String) -> some View {
        let inner = CGSize(width: Self.tileSide * 0.78, height: Self.tileSide * 0.78)
        if let path = PrimaeLetterRenderer.glyphPath(letter: letter, size: inner) {
            path.fill(Color.ink)
                .frame(width: inner.width, height: inner.height)
        } else {
            Text(letter)
                .font(.display(FontSize.xxxxl, weight: .bold))
                .foregroundStyle(Color.ink)
        }
    }

    // MARK: - Proctor: judgement marks (bottom-right)

    private var proctorMarks: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                if let focus = vm.letterKnowledgeFocus {
                    let current = vm.letterKnowledge?.entries.first { $0.letter == focus }?.judgement
                    HStack(spacing: 10) {
                        Text(focus)
                            .font(.body(FontSize.sm, weight: .semibold))
                            .foregroundStyle(Color.inkFaint)
                            .accessibilityHidden(true)
                        mark("checkmark", .correct, current: current, label: "Richtig benannt", id: "letterKnowledgeMarkCorrect")
                        mark("xmark", .incorrect, current: current, label: "Falsch benannt", id: "letterKnowledgeMarkIncorrect")
                        mark("minus", .noName, current: current, label: "Nichts gesagt", id: "letterKnowledgeMarkNoName")
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.paper.opacity(0.55), in: Capsule())
                    .transition(.opacity)
                }
            }
            .padding(.trailing, 14)
            .padding(.bottom, 12)
        }
    }

    private func mark(_ symbol: String, _ judgement: LetterKnowledgeJudgement,
                      current: LetterKnowledgeJudgement?, label: String, id: String) -> some View {
        let chosen = current == judgement
        return Button {
            vm.letterKnowledgeJudge(judgement)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(chosen ? Color.paper : Color.inkSoft)
                .frame(width: Self.markSide, height: Self.markSide)
                .background(chosen ? Color.inkSoft : Color.clear, in: Circle())
                .overlay(Circle().stroke(Color.inkFaint, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(chosen ? "gewählt" : "")
        .accessibilityIdentifier(id)
    }

    // MARK: - Proctor: end (top-right, long press)

    @ViewBuilder
    private var endMark: some View {
        // Offered once every tapped tile is judged (also with no tap at all:
        // a child who knows none).
        if vm.letterKnowledgeCanEnd {
            VStack {
                HStack {
                    Spacer()
                    Image(systemName: "forward.end")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.inkSoft)
                        .frame(width: Self.markSide, height: Self.markSide)
                        .overlay(Circle().stroke(Color.inkFaint, lineWidth: 1))
                        .contentShape(Circle())
                        .onLongPressGesture(minimumDuration: 0.8) { vm.endLetterKnowledgeTask() }
                        .accessibilityElement()
                        .accessibilityLabel("Aufgabe beenden")
                        .accessibilityHint("Lange drücken.")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { vm.endLetterKnowledgeTask() }
                        .accessibilityIdentifier("letterKnowledgeEnd")
                }
                .padding(.trailing, 14)
                .padding(.top, 12)
                Spacer()
            }
        }
    }
}
