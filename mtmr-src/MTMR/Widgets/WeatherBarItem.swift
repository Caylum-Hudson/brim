//
//  WeatherBarItem.swift
//  MTMR
//
//  Created by Daniel Apatin on 18.04.2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa
import CoreLocation

class WeatherBarItem: CustomButtonTouchBarItem, CLLocationManagerDelegate {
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
    private var units: String
    private var api_key: String
    private var prev_location: CLLocation?
    private var location: CLLocation?
    private let iconsImages = ["01d": "☀️", "01n": "☀️", "02d": "⛅️", "02n": "⛅️", "03d": "☁️", "03n": "☁️", "04d": "☁️", "04n": "☁️", "09d": "⛅️", "09n": "⛅️", "10d": "🌦", "10n": "🌦", "11d": "🌩", "11n": "🌩", "13d": "❄️", "13n": "❄️", "50d": "🌫", "50n": "🌫"]
    private let iconsText = ["01d": "☀", "01n": "☀", "02d": "☁", "02n": "☁", "03d": "☁", "03n": "☁", "04d": "☁", "04n": "☁", "09d": "☂", "09n": "☂", "10d": "☂", "10n": "☂", "11d": "☈", "11n": "☈", "13d": "☃", "13n": "☃", "50d": "♨", "50n": "♨"]
    private var iconsSource: Dictionary<String, String>
    private var condition: String?

    private var manager: CLLocationManager!

    init(identifier: NSTouchBarItem.Identifier, interval: TimeInterval, units: String, api_key: String, icon_type: String? = "text") {
        activity = NSBackgroundActivityScheduler(identifier: "\(identifier.rawValue).updatecheck")
        activity.interval = interval
        self.units = units
        self.api_key = api_key

        if icon_type == "images" {
            iconsSource = iconsImages
        } else {
            iconsSource = iconsText
        }

        super.init(identifier: identifier, title: "⏳")

        guard !api_key.isEmpty else { title = "Weather —"; return }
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
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// What to ask OpenWeatherMap for and how to mark the answer. "auto" follows the Mac at each
    /// reading; anything else is sent as it is saved.
    static func scale(for units: String, mac: () -> Bool) -> (units: String, symbol: String) {
        let asked = units == WeatherUnits.auto ? (mac() ? "imperial" : "metric") : units
        return (asked, asked == "metric" ? "°C" : "°F")
    }

    private var request: URLSessionDataTask?
    @objc func updateWeather() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.updateWeather() }
            return
        }
        guard let location, !api_key.isEmpty else { return }
        let scale = Self.scale(for: units, mac: OpenMeteoWeatherBarItem.environment.fahrenheit)
        var components = URLComponents(string:"https://api.openweathermap.org/data/2.5/weather")
        components?.queryItems = [URLQueryItem(name:"lat",value:String(location.coordinate.latitude)),
            URLQueryItem(name:"lon",value:String(location.coordinate.longitude)), URLQueryItem(name:"units",value:scale.units),
            URLQueryItem(name:"appid",value:api_key)]
        guard let url = components?.url else { return }
        request?.cancel()
        request = URLSession.shared.dataTask(with:url) { [weak self] data, _, _ in
            guard let data, let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                  let main = json["main"] as? [String:Any], let temp = main["temp"] as? Double, abs(temp) < 10000 else { return }
            let sky = (json["weather"] as? [[String:Any]])?.first
            let icon = sky?["icon"] as? String ?? ""
            DispatchQueue.main.async {
                guard let self else { return }
                self.condition = (sky?["description"] as? String)?.capitalized
                self.setWeather(text:"\(self.iconsSource[icon] ?? "") \(Int(temp))\(scale.symbol)")
            }
        }
        request?.resume()
    }

    func setWeather(text: String) {
        title = text
    }

    func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let lastLocation = locations.last else { return }
        location = lastLocation
        if prev_location == nil {
            updateWeather()
        }
        prev_location = lastLocation
    }

    func locationManager(_: CLLocationManager, didFailWithError error: Error) {
        print(error)
    }

    func locationManager(_: CLLocationManager, didChangeAuthorization _: CLAuthorizationStatus) {
//        print("inside didChangeAuthorization ");
        updateWeather()
    }
    
    deinit {
        request?.cancel()
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        activity.invalidate()
    }
}
