// MetricKitSubscriber.swift: stores MetricKit crash, hang and disk-write
// diagnostics on device. Metrics payloads are ignored.

import Foundation
import MetricKit

final class MetricKitSubscriber: NSObject, MXMetricManagerSubscriber {
    static let shared = MetricKitSubscriber()

    func start() {
        MXMetricManager.shared.add(self)
    }

    func didReceive(_ payloads: [MXMetricPayload]) {}

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            DiagnosticPayloadStore.shared.save(payload.jsonRepresentation(), receivedAt: payload.timeStampEnd)
        }
    }
}
