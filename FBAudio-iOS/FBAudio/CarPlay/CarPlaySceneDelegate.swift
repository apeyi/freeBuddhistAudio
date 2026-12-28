import CarPlay
import Combine
import UIKit

/// The app on a car's screen. Named in `project.yml` (UIApplicationSceneManifest); needs the
/// CarPlay audio entitlement.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var menu: CarPlayMenu?

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        menu = CarPlayMenu(interfaceController)
        menu?.start()
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        menu = nil // playback carries on, on the phone
    }
}

/// Recently listened · Downloads · Sangharakshita (series, then talks) · Latest, the same as
/// Android Auto. The first three work without a connection as far as the phone has them.
@MainActor
final class CarPlayMenu: NSObject, CPInterfaceControllerDelegate {
    private let interface: CPInterfaceController
    private let player = AudioPlayer.shared
    private var observers: Set<AnyCancellable> = []
    private var latestLoaded = false

    private let recent = CarPlayMenu.list("Recent", image: "clock",
                                          empty: "Nothing here yet", hint: "Talks you listen to appear here.")
    private let downloads = CarPlayMenu.list("Downloads", image: "arrow.down.circle",
                                             empty: "No downloads yet", hint: "Download talks on your iPhone to play them anywhere.")
    private let sangharakshita = CarPlayMenu.list("Sangharakshita", image: "person",
                                                  empty: "No series found", hint: "")
    private let latest = CarPlayMenu.list("Latest", image: "sparkles", empty: "Loading", hint: "")

    init(_ interface: CPInterfaceController) {
        self.interface = interface
        super.init()
    }

    func start() {
        interface.delegate = self
        sangharakshita.updateSections([section(SharedDataLoader.sangharakshitaSeries.map(seriesItem))])
        interface.setRootTemplate(CPTabBarTemplate(templates: [recent, downloads, sangharakshita, latest]),
                                  animated: false, completion: nil)

        // @Published sends before the value is stored: look at it on the next turn.
        player.$currentTalk.map { $0?.catNum }.removeDuplicates()
            .combineLatest(player.$playedThisSession.removeDuplicates())
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.showRecent()
                self?.markPlaying()
            }
            .store(in: &observers)
        player.$playbackSpeed.removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.showSpeedButton($0) }
            .store(in: &observers)
        DownloadManager.shared.$downloads
            .map { CarPlayRules.downloads(Array($0.values)) }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] rows in self?.show(rows, in: self?.downloads) }
            .store(in: &observers)
        loadLatest()
    }

    /// Our own button: CarPlay's CPNowPlayingPlaybackRateButton read "0×", playing or paused.
    private func showSpeedButton(_ speed: Float) {
        let button = CPNowPlayingImageButton(image: Self.picture(ofSpeed: speed)) { [weak self] _ in
            guard let self else { return }
            self.player.setPlaybackSpeed(CarPlayRules.nextSpeed(after: self.player.playbackSpeed))
        }
        CPNowPlayingTemplate.shared.updateNowPlayingButtons([button])
    }

    /// The speed as a picture. The button is a small square (20 x 20 points), so the digits are
    /// narrow and as large as fits, and "×" is only there when there is room ("1×", "2×").
    private static func picture(ofSpeed speed: Float) -> UIImage {
        let label = PlayerScreen.speedLabel(speed)
        let shown = label.count > 2 ? String(label.dropLast()) : label
        let size = CPNowPlayingButtonMaximumImageSize
        var fontSize = size.height * 1.1
        func text() -> NSAttributedString {
            NSAttributedString(string: shown, attributes: [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .heavy, width: .compressed),
            ])
        }
        while text().size().width > size.width, fontSize > 6 { fontSize -= 0.5 }
        let drawn = text(), box = drawn.size()
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            drawn.draw(at: CGPoint(x: (size.width - box.width) / 2, y: (size.height - box.height) / 2))
        }
        image.accessibilityLabel = "Playback speed \(label)"
        return image.withRenderingMode(.alwaysTemplate)
    }

    // MARK: - Lists

    private static func list(_ title: String, image: String, empty: String, hint: String) -> CPListTemplate {
        let template = CPListTemplate(title: title, sections: [])
        template.tabTitle = title
        template.tabImage = UIImage(systemName: image)
        template.emptyViewTitleVariants = [empty]
        template.emptyViewSubtitleVariants = hint.isEmpty ? [] : [hint]
        return template
    }

    /// Cars limit how long a list may be.
    private func section(_ items: [CPListItem]) -> CPListSection {
        CPListSection(items: Array(items.prefix(Int(CPListTemplate.maximumItemCount))))
    }

    private func show(_ rows: [CarPlayRules.Row], in template: CPListTemplate?) {
        template?.updateSections(rows.isEmpty ? [] : [section(rows.map(talkItem))])
    }

    private func showRecent() {
        show(CarPlayRules.recent(PersistenceManager.shared.getRecentlyListened()), in: recent)
    }

    private func loadLatest() {
        guard !latestLoaded else { return }
        latest.emptyViewTitleVariants = ["Loading"]
        Task {
            let rows = await talks(in: .apiCollection("latest", title: "Latest"))
            latestLoaded = !rows.isEmpty
            if rows.isEmpty { latest.emptyViewTitleVariants = [Self.noConnection] }
            show(rows, in: latest)
        }
    }

    private static let noConnection = "Couldn't load the talks. Check your connection."

    private func talks(in source: ContentSource) async -> [CarPlayRules.Row] {
        let page = try? await ContentRepository.shared.getPage(source, page: 1)
        return CarPlayRules.talks(page?.items ?? [])
    }

    private func seriesItem(_ series: SharedDataLoader.SangSeries) -> CPListItem {
        let item = CPListItem(text: series.title, detailText: nil)
        item.accessoryType = .disclosureIndicator
        item.handler = { [weak self] _, done in
            Task { @MainActor in
                await self?.open(series)
                done()
            }
        }
        return item
    }

    private func open(_ series: SharedDataLoader.SangSeries) async {
        let rows = await talks(in: .seriesByCatNum(series.id))
        guard !rows.isEmpty else { return complain(Self.noConnection) }
        let template = CPListTemplate(title: series.title, sections: [section(rows.map(talkItem))])
        interface.pushTemplate(template, animated: true, completion: nil)
    }

    private func talkItem(_ row: CarPlayRules.Row) -> CPListItem {
        let item = CPListItem(text: row.title, detailText: row.subtitle)
        item.userInfo = row.catNum
        item.isPlaying = player.activeCatNum == row.catNum
        item.handler = { [weak self] _, done in
            Task { @MainActor in
                await self?.play(row.catNum)
                done()
            }
        }
        Task { [weak item] in
            if let image = await CarPlayArtwork.image(row.imageUrl) { item?.setImage(image) }
        }
        return item
    }

    /// The playing mark on every list that is open.
    private func markPlaying() {
        let tabs = [recent, downloads, latest]
        for template in tabs + interface.templates.compactMap({ $0 as? CPListTemplate }) {
            for item in template.sections.flatMap(\.items).compactMap({ $0 as? CPListItem }) {
                guard let catNum = item.userInfo as? String else { continue }
                item.isPlaying = player.activeCatNum == catNum
            }
        }
    }

    // MARK: - Playing

    private func play(_ catNum: String) async {
        if player.activeCatNum == catNum {
            player.play()
        } else if let talk = await TalkRepository.shared.getTalkDetailForPlayback(catNum) {
            // "Playing from CarPlay" on the phone; its own section is put back for the next tap there.
            let section = player.section
            player.section = ("CarPlay", nil)
            player.playTalk(talk)
            player.section = section
        } else {
            return complain("Couldn't play this talk. Check your connection.")
        }
        if interface.topTemplate !== CPNowPlayingTemplate.shared {
            interface.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
        }
    }

    private func complain(_ message: String) {
        let ok = CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in
            self?.interface.dismissTemplate(animated: true, completion: nil)
        }
        interface.presentTemplate(CPAlertTemplate(titleVariants: [message], actions: [ok]), animated: true, completion: nil)
    }

    // MARK: - CPInterfaceControllerDelegate

    nonisolated func templateWillAppear(_ template: CPTemplate, animated: Bool) {
        Task { @MainActor in
            if template === self.latest { self.loadLatest() }
            if template === self.recent { self.showRecent() }
        }
    }
}

/// Small pictures for the list rows.
enum CarPlayArtwork {
    private static let cache = NSCache<NSString, UIImage>()

    @MainActor
    static func image(_ address: String) async -> UIImage? {
        if let known = cache.object(forKey: address as NSString) { return known }
        // The app's own loader: pictures stored as a circle are cropped inside it, as everywhere else.
        guard let full = await ArtworkLoader.shared.image(for: address, aspect: 1) else { return nil }
        let size = CPListItem.maximumImageSize
        guard let small = await full.byPreparingThumbnail(ofSize: fill(full.size, size)) else { return nil }
        // Square, from the middle.
        let square = UIGraphicsImageRenderer(size: size).image { _ in
            small.draw(at: CGPoint(x: (size.width - small.size.width) / 2, y: (size.height - small.size.height) / 2))
        }
        cache.setObject(square, forKey: address as NSString)
        return square
    }

    /// The size at which a picture just covers `target`.
    static func fill(_ picture: CGSize, _ target: CGSize) -> CGSize {
        guard picture.width > 0, picture.height > 0 else { return target }
        let scale = max(target.width / picture.width, target.height / picture.height)
        return CGSize(width: picture.width * scale, height: picture.height * scale)
    }
}
