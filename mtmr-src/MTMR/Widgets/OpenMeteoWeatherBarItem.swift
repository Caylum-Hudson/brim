//
//  OpenMeteoWeatherBarItem.swift
//  MTMR
//

import Cocoa
import CoreLocation

final class OpenMeteoWeatherBarItem: CustomButtonTouchBarItem, CLLocationManagerDelegate {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        if image != nil { readout.image = image }
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        readout.kind = text.contains(where: \.isNumber) ? .value(text) : .action
        if case .action = readout.kind, !text.isEmpty { readout.name = text }
        readout.detail = view.toolTip
        return readout
    }

    private static let minimumRefreshInterval: TimeInterval = 300
    private static let maxCityLength = 80
    private static let defaultIconName = "cloud.fill"

    private let cityQuery: String?
    private let temperatureUnitParameter: String
    private let unitSymbol: String
    private let refreshInterval: TimeInterval

    private var cachedCoordinate: (latitude: Double, longitude: Double, label: String)?
    private var locationManager: CLLocationManager?
    private var refreshTimer: Timer?
    private var geocodeTask: URLSessionDataTask?
    private var weatherTask: URLSessionDataTask?
    private var isAwaitingLocation = false
    private var lastDisplayLabel: String?

    init(
        identifier: NSTouchBarItem.Identifier,
        city: String? = nil,
        units: String = "metric",
        refreshInterval: TimeInterval = 900
    ) {
        let trimmedCity = city?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedCity, !trimmedCity.isEmpty, trimmedCity.count <= Self.maxCityLength,
           !LaunchSession.containsForbiddenTextCharacters(trimmedCity) {
            cityQuery = trimmedCity
        } else {
            cityQuery = nil
        }

        let isImperial = units.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "imperial"
        temperatureUnitParameter = isImperial ? "fahrenheit" : "celsius"
        unitSymbol = isImperial ? "°F" : "°C"
        self.refreshInterval = max(Self.minimumRefreshInterval, refreshInterval)

        let initialTitle = cityQuery == nil ? "Weather" : "—"
        super.init(identifier: identifier, title: initialTitle)

        image = Self.symbolImage(named: Self.defaultIconName)
        view.setAccessibilityLabel("Weather")
        view.toolTip = cityQuery.map { "Weather for \($0)" } ?? "Weather — set a city or allow Location Services"

        startUpdates()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        refreshTimer?.invalidate()
        refreshTimer = nil
        geocodeTask?.cancel()
        geocodeTask = nil
        weatherTask?.cancel()
        weatherTask = nil
        locationManager?.delegate = nil
        locationManager?.stopUpdatingLocation()
        locationManager = nil
    }

    private func startUpdates() {
        scheduleRefreshTimer()
        if cityQuery != nil {
            refreshWeather()
        } else {
            configureLocationServices()
        }
    }

    private func scheduleRefreshTimer() {
        refreshTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            self?.refreshWeather()
        }
        timer.tolerance = min(60, refreshInterval * 0.1)
        refreshTimer = timer
    }

    private func configureLocationServices() {
        guard CLLocationManager.locationServicesEnabled() else {
            showLocationUnavailable(detail: "Set a city or enable Location Services for live weather.")
            return
        }

        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        locationManager = manager

        let status = manager.authorizationStatus
        switch status {
        case .authorizedAlways, .authorized:
            isAwaitingLocation = true
            manager.requestLocation()
        case .notDetermined:
            showLocationUnavailable(detail: "Set a city or allow Location Services for live weather.")
        case .denied, .restricted:
            showLocationUnavailable(detail: "Set a city or allow Location Services in System Settings.")
        @unknown default:
            showLocationUnavailable(detail: "Set a city for live weather.")
        }
    }

    private func showLocationUnavailable(detail: String) {
        image = Self.symbolImage(named: Self.defaultIconName)
        title = "Set city"
        view.toolTip = detail
    }

    private func refreshWeather() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.refreshWeather() }
            return
        }

        if let coordinate = cachedCoordinate {
            fetchWeather(latitude: coordinate.latitude, longitude: coordinate.longitude, label: coordinate.label)
            return
        }

        if let cityQuery {
            geocodeCity(cityQuery)
            return
        }

        guard let manager = locationManager else {
            showLocationUnavailable(detail: "Set a city or allow Location Services for live weather.")
            return
        }

        let status = manager.authorizationStatus
        if status == .authorizedAlways || status == .authorized {
            if !isAwaitingLocation {
                isAwaitingLocation = true
                manager.requestLocation()
            }
        } else {
            showLocationUnavailable(detail: "Set a city or allow Location Services in System Settings.")
        }
    }

    private func geocodeCity(_ city: String) {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        components?.queryItems = [
            URLQueryItem(name: "name", value: city),
            URLQueryItem(name: "count", value: "1")
        ]
        guard let url = components?.url else {
            title = "Weather"
            view.toolTip = "Could not build geocoding URL for \(city)."
            return
        }

        geocodeTask?.cancel()
        let task = URLSession.shared.dataTask(with: url) { [weak self] data, response, error in
            guard error == nil,
                  let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode),
                  let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]],
                  let first = results.first,
                  let latitude = first["latitude"] as? Double,
                  let longitude = first["longitude"] as? Double else {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if self.lastDisplayLabel == nil {
                        self.title = "Weather"
                        self.view.toolTip = "Could not find weather location for \(city)."
                    }
                }
                return
            }

            let resolvedName = (first["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = (resolvedName?.isEmpty == false ? resolvedName : nil) ?? city

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.cachedCoordinate = (latitude: latitude, longitude: longitude, label: label)
                self.fetchWeather(latitude: latitude, longitude: longitude, label: label)
            }
        }
        geocodeTask = task
        task.resume()
    }

    private func fetchWeather(latitude: Double, longitude: Double, label: String) {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(latitude)),
            URLQueryItem(name: "longitude", value: String(longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code"),
            URLQueryItem(name: "temperature_unit", value: temperatureUnitParameter)
        ]
        guard let url = components?.url else { return }

        weatherTask?.cancel()
        let task = URLSession.shared.dataTask(with: url) { [weak self] data, response, error in
            guard error == nil,
                  let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode),
                  let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = json["current"] as? [String: Any],
                  let temperature = current["temperature_2m"] as? Double,
                  temperature.isFinite,
                  abs(temperature) < 1000 else {
                return
            }

            let weatherCode = (current["weather_code"] as? Int) ?? (current["weather_code"] as? Double).map(Int.init)
            let symbolName = Self.symbolName(forWMOCode: weatherCode)

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let formatted = "\(Int(temperature.rounded()))\(self.unitSymbol)"
                self.image = Self.symbolImage(named: symbolName)
                self.title = formatted
                self.lastDisplayLabel = formatted
                self.view.toolTip = "\(label): \(formatted)"
                self.view.setAccessibilityLabel("Weather in \(label): \(formatted)")
            }
        }
        weatherTask = task
        task.resume()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        isAwaitingLocation = false
        guard let latest = locations.last else { return }
        cachedCoordinate = (
            latitude: latest.coordinate.latitude,
            longitude: latest.coordinate.longitude,
            label: "Current location"
        )
        fetchWeather(
            latitude: latest.coordinate.latitude,
            longitude: latest.coordinate.longitude,
            label: "Current location"
        )
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        isAwaitingLocation = false
        if lastDisplayLabel == nil {
            title = "Weather"
            view.toolTip = "Location unavailable. Set a city in Brim."
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedAlways || status == .authorized {
            refreshWeather()
        } else if cityQuery == nil && cachedCoordinate == nil {
            showLocationUnavailable(detail: "Set a city or allow Location Services in System Settings.")
        }
    }

    static func symbolName(forWMOCode code: Int?) -> String {
        guard let code else { return defaultIconName }
        switch code {
        case 0:
            return "sun.max.fill"
        case 1...3:
            return "cloud.sun.fill"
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
