//
//  OpenMeteoWeatherBarItem.swift
//  MTMR
//

import Cocoa
import CoreLocation

/// What macOS allows the weather to know about where this Mac is.
enum WeatherLocationAccess { case off, denied, notAsked, allowed }

/// A Weather widget's units: "metric", "imperial", or "auto", which follows the Mac.
enum WeatherUnits {
    static let auto = "auto"

    /// The Temperature picked in Language & Region, or else what the Mac's region uses.
    static func macUsesFahrenheit(chosen: String? = UserDefaults.standard.string(forKey: "AppleTemperatureUnit"),
                                  locale: Locale = .autoupdatingCurrent) -> Bool {
        if let chosen { return chosen == "Fahrenheit" }
        let formatter = MeasurementFormatter()
        formatter.locale = locale
        return formatter.string(from: Measurement(value: 0, unit: UnitTemperature.celsius)).contains("F")
    }

    /// Anything unknown is Celsius, as it has always been.
    static func fahrenheit(_ units: String, mac: () -> Bool) -> Bool {
        switch units.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "imperial": return true
        case auto: return mac()
        default: return false
        }
    }
}

/// Everything the weather widget reaches outside Brim for. The self-test replaces it,
/// so a check never goes online, asks for the location or takes the keyboard.
struct WeatherEnvironment {
    /// The Mac's own temperature setting, read each time so that a change is seen at the next reading.
    var fahrenheit: () -> Bool = { WeatherUnits.macUsesFahrenheit() }
    /// Calls back with nil when the service can't be reached. Returns how to cancel.
    var load: (URL, @escaping (Data?) -> Void) -> (() -> Void) = { url, done in
        let task = URLSession.shared.dataTask(with: url) { data, response, error in
            let ok = error == nil && (response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } == true
            DispatchQueue.main.async { done(ok ? data : nil) }
        }
        task.resume()
        return { task.cancel() }
    }
    var access: (CLLocationManager) -> WeatherLocationAccess = { manager in
        guard CLLocationManager.locationServicesEnabled() else { return .off }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorized: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }
    var askForAccess: (CLLocationManager) -> Void = { $0.requestWhenInUseAuthorization(); $0.requestLocation() }
    var locate: (CLLocationManager) -> Void = { $0.requestLocation() }
    var openLocationSettings: () -> Void = {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }
    var openBrim: () -> Void = { DesignerWindowController.shared.showWindow() }
    /// The notch has room for a popover with a text field. The Touch Bar doesn't.
    var canType: (NSView) -> Bool = { $0.window is StudioSimulator }
    var takeKeyboard: (NSWindow?) -> Void = { window in
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKey()
    }
    var present: (NSPopover, NSView) -> Void = { $0.show(relativeTo: $1.bounds, of: $1, preferredEdge: .minY) }
    var dismiss: (NSPopover) -> Void = { $0.performClose(nil) }
    var makePopover: () -> NSPopover = { NotchPopover() }
    /// Runs something after a pause. Returns how to cancel it.
    var after: (TimeInterval, @escaping () -> Void) -> (() -> Void) = { delay, work in
        let pending = DispatchWorkItem(block: work)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: pending)
        return { pending.cancel() }
    }
    var now: () -> Date = { Date() }
    /// Whether the widget can be seen. Nothing looks for this Mac again while it can't.
    var visible: () -> Bool = { BrimActivityGate.shared.shouldPoll() }
    /// Says whether hours are told on a 12 or a 24-hour clock.
    var locale: () -> Locale = { .autoupdatingCurrent }
    /// The town at a location, or nil when it can't be told. Returns how to cancel.
    var placeName: (CLLocation, @escaping (String?) -> Void) -> (() -> Void) = { location, done in
        let geocoder = CLGeocoder()
        geocoder.reverseGeocodeLocation(location) { found, _ in
            let place = found?.first
            DispatchQueue.main.async { done(place?.locality ?? place?.subAdministrativeArea ?? place?.administrativeArea) }
        }
        return { geocoder.cancelGeocode() }
    }
}

/// A place the city search knows.
struct WeatherPlace {
    /// The most a widget's saved city can hold.
    static let maxSavedLength = 80

    let name: String
    let region: String
    let country: String
    let latitude: Double
    let longitude: Double

    init?(_ result: [String: Any]) {
        func text(_ key: String) -> String {
            (result[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        guard let latitude = result["latitude"] as? Double, let longitude = result["longitude"] as? Double else { return nil }
        name = text("name")
        region = text("admin1")
        country = text("country")
        self.latitude = latitude
        self.longitude = longitude
    }

    /// "City, Region, Country", leaving out what is missing or would be said twice.
    var title: String {
        [name, region, country].reduce(into: [String]()) { parts, part in
            if !part.isEmpty, part != parts.last { parts.append(part) }
        }.joined(separator: ", ")
    }

    /// What the widget saves as its city. It finds this place again.
    var savedName: String {
        let choices = [title, [name, country].filter { !$0.isEmpty }.joined(separator: ", ")]
        return choices.first { $0.count <= Self.maxSavedLength } ?? String(name.prefix(Self.maxSavedLength))
    }

    var canBeSaved: Bool { !name.isEmpty && !LaunchSession.containsForbiddenTextCharacters(savedName) }

    func isNamed(_ city: String) -> Bool {
        savedName.compare(city, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}

/// A city saved from the notch, kept so an open editor's older copy can't undo it.
struct WeatherCityEdit {
    let revision: Int
    let profile: String
    /// Which weather widget of that profile, counting in reading order.
    let index: Int
    let previous: String
    let city: String
    var json: [String: Any] { ["revision": revision, "profile": profile, "index": index, "previous": previous, "city": city] }
}

extension StudioStore {
    private static func savedCity(_ item: [String: Any]) -> String {
        (item["city"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Visits every weather widget Brim would load, submenus included, in reading order.
    private func mappingWeather(_ items: [[String: Any]], _ index: inout Int,
                                _ change: (Int, inout [String: Any]) -> Void) -> [[String: Any]] {
        items.map { original in
            guard !safeItems([original]).isEmpty else { return original }
            var item = original
            if item["type"] as? String == "weather" {
                change(index, &item)
                index += 1
            } else if let children = item["items"] as? [[String: Any]] {
                item["items"] = mappingWeather(children, &index, change)
            }
            return item
        }
    }

    private func mappingWeather(_ items: [[String: Any]], _ change: (Int, inout [String: Any]) -> Void) -> [[String: Any]] {
        var index = 0
        return mappingWeather(items, &index, change)
    }

    /// Gives each weather widget of the layout in use an id that leads back to its saved entry.
    func taggingWeather(_ items: [[String: Any]], profile: String) -> [[String: Any]] {
        mappingWeather(items) { index, item in
            if item["studioId"] == nil { item["studioId"] = "weather:\(profile):\(index)" }
        }
    }

    private func weatherPlace(_ slot: String) -> (profile: String, index: Int)? {
        let parts = slot.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts[0] == "weather", let index = Int(parts[parts.count - 1]) else { return nil }
        return (parts[1..<(parts.count - 1)].joined(separator: ":"), index)
    }

    /// What is saved, or for someone who has saved nothing yet, the Everyday layout they are looking at.
    private var profilesOrStarting: [String: [String: Any]]? {
        if let saved = workspace["profiles"] as? [String: [String: Any]] { return saved }
        guard StartingLayout.usesEveryday else { return nil }
        return ["default": ["id": "default", "name": "Default", "enabled": true, "items": StartingLayout.items]]
    }

    /// The city saved for that widget, "" when it follows the Mac's location, nil when it isn't saved.
    func weatherCity(slot: String) -> String? {
        guard let place = weatherPlace(slot), let profiles = profilesOrStarting,
              let items = profiles[place.profile]?["items"] as? [[String: Any]] else { return nil }
        var city: String?
        _ = mappingWeather(items) { index, item in
            if index == place.index { city = Self.savedCity(item) }
        }
        return city
    }

    /// Saves one widget's city and leaves the rest of the layout, and what is on screen, as it is.
    func setWeatherCity(_ city: String, slot: String) throws {
        let failure = NSError(domain: "Studio", code: 15, userInfo: [NSLocalizedDescriptionKey: "Couldn’t save the city."])
        guard workspaceLoadError == nil, let place = weatherPlace(slot),
              var profiles = profilesOrStarting,
              var profile = profiles[place.profile], let items = profile["items"] as? [[String: Any]] else { throw failure }
        var previous: String?
        profile["items"] = mappingWeather(items) { index, item in
            guard index == place.index else { return }
            previous = Self.savedCity(item)
            if city.isEmpty { item.removeValue(forKey: "city") } else { item["city"] = city }
        }
        guard let previous else { throw failure }
        guard previous != city else { return }
        profiles[place.profile] = profile
        var updated = workspace
        // The first thing set up in a starting layout saves it.
        updated["version"] = 1
        updated["profiles"] = profiles
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoded = try JSONSerialization.data(withJSONObject: updated, options: [.prettyPrinted, .sortedKeys])
        try Self.preserveWorkspaceBeforeReplacement(file: file, directory: directory)
        try encoded.write(to: file, options: .atomic)
        workspace = updated
        weatherCityEdits.append(WeatherCityEdit(revision: weatherCityEdits.count + 1, profile: place.profile,
                                                index: place.index, previous: previous, city: city))
    }

    /// An editor saving a copy older than a city chosen on the notch keeps that city,
    /// unless the city was changed in the editor too.
    func keepingWeatherCities(in data: [String: Any], seen: Int) -> [String: Any] {
        guard var profiles = data["profiles"] as? [String: [String: Any]] else { return data }
        for edit in weatherCityEdits where edit.revision > seen {
            guard var profile = profiles[edit.profile], let items = profile["items"] as? [[String: Any]] else { continue }
            profile["items"] = mappingWeather(items) { index, item in
                guard index == edit.index, Self.savedCity(item) == edit.previous else { return }
                if edit.city.isEmpty { item.removeValue(forKey: "city") } else { item["city"] = edit.city }
            }
            profiles[edit.profile] = profile
        }
        var result = data
        result["profiles"] = profiles
        return result
    }
}

final class OpenMeteoWeatherBarItem: CustomButtonTouchBarItem, CLLocationManagerDelegate, NSPopoverDelegate {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        if image != nil { readout.image = image }
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        readout.kind = text.contains(where: \.isNumber) ? .value(text) : .action
        if case .action = readout.kind, !text.isEmpty { readout.name = text }
        readout.detail = view.toolTip
        // The sky, or else where. "Weather" would only repeat the symbol.
        let place = cachedCoordinate?.label
        readout.note = hasReading ? condition ?? (place == Self.locationName(nil) ? nil : place) : nil
        return readout
    }

    private var condition: String?

    static func condition(forWMOCode code: Int?) -> String? {
        switch code ?? -1 {
        case 0: return "Clear"
        case 1: return "Mostly Clear"
        case 2: return "Partly Cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Fog"
        case 51...57: return "Drizzle"
        case 61...65: return "Rain"
        case 66, 67: return "Freezing Rain"
        case 71...77: return "Snow"
        case 80...82: return "Showers"
        case 85, 86: return "Snow Showers"
        case 95...99: return "Thunderstorm"
        default: return nil
        }
    }

    static var environment = WeatherEnvironment()
    /// True while the city popover is up. Its text field makes Brim the front app, which must
    /// not swap the layout underneath it.
    private(set) static var isEnteringCity = false

    /// Where this Mac was last found and what that place is called, shared by the widgets and
    /// Brim's settings, so it is only looked up again after a real move.
    private(set) static var macPlace: (location: CLLocation, name: String?)?
    /// The latest fix any of them had, so that one does for all of them.
    private(set) static var lastFix: (location: CLLocation, time: Date)?
    /// Nearer than this is the same place.
    private static let sameSpot: CLLocationDistance = 2000
    static func locationName(_ name: String?) -> String { name ?? "Current Location" }

    static func noteFix(_ location: CLLocation) { lastFix = (location, environment.now()) }

    /// A name being looked up, and everyone waiting for it.
    private final class Naming {
        let location: CLLocation
        var waiting: [Int: (String?) -> Void] = [:]
        var cancel: () -> Void = {}
        private var count = 0
        init(_ location: CLLocation) { self.location = location }

        /// Returns how to stop waiting. The last one to stop cancels the lookup.
        func add(_ done: @escaping (String?) -> Void) -> (() -> Void) {
            count += 1
            let number = count
            waiting[number] = done
            return { [weak self] in
                guard let self, self.waiting.removeValue(forKey: number) != nil, self.waiting.isEmpty else { return }
                if OpenMeteoWeatherBarItem.naming === self { OpenMeteoWeatherBarItem.naming = nil }
                self.cancel()
            }
        }
    }
    private static var naming: Naming?
#if STUDIO_SELF_TEST
    static func checksForgetPlace() {
        macPlace = nil
        lastFix = nil
        naming = nil
        WeatherPlaceRequest.shared.checksForget()
    }
#endif

    static func namePlace(_ location: CLLocation, _ done: @escaping (String?) -> Void) -> (() -> Void) {
        if let known = macPlace, let name = known.name, location.distance(from: known.location) < sameSpot {
            done(name)
            return {}
        }
        if let naming, location.distance(from: naming.location) < sameSpot { return naming.add(done) }
        let new = Naming(location)
        naming = new
        macPlace = (location, nil)
        let stop = new.add(done)
        new.cancel = environment.placeName(location) { name in
            if macPlace?.location === location { macPlace?.name = name }
            if naming === new { naming = nil }
            let waiting = new.waiting
            new.waiting = [:]
            waiting.sorted { $0.key < $1.key }.forEach { $0.value(name) }
        }
        return stop
    }

    private static let minimumRefreshInterval: TimeInterval = 300
    private static let defaultIconName = "cloud.fill"

    private(set) var cityQuery: String?
    private let units: String
    /// The scale the newest request asked for, which its answer is in.
    private var requestedFahrenheit = false
    private let refreshInterval: TimeInterval
    private let store: StudioStore
    private let slot: String?

    private var cachedCoordinate: (latitude: Double, longitude: Double, label: String)?
    private var locationManager: CLLocationManager?
    private var refreshTimer: Timer?
    private var cancelGeocode: (() -> Void)?
    private var cancelWeather: (() -> Void)?
    private var cancelLookup: (() -> Void)?
    private var activityObserver: NSObjectProtocol?
    private var lastRefresh = Date.distantPast
    private var isAwaitingLocation = false
    private var isAwaitingPermission = false
    private var cityNotFound = false
    private var hasReading = false
    /// Only the newest lookup and the newest reading are listened to.
    private var lookupNumber = 0
    private var readingNumber = 0
    private var geocodeNumber = 0
    /// Goes up whenever the widget is given a place, so a fix asked for earlier is dropped.
    private var placeNumber = 0
    private var cancelNaming: (() -> Void)?
    private var forecast: WeatherForecast?
    private var forecastDate = Date.distantPast
    /// Why the latest reading didn't arrive.
    private var failure: String?

    /// One pop-up at a time: the city field or the forecast.
    private(set) var popover: NSPopover?
    private(set) var cityView: WeatherCityViewController?
    private(set) var forecastView: WeatherForecastViewController?

    init(
        identifier: NSTouchBarItem.Identifier,
        city: String? = nil,
        units: String = "metric",
        refreshInterval: TimeInterval = 900,
        slot: String? = nil,
        store: StudioStore = .shared
    ) {
        // A rebuilt bar can hold an older definition, so the saved city wins.
        cityQuery = Self.validCity(slot.flatMap { store.weatherCity(slot: $0) } ?? city)
        self.slot = slot
        self.store = store

        self.units = units
        self.refreshInterval = max(Self.minimumRefreshInterval, refreshInterval)

        let initialTitle = cityQuery == nil ? "Weather" : "—"
        super.init(identifier: identifier, title: initialTitle)

        image = Self.symbolImage(named: Self.defaultIconName)
        view.setAccessibilityLabel("Weather")
        view.toolTip = cityQuery.map { "Weather for \($0)" } ?? "Click to set a city or use your location"
        actions.append(ItemAction(trigger: .singleTap) { [weak self] in self?.clicked() })
        actions.append(ItemAction(trigger: .longTap) { [weak self] in self?.held() })

        startUpdates()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        refreshTimer?.invalidate()
        cancelGeocode?()
        cancelWeather?()
        cancelLookup?()
        cancelNaming?()
        if let activityObserver { NotificationCenter.default.removeObserver(activityObserver) }
        locationManager?.delegate = nil
        locationManager?.stopUpdatingLocation()
        if isAwaitingPermission { NotchApprovalHold.end() }
        if let popover {
            if cityView != nil { Self.isEnteringCity = false }
            NotchPopoverRegistry.shared.unregister(popover)
            popover.delegate = nil
            popover.close()
        }
    }

    static func validCity(_ city: String?) -> String? {
        guard let trimmed = city?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty,
              trimmed.count <= WeatherPlace.maxSavedLength, !LaunchSession.containsForbiddenTextCharacters(trimmed) else { return nil }
        return trimmed
    }

    // MARK: - Updating

    private func startUpdates() {
        scheduleRefreshTimer()
        // A closed notch shows nothing, so the reading waits until it opens.
        activityObserver = NotificationCenter.default.addObserver(forName: BrimActivityGate.didBecomeActiveNotification,
                                                                  object: nil, queue: .main) { [weak self] _ in
            guard let self, self.isInOtherScale || Self.environment.now().timeIntervalSince(self.lastRefresh) >= self.refreshInterval else { return }
            self.refreshWeather()
        }
        if cityQuery != nil {
            refreshWeather()
        } else {
            configureLocationServices()
        }
    }

    private var wantsFahrenheit: Bool { WeatherUnits.fahrenheit(units, mac: Self.environment.fahrenheit) }
    /// The scale of the reading on show, which stays until another arrives.
    private var isFahrenheit: Bool { forecast?.isFahrenheit ?? wantsFahrenheit }
    /// The Mac's setting has changed since the reading was taken.
    private var isInOtherScale: Bool { forecast.map { $0.isFahrenheit != wantsFahrenheit } ?? false }

    private func scheduleRefreshTimer() {
        let timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            self?.timerFired()
        }
        timer.tolerance = min(60, refreshInterval * 0.1)
        refreshTimer = timer
    }

    func timerFired() {
        guard Self.environment.visible() else { return }
        refreshWeather()
    }

    private func manager() -> CLLocationManager {
        if let locationManager { return locationManager }
        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        locationManager = manager
        return manager
    }

    private var access: WeatherLocationAccess { Self.environment.access(manager()) }

    private func configureLocationServices() {
        if access == .allowed { locate() } else { showLocationUnavailable() }
    }

    private func locate() {
        guard !isAwaitingLocation else { return }
        isAwaitingLocation = true
        lastRefresh = Self.environment.now()
        Self.environment.locate(manager())
    }

    private func showLocationUnavailable() {
        hasReading = false
        image = Self.symbolImage(named: Self.defaultIconName)
        title = "Set city"
        view.toolTip = "Click to set a city or use your location"
        view.setAccessibilityLabel("Weather: set city")
    }

    private func refreshWeather() {
        if cachedCoordinate != nil {
            if cityQuery == nil { refreshThisMac() } else { fetchCachedPlace() }
        } else if let cityQuery {
            lookUpSavedCity(cityQuery)
        } else if access == .allowed {
            locate()
        } else {
            showLocationUnavailable()
        }
    }

    private func fetchCachedPlace() {
        guard let coordinate = cachedCoordinate else { return }
        fetchWeather(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    /// The Mac may have moved since it was last found, so an old fix is taken again first. The old
    /// reading stays up until there is another to put in its place. Nothing here asks for access.
    private func refreshThisMac() {
        let time = Self.environment.now()
        guard access == .allowed, Self.environment.visible(),
              Self.lastFix.map({ time.timeIntervalSince($0.time) >= refreshInterval }) ?? true else { return fetchFollowedPlace() }
        lastRefresh = time
        let number = placeNumber
        WeatherPlaceRequest.shared.findAgain(for: self) { [weak self] _ in
            guard let self, number == self.placeNumber, self.cityQuery == nil else { return }
            // A fix that failed leaves the last known place.
            self.fetchFollowedPlace()
        }
    }

    private func fetchFollowedPlace() {
        guard let coordinate = cachedCoordinate, let fix = Self.lastFix?.location, access == .allowed,
              fix.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) >= Self.sameSpot else {
            return fetchCachedPlace()
        }
        move(to: fix)
    }

    /// The new place's name and weather arrive separately and are shown together. Until both are
    /// here, or if the weather never is, the old place keeps its own.
    private func move(to location: CLLocation) {
        let at = location.coordinate
        var name: String??
        var reading: WeatherForecast?
        var number = 0
        let showBoth = { [weak self] in
            guard let self, number == self.readingNumber, self.cityQuery == nil, let name, let reading else { return }
            self.cachedCoordinate = (at.latitude, at.longitude, Self.locationName(name))
            self.show(reading)
            self.noteReadoutChanged()
        }
        requestWeather(latitude: at.latitude, longitude: at.longitude) { [weak self] data in
            guard let self else { return }
            reading = self.read(data)
            showBoth()
        }
        number = readingNumber
        cancelNaming?()
        cancelNaming = Self.namePlace(location) { [weak self] found in
            guard self != nil else { return }
            name = .some(found)
            showBoth()
        }
    }

    private enum Lookup {
        case found(latitude: Double, longitude: Double, label: String)
        case notFound, unreachable
    }

    /// Calls back with nil when the service can't be reached.
    private static func search(_ text: String, count: Int,
                               _ done: @escaping ([WeatherPlace]?) -> Void) -> (() -> Void) {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        components?.queryItems = [URLQueryItem(name: "name", value: text),
                                  URLQueryItem(name: "count", value: String(count)),
                                  URLQueryItem(name: "language", value: "en")]
        guard let url = components?.url else { done([]); return {} }
        return environment.load(url) { data in
            guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return done(nil)
            }
            done((json["results"] as? [[String: Any]] ?? []).compactMap(WeatherPlace.init))
        }
    }

    /// The place a typed or saved city means. A plain name is the service's first answer.
    /// "City, Region, Country" is looked for under its first part, so it stays the place
    /// that was picked. Anything else with a comma goes to the service as written.
    private static func geocode(_ city: String, _ done: @escaping (Lookup) -> Void) -> (() -> Void) {
        var cancel: () -> Void = {}
        func asWritten() {
            cancel = search(city, count: 1) { places in
                guard let places else { return done(.unreachable) }
                guard let place = places.first else { return done(.notFound) }
                done(.found(latitude: place.latitude, longitude: place.longitude,
                            label: place.name.isEmpty ? city : place.name))
            }
        }
        let name = city.prefix { $0 != "," }.trimmingCharacters(in: .whitespaces)
        if name.isEmpty || name == city {
            asWritten()
        } else {
            cancel = search(name, count: 100) { places in
                guard let places else { return done(.unreachable) }
                guard let place = places.first(where: { $0.isNamed(city) }) else { return asWritten() }
                done(.found(latitude: place.latitude, longitude: place.longitude, label: place.name))
            }
        }
        return { cancel() }
    }

    /// Up to five places for what has been typed so far, none of them listed twice.
    static func suggestions(_ text: String,
                                    _ done: @escaping ([WeatherPlace]?) -> Void) -> (() -> Void) {
        search(text, count: 5) { places in
            done(places?.filter(\.canBeSaved).reduce(into: [WeatherPlace]()) { kept, place in
                if !kept.contains(where: { $0.isNamed(place.savedName) }) { kept.append(place) }
            })
        }
    }

    private func lookUpSavedCity(_ city: String) {
        lastRefresh = Self.environment.now()
        stopGeocoding()
        let number = geocodeNumber
        cancelGeocode = Self.geocode(city) { [weak self] result in
            // A cancelled search answers too, and is not to be believed.
            guard let self, number == self.geocodeNumber, self.cityQuery == city else { return }
            guard case let .found(latitude, longitude, label) = result else {
                if case .notFound = result { self.cityNotFound = true }
                if !self.hasReading {
                    self.title = "Weather"
                    self.view.toolTip = self.cityNotFound ? "Couldn’t find \(city). Click to choose another." : "Couldn’t reach the weather service."
                }
                self.failure = self.cityNotFound ? "Couldn’t find “\(city)”." : "Couldn’t reach the weather service."
                self.updateForecast()
                return
            }
            self.cityNotFound = false
            self.cachedCoordinate = (latitude, longitude, label)
            self.fetchWeather(latitude: latitude, longitude: longitude)
        }
    }

    private func stopGeocoding() {
        geocodeNumber += 1
        cancelGeocode?()
    }

    private func fetchWeather(latitude: Double, longitude: Double, then done: ((Bool) -> Void)? = nil) {
        requestWeather(latitude: latitude, longitude: longitude) { [weak self] data in
            guard let self else { return }
            guard let reading = self.read(data) else {
                done?(false)
                return
            }
            self.show(reading)
            done?(true)
        }
    }

    /// Only the newest request is answered.
    private func requestWeather(latitude: Double, longitude: Double, _ done: @escaping (Data?) -> Void) {
        let fahrenheit = wantsFahrenheit
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(latitude)),
            URLQueryItem(name: "longitude", value: String(longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
            // For the pop-up, asked for in the same request.
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "2")
        ]
        guard let url = components?.url else { return }

        lastRefresh = Self.environment.now()
        requestedFahrenheit = fahrenheit
        readingNumber += 1
        let number = readingNumber
        cancelWeather?()
        cancelWeather = Self.environment.load(url) { [weak self] data in
            guard let self, number == self.readingNumber else { return }
            done(data)
        }
    }

    /// The reading in an answer, or nil after saying why there isn't one.
    private func read(_ data: Data?) -> WeatherForecast? {
        if let data, var reading = WeatherForecast(data) {
            reading.isFahrenheit = requestedFahrenheit
            return reading
        }
        failure = data == nil ? "Couldn’t reach the weather service." : "Couldn’t get the weather."
        updateForecast()
        return nil
    }

    private func show(_ reading: WeatherForecast) {
        forecast = reading
        forecastDate = Self.environment.now()
        failure = nil
        hasReading = true
        condition = Self.condition(forWMOCode: reading.code)
        image = Self.symbolImage(named: Self.symbolName(forWMOCode: reading.code, night: reading.isNight))
        title = degrees(reading.temperature) + unitLetter
        showPlaceAndReading()
        updateForecast()
    }

    private var placeLabel: String { cachedCoordinate?.label ?? cityQuery ?? "Weather" }

    private func showPlaceAndReading() {
        view.toolTip = "\(placeLabel): \(title)"
        view.setAccessibilityLabel("Weather in \(placeLabel): \(title)")
    }

    private func degrees(_ temperature: Double) -> String { "\(Int(temperature.rounded()))°" }
    private var unitLetter: String { isFahrenheit ? "F" : "C" }

    // MARK: - Location

    func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        isAwaitingLocation = false
        // A city typed in the meantime wins.
        guard cityQuery == nil, let latest = locations.last else { return }
        useLocation(latitude: latest.coordinate.latitude, longitude: latest.coordinate.longitude)
    }

    func useLocation(latitude: Double, longitude: Double) {
        Self.noteFix(CLLocation(latitude: latitude, longitude: longitude))
        placeNumber += 1
        cachedCoordinate = (latitude, longitude, Self.locationName(nil))
        cancelNaming?()
        cancelNaming = Self.namePlace(CLLocation(latitude: latitude, longitude: longitude)) { [weak self] name in
            self?.locationNamed(name, latitude: latitude, longitude: longitude)
        }
        fetchWeather(latitude: latitude, longitude: longitude) { [weak self] shown in
            // The city pop-up has done its job. A forecast that is open stays.
            if shown { if self?.cityView != nil { self?.close() } }
            else { self?.cityView?.show("Couldn’t get the weather. Try again.") }
        }
    }

    private func locationNamed(_ name: String?, latitude: Double, longitude: Double) {
        guard cityQuery == nil, let name, let at = cachedCoordinate, at.latitude == latitude, at.longitude == longitude else { return }
        cachedCoordinate?.label = name
        if hasReading {
            showPlaceAndReading()
            noteReadoutChanged()
        }
        updateForecast()
    }

    func locationManager(_: CLLocationManager, didFailWithError _: Error) {
        isAwaitingLocation = false
        // While macOS is still asking, there is nothing to report yet.
        guard !isAwaitingPermission, cityQuery == nil else { return }
        cityView?.show("Couldn’t find your location. Type a city instead.")
        if !hasReading {
            title = "Weather"
            view.toolTip = "Location unavailable. Click to set a city."
        }
    }

    func locationManagerDidChangeAuthorization(_: CLLocationManager) {
        authorizationChanged()
    }

    func authorizationChanged() {
        let access = self.access
        if isAwaitingPermission {
            guard access != .notAsked else { return }
            isAwaitingPermission = false
            NotchApprovalHold.protectPopover(popover, during: false)
            NotchApprovalHold.end()
            if access == .allowed {
                isAwaitingLocation = false
                followLocation()
            } else {
                cityView?.showLocationButton(access)
                cityView?.show("Location access is off.")
            }
        } else if access == .allowed {
            if cityQuery == nil { refreshWeather() }
        } else if cityQuery == nil && cachedCoordinate == nil && locationManager != nil {
            showLocationUnavailable()
        }
    }

    /// Drops the saved city, so the weather follows this Mac.
    private func followLocation() {
        if let slot, cityQuery != nil {
            do { try store.setWeatherCity("", slot: slot) } catch {
                cityView?.show(error.localizedDescription)
                return
            }
        }
        cityQuery = nil
        cityNotFound = false
        cachedCoordinate = nil
        placeNumber += 1
        forgetReading()
        stopGeocoding()
        cityView?.field.stringValue = ""
        cityView?.closeSuggestions()
        lookupNumber += 1
        cancelLookup?()
        cityView?.show("Finding you…")
        isAwaitingLocation = false
        locate()
    }

    private func locationButtonPressed() {
        switch access {
        case .off, .denied:
            close()
            Self.environment.openLocationSettings()
        case .notAsked:
            guard !isAwaitingPermission else { return }
            isAwaitingPermission = true
            // Keeps the notch and this popover up while macOS asks.
            NotchApprovalHold.begin()
            NotchApprovalHold.protectPopover(popover, during: true)
            cityView?.show("Waiting for permission…")
            isAwaitingLocation = true
            Self.environment.askForAccess(manager())
        case .allowed:
            followLocation()
        }
    }

    // MARK: - Choosing a city

    private var hasOtherJob: Bool { actions.filter { $0.trigger == .singleTap }.count > 1 }

    /// There is a city that wasn't refused, or this Mac has been found.
    private var hasPlace: Bool { cachedCoordinate != nil || cityQuery != nil && !cityNotFound }

    /// A click shows today's forecast, or asks for a place when there is none. A widget given
    /// something else to do keeps it, and holding it sets the city.
    private func clicked() {
        if hasOtherJob && (hasReading || hasPlace) { return }
        guard Self.environment.canType(view) else { return chooseWithoutTyping() }
        if popover != nil { return close() }
        if hasPlace { showForecast() } else { chooseCity() }
    }

    private func held() {
        if actions.filter({ $0.trigger == .longTap }).count > 1 { return }
        chooseCity()
    }

    private func showForecast() {
        guard view.window != nil else { return }
        let content = WeatherForecastViewController()
        content.onRetry = { [weak self] in self?.refetch() }
        content.onClose = { [weak self] in self?.close() }
        _ = content.view
        let popover = makePopover(content)
        content.host = popover
        self.popover = popover
        forecastView = content
        updateForecast()
        Self.environment.present(popover, view)
        // It takes neither the keyboard nor the front from the app in use.
        NotchPopoverRegistry.shared.register(popover, activity: .quickPopover)
        if forecast == nil || isInOtherScale || Self.environment.now().timeIntervalSince(forecastDate) >= Self.minimumRefreshInterval { refetch() }
    }

    private func refetch() {
        failure = nil
        updateForecast()
        refreshWeather()
    }

    private func updateForecast() {
        forecastView?.show(forecastPage())
    }

    private func forecastPage() -> WeatherForecastPage {
        var page = WeatherForecastPage(place: placeLabel, message: failure ?? (forecast == nil ? "Loading…" : nil),
                                       canRetry: failure != nil && !cityNotFound)
        guard let forecast else { return page }
        let time = Self.environment.now(), locale = Self.environment.locale()
        let scale = isFahrenheit ? "Fahrenheit" : "Celsius"
        func spokenDegrees(_ value: Double) -> String { "\(Int(value.rounded())) degrees" }

        let condition = Self.condition(forWMOCode: forecast.code)
        let today = forecast.today(time)
        var spoken = ["Now \(spokenDegrees(forecast.temperature)) \(scale)"] + (condition.map { [$0] } ?? [])
        if let today { spoken.append("high \(spokenDegrees(today.high)), low \(spokenDegrees(today.low))") }
        page.now = .init(symbol: Self.symbolName(forWMOCode: forecast.code, night: forecast.isNight),
                         temperature: degrees(forecast.temperature) + unitLetter, condition: condition,
                         range: today.map { "High \(degrees($0.high))  Low \(degrees($0.low))" },
                         spoken: spoken.joined(separator: ", "))
        page.columns = forecast.ahead(time).map { hour in
            let label = WeatherForecast.hourLabel(hour.time, locale: locale)
            let parts = [label, Self.condition(forWMOCode: hour.code), "\(spokenDegrees(hour.temperature)) \(scale)",
                         hour.rain.map { "\($0)% chance of rain" }]
            return .init(time: label, symbol: Self.symbolName(forWMOCode: hour.code, night: hour.isNight), temperature: degrees(hour.temperature),
                         rain: hour.rain.map { "\($0)%" }, spoken: parts.compactMap { $0 }.joined(separator: ", "))
        }
        return page
    }

    private func forgetReading() {
        readingNumber += 1
        cancelWeather?()
        forecast = nil
        failure = nil
    }

    private func makePopover(_ content: NSViewController) -> NSPopover {
        let popover = Self.environment.makePopover()
        NotchPopoverStyle.dress(popover)
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        popover.contentViewController = content
        return popover
    }

    /// Lets go of the open pop-up so another can take its place.
    private func dropPopover() {
        guard let old = popover else { return }
        forgetPopover()
        Self.environment.dismiss(old)
    }

    private func chooseCity() {
        guard Self.environment.canType(view) else { return chooseWithoutTyping() }
        if cityView != nil { return close() }
        guard view.window != nil else { return }
        dropPopover()

        let content = WeatherCityViewController()
        content.onSubmit = { [weak self] in self?.submit($0) }
        content.onLocation = { [weak self] in self?.locationButtonPressed() }
        content.onClose = { [weak self] in self?.close() }
        content.onPick = { [weak self] in self?.pick($0) }
        content.findPlaces = { Self.suggestions($0, $1) }
        _ = content.view
        content.field.stringValue = cityQuery ?? ""
        content.showLocationButton(access)
        if cityNotFound, let cityQuery { content.show("Couldn’t find “\(cityQuery)”.") }

        let popover = makePopover(content)
        content.host = popover
        content.fit()
        self.popover = popover
        cityView = content
        Self.isEnteringCity = true
        Self.environment.present(popover, view)
        NotchPopoverRegistry.shared.register(popover, activity: .textInput)
        let window = content.view.window
        Self.environment.takeKeyboard(window)
        window?.makeFirstResponder(content.field)
    }

    private func close() {
        if let popover { Self.environment.dismiss(popover) }
    }

    /// The Touch Bar can't take text, so this goes to where it can be done.
    private func chooseWithoutTyping() {
        guard cityQuery == nil, !hasReading else { return Self.environment.openBrim() }
        switch access {
        case .notAsked: Self.environment.askForAccess(manager())
        case .off, .denied: Self.environment.openLocationSettings()
        case .allowed: Self.environment.openBrim()
        }
    }

    private func submit(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { cityView?.show("Type a city name."); return }
        guard let city = Self.validCity(trimmed) else {
            cityView?.show("Use a shorter, plain city name.")
            return
        }
        cityView?.show("Looking up…")
        lookupNumber += 1
        let number = lookupNumber
        cancelLookup?()
        cancelLookup = Self.geocode(city) { [weak self] result in
            guard let self, number == self.lookupNumber else { return }
            switch result {
            case .unreachable:
                self.cityView?.show("Couldn’t reach the weather service. Try again.")
            case .notFound:
                self.cityView?.show("Couldn’t find “\(city)”. Check the spelling.")
            case let .found(latitude, longitude, label):
                self.use(city, latitude: latitude, longitude: longitude, label: label)
            }
        }
    }

    /// A suggestion already says where it is, so there is nothing to look up.
    private func pick(_ place: WeatherPlace) {
        lookupNumber += 1
        cancelLookup?()
        cityView?.show("Looking up…")
        use(place.savedName, latitude: place.latitude, longitude: place.longitude, label: place.name)
    }

    private func use(_ city: String, latitude: Double, longitude: Double, label: String) {
        if let slot {
            do { try store.setWeatherCity(city, slot: slot) } catch {
                cityView?.show(error.localizedDescription)
                return
            }
        }
        stopGeocoding()
        forgetReading()
        placeNumber += 1
        cityQuery = city
        cityNotFound = false
        cachedCoordinate = (latitude, longitude, label)
        fetchWeather(latitude: latitude, longitude: longitude) { [weak self] shown in
            if shown { if self?.cityView != nil { self?.close() } }
            else { self?.cityView?.show("City saved, but the weather didn’t load.") }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        guard let closed = (notification.object as? NSPopover) ?? popover else { return }
        NotchPopoverRegistry.shared.unregister(closed)
        guard closed === popover else { return }
        forgetPopover()
    }

    private func forgetPopover() {
        if let popover { NotchPopoverRegistry.shared.unregister(popover) }
        cityView?.closeSuggestions()
        if isAwaitingPermission {
            isAwaitingPermission = false
            isAwaitingLocation = false
            NotchApprovalHold.end()
        }
        if cityView != nil { Self.isEnteringCity = false }
        popover = nil
        cityView = nil
        forecastView = nil
    }

    /// The one rule for the notch and the pop-up.
    static func symbolName(forWMOCode code: Int?, night: Bool) -> String {
        guard let code else { return defaultIconName }
        switch code {
        case 0:
            return night ? "moon.stars.fill" : "sun.max.fill"
        case 1...3:
            return night ? "cloud.moon.fill" : "cloud.sun.fill"
        case 45, 48:
            return "cloud.fog.fill"
        case 51...67, 80...82:
            return "cloud.rain.fill"
        case 71...77, 85...86:
            return "snowflake"
        case 95...99:
            return "cloud.bolt.rain.fill"
        default:
            return defaultIconName
        }
    }

    private static func symbolImage(named name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }
}

/// Brim's settings asking about this Mac's place, with no widget of their own.
final class WeatherPlaceRequest: NSObject, CLLocationManagerDelegate {
    static let shared = WeatherPlaceRequest()

    private lazy var manager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        return manager
    }()
    private var waiting: [() -> Void] = []
    /// Widgets waiting to hear where this Mac is now, one entry each.
    private var following: [ObjectIdentifier: (CLLocation?) -> Void] = [:]
    private var followingSince = Date.distantPast
    /// A request with no answer after this long is made again.
    private static let patience: TimeInterval = 60

    private var environment: WeatherEnvironment { OpenMeteoWeatherBarItem.environment }
    var access: WeatherLocationAccess { environment.access(manager) }
    /// The town this Mac is in, when it is known and may be used.
    var place: String? { access == .allowed ? OpenMeteoWeatherBarItem.macPlace?.name : nil }

    /// Asks macOS if it hasn't been asked, then finds the town. Calls back when there is no
    /// more to learn.
    func use(_ done: @escaping () -> Void) {
        switch access {
        case .off, .denied:
            done()
        case .notAsked:
            waiting.append(done)
            environment.askForAccess(manager)
        case .allowed:
            if place != nil { return done() }
            waiting.append(done)
            environment.locate(manager)
        }
    }

    /// Finds this Mac again, once for everyone asking. It only looks where access is already
    /// allowed. Calls back with nil when it can't be found.
    func findAgain(for owner: AnyObject, _ done: @escaping (CLLocation?) -> Void) {
        guard access == .allowed else { return done(nil) }
        let time = environment.now()
        let isOut = !following.isEmpty && time.timeIntervalSince(followingSince) < Self.patience
        following[ObjectIdentifier(owner)] = done
        guard !isOut else { return }
        followingSince = time
        environment.locate(manager)
    }

    private func found(_ location: CLLocation?) {
        let done = following
        following = [:]
        done.values.forEach { $0(location) }
    }

#if STUDIO_SELF_TEST
    func checksForget() {
        waiting = []
        following = [:]
    }
#endif

    private func finish() {
        let done = waiting
        waiting = []
        done.forEach { $0() }
    }

    func locationManagerDidChangeAuthorization(_: CLLocationManager) {
        if !following.isEmpty, access == .off || access == .denied { found(nil) }
        guard !waiting.isEmpty else { return }
        switch access {
        case .notAsked: return
        case .allowed: environment.locate(manager)
        case .off, .denied: finish()
        }
    }

    func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        OpenMeteoWeatherBarItem.noteFix(latest)
        found(latest)
        guard !waiting.isEmpty else { return }
        _ = OpenMeteoWeatherBarItem.namePlace(latest) { [weak self] _ in self?.finish() }
    }

    func locationManager(_: CLLocationManager, didFailWithError _: Error) {
        found(nil)
        // While macOS is still asking, there is nothing to report yet.
        if access != .notAsked { finish() }
    }
}

/// A city field with suggestions, a Set button and the way to use the Mac's location instead.
final class WeatherCityViewController: NSViewController, NSTextFieldDelegate {
    var onSubmit: (String) -> Void = { _ in }
    var onPick: (WeatherPlace) -> Void = { _ in }
    var onLocation: () -> Void = {}
    var onClose: () -> Void = {}
    /// Calls back with nil when the service can't be reached. Returns how to cancel.
    var findPlaces: (String, @escaping ([WeatherPlace]?) -> Void) -> (() -> Void) = { _, _ in {} }
    weak var host: NSPopover?

    static let typingPause: TimeInterval = 0.25
    private static var rowHeight: CGFloat { NotchPopoverStyle.line(28) }
    private static var rowGap: CGFloat { NotchPopoverStyle.rowGap(2) }

    let field = FirstMouseTextField.make()
    private(set) lazy var setButton = NotchPopoverStyle.makeActionButton(title: "Set", style: .primary, target: self, action: #selector(submit))
    private(set) lazy var locationButton = NotchPopoverStyle.makeActionButton(title: "Use My Location", symbolName: "location.fill", style: .secondary, target: self, action: #selector(location))
    private(set) var status = NSTextField(wrappingLabelWithString: "")
    private(set) var places: [WeatherPlace] = []
    private(set) var rows: [FirstMouseButton] = []
    /// The suggestion the arrow keys are on.
    private(set) var highlighted: Int?

    private var header = NSView()
    private let content = NSStackView()
    private let list = NSStackView()
    private var cancelPause: (() -> Void)?
    private var cancelSearch: (() -> Void)?
    private var searchNumber = 0

    override func loadView() {
        let width = NotchPopoverStyle.compactWidth
        let inset = NotchPopoverStyle.contentInset
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 140))
        header = NotchPopoverStyle.makeHeader(title: NotchGlass.isOn ? "Weather City" : "Weather city", showsDivider: true)

        field.placeholderString = "City, such as Auckland"
        field.bezelStyle = .roundedBezel
        field.font = NotchPopoverStyle.bodyFont
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        field.setAccessibilityLabel("City")
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        setButton.setContentHuggingPriority(.required, for: .horizontal)
        setButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        setButton.setAccessibilityLabel("Set city")

        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = Self.rowGap
        list.isHidden = true
        list.setAccessibilityElement(true)
        list.setAccessibilityRole(.group)
        list.setAccessibilityLabel("City suggestions")

        status.font = NotchPopoverStyle.secondaryFont
        status.textColor = NotchPopoverStyle.secondaryText
        status.preferredMaxLayoutWidth = width - NotchPopoverStyle.textInset * 2
        status.isHidden = true

        let row = NSStackView(views: [field, setButton])
        row.spacing = 8
        // On glass the way to the place is the last row, under a hairline.
        let line = NotchGlass.isOn ? NotchPopoverStyle.makeDivider() : nil
        content.setViews([row, list, status] + (line.map { [$0] } ?? []) + [locationButton], in: .top)
        content.orientation = .vertical
        // On glass, the field and the buttons stand on the pop-up's one margin; the suggestions'
        // highlights reach past it.
        content.alignment = NotchGlass.isOn ? .centerX : .leading
        content.spacing = NotchPopoverStyle.sectionSpacing

        for view in [header, content] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        // Nothing holds the rows to the bottom: the pop-up takes its height from them.
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: width),
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            content.topAnchor.constraint(equalTo: header.bottomAnchor, constant: inset),
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            row.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -2 * NotchPopoverStyle.bareInset),
            list.widthAnchor.constraint(equalTo: content.widthAnchor),
            status.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -2 * NotchPopoverStyle.bareInset),
            locationButton.widthAnchor.constraint(equalTo: content.widthAnchor, constant: NotchGlass.isOn ? 0 : -2 * NotchPopoverStyle.bareInset),
        ])
        line?.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        NotchPopoverStyle.plainRow(locationButton)
        if NotchGlass.isOn {
            NotchPopoverStyle.surface(root)
            // The same room under the last button as beside it.
            content.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -NotchPopoverStyle.bottomRoom).isActive = true
            field.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.actionButtonHeight).isActive = true
            updateSet()
        }
        view = root
    }

    /// Sizes the pop-up to what it holds, growing and shrinking with messages and suggestions.
    func fit() {
        view.layoutSubtreeIfNeeded()
        let height = header.fittingSize.height + content.fittingSize.height + NotchPopoverStyle.contentInset
            + (NotchGlass.isOn ? NotchPopoverStyle.bottomRoom : NotchPopoverStyle.contentInset)
        NotchPopoverStyle.resize(self, popover: host,
                                 to: NSSize(width: NotchPopoverStyle.compactWidth, height: ceil(height)))
    }

    func show(_ message: String) {
        status.stringValue = message
        status.isHidden = message.isEmpty
        fit()
        announce(message)
    }

    private func announce(_ message: String) {
        guard !message.isEmpty, let window = view.window else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    func showLocationButton(_ access: WeatherLocationAccess) {
        let title = access == .off || access == .denied ? "Open Location Settings" : "Use My Location"
        locationButton.title = title
        NotchPopoverStyle.styleActionButton(locationButton, style: .secondary)
        NotchPopoverStyle.plainRow(locationButton)
        locationButton.setAccessibilityLabel(title)
    }

    // MARK: Suggestions

    /// Waits for a pause in typing. What is listed stays until there is something newer.
    private func suggest(for text: String) {
        stopSearching()
        highlight(nil)
        guard let query = OpenMeteoWeatherBarItem.validCity(text), query.count >= 2 else { return showPlaces([]) }
        cancelPause = OpenMeteoWeatherBarItem.environment.after(Self.typingPause) { [weak self] in
            self?.search(query)
        }
    }

    private func search(_ query: String) {
        searchNumber += 1
        let number = searchNumber
        cancelSearch = findPlaces(query) { [weak self] found in
            // A reply to something typed earlier never replaces a newer one.
            guard let self, number == self.searchNumber else { return }
            self.showPlaces(found ?? [])
        }
    }

    private func stopSearching() {
        searchNumber += 1
        cancelPause?()
        cancelSearch?()
        cancelPause = nil
        cancelSearch = nil
    }

    func closeSuggestions() {
        stopSearching()
        showPlaces([])
    }

    private func showPlaces(_ found: [WeatherPlace]) {
        guard !found.isEmpty || !places.isEmpty else { return }
        let countBefore = places.count
        // A short screen lists fewer.
        let step = Self.rowHeight + Self.rowGap
        let chrome = preferredContentSize.height - (list.isHidden ? 0 : list.fittingSize.height)
        let room = NotchPopoverStyle.listHeightLimit(step * 5, chrome: chrome)
        places = Array(found.prefix(max(1, Int((room + Self.rowGap) / step))))
        highlighted = nil

        rows.forEach { $0.removeFromSuperview() }
        rows = places.enumerated().map { index, place in makeRow(place, index) }
        for row in rows {
            list.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
        }
        list.isHidden = places.isEmpty
        fit()
        if !places.isEmpty, places.count != countBefore {
            announce(places.count == 1 ? "1 city suggested" : "\(places.count) cities suggested")
        }
    }

    private func makeRow(_ place: WeatherPlace, _ index: Int) -> FirstMouseButton {
        let row = FirstMouseButton(title: place.title, target: self, action: #selector(rowPressed))
        row.tag = index
        row.isBordered = false
        row.refusesFirstResponder = true
        row.buttonHeight = Self.rowHeight
        row.alignment = .left

        let paragraph = NSMutableParagraphStyle()
        // A long name loses its middle: the end is what tells same-named places apart.
        paragraph.lineBreakMode = .byTruncatingMiddle
        paragraph.firstLineHeadIndent = 8
        paragraph.tailIndent = -8
        let text = NSMutableAttributedString(string: place.title, attributes: [
            .font: NotchPopoverStyle.bodyFont, .foregroundColor: NotchPopoverStyle.secondaryText,
            .paragraphStyle: paragraph])
        text.addAttributes([.font: NotchPopoverStyle.bodyMediumFont, .foregroundColor: NotchPopoverStyle.primaryText],
                           range: NSRange(location: 0, length: (place.name as NSString).length))
        row.attributedTitle = text
        row.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        row.wantsLayer = true
        row.layer?.cornerRadius = NotchPopoverStyle.rowCornerRadius
        row.restingBackgroundColor = .clear
        row.hoverBackgroundColor = NotchPopoverStyle.hoverFill
        row.toolTip = place.title
        row.setAccessibilityLabel(place.title)
        return row
    }

    private func highlight(_ index: Int?) {
        highlighted = index
        for (number, row) in rows.enumerated() {
            row.restingBackgroundColor = number == index ? NotchPopoverStyle.selectedFill : .clear
            row.setAccessibilitySelected(number == index)
        }
    }

    private func choose(_ index: Int) {
        guard places.indices.contains(index) else { return }
        let place = places[index]
        NotchPopoverRegistry.shared.recordTypingActivity()
        field.stringValue = place.savedName
        updateSet()
        closeSuggestions()
        onPick(place)
    }

    @objc private func rowPressed(_ sender: NSButton) { choose(sender.tag) }

    // MARK: Actions

    @objc private func submit() {
        NotchPopoverRegistry.shared.recordTypingActivity()
        closeSuggestions()
        onSubmit(field.stringValue)
    }

    @objc private func location() { onLocation() }

    /// On glass there is nothing to set while the field is empty, and the button says so.
    private func updateSet() {
        guard NotchGlass.isOn else { return }
        let ready = !field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty
        guard ready != setButton.isEnabled || setButton.alphaValue == 1 && !ready else { return }
        setButton.isEnabled = ready
        NotchPopoverStyle.styleActionButton(setButton, style: ready ? .primary : .secondary)
        setButton.alphaValue = ready ? 1 : 0.45
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        updateSet()
    }

    func controlTextDidChange(_: Notification) {
        updateSet()
        NotchPopoverRegistry.shared.recordTypingActivity()
        if !status.isHidden { show("") }
        suggest(for: field.stringValue)
    }

    func control(_: NSControl, textView _: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            if let highlighted { choose(highlighted) } else { submit() }
        case #selector(NSResponder.moveDown(_:)) where !places.isEmpty:
            arrow(to: highlighted.map { min($0 + 1, places.count - 1) } ?? 0)
        case #selector(NSResponder.moveUp(_:)) where highlighted != nil:
            // Above the first suggestion is the field again.
            arrow(to: highlighted.flatMap { $0 > 0 ? $0 - 1 : nil })
        case #selector(NSResponder.cancelOperation(_:)):
            escape()
        default:
            return false
        }
        return true
    }

    private func arrow(to index: Int?) {
        NotchPopoverRegistry.shared.recordTypingActivity()
        // The list being moved through must not change underneath.
        stopSearching()
        highlight(index)
        if let index { announce(places[index].title) }
    }

    /// Escape closes the list first, then the pop-up.
    private func escape() {
        if !closeInnerStep() { onClose() }
    }

    func closeInnerStep() -> Bool {
        guard !places.isEmpty else { return false }
        closeSuggestions()
        return true
    }

    override func cancelOperation(_: Any?) { escape() }
}
