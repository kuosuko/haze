import SwiftUI
import UIKit
import os

/// Stick: every category in one strip that scrolls sideways, as on the
/// system keyboard; Recents first. Cells are reused and show images from
/// `EmojiRenderer`, which keeps memory flat however far the strip scrolls.
struct EmojiGrid: UIViewRepresentable {
    struct Section: Equatable {
        let id: String
        let emojis: [String]
    }

    let sections: [Section]
    let rows: Int
    /// Changes when a category tab is tapped; the grid scrolls to it.
    let scrollTarget: ScrollTarget?
    let onSelect: (String) -> Void
    /// The section at the left edge, as the user scrolls.
    let onVisibleSection: (String) -> Void

    struct ScrollTarget: Equatable {
        let sectionID: String
        let request: Int
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UICollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        let view = StripView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .clear
        view.showsHorizontalScrollIndicator = false
        view.register(Cell.self, forCellWithReuseIdentifier: Cell.id)
        view.dataSource = context.coordinator
        view.delegate = context.coordinator
        view.prefetchDataSource = context.coordinator
        view.delaysContentTouches = false
        #if DEBUG
        ScrollProbe.attach(to: view)
        #endif
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelect = onSelect
        coordinator.onVisibleSection = onVisibleSection
        coordinator.rows = rows
        (view as? StripView)?.rows = rows
        if coordinator.sections != sections {
            coordinator.sections = sections
            view.reloadData()
        }
        // No invalidateLayout() here: SwiftUI updates this view each time the
        // category under the left edge changes, and redoing the layout of
        // ~1,900 cells mid-scroll was a hitch at every category boundary.
        // StripView redoes it when its size changes, which is all it needs.
        if let target = scrollTarget, target != coordinator.lastTarget,
           let index = sections.firstIndex(where: { $0.id == target.sectionID }), !sections[index].emojis.isEmpty {
            coordinator.lastTarget = target
            view.layoutIfNeeded()
            coordinator.isProgrammaticScroll = true
            view.scrollToItem(at: IndexPath(item: 0, section: index), at: .left, animated: false)
            coordinator.isProgrammaticScroll = false
        }
    }

    /// Lays the strip out again only when its size or row count changes:
    /// cell size follows its height, and the emoji size follows the cells.
    final class StripView: UICollectionView {
        var rows = 4 { didSet { if rows != oldValue { setNeedsLayout() } } }
        private var laidOut: (size: CGSize, rows: Int) = (.zero, 0)

        override func layoutSubviews() {
            if bounds.size != laidOut.size || rows != laidOut.rows {
                laidOut = (bounds.size, rows)
                // Apple's emoji fill about three quarters of their row; its
                // emoji page is taller than ours, so a smaller share here
                // read as smaller emoji.
                let row = floor(bounds.height / CGFloat(max(rows, 1)))
                if row > 0 { EmojiRenderer.shared.pointSize = floor(row * 0.75) }
                collectionViewLayout.invalidateLayout()
                reloadData()
            }
            super.layoutSubviews()
        }
    }

    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDataSourcePrefetching,
                             UICollectionViewDelegateFlowLayout {
        var sections: [Section] = []
        var rows = 4
        var onSelect: (String) -> Void = { _ in }
        var onVisibleSection: (String) -> Void = { _ in }
        var lastTarget: ScrollTarget?
        var isProgrammaticScroll = false
        private var lastReported: String?

        func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            sections[section].emojis.count
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: Cell.id, for: indexPath) as! Cell
            cell.show(sections[indexPath.section].emojis[indexPath.item])
            return cell
        }

        func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
            EmojiRenderer.shared.prefetch(indexPaths.compactMap { emoji(at: $0) })
        }

        private func emoji(at indexPath: IndexPath) -> String? {
            guard sections.indices.contains(indexPath.section),
                  sections[indexPath.section].emojis.indices.contains(indexPath.item) else { return nil }
            return sections[indexPath.section].emojis[indexPath.item]
        }

        func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                            sizeForItemAt indexPath: IndexPath) -> CGSize {
            // Square cells, as on the system picker.
            let height = floor(collectionView.bounds.height / CGFloat(max(rows, 1)))
            return CGSize(width: max(height, 38), height: height)
        }

        /// A little room between categories, as the system picker leaves.
        func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                            insetForSectionAt section: Int) -> UIEdgeInsets {
            UIEdgeInsets(top: 0, left: section == 0 ? 6 : 0, bottom: 0, right: 14)
        }

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            onSelect(sections[indexPath.section].emojis[indexPath.item])
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !isProgrammaticScroll, let view = scrollView as? UICollectionView else { return }
            let probe = CGPoint(x: view.contentOffset.x + 24, y: view.bounds.height / 2)
            guard let indexPath = view.indexPathForItem(at: probe)
                    ?? view.indexPathsForVisibleItems.min() else { return }
            let id = sections[indexPath.section].id
            guard id != lastReported else { return }
            lastReported = id
            onVisibleSection(id)
        }
    }

    final class Cell: UICollectionViewCell {
        static let id = "emoji"
        let imageView = UIImageView()

        override init(frame: CGRect) {
            super.init(frame: frame)
            // Images from EmojiRenderer, not a label: drawing emoji as text keeps
            // every glyph in CoreText's cache for good (90 MB for the full set).
            imageView.contentMode = .center
            imageView.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(imageView)
            NSLayoutConstraint.activate([
                imageView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
                imageView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            ])
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        private var emoji: String?

        /// Shows `emoji` now if it's drawn, else as soon as it is; a cell
        /// reused for another emoji meanwhile ignores the late image.
        func show(_ emoji: String) {
            self.emoji = emoji
            if let image = EmojiRenderer.shared.cachedImage(for: emoji) {
                imageView.image = image
                return
            }
            imageView.image = nil
            EmojiRenderer.shared.image(for: emoji) { [weak self] image in
                guard let self, self.emoji == emoji else { return }
                self.imageView.image = image
            }
        }

        /// The pressed look, as on the system picker.
        override var isHighlighted: Bool {
            didSet {
                contentView.backgroundColor = isHighlighted ? UIColor.label.withAlphaComponent(0.1) : .clear
                contentView.layer.cornerRadius = 8
            }
        }
    }
}

#if DEBUG
// MARK: - Scroll diagnostics (temporary)

/// Logs how long the strip takes to start following a drag, and any frame
/// that takes over 25 ms while it moves, to find why scrolling lags the
/// finger on the phone. Lines also go to emojiScroll.log in the App Group
/// container, copied off with `devicectl device copy from`. Remove once the
/// cause is found.
@MainActor
final class ScrollProbe: NSObject {
    private static let logger = Logger(subsystem: "Stick", category: "emojiScroll")
    private static let fileQueue = DispatchQueue(label: "stick.emojiScroll.log")
    private static let start = CACurrentMediaTime()

    static func note(_ line: String) {
        logger.notice("\(line, privacy: .public)")
        let stamped = String(format: "%.3f ", CACurrentMediaTime() - start) + line + "\n"
        fileQueue.async {
            guard let url = AppGroup.containerURL?.appendingPathComponent("Library/Caches/emojiScroll.log"),
                  let data = stamped.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: url)
            }
        }
    }
    private static var probes: [ObjectIdentifier: ScrollProbe] = [:]

    private var touchDown: CFTimeInterval = 0
    private var panned = false
    private var panBegan: CFTimeInterval = 0
    private var lastFrame: CFTimeInterval = 0
    private var link: CADisplayLink?
    private var slowFrames = 0
    private var frames = 0

    static func attach(to view: UIScrollView) {
        let probe = ScrollProbe()
        probes[ObjectIdentifier(view)] = probe
        let tap = TouchDownRecognizer {
            probe.touchDown = CACurrentMediaTime()
            probe.panned = false
            note("emojiScroll touch down; strip \(view.isDecelerating ? "decelerating" : view.isDragging ? "dragging" : "still")")
        } onUp: {
            if !probe.panned { note("emojiScroll touch up \(Int((CACurrentMediaTime() - probe.touchDown) * 1000)) ms after down, no pan") }
        }
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        view.addGestureRecognizer(tap)
        view.panGestureRecognizer.addTarget(probe, action: #selector(pan(_:)))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak view] in
            guard let view else { return }
            var chain: [String] = []
            var node: UIView? = view.superview
            while let current = node {
                for r in current.gestureRecognizers ?? [] {
                    chain.append("\(type(of: current)): \(type(of: r)) delaysBegan=\(r.delaysTouchesBegan) cancels=\(r.cancelsTouchesInView)")
                }
                node = current.superview
            }
            for r in view.window?.gestureRecognizers ?? [] {
                chain.append("window: \(type(of: r)) delaysBegan=\(r.delaysTouchesBegan) cancels=\(r.cancelsTouchesInView)")
            }
            note("emojiScroll recognizers above the strip:\n  " + chain.joined(separator: "\n  "))
        }
    }

    @objc private func pan(_ pan: UIPanGestureRecognizer) {
        let now = CACurrentMediaTime()
        switch pan.state {
        case .began:
            panned = true
            panBegan = now
            Self.note("emojiScroll pan began \(Int((now - self.touchDown) * 1000)) ms after touch down")
            frames = 0
            slowFrames = 0
            lastFrame = now
            link?.invalidate()
            let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        case .ended, .cancelled, .failed:
            let span = max(now - self.panBegan, 0.001)
            Self.note("emojiScroll pan \(pan.state == .ended ? "ended" : "cancelled") after \(Int((now - self.touchDown) * 1000)) ms; \(self.frames) frames in \(Int(span * 1000)) ms (~\(Int(Double(self.frames) / span)) fps), \(self.slowFrames) over 25 ms")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.link?.invalidate()
                self?.link = nil
            }
        default:
            break
        }
    }

    @objc private func frame(_ link: CADisplayLink) {
        let gap = link.timestamp - lastFrame
        lastFrame = link.timestamp
        frames += 1
        if gap > 0.025, frames > 1 {
            slowFrames += 1
            Self.note("emojiScroll slow frame \(Int(gap * 1000)) ms")
        }
    }
}

/// Never recognizes; only reports when a finger lands.
private final class TouchDownRecognizer: UIGestureRecognizer {
    private let onDown: () -> Void
    private let onUp: () -> Void

    init(onDown: @escaping () -> Void, onUp: @escaping () -> Void) {
        self.onDown = onDown
        self.onUp = onUp
        super.init(target: nil, action: nil)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { onDown() }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { onUp(); state = .failed }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        note("emojiScroll touches cancelled by the system")
        state = .failed
    }

    private func note(_ line: String) { MainActor.assumeIsolated { ScrollProbe.note(line) } }

    /// Never blocks or is blocked by anything.
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
#endif
