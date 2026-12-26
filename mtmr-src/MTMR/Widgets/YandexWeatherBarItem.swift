//
//  YandexWeatherBarItem.swift
//  MTMR
//
//  Created by bobrosoft on 22/07/2019.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa
import CoreLocation

class YandexWeatherBarItem: CustomButtonTouchBarItem, CLLocationManagerDelegate {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        if image != nil { readout.image = image }
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        readout.kind = text.contains(where: \.isNumber) ? .value(text) : .action
        if case .action = readout.kind, !text.isEmpty { readout.name = text }
        readout.detail = view.toolTip
        readout.note = condition
        return readout
    }

    private let activity: NSBackgroundActivityScheduler
    private let unitsStr = "°C"
    private let iconsSource = [
        "clear": "☀️",
        "mostly-clear": "🌤",
        "partly-cloudy": "⛅️",
        "overcast": "☁️",
        "cloudy": "☁️",
        "light-rain": "🌦",
        "drizzle": "💦",
        "rain": "🌧",
        "heavy-rain": "⛈",
        "storm": "🌩",
        "thunderstorm-with-rain": "⛈",
        "sleet": "☔️",
        "light-snow": "❄️",
        "snow": "🌨",
        "fog": "🌫"
    ]
    private var location: CLLocation?
    private var prevLocation: CLLocation?
    private var manager: CLLocationManager!
    private var condition: String?
    private var updateWeatherTask: URLSessionDataTask?

    init(identifier: NSTouchBarItem.Identifier, interval: TimeInterval) {
        activity = NSBackgroundActivityScheduler(identifier: "\(identifier.rawValue).updatecheck")
        activity.interval = interval

        super.init(identifier: identifier, title: "⏳")

        let status = CLLocationManager().authorizationStatus
        if status == .restricted || status == .denied {
            print("User permission not given")
            return
        }

        if !CLLocationManager.locationServicesEnabled() {
            print("Location services not enabled")
            return
        }

        activity.repeats = true
        activity.qualityOfService = .utility
        activity.schedule { [weak self] (completion: NSBackgroundActivityScheduler.CompletionHandler) in
            self?.updateWeather()
            completion(NSBackgroundActivityScheduler.Result.finished)
        }
        updateWeather()

        manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.startUpdatingLocation()
        
        if actions.filter({ $0.trigger == .singleTap }).isEmpty {
            actions.append(ItemAction(
                trigger: .singleTap,
                { [weak self] in self?.defaultTapAction() }
            ))
        }
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc func updateWeather() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.updateWeather() }
            return
        }
        guard let url = getWeatherUrl() else { return }
        var urlRequest = URLRequest(url:url)
        urlRequest.addValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_14_4) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/75.0.3770.100 Safari/537.36", forHTTPHeaderField: "user-agent") // important for the right format

        updateWeatherTask?.cancel()
        updateWeatherTask = URLSession.shared.dataTask(with: urlRequest) { [weak self] data, _, error in
            guard let self, error == nil, let response = data?.utf8string else {
                return
            }
//            print(response)

            var matches: [[String]]
            var temperature: String?
            matches = response.matchingStrings(regex: "fact__temp.*?temp__value.*?>(.*?)<")
            temperature = matches.first?.item(at: 1)

            var icon: String?
            matches = response.matchingStrings(regex: "\"condition\":\"(.*?)\"")
            icon = matches.first?.item(at: 1)
            let code = icon
            if let key = icon, let test = self.iconsSource[key] {
                icon = test
            }

            if let temperature {
                DispatchQueue.main.async {
                    self.condition = code?.replacingOccurrences(of: "-", with: " ").capitalized
                    self.setWeather(text: "\(icon ?? "?") \(temperature)\(self.unitsStr)")
                }
            }
        }

        updateWeatherTask?.resume()
    }

    func getWeatherUrl() -> URL? {
        var components = URLComponents(string:"https://yandex.ru/pogoda/")
        var query = [URLQueryItem(name:"lang",value:"ru")]
        if let location {
            query.append(URLQueryItem(name:"lat",value:String(location.coordinate.latitude)))
            query.append(URLQueryItem(name:"lon",value:String(location.coordinate.longitude)))
        }
        components?.queryItems = query
        return components?.url
    }

    func setWeather(text: String) {
        title = text
    }

    func defaultTapAction() {
        if let url = getWeatherUrl() {
            NSWorkspace.shared.open(url)
        }
    }

    func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let lastLocation = locations.last else { return }
        location = lastLocation
        if prevLocation == nil {
            updateWeather()
        }
        prevLocation = lastLocation
    }

    func locationManager(_: CLLocationManager, didFailWithError error: Error) {
        print(error)
    }

    func locationManager(_: CLLocationManager, didChangeAuthorization _: CLAuthorizationStatus) {
        updateWeather()
    }

    deinit {
        updateWeatherTask?.cancel()
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        activity.invalidate()
    }
}

extension String {
    func matchingStrings(regex: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: regex, options: []) else { return [] }
        let nsString = self as NSString
        let results = regex.matches(in: self, options: [], range: NSMakeRange(0, nsString.length))
        return results.map { result in
            (0 ..< result.numberOfRanges).map {
                result.range(at: $0).location != NSNotFound
                    ? nsString.substring(with: result.range(at: $0))
                    : ""
            }
        }
    }
}

extension Array {
    func item(at index: Int) -> Element? {
        return indices.contains(index) ? self[index] : nil
    }
}
