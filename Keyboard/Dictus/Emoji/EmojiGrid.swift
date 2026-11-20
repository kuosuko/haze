import SwiftUI
import UIKit

/// Stick: every category in one strip that scrolls sideways, as on the
/// system keyboard; Recents first. A collection view rather than a SwiftUI
/// grid so cells are reused: Dictus kept one category on screen at a time
/// because ~1,900 live emoji views pushed the keyboard past its memory limit.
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
        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .clear
        view.showsHorizontalScrollIndicator = false
        view.register(Cell.self, forCellWithReuseIdentifier: Cell.id)
        view.dataSource = context.coordinator
        view.delegate = context.coordinator
        view.delaysContentTouches = false
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelect = onSelect
        coordinator.onVisibleSection = onVisibleSection
        coordinator.rows = rows
        if coordinator.sections != sections {
            coordinator.sections = sections
            view.reloadData()
        }
        view.collectionViewLayout.invalidateLayout()
        if let target = scrollTarget, target != coordinator.lastTarget,
           let index = sections.firstIndex(where: { $0.id == target.sectionID }), !sections[index].emojis.isEmpty {
            coordinator.lastTarget = target
            view.layoutIfNeeded()
            coordinator.isProgrammaticScroll = true
            view.scrollToItem(at: IndexPath(item: 0, section: index), at: .left, animated: false)
            coordinator.isProgrammaticScroll = false
        }
    }

    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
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
            cell.label.text = sections[indexPath.section].emojis[indexPath.item]
            return cell
        }

        func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                            sizeForItemAt indexPath: IndexPath) -> CGSize {
            let height = floor(collectionView.bounds.height / CGFloat(max(rows, 1)))
            return CGSize(width: max(height + 6, 38), height: height)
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
        let label = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            // 20 pt draws from Apple Color Emoji's 64 px bitmaps. At 27 pt it used
            // the 160 px ones, and CoreText's cache of them grew 34 MB over one
            // swipe through the strip (measured), past a keyboard's memory limit.
            label.font = .systemFont(ofSize: 20)
            label.textAlignment = .center
            label.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(label)
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
                label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            ])
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        /// The pressed look, as on the system picker.
        override var isHighlighted: Bool {
            didSet {
                contentView.backgroundColor = isHighlighted ? UIColor.label.withAlphaComponent(0.1) : .clear
                contentView.layer.cornerRadius = 8
            }
        }
    }
}
