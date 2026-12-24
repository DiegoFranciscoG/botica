//// El día de hoy en Ecuador continental (UTC−5, sin cambio de hora).

import botica_core/day.{type Day}
import gleam/time/timestamp

pub fn today() -> Day {
  let #(seconds, _) =
    timestamp.to_unix_seconds_and_nanoseconds(timestamp.system_time())
  at(seconds)
}

pub fn at(unix_seconds: Int) -> Day {
  // División entera hacia abajo; las fechas de botica son siempre posteriores a 1970.
  day.from_number({ unix_seconds - 5 * 3600 } / 86_400)
}
