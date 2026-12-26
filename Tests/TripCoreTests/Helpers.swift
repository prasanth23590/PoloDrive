import Foundation
@testable import TripCore

/// A fixed moment, so that no test depends on the clock.
let t0 = Date(timeIntervalSince1970: 1_790_000_000)
func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

/// A good fix unless told otherwise.
func fix(_ seconds: Double, speed: Double = 0, _ point: GeoPoint = GeoPoint(12.9763, 77.5929), accuracy: Double = 5, course: Double = 90,
         speedAccuracy: Double = 0.5) -> LocationSample {
    LocationSample(time: at(seconds), latitude: point.latitude, longitude: point.longitude, altitude: 900, speed: speed, course: course,
                   horizontalAccuracy: accuracy, verticalAccuracy: 4, speedAccuracy: speedAccuracy, courseAccuracy: 3)
}

func motion(_ seconds: Double) -> MotionSample {
    MotionSample(time: at(seconds), acceleration: Vector3(0.01, -0.02, 0.03), gravity: Vector3(0, -0.6, -0.8), rotation: Vector3(0.1, 0, -0.1))
}

/// 25 Hz readings from one moment to another.
func motions(_ from: Double, _ to: Double) -> [MotionSample] { stride(from: from, to: to, by: 0.04).map(motion) }

/// East along a parallel at a steady speed, one fix a second. Uses the length of a degree of longitude on the WGS84 ellipsoid.
func drive(from start: Double = 0, seconds: Int, speed: Double, origin: GeoPoint = GeoPoint(12.9763, 77.5929), metresAlready: Double = 0) -> [LocationSample] {
    let phi = origin.latitude * .pi / 180, a = 6_378_137.0, e2 = 0.00669437999014
    let perDegree = .pi / 180 * a * cos(phi) / (1 - e2 * sin(phi) * sin(phi)).squareRoot()
    return (0...seconds).map { i in
        fix(start + Double(i), speed: speed, GeoPoint(origin.latitude, origin.longitude + (metresAlready + speed * Double(i)) / perDegree))
    }
}
