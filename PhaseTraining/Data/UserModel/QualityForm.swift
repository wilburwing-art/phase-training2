// QualityForm.swift — one fitness-fatigue form per quality (strength,
// aerobic, tissue), read from `QualityLoad` events (PLAN-user-model.md part 2,
// backlog 2026-12 user model 1.2).
//
// PURE. Each quality runs its own `FormModel` curve over its own weighted
// minutes. A quality starts on `FormParams.prior` and reports `isDefault`
// until a fitted set of constants is passed for it; only strength gets fitted
// (1.4), aerobic and tissue stay on the prior until an outcome exists for them.

import Foundation

struct QualityFormReading: Equatable, Sendable {
    /// 0 to 1, 0.5 neutral, as `FormModel.form`.
    let value: Double
    /// True when the curve ran on `FormParams.prior` rather than fitted constants.
    let isDefault: Bool
}

enum QualityForm {

    /// Form per quality at the start of `date`'s day. A quality with no load
    /// inside the window is absent from the result. `params` holds fitted
    /// constants by quality; a quality not in it runs on the prior.
    static func form(
        events: [QualityLoadEvent],
        at date: Date,
        params: [Quality: FormParams] = [:],
        calendar: Calendar = .current
    ) -> [Quality: QualityFormReading] {
        var out: [Quality: QualityFormReading] = [:]
        for quality in Quality.allCases {
            let hours = events.compactMap { e -> (date: Date, hours: Double)? in
                guard let minutes = e.minutes[quality], minutes > 0 else { return nil }
                return (e.date, minutes / 60)
            }
            let fitted = params[quality]
            guard let value = FormModel.form(hours: hours, at: date, params: fitted ?? .prior,
                                             calendar: calendar) else { continue }
            out[quality] = QualityFormReading(value: value, isDefault: fitted == nil)
        }
        return out
    }
}
