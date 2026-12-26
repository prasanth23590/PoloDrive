import Foundation

public struct GeoPoint: Hashable, Codable, Sendable {
    public var latitude: Double, longitude: Double
    public init(_ latitude: Double, _ longitude: Double) { self.latitude = latitude; self.longitude = longitude }

    /// Metres.
    public func distance(to other: GeoPoint) -> Double { 0 }
}

/// One GPS fix as Core Location reported it, good or bad. Metres, m/s, degrees; negative accuracies mean "invalid".
public struct LocationSample: Codable, Equatable, Sendable {
    public var time: Date
    public var latitude: Double, longitude: Double, altitude: Double
    public var speed: Double, course: Double
    public var horizontalAccuracy: Double, verticalAccuracy: Double, speedAccuracy: Double, courseAccuracy: Double
    public var point: GeoPoint { GeoPoint(latitude, longitude) }

    /// Good enough to say where the car is and how fast it goes.
    public var isUsable: Bool { horizontalAccuracy >= 0 && horizontalAccuracy <= 50 && speed >= 0 && speedAccuracy >= 0 }

    public init(time: Date, latitude: Double, longitude: Double, altitude: Double, speed: Double, course: Double,
                horizontalAccuracy: Double, verticalAccuracy: Double, speedAccuracy: Double, courseAccuracy: Double) {
        self.time = time; self.latitude = latitude; self.longitude = longitude; self.altitude = altitude
        self.speed = speed; self.course = course
        self.horizontalAccuracy = horizontalAccuracy; self.verticalAccuracy = verticalAccuracy
        self.speedAccuracy = speedAccuracy; self.courseAccuracy = courseAccuracy
    }
}

public struct Vector3: Codable, Equatable, Sendable {
    public var x: Double, y: Double, z: Double
    public init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }
}

/// One reading of the phone's motion sensors, in the phone's own axes. Acceleration and gravity in g, rotation in rad/s.
public struct MotionSample: Codable, Equatable, Sendable {
    public var time: Date
    public var acceleration: Vector3, gravity: Vector3, rotation: Vector3
    public init(time: Date, acceleration: Vector3, gravity: Vector3, rotation: Vector3) {
        self.time = time; self.acceleration = acceleration; self.gravity = gravity; self.rotation = rotation
    }
}
