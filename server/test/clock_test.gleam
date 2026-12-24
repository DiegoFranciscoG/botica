import botica_core/day
import botica_server/clock

/// A las 23:59 de Quito ya es el día siguiente en Londres, pero no aquí.
pub fn day_changes_at_midnight_in_ecuador_test() {
  // 2026-12-25 04:59:59 UTC
  assert day.to_iso(clock.at(1_798_174_799)) == "2026-12-24"
  assert day.to_iso(clock.at(1_798_174_800)) == "2026-12-25"
}
