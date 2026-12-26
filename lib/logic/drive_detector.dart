/// Decides when the car is switched on, when a trip starts and when it ends,
/// from the phone's GPS speed and the battery current (negative = out of the battery).
///
/// Rules (v2.4, v2.7):
///  * A trip starts after 5 s of moving (GPS above 5 km/h) or of a strong draw (more than 25 A).
///    With the BMS connected, slow GPS movement (5-15 km/h) counts only when current flows.
///  * Braking with regen (current flowing into the battery) is part of driving. It never
///    ends a trip and never counts as charging.
///  * Standing still (red light, traffic jam, a short stop) keeps the trip open for up to
///    10 minutes. Only after 10 minutes still, or when real charging starts, does the trip
///    end, and it ends at the moment the car stopped, so no waiting time is added.
///  * "Car on" (not driving) switches off after 90 s without draw, or 10 min during a trip.
///  * (v3) GPS never overrules the battery: a phone whose GPS jumps around the city can show
///    40 km/h while the car is parked. With the BMS connected, movement needs battery current in
///    the last two minutes (coasting is fine), and three minutes without any is standing still.
class DriveDetector {
  DriveDetector(this.ignitionAmps);

  double ignitionAmps;
  bool ignition = false, trip = false;

  /// Seconds the car has been standing still during the current trip.
  double stillS = 0;

  /// When the car stopped (the end time of the trip if it does not move again).
  DateTime? stoppedAt;

  double _ignOn = 0, _ignOff = 0, _tripOn = 0;

  /// Seconds since the battery last gave or took real current (endless until it first does).
  double _quietS = double.infinity;

  static const double tripStartS = 5;
  static const double ignitionOnS = 8;
  static const double ignitionOffS = 90;
  static const double holdS = 600; // a red light or a jam can last several minutes

  /// One step. [charging] is the app's real charging state (a charger, not regen).
  /// Returns what changed, in order.
  List<DriveChange> step(double dt, double spd, double? current, DateTime t, {required bool charging}) {
    final out = <DriveChange>[];
    // With the battery current known, GPS speed alone is not enough: a parked car draws almost
    // nothing, while a cheap phone's GPS can show 5-10 km/h lying still. A moving EV draws
    // current (or regenerates), so slow GPS movement counts only with some current.
    if (current != null) _quietS = current.abs() >= 3 ? 0 : _quietS + dt;
    final moving = spd > 5 && (current == null || current.abs() >= 1.5 || (spd > 15 && _quietS < 120));
    final drawing = current != null && current < -ignitionAmps;

    // ---- car on / off ----
    if (!ignition) {
      if ((drawing || moving) && !charging) {
        _ignOn += dt;
        if (_ignOn >= ignitionOnS) {
          ignition = true;
          _ignOn = _ignOff = 0;
          out.add(DriveChange.ignitionOn);
        }
      } else {
        _ignOn = 0;
      }
    } else {
      // regen (current > 0) while rolling is still "on": only standing still without draw counts
      final idle = !moving && (current == null || current > -ignitionAmps * 0.6);
      if (idle || charging) {
        _ignOff += dt;
        if (charging || _ignOff >= (trip ? holdS : ignitionOffS)) {
          ignition = false;
          _ignOn = _ignOff = 0;
          out.add(DriveChange.ignitionOff);
        }
      } else {
        _ignOff = 0;
      }
    }

    // ---- trips ----
    final drive = moving || (current != null && current < -25);
    if (!trip) {
      if (drive && !charging) {
        _tripOn += dt;
        if (_tripOn >= tripStartS) {
          trip = true;
          _tripOn = 0;
          stillS = 0;
          stoppedAt = null;
          out.add(DriveChange.tripStart);
        }
      } else {
        _tripOn = 0;
      }
    } else {
      // Still = GPS below 2 km/h and no real current either way. Strong regen or draw means
      // the car is rolling even if the GPS lags.
      final still = (spd < 2 && (current == null || current.abs() < 10)) || (current != null && _quietS > 180);
      if (charging) {
        stoppedAt ??= t;
        trip = false;
        out.add(DriveChange.tripEnd);
      } else if (still) {
        stoppedAt ??= t.subtract(Duration(milliseconds: (dt * 1000).round()));
        stillS += dt;
        if (stillS >= holdS) {
          trip = false;
          out.add(DriveChange.tripEnd);
        }
      } else {
        stillS = 0;
        stoppedAt = null;
      }
    }
    return out;
  }

  /// Seconds still during a trip, once it is long enough to show ("stopped 3 min").
  double? get stoppedForS => trip && stillS >= 30 ? stillS : null;

  void reset() {
    ignition = trip = false;
    stillS = 0;
    stoppedAt = null;
    _ignOn = _ignOff = _tripOn = 0;
    _quietS = double.infinity;
  }

  /// Goes on with a trip that was running before the phone closed the app.
  void resume() {
    ignition = trip = true;
    stillS = 0;
    stoppedAt = null;
    _ignOn = _ignOff = _tripOn = _quietS = 0;
  }

  /// After a trip ends: forget the stop (call once the trip is saved).
  void tripSaved() {
    stillS = 0;
    stoppedAt = null;
  }
}

enum DriveChange { ignitionOn, ignitionOff, tripStart, tripEnd }
