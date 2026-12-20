import CoreLocation
import Foundation

final class LocationSensors: NSObject, CLLocationManagerDelegate {
    var onFix: ((UUID, Result<ObserverCoordinates, Error>) -> Void)?
    var onHeading: ((HeadingSample) -> Void)?

    private var request: (id: UUID, manager: CLLocationManager, started: Bool)?
    private var headingManager: CLLocationManager?

    enum LocationError: LocalizedError {
        case denied, unavailable
        var errorDescription: String? {
            switch self {
            case .denied: "Location access is off. Use the map or enter coordinates."
            case .unavailable: "Current location unavailable. Use the map or enter coordinates."
            }
        }
    }

    func locate(id: UUID) {
        cancelFix()
        let manager = CLLocationManager()
        manager.desiredAccuracy = kCLLocationAccuracyBest
        request = (id, manager, false)
        manager.delegate = self
        authorize(manager, prompt: true)
    }

    func cancelFix() {
        request?.manager.delegate = nil
        request?.manager.stopUpdatingLocation()
        request = nil
    }

    private func authorize(_ manager: CLLocationManager, prompt: Bool) {
        guard let request, manager === request.manager else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            if prompt { manager.requestWhenInUseAuthorization() }
        case .authorizedAlways, .authorizedWhenInUse:
            if !request.started {
                self.request?.started = true
                manager.requestLocation()
            }
        case .restricted, .denied:
            finish(manager, with: .failure(LocationError.denied))
        @unknown default:
            finish(manager, with: .failure(LocationError.unavailable))
        }
    }

    private func finish(_ manager: CLLocationManager, with result: Result<ObserverCoordinates, Error>) {
        guard let request, manager === request.manager else { return }
        cancelFix()
        onFix?(request.id, result)
    }

    func startHeading() -> Bool {
        guard CLLocationManager.headingAvailable() else { return false }
        let manager = CLLocationManager()
        guard [.authorizedAlways, .authorizedWhenInUse].contains(manager.authorizationStatus) else { return false }
        headingManager = manager
        manager.delegate = self
        manager.headingOrientation = .portrait
        manager.headingFilter = kCLHeadingFilterNone
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        // Core Location needs position data to produce trueHeading.
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
        return true
    }

    func stopHeading() {
        headingManager?.delegate = nil
        headingManager?.stopUpdatingHeading()
        headingManager?.stopUpdatingLocation()
        headingManager = nil
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorize(manager, prompt: false)
        if manager === headingManager,
           ![.authorizedAlways, .authorizedWhenInUse].contains(manager.authorizationStatus) {
            stopHeading()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard manager === request?.manager else { return }
        guard let location = locations.last, location.horizontalAccuracy >= 0,
              abs(location.timestamp.timeIntervalSinceNow) <= 30,
              let point = ObserverCoordinates(latitude: location.coordinate.latitude,
                                              longitude: location.coordinate.longitude) else {
            finish(manager, with: .failure(LocationError.unavailable))
            return
        }
        finish(manager, with: .success(point))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(manager, with: .failure(LocationError.unavailable))
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading heading: CLHeading) {
        guard manager === headingManager else { return }
        onHeading?(HeadingSample(trueHeading: heading.trueHeading, accuracy: heading.headingAccuracy,
                                 timestamp: heading.timestamp))
    }
}
