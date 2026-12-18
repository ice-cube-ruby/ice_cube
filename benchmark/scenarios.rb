# Benchmark scenarios for ice_cube.
#
# Each scenario block runs once as setup and returns a callable. Only the
# callable is measured, so build schedules in the block and query them in the
# lambda. Scenario names are the keys used to compare two versions of the
# library, so renaming one loses its comparison for that pull request.
#
# The same copy of this file is run against both versions being compared.
# A scenario that uses an API missing from the older version is reported as
# "new" rather than failing the run.

module IceCubeBenchmark
  SCENARIOS = {}

  def self.scenario(name, &setup)
    raise ArgumentError, "duplicate scenario: #{name}" if SCENARIOS.key?(name)
    SCENARIOS[name] = setup
  end

  UTC_START = Time.utc(2020, 1, 1, 9, 0, 0)
  LOCAL_START = Time.local(2020, 1, 1, 9, 0, 0)
  FAR_FUTURE = Time.utc(2045, 6, 1, 0, 0, 0)

  def self.schedule(start = UTC_START, *rules)
    schedule = IceCube::Schedule.new(start)
    rules.each { |rule| schedule.add_recurrence_rule(rule) }
    schedule
  end

  # --- One scenario per frequency -------------------------------------------

  scenario "secondly: first 1000" do
    s = schedule(UTC_START, IceCube::Rule.secondly(30))
    -> { s.first(1000) }
  end

  scenario "minutely: first 1000" do
    s = schedule(UTC_START, IceCube::Rule.minutely(15))
    -> { s.first(1000) }
  end

  scenario "hourly + hour_of_day: first 500" do
    s = schedule(UTC_START, IceCube::Rule.hourly.hour_of_day(9, 12, 15, 18))
    -> { s.first(500) }
  end

  scenario "daily: first 365" do
    s = schedule(UTC_START, IceCube::Rule.daily)
    -> { s.first(365) }
  end

  scenario "weekly + day: first 300" do
    s = schedule(UTC_START, IceCube::Rule.weekly.day(:monday, :wednesday, :friday))
    -> { s.first(300) }
  end

  scenario "monthly + day_of_month(-1): first 120" do
    s = schedule(UTC_START, IceCube::Rule.monthly.day_of_month(-1))
    -> { s.first(120) }
  end

  scenario "monthly + day_of_week: first 120" do
    s = schedule(UTC_START, IceCube::Rule.monthly.day_of_week(tuesday: [1, -1]))
    -> { s.first(120) }
  end

  scenario "yearly + month_of_year + day_of_month: first 50" do
    s = schedule(UTC_START, IceCube::Rule.yearly.month_of_year(:march, :september).day_of_month(15))
    -> { s.first(50) }
  end

  scenario "yearly + day_of_year: first 50" do
    s = schedule(UTC_START, IceCube::Rule.yearly.day_of_year(100, -1))
    -> { s.first(50) }
  end

  # --- Expansions and filters -----------------------------------------------

  scenario "daily + hour/minute expansion: first 500" do
    s = schedule(UTC_START, IceCube::Rule.daily.hour_of_day(8, 13, 18).minute_of_hour(0, 30))
    -> { s.first(500) }
  end

  scenario "monthly + by_set_pos (last weekday): first 12" do
    rule = IceCube::Rule.monthly.day(:monday, :tuesday, :wednesday, :thursday, :friday).by_set_pos(-1)
    s = schedule(UTC_START, rule)
    -> { s.first(12) }
  end

  scenario "weekly + by_set_pos: first 100" do
    s = schedule(UTC_START, IceCube::Rule.weekly.day(:monday, :wednesday, :friday).by_set_pos(2))
    -> { s.first(100) }
  end

  scenario "count-terminated: all_occurrences" do
    s = schedule(UTC_START, IceCube::Rule.daily.count(365))
    -> { s.all_occurrences }
  end

  scenario "until-terminated: all_occurrences" do
    s = schedule(UTC_START, IceCube::Rule.weekly.until(UTC_START + 5 * 365 * 86_400))
    -> { s.all_occurrences }
  end

  # --- Exceptions and multiple rules ----------------------------------------

  scenario "daily + exception rule + exception times: first 365" do
    s = schedule(UTC_START, IceCube::Rule.daily)
    s.add_exception_rule(IceCube::Rule.weekly.day(:saturday, :sunday))
    50.times { |i| s.add_exception_time(UTC_START + i * 9 * 86_400) }
    -> { s.first(365) }
  end

  scenario "three rules + recurrence times: first 300" do
    s = schedule(
      UTC_START,
      IceCube::Rule.daily(3),
      IceCube::Rule.weekly.day(:tuesday),
      IceCube::Rule.monthly.day_of_month(1, 15)
    )
    20.times { |i| s.add_recurrence_time(UTC_START + i * 11 * 86_400 + 3600) }
    -> { s.first(300) }
  end

  # --- Queries far from start_time ------------------------------------------

  scenario "daily: occurrences_between 25 years after start" do
    s = schedule(UTC_START, IceCube::Rule.daily)
    -> { s.occurrences_between(FAR_FUTURE, FAR_FUTURE + 31 * 86_400) }
  end

  scenario "weekly + day: next_occurrence 25 years after start" do
    s = schedule(UTC_START, IceCube::Rule.weekly(2).day(:monday, :thursday))
    -> { s.next_occurrence(FAR_FUTURE) }
  end

  scenario "monthly: occurs_on? 25 years after start" do
    s = schedule(UTC_START, IceCube::Rule.monthly.day_of_month(1))
    date = Date.new(2045, 6, 1)
    -> { s.occurs_on?(date) }
  end

  scenario "hourly: previous_occurrence 1 year after start" do
    s = schedule(UTC_START, IceCube::Rule.hourly(6))
    from = UTC_START + 365 * 86_400
    -> { s.previous_occurrence(from) }
  end

  scenario "hourly: previous_occurrences(100) 1 year after start" do
    s = schedule(UTC_START, IceCube::Rule.hourly(6))
    from = UTC_START + 365 * 86_400
    -> { s.previous_occurrences(100, from) }
  end

  # Occurrences are a year apart, so a search backward from the query time
  # has a long way to go before it finds one.
  scenario "yearly: previous_occurrence 11 months after the last one" do
    s = schedule(UTC_START, IceCube::Rule.yearly)
    from = Time.utc(2030, 12, 1, 9, 0, 0)
    -> { s.previous_occurrence(from) }
  end

  # A count rule has to be enumerated from start_time to count its occurrences.
  scenario "daily + count: previous_occurrence after the last one" do
    s = schedule(UTC_START, IceCube::Rule.daily.count(1000))
    from = UTC_START + 1500 * 86_400
    -> { s.previous_occurrence(from) }
  end

  # Asks for more occurrences than exist, so every one of them is returned.
  scenario "minutely + until: previous_occurrences(5000) with 1008 existing" do
    s = schedule(UTC_START, IceCube::Rule.minutely(10).until(UTC_START + 7 * 86_400 - 1))
    from = UTC_START + 8 * 86_400
    -> { s.previous_occurrences(5000, from) }
  end

  scenario "daily + exception rule: previous_occurrence 3 years after start" do
    s = schedule(UTC_START, IceCube::Rule.daily)
    s.add_exception_rule(IceCube::Rule.weekly.day(:saturday, :sunday))
    from = UTC_START + 3 * 365 * 86_400
    -> { s.previous_occurrence(from) }
  end

  scenario "daily with duration: occurring_at? 1 year after start" do
    s = IceCube::Schedule.new(UTC_START, duration: 3600)
    s.add_recurrence_rule(IceCube::Rule.daily)
    time = UTC_START + 365 * 86_400 + 1800
    -> { s.occurring_at?(time) }
  end

  # --- Time classes ---------------------------------------------------------

  scenario "local Time, daily across DST: first 365" do
    s = schedule(LOCAL_START, IceCube::Rule.daily)
    -> { s.first(365) }
  end

  scenario "local Time, weekly + day across DST: first 300" do
    s = schedule(LOCAL_START, IceCube::Rule.weekly.day(:monday, :wednesday, :friday))
    -> { s.first(300) }
  end

  if defined?(ActiveSupport::TimeZone)
    ZONE_START = ActiveSupport::TimeZone["America/New_York"].local(2020, 1, 1, 9, 0, 0)

    scenario "TimeWithZone, daily across DST: first 365" do
      s = schedule(ZONE_START, IceCube::Rule.daily)
      -> { s.first(365) }
    end

    scenario "TimeWithZone, weekly + day across DST: first 300" do
      s = schedule(ZONE_START, IceCube::Rule.weekly.day(:monday, :wednesday, :friday))
      -> { s.first(300) }
    end

    scenario "TimeWithZone, monthly + day_of_week: first 120" do
      s = schedule(ZONE_START, IceCube::Rule.monthly.day_of_week(tuesday: [1, -1]))
      -> { s.first(120) }
    end

    scenario "TimeWithZone, hourly: occurrences_between 1 month" do
      s = schedule(ZONE_START, IceCube::Rule.hourly)
      from = ZONE_START + 300 * 86_400
      -> { s.occurrences_between(from, from + 31 * 86_400) }
    end

    scenario "TimeWithZone, daily: previous_occurrence 3 years after start" do
      s = schedule(ZONE_START, IceCube::Rule.daily)
      from = ZONE_START + 3 * 365 * 86_400
      -> { s.previous_occurrence(from) }
    end
  end

  # --- Building and serialization -------------------------------------------

  def self.complex_schedule
    s = IceCube::Schedule.new(UTC_START, duration: 3600)
    s.add_recurrence_rule(IceCube::Rule.weekly(2).day(:monday, :friday).hour_of_day(9, 17).count(100))
    s.add_recurrence_rule(IceCube::Rule.monthly.day_of_week(tuesday: [1, -1]).until(FAR_FUTURE))
    s.add_exception_rule(IceCube::Rule.yearly.month_of_year(:december))
    s.add_recurrence_time(UTC_START + 86_400)
    s.add_exception_time(UTC_START + 14 * 86_400)
    s
  end

  scenario "build a schedule with rules" do
    -> { complex_schedule }
  end

  scenario "to_ical" do
    s = complex_schedule
    -> { s.to_ical }
  end

  scenario "from_ical" do
    ical = complex_schedule.to_ical
    -> { IceCube::Schedule.from_ical(ical) }
  end

  scenario "to_hash" do
    s = complex_schedule
    -> { s.to_hash }
  end

  scenario "from_hash" do
    hash = complex_schedule.to_hash
    -> { IceCube::Schedule.from_hash(hash) }
  end

  scenario "to_yaml + from_yaml" do
    s = complex_schedule
    -> { IceCube::Schedule.from_yaml(s.to_yaml) }
  end

  scenario "to_s" do
    s = complex_schedule
    -> { s.to_s }
  end
end
