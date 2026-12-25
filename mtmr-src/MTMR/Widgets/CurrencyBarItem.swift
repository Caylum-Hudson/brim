//
//  CurrencyBarItem.swift
//  MTMR
//
//  Created by Daniel Apatin on 18.04.2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa
import CoreLocation

class CurrencyBarItem: CustomButtonTouchBarItem {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.kind = .value(title.trimmingCharacters(in: .whitespaces))
        return readout
    }

    private let activity: NSBackgroundActivityScheduler
    private var prefix: String
    private var postfix: String
    private var from: String
    private var to: String
    private var decimal: Int
    private var oldValue: Float32?
    private var full: Bool = false

    private let currencies = [
        "USD": "$",
        "EUR": "€",
        "RUB": "₽",
        "JPY": "¥",
        "GBP": "₤",
        "CAD": "$",
        "KRW": "₩",
        "CNY": "¥",
        "AUD": "$",
        "BRL": "R$",
        "IDR": "Rp",
        "MXN": "$",
        "SGD": "$",
        "BTC": "฿",
        "LTC": "Ł",
        "ETH": "Ξ",
        "SOL": "◎",
        "DOT": "●",
        "DOGE": "Ð",
        "XMR": "ɱ",
        "ADA": "₳",
        "PLN": "zł",
        "UAH": "₴",
    ]
    private let decimals = [
        "USD": 4,
        "EUR": 4,
        "RUB": 2,
        "JPY": 2,
        "GBP": 4,
        "CAD": 4,
        "KRW": 4,
        "CNY": 4,
        "AUD": 4,
        "BRL": 4,
        "IDR": 1,
        "MXN": 2,
        "SGD": 4,
        "CHF": 4,
        "BTC": 3,
        "LTC": 2,
        "ETH": 2,
        "DOT": 3,
        "DOGE": 4,
        "ADA": 3,
        "USDT": 3
    ]

    init(identifier: NSTouchBarItem.Identifier, interval: TimeInterval, from: String, to: String, full: Bool) {
        activity = NSBackgroundActivityScheduler(identifier: "\(identifier.rawValue).updatecheck")
        activity.interval = interval
        self.from = from
        self.to = to
        self.full = full

        if let prefix = currencies[from] {
            self.prefix = prefix
        } else {
            prefix = from
        }

        if let postfix = currencies[to] {
            self.postfix = postfix
        } else {
            postfix = to
        }

        
        if let decimal = decimals[to] {
            self.decimal = decimal
        } else {
            decimal = 2
        }
        
        
        super.init(identifier: identifier, title: "⏳")

        activity.repeats = true
        activity.qualityOfService = .utility
        activity.schedule { [weak self] (completion: NSBackgroundActivityScheduler.CompletionHandler) in
            self?.updateCurrency()
            completion(NSBackgroundActivityScheduler.Result.finished)
        }
        updateCurrency()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var request: URLSessionDataTask?
    @objc func updateCurrency() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.updateCurrency() }
            return
        }
        var components = URLComponents(string:"https://api.coinbase.com/v2/exchange-rates")
        components?.queryItems = [URLQueryItem(name:"currency",value:from)]
        guard let url = components?.url else { return }
        let currency = to
        request?.cancel()
        request = URLSession.shared.dataTask(with:url) { [weak self] data, _, _ in
            guard let data, let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                  let body = json["data"] as? [String:Any], let rates = body["rates"] as? [String:String],
                  let text = rates[currency], let value = Float32(text), value.isFinite else { return }
            DispatchQueue.main.async { self?.setCurrency(value:value) }
        }
        request?.resume()
    }

    func setCurrency(value: Float32) {
        var color = NSColor.white

        if let oldValue = self.oldValue {
            if oldValue < value {
                color = NSColor.green
            } else if oldValue > value {
                color = NSColor.red
            }
        }

        oldValue = value
        let decimalValue = (value * pow(10,Float(decimal))).rounded() / pow(10,Float(decimal))
        let decimalString = String(decimalValue)

        var title = ""
        if full {
            title = String(format: "%@%@‣%@", prefix, postfix, decimalString)
        } else {
            title = String(format: "%@%.2f", prefix, value)
        }

        let regularFont = (attributedTitle.length > 0 ? attributedTitle.attribute(.font, at:0, effectiveRange:nil) as? NSFont : nil) ?? NSFont.systemFont(ofSize:15)
        let newTitle = NSMutableAttributedString(string: title as String, attributes: [.foregroundColor: color, .font: regularFont, .baselineOffset: 1])
        newTitle.setAlignment(.center, range: NSRange(location: 0, length: title.utf16.count))
        attributedTitle = newTitle
    }
    
    deinit {
        request?.cancel()
        activity.invalidate()
    }
}
