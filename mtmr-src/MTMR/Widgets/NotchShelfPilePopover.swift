import Cocoa

/// A pile opened up: a grid of its files, to drag out one at a time or a few together.
final class NotchShelfPilePopoverVC: NSViewController, NSCollectionViewDataSource, NSCollectionViewDelegate {
    /// Wide enough that a camera's names show whole.
    private static let columns = 4
    private static let rowsShown: CGFloat = 3.5
    private static let cellHeight: CGFloat = 80
    private static let gap: CGFloat = 4
    /// Above the first row and under the last.
    private static let margin: CGFloat = 8
    private static var bottomGap: CGFloat { NotchGlass.isOn ? 6 : 2 }

    let pile: UUID
    private(set) var files: [NotchShelfItem]
    var close: () -> Void = {}
    weak var hostPopover: NSPopover?
    private weak var shelf: NotchFileShelfView?
    private var heading: String
    private let grid = NotchShelfPileGrid()
    private let scrollView = NotchFadingScrollView()
    private var titleLabel: NSTextField?
    private var heightConstraint: NSLayoutConstraint?
    private var thumbnailObserver: NSObjectProtocol?

    init(shelf: NotchFileShelfView, pile: UUID, files: [NotchShelfItem], title: String) {
        self.shelf = shelf
        self.pile = pile
        self.files = files
        heading = title
        super.init(nibName: nil, bundle: nil)
        // Only the cells on screen are touched.
        thumbnailObserver = NotificationCenter.default.addObserver(forName: NotchShelfThumbnails.didLoad, object: nil, queue: .main) { [weak self] _ in
            self?.grid.visibleItems().forEach { ($0 as? NotchShelfPileCell)?.loadPicture() }
        }
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let thumbnailObserver { NotificationCenter.default.removeObserver(thumbnailObserver) }
    }

    private static func gridHeight(_ count: Int) -> CGFloat {
        let rows = CGFloat((count + columns - 1) / columns)
        let all = margin * 2 + rows * cellHeight + max(0, rows - 1) * gap
        let most = margin + rowsShown * (cellHeight + gap)
        return min(all, NotchPopoverStyle.listHeightLimit(most, chrome: NotchPopoverStyle.headerHeight + bottomGap))
    }

    private var size: NSSize {
        NSSize(width: NotchPopoverStyle.listWidth, height: NotchPopoverStyle.headerHeight + Self.gridHeight(files.count) + Self.bottomGap)
    }

    override func loadView() {
        let width = NotchPopoverStyle.listWidth
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        let more = NotchPopoverStyle.makeOverflowMenuButton(accessibilityLabel: "More Actions") { [weak self] in
            guard let self else { return NSMenu() }
            return self.shelf?.openPileMenu(self.pile) ?? NSMenu()
        }
        let header = NotchPopoverStyle.makeHeader(title: heading, trailingViews: [more], showsDivider: true)
        titleLabel = (header.subviews.first as? NSStackView)?.arrangedSubviews.first as? NSTextField
        titleLabel.map(NotchPopoverStyle.truncatesName)
        root.addSubview(header)

        let layout = NSCollectionViewFlowLayout()
        layout.minimumInteritemSpacing = Self.gap
        layout.minimumLineSpacing = Self.gap
        fitColumns(layout, in: width)

        grid.frame = NSRect(x: 0, y: 0, width: width, height: Self.gridHeight(files.count))
        grid.collectionViewLayout = layout
        // With a mouse, macOS can give the scroll bar room of its own.
        grid.widthChanged = { [weak self, weak layout] width in
            if let layout { self?.fitColumns(layout, in: width) }
        }
        grid.register(NotchShelfPileCell.self, forItemWithIdentifier: NotchShelfPileCell.identifier)
        grid.backgroundColors = [.clear]
        grid.isSelectable = true
        grid.allowsMultipleSelection = true
        grid.setDraggingSourceOperationMask(.copy, forLocal: true)
        grid.setDraggingSourceOperationMask(.copy, forLocal: false)
        grid.setAccessibilityLabel("Files")
        grid.dataSource = self
        grid.delegate = self
        grid.open = { [weak self] path in self?.openPreview(path) }
        grid.remove = { [weak self] in self?.removeSelected() }
        grid.menuForFile = { [weak self] path in self?.menu(for: path) }

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = grid
        root.addSubview(scrollView)

        let height = scrollView.heightAnchor.constraint(equalToConstant: Self.gridHeight(files.count))
        heightConstraint = height
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: width),
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -Self.bottomGap),
            height,
        ])
        view = root
        preferredContentSize = size
    }

    /// The same number to a row, with the same room left and right, where a rubber band can start.
    private func fitColumns(_ layout: NSCollectionViewFlowLayout, in width: CGFloat) {
        let gaps = CGFloat(Self.columns - 1) * Self.gap
        let cell = NSSize(width: floor((width - NotchPopoverStyle.contentInset * 2 - gaps) / CGFloat(Self.columns)), height: Self.cellHeight)
        let side = floor((width - cell.width * CGFloat(Self.columns) - gaps) / 2)
        guard cell.width > 0, layout.itemSize != cell || layout.sectionInset.left != side else { return }
        layout.itemSize = cell
        layout.sectionInset = NSEdgeInsets(top: Self.margin, left: side, bottom: Self.margin, right: side)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // For the keys: Space, Return, Delete and the arrows. Only a real pop-up takes them, never a check's window.
        guard hostPopover != nil else { return }
        view.window?.makeKey()
        view.window?.makeFirstResponder(grid)
    }

    /// The pile changed while open. What is selected and how far it is scrolled stay.
    func show(_ next: [NotchShelfItem], title: String) {
        guard next.map(\.id) != files.map(\.id) || next.map(\.fileURL) != files.map(\.fileURL) else { return }
        let chosen = Set(selected.map(\.id))
        let top = scrollView.contentView.bounds.origin.y
        files = next
        heading = title
        guard isViewLoaded else { return }
        titleLabel?.stringValue = title
        titleLabel?.toolTip = title
        grid.reloadData()
        heightConstraint?.constant = Self.gridHeight(files.count)
        NotchPopoverStyle.resize(self, popover: hostPopover, to: size)
        view.layoutSubtreeIfNeeded()
        grid.selectionIndexPaths = Set(files.indices.filter { chosen.contains(files[$0].id) }.map { IndexPath(item: $0, section: 0) })
        let end = max(0, grid.collectionViewLayout!.collectionViewContentSize.height - scrollView.contentView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(top, end)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    // MARK: The files

    private var selected: [NotchShelfItem] {
        grid.selectionIndexPaths.map(\.item).sorted().compactMap { files.indices.contains($0) ? files[$0] : nil }
    }

    func removeSelected() {
        let ids = Set(selected.map(\.id))
        if !ids.isEmpty { shelf?.removeItems(ids) }
    }

    private func openPreview(_ path: IndexPath) {
        guard files.indices.contains(path.item) else { return }
        shelf?.openPreview(of: files[path.item].id)
    }

    /// A right click acts on the selection if it is in it, and otherwise selects that file alone.
    private func menu(for path: IndexPath) -> NSMenu {
        if !grid.selectionIndexPaths.contains(path) { grid.selectionIndexPaths = [path] }
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ symbol: String) {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        if grid.selectionIndexPaths.count == 1 { add("Open Preview", #selector(previewSelectedAction), "arrow.up.forward.square") }
        add("Show in Finder", #selector(showSelectedAction), "folder")
        add("Copy", #selector(copySelectedAction), "doc.on.doc")
        menu.addItem(.separator())
        add("Remove from Shelf", #selector(removeSelectedAction), "trash")
        return menu
    }

    @objc private func previewSelectedAction() {
        grid.selectionIndexPaths.first.map(openPreview)
    }

    @objc private func showSelectedAction() {
        shelf?.showInFinder(selected)
    }

    @objc private func copySelectedAction() {
        shelf?.copyFiles(selected)
    }

    @objc private func removeSelectedAction() {
        removeSelected()
    }

    // MARK: Grid

    func collectionView(_: NSCollectionView, numberOfItemsInSection _: Int) -> Int { files.count }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let cell = collectionView.makeItem(withIdentifier: NotchShelfPileCell.identifier, for: indexPath)
        (cell as? NotchShelfPileCell)?.show(files[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: NSCollectionView, didEndDisplaying item: NSCollectionViewItem, forRepresentedObjectAt _: IndexPath) {
        guard let url = (item as? NotchShelfPileCell)?.url,
              !collectionView.visibleItems().contains(where: { $0 !== item && ($0 as? NotchShelfPileCell)?.url == url }) else { return }
        NotchShelfThumbnails.shared.drop(url)
    }

    // MARK: Dragging out

    /// Says which files have moved. With none left there is no drag.
    func collectionView(_: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with _: NSEvent) -> Bool {
        shelf?.filesStillThere(indexPaths.map { files[$0.item] }).isEmpty == false
    }

    func collectionView(_: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
        guard files.indices.contains(indexPath.item), let url = files[indexPath.item].fileURL,
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url as NSURL
    }

    func collectionView(_: NSCollectionView, draggingSession _: NSDraggingSession, willBeginAt _: NSPoint, forItemsAt indexPaths: Set<IndexPath>) {
        startDrag(indexPaths)
    }

    func collectionView(_: NSCollectionView, draggingSession _: NSDraggingSession, endedAt _: NSPoint, dragOperation: NSDragOperation) {
        endDrag(dragOperation)
    }

    /// Only the files that went are cleared afterwards, if that is wanted.
    func startDrag(_ indexPaths: Set<IndexPath>) {
        let gone = indexPaths.filter { collectionView(grid, pasteboardWriterForItemAt: $0) != nil }
        shelf?.startDrag(of: Set(gone.map { files[$0.item].id }))
    }

    func endDrag(_ operation: NSDragOperation) {
        NotchPopoverRegistry.shared.recordFileActivity()
        shelf?.finishDrag(operation)
    }

#if STUDIO_SELF_TEST
    var checkGrid: NSCollectionView { grid }
#endif
}

/// Takes the first click, opens a file on a double click and has a menu on a right click.
private final class NotchShelfPileGrid: NSCollectionView {
    var open: (IndexPath) -> Void = { _ in }
    var remove: () -> Void = {}
    var menuForFile: (IndexPath) -> NSMenu? = { _ in nil }
    var widthChanged: (CGFloat) -> Void = { _ in }

    override func setFrameSize(_ size: NSSize) {
        if size.width != frame.width { widthChanged(size.width) }
        super.setFrameSize(size)
    }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    private func path(of event: NSEvent) -> IndexPath? { indexPathForItem(at: convert(event.locationInWindow, from: nil)) }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2, let path = path(of: event) { open(path) }
    }

    override func menu(for event: NSEvent) -> NSMenu? { path(of: event).flatMap(menuForFile) }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76, 49: // Return, Enter and Space.
            if selectionIndexPaths.count == 1, let path = selectionIndexPaths.first { open(path) }
        case 51, 117: // Delete, both ways.
            remove()
        default:
            super.keyDown(with: event)
        }
    }
}

/// One file in the grid: its picture and its name.
final class NotchShelfPileCell: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("pileFile")

    private final class Body: NSView {
        override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
        // The picture and the name are no targets of their own, so the first click reaches the grid.
        override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    }

    private(set) var url: URL?
    private(set) var hasPicture = false

    override func loadView() {
        let body = Body()
        body.wantsLayer = true
        body.layer?.cornerRadius = NotchPopoverStyle.rowCornerRadius
        body.layer?.cornerCurve = .continuous

        let picture = NSImageView()
        picture.imageScaling = .scaleProportionallyUpOrDown
        let name = NSTextField(labelWithString: "")
        name.font = NotchPopoverStyle.hintFont
        name.textColor = NotchPopoverStyle.primaryText
        name.alignment = .center
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for part in [picture, name] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            body.addSubview(part)
        }
        picture.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        picture.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        NSLayoutConstraint.activate([
            picture.topAnchor.constraint(equalTo: body.topAnchor, constant: 6),
            picture.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 6),
            picture.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -6),
            picture.heightAnchor.constraint(equalToConstant: 50),
            name.topAnchor.constraint(equalTo: picture.bottomAnchor, constant: 5),
            name.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 2),
            name.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -2),
        ])
        (imageView, textField, view) = (picture, name, body)
    }

    func show(_ file: NotchShelfItem) {
        _ = view
        url = file.fileURL
        hasPicture = false
        textField?.stringValue = file.displayName
        view.toolTip = file.displayName
        // The file's icon until its picture is ready.
        let icon = file.icon.copy() as? NSImage
        icon?.size = NSSize(width: 48, height: 48)
        imageView?.image = icon
        loadPicture()
    }

    func loadPicture() {
        guard !hasPicture, let url, let picture = NotchShelfThumbnails.shared.image(for: url, droppable: true) else { return }
        imageView?.image = picture
        hasPicture = true
    }

    override var isSelected: Bool { didSet { restyle() } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { restyle() } }

    /// Lit while selected, also while a rubber band is on its way over it.
    private func restyle() {
        let lit = highlightState == .forSelection || isSelected && highlightState != .forDeselection
        NotchPopoverMotion.ease(view, "backgroundColor", to: (lit ? NotchPopoverStyle.selectedFill : .clear).cgColor, NotchMotion.hover)
        view.layer?.borderWidth = lit ? 1 : 0
        view.layer?.borderColor = NotchPopoverStyle.selectedStroke.cgColor
    }
}
