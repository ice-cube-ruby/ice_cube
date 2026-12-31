require File.dirname(__FILE__) + "/../spec_helper"
require "benchmark"

describe IceCube::Schedule do
  include IceCube

  it "yields itself for configuration" do
    t1 = Time.utc(2013, 2, 12, 12, 34, 56)
    schedule = IceCube::Schedule.new do |s|
      s.start_time = t1
    end
    expect(schedule.start_time).to eq(t1)
  end

  it "initializes with a start_time" do
    t1 = Time.local(2013, 2, 14, 0, 32, 0)
    schedule = IceCube::Schedule.new(t1)
    expect(schedule.start_time).to be_a Time
    expect(schedule.start_time).to eq(t1)
  end

  it "converts initialized DateTime to Time", expect_warnings: true do
    dt = DateTime.new(2013, 2, 14, 0, 32, 0)
    schedule = IceCube::Schedule.new(dt)
    expect(schedule.start_time).to be_a Time
    expect(schedule.start_time).to eq(Time.local(dt.year, dt.month, dt.day, dt.hour, dt.min, dt.sec))
  end

  describe :next_occurrence do
    it "should not raise an exception when calling next occurrence with no remaining occurrences" do
      schedule = IceCube::Schedule.new Time.now
      expect { schedule.next_occurrence }.not_to raise_error
    end

    it "should not skip ahead a day when called with a date" do
      schedule = IceCube::Schedule.new(Time.utc(2014, 1, 1, 12, 34, 56)) do |s|
        s.add_recurrence_rule IceCube::Rule.hourly
      end
      next_hour = schedule.next_occurrence(Date.new(2014, 1, 2))
      expect(next_hour).to eq Time.utc(2014, 1, 2, 0o0, 34, 56)
    end
  end

  describe :duration do
    it "should be based on end_time" do
      start = Time.now
      schedule = IceCube::Schedule.new(start)
      expect(schedule.duration).to eq(0)
      schedule.end_time = start + 3600
      expect(schedule.duration).to eq(3600)
    end

    it "should give precedence to :end_time option" do
      start = Time.now
      conflicting_options = {end_time: start + 600, duration: 1200}
      schedule = IceCube::Schedule.new(start, conflicting_options)
      expect(schedule.duration).to eq(600)
    end
  end

  describe :occurring_at? do
    it "should not capture multiple days when called with a date" do
      schedule = IceCube::Schedule.new do |s|
        s.start_time = Time.utc(2013, 12, 31, 23, 59, 50)
        s.duration = 20
        s.add_recurrence_rule IceCube::Rule.daily(2)
      end
      expect(schedule.occurring_at?(Date.new(2014, 1, 1))).to eq true
      expect(schedule.occurring_at?(Date.new(2014, 1, 2))).to eq false
    end
  end

  describe :recurrence_times do
    it "should start empty" do
      expect(IceCube::Schedule.new.recurrence_times).to be_empty
    end

    it "should include added times" do
      schedule = IceCube::Schedule.new(t0 = Time.now)
      schedule.add_recurrence_time(t1 = t0 + 3600)
      expect(schedule.recurrence_times).to eq([t1])
    end

    it "can include start time" do
      schedule = IceCube::Schedule.new(t0 = Time.now)
      schedule.add_recurrence_time(t0)
      expect(schedule.recurrence_times).to eq([t0])
    end
  end

  describe :conflicts_with? do
    it "should raise an error if both are not terminating" do
      schedules = 2.times.map do
        schedule = IceCube::Schedule.new(Time.now)
        schedule.rrule IceCube::Rule.daily
        schedule
      end
      expect do
        schedules.first.conflicts_with?(schedules.last)
      end.to raise_error(ArgumentError)
    end

    it "should not raise error if both are non-terminating closing time present" do
      schedule1 = IceCube::Schedule.new Time.now
      schedule1.rrule IceCube::Rule.weekly
      schedule2 = IceCube::Schedule.new Time.now
      schedule2.rrule IceCube::Rule.weekly
      expect do
        schedule1.conflicts_with?(schedule2, Time.now + IceCube::ONE_DAY)
      end.not_to raise_error
    end

    it "should not raise an error if one is non-terminating" do
      schedule1 = IceCube::Schedule.new Time.now
      schedule1.rrule IceCube::Rule.weekly
      schedule2 = IceCube::Schedule.new Time.now
      schedule2.rrule IceCube::Rule.weekly.until(Time.now)
      expect do
        schedule1.conflicts_with?(schedule2)
      end.not_to raise_error
    end

    it "should not raise an error if the other is non-terminating" do
      schedule1 = IceCube::Schedule.new Time.now
      schedule1.rrule IceCube::Rule.weekly.until(Time.now)
      schedule2 = IceCube::Schedule.new Time.now
      schedule2.rrule IceCube::Rule.weekly
      expect do
        schedule1.conflicts_with?(schedule2)
      end.not_to raise_error
    end

    it "should return true if conflict is present" do
      start_time = Time.now
      schedule1 = IceCube::Schedule.new(start_time)
      schedule1.rrule IceCube::Rule.daily
      schedule2 = IceCube::Schedule.new(start_time)
      schedule2.rrule IceCube::Rule.daily
      conflict = schedule1.conflicts_with?(schedule2, start_time + IceCube::ONE_DAY)
      expect(conflict).to be_truthy
    end

    it "should return false if conflict is not present" do
      start_time = Time.now
      schedule1 = IceCube::Schedule.new(start_time)
      schedule1.rrule IceCube::Rule.weekly.day(:tuesday)
      schedule2 = IceCube::Schedule.new(start_time)
      schedule2.rrule IceCube::Rule.weekly.day(:monday)
      conflict = schedule1.conflicts_with?(schedule2, start_time + IceCube::ONE_DAY)
      expect(conflict).to be_falsey
    end

    it "should return true if conflict is present based on duration" do
      start_time = Time.now
      schedule1 = IceCube::Schedule.new(start_time, duration: IceCube::ONE_DAY + 1)
      schedule1.rrule IceCube::Rule.weekly.day(:monday)
      schedule2 = IceCube::Schedule.new(start_time)
      schedule2.rrule IceCube::Rule.weekly.day(:tuesday)
      conflict = schedule1.conflicts_with?(schedule2, start_time + IceCube::ONE_WEEK)
      expect(conflict).to be_truthy
    end

    it "should return true if conflict is present based on duration - other way" do
      start_time = Time.now
      schedule1 = IceCube::Schedule.new(start_time)
      schedule1.rrule IceCube::Rule.weekly.day(:tuesday)
      schedule2 = IceCube::Schedule.new(start_time, duration: IceCube::ONE_DAY + 1)
      schedule2.rrule IceCube::Rule.weekly.day(:monday)
      conflict = schedule1.conflicts_with?(schedule2, start_time + IceCube::ONE_WEEK)
      expect(conflict).to be_truthy
    end

    it "should return false if conflict is past closing_time" do
      start_time = Time.local(2011, 1, 1, 12) # Sunday
      schedule1 = IceCube::Schedule.new(start_time)
      schedule1.rrule IceCube::Rule.weekly.day(:friday)
      schedule2 = IceCube::Schedule.new(start_time)
      schedule2.rrule IceCube::Rule.weekly.day(:friday)
      expect(schedule2.conflicts_with?(schedule1, start_time + IceCube::ONE_WEEK))
        .to be_truthy
      expect(schedule2.conflicts_with?(schedule1, start_time + IceCube::ONE_DAY))
        .to be_falsey
    end

    it "should return false if conflict is not present based on duration" do
      start_time = Time.now
      schedule1 = IceCube::Schedule.new(start_time, duration: IceCube::ONE_HOUR)
      schedule1.rrule IceCube::Rule.weekly.day(:monday)
      schedule2 = IceCube::Schedule.new(start_time, duration: IceCube::ONE_HOUR)
      schedule2.rrule IceCube::Rule.weekly.day(:tuesday)
      conflict = schedule1.conflicts_with?(schedule2, start_time + IceCube::ONE_WEEK)
      expect(conflict).to be_falsey
    end

    it "should return false if conflict is not present on same day based on duration" do
      start_time = Time.now
      schedule1 = IceCube::Schedule.new(start_time, duration: IceCube::ONE_HOUR)
      schedule1.rrule IceCube::Rule.daily
      schedule2 = IceCube::Schedule.new(start_time + 3600, duration: IceCube::ONE_HOUR)
      schedule2.rrule IceCube::Rule.daily
      conflict = schedule1.conflicts_with?(schedule2, start_time + IceCube::ONE_WEEK)
      expect(conflict).to be_falsey
    end

    it "should return true if conflict is present on same day based on duration" do
      start_time = Time.now
      schedule1 = IceCube::Schedule.new(start_time, duration: IceCube::ONE_HOUR)
      schedule1.rrule IceCube::Rule.daily
      schedule2 = IceCube::Schedule.new(start_time + 600, duration: IceCube::ONE_HOUR)
      schedule2.rrule IceCube::Rule.daily
      conflict = schedule1.conflicts_with?(schedule2, start_time + IceCube::ONE_WEEK)
      expect(conflict).to be_truthy
    end

    it "should return true if conflict is present and no recurrence" do
      start_time = Time.now
      schedule1 = IceCube::Schedule.new(start_time, duration: IceCube::ONE_HOUR)
      schedule1.add_recurrence_time(start_time)
      schedule2 = IceCube::Schedule.new(start_time + 600, duration: IceCube::ONE_HOUR)
      schedule2.add_recurrence_time(start_time + 600)
      conflict = schedule1.conflicts_with?(schedule2)
      expect(conflict).to be_truthy
      conflict = schedule2.conflicts_with?(schedule1)
      expect(conflict).to be_truthy
    end

    it "should return false if conflict is not present and no recurrence" do
      start_time = Time.now
      schedule1 = IceCube::Schedule.new(start_time, duration: IceCube::ONE_HOUR)
      schedule1.add_recurrence_time(start_time)
      schedule2 = IceCube::Schedule.new(start_time + IceCube::ONE_HOUR, duration: IceCube::ONE_HOUR)
      schedule2.add_recurrence_time(start_time + IceCube::ONE_HOUR)
      conflict = schedule1.conflicts_with?(schedule2)
      expect(conflict).to be_falsey
      conflict = schedule2.conflicts_with?(schedule1)
      expect(conflict).to be_falsey
    end

    it "should return false if conflict is not present and single recurrence" do
      start_time = Time.now
      schedule1 = IceCube::Schedule.new(start_time, duration: IceCube::ONE_HOUR)
      schedule1.add_recurrence_time(start_time)
      schedule2 = IceCube::Schedule.new(start_time + IceCube::ONE_HOUR, duration: IceCube::ONE_HOUR)
      schedule2.rrule IceCube::Rule.daily
      conflict = schedule1.conflicts_with?(schedule2)
      expect(conflict).to be_falsey
      conflict = schedule2.conflicts_with?(schedule1)
      expect(conflict).to be_falsey
    end

    it "should return true if conflict is present and single recurrence" do
      start_time = Time.now
      schedule1 = IceCube::Schedule.new(start_time, duration: IceCube::ONE_HOUR)
      schedule1.add_recurrence_time(start_time)
      schedule2 = IceCube::Schedule.new(start_time + 600, duration: IceCube::ONE_HOUR)
      schedule2.rrule IceCube::Rule.daily
      conflict = schedule1.conflicts_with?(schedule2)
      expect(conflict).to be_truthy
      conflict = schedule2.conflicts_with?(schedule1)
      expect(conflict).to be_truthy
    end

    it "should return false if conflict is not present and single recurrence and time originally specified as Time" do
      start_time = Time.local(2020, 9, 21, 11, 30, 0)
      schedule1 = IceCube::Schedule.new(start_time, duration: IceCube::ONE_HOUR)
      schedule1.add_recurrence_time(start_time)
      schedule2 = IceCube::Schedule.new(start_time + IceCube::ONE_HOUR, duration: IceCube::ONE_HOUR)
      schedule2.add_recurrence_time(start_time + IceCube::ONE_HOUR)
      conflict = schedule1.conflicts_with?(schedule2)
      expect(conflict).to be_falsey
      conflict = schedule2.conflicts_with?(schedule1)
      expect(conflict).to be_falsey
    end
  end

  describe :each do
    it "should be able to yield occurrences for a schedule" do
      schedule = IceCube::Schedule.new
      schedule.add_recurrence_rule IceCube::Rule.daily
      i = 0
      answers = []
      schedule.each_occurrence do |time|
        answers << time
        i += 1
        break if i > 9
      end
      expect(answers).to eq(schedule.first(10))
    end

    it "should return self" do
      schedule = IceCube::Schedule.new
      expect(schedule.each_occurrence { |s| }).to eq(schedule)
    end

    it "should stop itself when hitting the end of a schedule" do
      schedule = IceCube::Schedule.new(t0 = Time.now)
      t1 = t0 + 24 * IceCube::ONE_DAY
      schedule.add_recurrence_time t1
      answers = []
      schedule.each_occurrence { |t| answers << t }
      expect(answers).to eq([t0, t1])
    end
  end

  describe :all_occurrences_enumerator do
    it "should be equivalent to all_occurrences in terms of arrays" do
      schedule = IceCube::Schedule.new(Time.now, duration: IceCube::ONE_HOUR)
      schedule.add_recurrence_rule IceCube::Rule.daily.until(Time.now + 3 * IceCube::ONE_DAY)
      expect(schedule.all_occurrences).to match_array(schedule.all_occurrences_enumerator.to_a)
    end
  end

  describe :remaining_occurrences_enumerator do
    it "should be equivalent to remaining_occurrences in terms of arrays" do
      schedule = IceCube::Schedule.new(Time.now, duration: IceCube::ONE_HOUR)
      schedule.add_recurrence_rule IceCube::Rule.daily.until(Time.now + 3 * IceCube::ONE_DAY)
      expect(schedule.remaining_occurrences).to match_array(schedule.remaining_occurrences_enumerator.to_a)
    end
  end

  describe :occurrences_between_enumerator do
    it "should be equivalent to occurrences_between in terms of arrays" do
      start_time = Time.now
      schedule = IceCube::Schedule.new(start_time)
      schedule.add_recurrence_rule IceCube::Rule.daily.count(3)
      closing_time = start_time + 2 * IceCube::ONE_DAY

      expect(schedule.occurrences_between_enumerator(start_time, closing_time)).to be_an(Enumerator)
      expect(schedule.occurrences_between_enumerator(start_time, closing_time).to_a)
        .to eq(schedule.occurrences_between(start_time, closing_time))
    end

    it "lazily yields occurrences from a non-terminating schedule" do
      start_time = Time.utc(2020, 1, 1)
      schedule = IceCube::Schedule.new(start_time)
      schedule.add_recurrence_rule IceCube::Rule.daily

      enumerator = schedule.occurrences_between_enumerator(start_time, nil)

      expect(enumerator.next).to eq(start_time)
      expect(enumerator.next).to eq(start_time + IceCube::ONE_DAY)
      expect(enumerator.next).to eq(start_time + 2 * IceCube::ONE_DAY)
    end

    it "includes occurrences that span the opening time when requested" do
      start_time = Time.utc(2020, 1, 1)
      schedule = IceCube::Schedule.new(start_time, duration: IceCube::ONE_DAY)
      schedule.add_recurrence_rule IceCube::Rule.daily.count(3)
      opening_time = start_time + IceCube::ONE_DAY / 2
      closing_time = start_time + IceCube::ONE_DAY

      expect(schedule.occurrences_between_enumerator(opening_time, closing_time, spans: true).to_a)
        .to eq([start_time, start_time + IceCube::ONE_DAY])
    end

    it "excludes occurrences outside both ends of the window" do
      start_time = Time.utc(2020, 1, 1)
      schedule = IceCube::Schedule.new(start_time)
      schedule.add_recurrence_rule IceCube::Rule.daily.count(4)
      opening_time = start_time + IceCube::ONE_DAY
      closing_time = start_time + 2 * IceCube::ONE_DAY

      expect(schedule.occurrences_between_enumerator(opening_time, closing_time).to_a)
        .to eq([opening_time, closing_time])
    end

    it "defaults a nil opening time to the schedule start" do
      start_time = Time.utc(2020, 1, 1)
      schedule = IceCube::Schedule.new(start_time)
      schedule.add_recurrence_rule IceCube::Rule.daily.count(4)
      closing_time = start_time + IceCube::ONE_DAY

      expect(schedule.occurrences_between(nil, closing_time)).to eq([start_time, closing_time])
      expect(schedule.occurrences_between_enumerator(nil, closing_time).to_a)
        .to eq([start_time, closing_time])
      expect(schedule.occurs_between?(nil, closing_time)).to be true
    end

    it "keeps a nil closing time unbounded when the opening time is nil" do
      start_time = Time.utc(2020, 1, 1)
      schedule = IceCube::Schedule.new(start_time)
      schedule.add_recurrence_rule IceCube::Rule.daily.count(3)

      expect(schedule.occurrences_between(nil, nil)).to eq([
        start_time,
        start_time + IceCube::ONE_DAY,
        start_time + 2 * IceCube::ONE_DAY
      ])
    end

    it "defaults a nil opening time to the schedule start when matching spans" do
      start_time = Time.utc(2020, 1, 1)
      schedule = IceCube::Schedule.new(start_time, duration: IceCube::ONE_HOUR)
      schedule.add_recurrence_rule IceCube::Rule.daily.count(4)
      closing_time = start_time + IceCube::ONE_DAY

      expect(schedule.occurrences_between(nil, closing_time, spans: true)).to eq([start_time, closing_time])
      expect(schedule.occurring_between?(nil, closing_time)).to be true
      expect(schedule.occurring_between?(nil, start_time - IceCube::ONE_DAY)).to be false
    end
  end

  describe :all_occurrences do
    it "has end times for each occurrence" do
      schedule = IceCube::Schedule.new(Time.now, duration: IceCube::ONE_HOUR)
      schedule.add_recurrence_rule IceCube::Rule.daily.until(Time.now + 3 * IceCube::ONE_DAY)
      schedule.all_occurrences.all? { |o| expect(o.end_time).to eq(o + IceCube::ONE_HOUR) }
    end

    it "should include its start time when empty" do
      schedule = IceCube::Schedule.new(t0 = Time.now)
      expect(schedule.all_occurrences).to eq([t0])
    end

    it "should have one occurrence with one recurrence time at start_time" do
      schedule = IceCube::Schedule.new(t0 = Time.local(2012, 12, 12, 12, 12, 12))
      schedule.add_recurrence_time t0
      expect(schedule.all_occurrences).to eq([t0])
    end

    it "should have two occurrences with a recurrence time after start_time" do
      schedule = IceCube::Schedule.new(t0 = Time.local(2012, 12, 12, 12, 12, 12))
      schedule.add_recurrence_time t1 = Time.local(2013, 1, 13, 1, 13, 1)
      expect(schedule.all_occurrences).to eq([t0, t1])
    end

    it "should return an error if there is nothing to stop it" do
      schedule = IceCube::Schedule.new
      schedule.rrule IceCube::Rule.daily
      expect do
        schedule.all_occurrences
      end.to raise_error(ArgumentError)
    end

    it "should consider count limits separately for multiple rules" do
      schedule = IceCube::Schedule.new
      schedule.rrule IceCube::Rule.minutely.count(3)
      schedule.rrule IceCube::Rule.daily.count(3)
      expect(schedule.all_occurrences.size).to eq(5)
    end

    it "should consume counts for overlapping occurrences across rules" do
      start_time = Time.new(2019, 1, 1)
      schedule = IceCube::Schedule.new(start_time)
      schedule.rrule IceCube::Rule.daily.count(2)
      schedule.rrule IceCube::Rule.daily.count(2)
      expect(schedule.all_occurrences).to eq([start_time, start_time + ONE_DAY])
    end

    it "should apply count limits independently across multiple rules without overlap" do
      start_time = Time.new(2019, 1, 1)
      schedule = IceCube::Schedule.new(start_time)
      schedule.rrule IceCube::Rule.monthly.day_of_month(1).count(12)
      schedule.rrule IceCube::Rule.monthly.day_of_month(15).count(12)
      occurrences = schedule.occurrences_between(start_time, Time.new(2021, 1, 1))
      expect(occurrences.size).to eq(24)
    end
  end

  describe :next_occurrences do
    let(:nonsense) { IceCube::Rule.monthly.day_of_week(monday: [1]).day_of_month(31) }

    it "should be able to calculate next occurrences ignoring excluded times" do
      start_time = Time.now
      schedule = IceCube::Schedule.new start_time
      schedule.rrule IceCube::Rule.daily(1)
      schedule.extime start_time + IceCube::ONE_DAY
      occurrences = schedule.next_occurrences(2, start_time) # 3 occurrences in the next year
      expect(occurrences).to eq([
        start_time + IceCube::ONE_DAY * 2,
        start_time + IceCube::ONE_DAY * 3
      ])
    end

    it "should be empty if nothing is found before closing time" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2013, 1, 1)) do |s|
        next_year = Date.new(t0.year + 1, t0.month, t0.day)
        s.add_recurrence_rule nonsense.until(next_year)
      end
      trap_infinite_loop_beyond(24)
      expect(schedule.next_occurrences(1)).to be_empty
    end

    it "should not skip ahead a day when called with a date" do
      schedule = IceCube::Schedule.new(Time.utc(2014, 1, 1, 12, 34, 56)) do |s|
        s.add_recurrence_rule IceCube::Rule.hourly
      end
      next_hours = schedule.next_occurrences(2, Date.new(2014, 1, 2))
      expect(next_hours).to eq [Time.utc(2014, 1, 2, 0o0, 34, 56),
        Time.utc(2014, 1, 2, 0o1, 34, 56)]
    end
  end

  describe :next_occurrence do
    it "should be able to calculate the next occurrence past an exception time" do
      start_time = Time.now
      schedule = IceCube::Schedule.new start_time
      schedule.rrule IceCube::Rule.daily(1)
      schedule.extime start_time + IceCube::ONE_DAY
      occurrence = schedule.next_occurrence(start_time) # 3 occurrences in the next year
      expect(occurrence).to eq(start_time + IceCube::ONE_DAY * 2)
    end

    it "should respect time zone info for a local future time [#115]" do
      start_time = Time.local(Time.now.year + 1, 7, 1, 0, 0, 0)
      compare_time_zone_info(start_time)
    end

    it "should respect time zone info for a local past time [#115]" do
      start_time = Time.local(Time.now.year - 1, 7, 1, 0, 0, 0)
      compare_time_zone_info(start_time)
    end

    it "should respect time zone info for a utc past time [#115]" do
      start_time = Time.utc(Time.now.year - 1, 7, 1, 0, 0, 0)
      compare_time_zone_info(start_time)
    end

    it "should respect time zone info for a utc future time [#115]" do
      start_time = Time.utc(Time.now.year + 1, 7, 1, 0, 0, 0)
      compare_time_zone_info(start_time)
    end

    it "should respect time zone info for a offset past time [#115]" do
      start_time = Time.utc(Time.now.year - 1, 7, 1, 0, 0, 0).localtime("-05:00")
      compare_time_zone_info(start_time)
    end

    it "should respect time zone info for a offset future time [#115]" do
      start_time = Time.utc(Time.now.year + 1, 7, 1, 0, 0, 0).localtime("-05:00")
      compare_time_zone_info(start_time)
    end
  end

  describe :spans do
    it "should find occurrence in past with duration beyond the start time" do
      t0 = Time.utc(2015, 10, 1, 15, 31)
      schedule = IceCube::Schedule.new(t0, duration: 2 * IceCube::ONE_HOUR)
      schedule.add_recurrence_rule IceCube::Rule.daily
      next_occ = schedule.next_occurrence(t0 + IceCube::ONE_HOUR, spans: true)
      expect(next_occ).to eq(t0)
    end

    it "should include occurrence in past with duration beyond the start time" do
      t0 = Time.utc(2015, 10, 1, 15, 31)
      schedule = IceCube::Schedule.new(t0, duration: 2 * IceCube::ONE_HOUR)
      schedule.add_recurrence_rule IceCube::Rule.daily.count(2)
      occs = schedule.next_occurrences(10, t0 + IceCube::ONE_HOUR, spans: true)
      expect(occs).to eq([t0, t0 + IceCube::ONE_DAY])
    end

    it "should allow duration span on remaining_occurrences" do
      t0 = Time.utc(2015, 10, 1, 0o0, 0o0)
      schedule = IceCube::Schedule.new(t0, duration: IceCube::ONE_DAY)
      schedule.add_recurrence_rule IceCube::Rule.daily.count(3)
      occs = schedule.remaining_occurrences(t0 + IceCube::ONE_DAY + IceCube::ONE_HOUR, spans: true)
      expect(occs).to eq([t0 + IceCube::ONE_DAY, t0 + 2 * IceCube::ONE_DAY])
    end

    it "should include occurrences with duration spanning the requested start time" do
      t0 = Time.utc(2015, 10, 1, 15, 31)
      schedule = IceCube::Schedule.new(t0, duration: 30 * IceCube::ONE_DAY)
      long_event = schedule.remaining_occurrences_enumerator(t0 + IceCube::ONE_DAY, spans: true).take(1)
      expect(long_event).to eq([t0])
    end

    it "should find occurrences between including previous one with duration spanning start" do
      t0 = Time.utc(2015, 10, 1, 10, 0o0)
      schedule = IceCube::Schedule.new(t0, duration: IceCube::ONE_HOUR)
      schedule.add_recurrence_rule IceCube::Rule.hourly.count(10)
      occs = schedule.occurrences_between(t0 + IceCube::ONE_HOUR + 1, t0 + 3 * IceCube::ONE_HOUR + 1, spans: true)
      expect(occs.length).to eq(3)
    end

    it "should include long occurrences starting before and ending after" do
      t0 = Time.utc(2015, 10, 1, 0o0, 0o0)
      schedule = IceCube::Schedule.new(t0, duration: IceCube::ONE_DAY)
      occs = schedule.occurrences_between(t0 + IceCube::ONE_HOUR, t0 + IceCube::ONE_DAY - IceCube::ONE_HOUR, spans: true)
      expect(occs).to eq([t0])
    end

    it "should not find occurrence with duration ending on start time" do
      t0 = Time.utc(2015, 10, 1, 12, 0o0)
      schedule = IceCube::Schedule.new(t0, duration: IceCube::ONE_HOUR)
      expect(schedule.occurs_between?(t0 + IceCube::ONE_HOUR, t0 + 2 * IceCube::ONE_HOUR, spans: true)).to be_falsey
    end

    it "should quickly fetch a future time from a recurring schedule" do
      t0 = Time.utc(2000, 10, 1, 0o0, 0o0)
      t1 = Time.utc(2015, 10, 1, 12, 0o0)
      schedule = IceCube::Schedule.new(t0, duration: IceCube::ONE_HOUR - 1)
      schedule.add_recurrence_rule IceCube::Rule.hourly
      occ = nil
      timing = Benchmark.realtime do
        occ = schedule.remaining_occurrences_enumerator(t1, spans: true).take(1)
      end
      expect(timing).to be < 0.1
      expect(occ).to eq([t1])
    end

    it "should not include occurrence ending on start time" do
      t0 = Time.utc(2015, 10, 1, 10, 0o0)
      schedule = IceCube::Schedule.new(t0, duration: IceCube::ONE_HOUR / 2)
      schedule.add_recurrence_rule IceCube::Rule.minutely(30).count(6)
      third_occ = schedule.next_occurrence(t0 + IceCube::ONE_HOUR, spans: true)
      expect(third_occ).to eq(t0 + IceCube::ONE_HOUR)
    end
  end

  describe :previous_occurrence do
    it "returns the previous occurrence for a time in the schedule" do
      t0 = Time.utc(2013, 5, 18, 12, 34)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.daily
      previous = schedule.previous_occurrence(t0 + 2 * IceCube::ONE_DAY)
      expect(previous).to eq(t0 + IceCube::ONE_DAY)
    end

    it "does not enumerate every occurrence since the start time" do
      t0 = Time.utc(2013, 5, 18, 12, 34)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.daily
      count = 0
      allow(schedule).to receive(:next_time).and_wrap_original do |m, *args|
        count += 1
        m.call(*args)
      end
      previous = schedule.previous_occurrence(Time.utc(2025, 11, 7, 12, 0))
      expect(previous).to eq(Time.utc(2025, 11, 6, 12, 34))
      expect(count).to be < 5
    end

    it "enumerates a count-limited schedule only once" do
      t0 = Time.utc(2013, 5, 18, 12, 34)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.daily.count(50)
      count = 0
      allow(schedule).to receive(:next_time).and_wrap_original do |m, *args|
        count += 1
        m.call(*args)
      end
      previous = schedule.previous_occurrence(Time.utc(2025, 11, 7, 12, 0))
      expect(previous).to eq(t0 + 49 * IceCube::ONE_DAY)
      expect(count).to be <= 51
    end

    it "returns nil given the start time" do
      t0 = Time.utc(2013, 5, 18, 12, 34)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.daily
      previous = schedule.previous_occurrence(t0)
      expect(previous).to be_nil
    end

    it "should not skip back a day when called with a date" do
      schedule = IceCube::Schedule.new(Time.utc(2014, 1, 1, 12, 34, 56)) do |s|
        s.add_recurrence_rule IceCube::Rule.hourly
      end
      prev_hour = schedule.previous_occurrence(Date.new(2014, 1, 2))
      expect(prev_hour).to eq Time.utc(2014, 1, 1, 23, 34, 56)
    end
  end

  describe :previous_occurrences do
    it "returns an array of previous occurrences from a given time" do
      t0 = Time.utc(2013, 5, 18, 12, 34)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.daily
      previous = schedule.previous_occurrences(2, t0 + 3 * IceCube::ONE_DAY)
      expect(previous).to eq([t0 + IceCube::ONE_DAY, t0 + 2 * IceCube::ONE_DAY])
    end

    it "limits the returned occurrences to a given count" do
      t0 = Time.utc(2013, 5, 18, 12, 34)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.daily
      previous = schedule.previous_occurrences(999, t0 + 2 * IceCube::ONE_DAY)
      expect(previous).to eq([t0, t0 + IceCube::ONE_DAY])
    end

    it "returns empty array given the start time" do
      t0 = Time.utc(2013, 5, 18, 12, 34)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.daily
      previous = schedule.previous_occurrences(2, t0)
      expect(previous).to eq([])
    end

    it "does not enumerate every occurrence since the start time" do
      t0 = Time.utc(2013, 5, 18, 12, 34)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.daily
      count = 0
      allow(schedule).to receive(:next_time).and_wrap_original do |m, *args|
        count += 1
        m.call(*args)
      end
      previous = schedule.previous_occurrences(3, Time.utc(2025, 11, 7, 12, 0))
      expect(previous).to eq([
        Time.utc(2025, 11, 4, 12, 34),
        Time.utc(2025, 11, 5, 12, 34),
        Time.utc(2025, 11, 6, 12, 34)
      ])
      expect(count).to be < 15
    end

    it "enumerates each occurrence once when fewer than num occurrences exist" do
      t0 = Time.utc(2013, 5, 18, 12, 34)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.hourly.until(t0 + 99 * IceCube::ONE_HOUR)
      count = 0
      allow(schedule).to receive(:next_time).and_wrap_original do |m, *args|
        count += 1
        m.call(*args)
      end
      previous = schedule.previous_occurrences(200, t0 + 10 * IceCube::ONE_DAY)
      expect(previous.size).to eq(100)
      expect(count).to be < 110
    end

    it "returns every earlier occurrence when num is infinite" do
      t0 = Time.utc(2013, 5, 18, 12, 34)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.daily
      previous = schedule.previous_occurrences(Float::INFINITY, t0 + 3 * IceCube::ONE_DAY)
      expect(previous).to eq([t0, t0 + IceCube::ONE_DAY, t0 + 2 * IceCube::ONE_DAY])
    end

    it "returns the same occurrences as a full enumeration" do
      t0 = Time.utc(2013, 5, 18, 12, 34, 0.25r)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.hourly(5)
      schedule.add_recurrence_time t0 + 3 * IceCube::ONE_DAY + 30 * IceCube::ONE_MINUTE
      schedule.add_exception_time t0 + 50 * IceCube::ONE_HOUR
      from = t0 + 9 * IceCube::ONE_DAY + 0.75r
      all = schedule.occurrences(from - 1)
      [1, 5, 13, 14, 30, 41, 100].each do |num|
        expect(schedule.previous_occurrences(num, from)).to eq(all.last(num))
      end
    end

    it "should not skip back a day when called with a date" do
      schedule = IceCube::Schedule.new(Time.utc(2014, 1, 1, 12, 34, 56)) do |s|
        s.add_recurrence_rule IceCube::Rule.hourly
      end
      prev_hours = schedule.previous_occurrences(2, Date.new(2014, 1, 2))
      expect(prev_hours).to eq [Time.utc(2014, 1, 1, 22, 34, 56),
        Time.utc(2014, 1, 1, 23, 34, 56)]
    end
  end

  describe :last do
    it "returns the last occurrence for a terminating schedule" do
      t0 = Time.utc(2013, 5, 18, 12, 34)
      t1 = Time.utc(2013, 5, 31, 12, 34)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.daily.until(t1 + 1)
      expect(schedule.last).to eq(t1)
    end

    it "returns an array of occurrences given a number" do
      t0 = Time.utc(2013, 5, 18, 12, 34)
      t1 = Time.utc(2013, 5, 31, 12, 34)
      schedule = IceCube::Schedule.new(t0)
      schedule.add_recurrence_rule IceCube::Rule.daily.until(t1 + 1)
      expect(schedule.last(2)).to eq([t1 - IceCube::ONE_DAY, t1])
    end

    it "raises an error for a non-terminating schedule" do
      schedule = IceCube::Schedule.new
      schedule.add_recurrence_rule IceCube::Rule.daily
      expect { schedule.last }.to raise_error(ArgumentError)
    end
  end

  describe :start_time= do
    it "should modify start date in rrule_occurrence_heads when changed" do
      schedule = IceCube::Schedule.new(Time.now - 1000)
      schedule.rrule IceCube::Rule.daily
      schedule.start_time = Time.now
      expect(Time.now - schedule.first.start_time).to be < 100
    end
  end

  describe :recurrence_rules do
    it "should not include rules for single occurrences" do
      schedule = IceCube::Schedule.new Time.now
      schedule.add_recurrence_time Time.now
      expect(schedule.rrules).to be_empty
    end
  end

  describe :remove_recurrence_rule do
    it "should be able to one rule based on the comparator" do
      schedule = IceCube::Schedule.new Time.now
      schedule.rrule IceCube::Rule.daily
      schedule.rrule IceCube::Rule.daily(2)
      schedule.remove_recurrence_rule schedule.rrules.first
      expect(schedule.rrules.count).to eq(1)
    end

    it "should be able to remove multiple rules based on the comparator" do
      schedule = IceCube::Schedule.new Time.now
      schedule.rrule IceCube::Rule.daily
      schedule.rrule IceCube::Rule.daily
      schedule.remove_recurrence_rule schedule.rrules.first
      expect(schedule.rrules).to be_empty
    end

    it "should return the rule that was removed" do
      schedule = IceCube::Schedule.new Time.now
      rule = IceCube::Rule.daily
      schedule.rrule rule
      rule2 = schedule.remove_recurrence_rule rule
      expect([rule]).to eq(rule2)
    end

    it "should return [] if nothing was removed" do
      schedule = IceCube::Schedule.new Time.now
      rule = IceCube::Rule.daily
      expect(schedule.remove_recurrence_rule(rule)).to eq([])
    end
  end

  describe :remove_recurrence_time do
    it "should be able to remove a recurrence date from a schedule" do
      time = Time.now
      schedule = IceCube::Schedule.new(time)
      schedule.add_recurrence_time time
      schedule.remove_recurrence_time time
      expect(schedule.recurrence_times).to be_empty
    end

    it "should return the time that was removed" do
      schedule = IceCube::Schedule.new Time.now
      time = Time.now
      schedule.rtime time
      expect(schedule.remove_rtime(time)).to eq(time)
    end

    it "should return nil if the date was not in the schedule" do
      schedule = IceCube::Schedule.new Time.now
      expect(schedule.remove_recurrence_time(Time.now)).to be_nil
    end
  end

  describe :remove_exception_time do
    it "should be able to remove a exception date from a schedule" do
      time = Time.now
      schedule = IceCube::Schedule.new(time)
      schedule.extime time
      schedule.remove_exception_time time
      expect(schedule.exception_times).to be_empty
    end

    it "should return the date that was removed" do
      schedule = IceCube::Schedule.new Time.now
      time = Time.now
      schedule.extime time
      expect(schedule.remove_extime(time)).to eq(time)
    end

    it "should return nil if the date was not in the schedule" do
      schedule = IceCube::Schedule.new Time.now
      expect(schedule.remove_exception_time(Time.now)).to be_nil
    end

    it "should restore the occurrence at a removed exception time" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1))
      schedule.rrule IceCube::Rule.hourly.count(3)
      schedule.extime t0 + ONE_HOUR
      expect(schedule.all_occurrences).to eq([t0, t0 + 2 * ONE_HOUR])
      schedule.remove_exception_time t0 + ONE_HOUR
      expect(schedule.all_occurrences).to eq([t0, t0 + ONE_HOUR, t0 + 2 * ONE_HOUR])
    end

    it "should allow an exception time to be added again after removal" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1))
      schedule.rrule IceCube::Rule.hourly.count(3)
      schedule.extime t0 + ONE_HOUR
      schedule.remove_exception_time t0 + ONE_HOUR
      schedule.extime t0 + ONE_HOUR
      expect(schedule.exception_times).to eq([t0 + ONE_HOUR])
      expect(schedule.all_occurrences).to eq([t0, t0 + 2 * ONE_HOUR])
    end

    it "should restore every occurrence when several exception times are removed in a row" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1))
      schedule.rrule IceCube::Rule.hourly.count(4)
      schedule.extime t0 + ONE_HOUR
      schedule.extime t0 + 2 * ONE_HOUR
      expect(schedule.all_occurrences).to eq([t0, t0 + 3 * ONE_HOUR])
      schedule.remove_exception_time t0 + ONE_HOUR
      schedule.remove_exception_time t0 + 2 * ONE_HOUR
      expect(schedule.all_occurrences).to eq([0, 1, 2, 3].map { |h| t0 + h * ONE_HOUR })
    end

    it "should keep a copy and its original consistent with their exception times" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1))
      schedule.rrule IceCube::Rule.hourly.count(4)
      schedule.extime t0 + ONE_HOUR
      schedule.all_occurrences
      copy = schedule.dup
      copy.remove_exception_time t0 + ONE_HOUR
      copy.extime t0 + 2 * ONE_HOUR
      [schedule, copy].each do |s|
        expect(s.all_occurrences).to eq([0, 1, 2, 3].map { |h| t0 + h * ONE_HOUR } - s.exception_times)
      end
    end

    it "should keep the other exception times when the time to remove is not set" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1))
      schedule.rrule IceCube::Rule.hourly.count(3)
      schedule.extime t0 + ONE_HOUR
      expect(schedule.remove_exception_time(t0 + 2 * ONE_HOUR)).to be_nil
      expect(schedule.all_occurrences).to eq([t0, t0 + 2 * ONE_HOUR])
    end
  end

  describe :add_exception_time do
    it "should not add the same exception time twice" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1))
      2.times { schedule.extime t0 + ONE_HOUR }
      expect(schedule.exception_times).to eq([t0 + ONE_HOUR])
    end

    it "should keep exception times that differ by a fraction of a second" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1))
      schedule.extime t0
      schedule.extime t0 + 0.5
      expect(schedule.exception_times).to eq([t0, t0 + 0.5])
    end

    it "should skip an exception time given in another time zone" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1))
      schedule.rrule IceCube::Rule.hourly.count(3)
      schedule.extime((t0 + ONE_HOUR).getlocal("+09:00"))
      expect(schedule.all_occurrences).to eq([t0, t0 + 2 * ONE_HOUR])
    end

    it "should accept an occurrence and still serialize" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1), duration: ONE_HOUR)
      schedule.rrule IceCube::Rule.hourly.count(3)
      schedule.extime schedule.next_occurrence(t0)

      expect(schedule.exception_times.map(&:class)).to eq([Time])
      expect(schedule.all_occurrences).to eq([t0, t0 + 2 * ONE_HOUR])
      expect(schedule.to_hash[:extimes]).to eq([t0 + ONE_HOUR])
      expect(schedule.to_ical).to include("EXDATE:20100101T010000Z")
      expect(IceCube::Schedule.from_yaml(schedule.to_yaml).all_occurrences).to eq([t0, t0 + 2 * ONE_HOUR])
    end

    it "should combine exception times with exception rules" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1))
      schedule.rrule IceCube::Rule.hourly.count(6)
      schedule.extime t0 + ONE_HOUR
      schedule.exrule IceCube::Rule.hourly(2)
      expect(schedule.all_occurrences).to eq([t0 + 3 * ONE_HOUR, t0 + 5 * ONE_HOUR])
    end

    it "should handle thousands of exception times quickly" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1))
      schedule.rrule IceCube::Rule.minutely(15).until(t0 + 32 * ONE_DAY)
      (ONE_DAY...31 * ONE_DAY).step(15 * ONE_MINUTE) { |offset| schedule.extime t0 + offset }
      expect(schedule.exception_times.size).to eq(2880)
      expect(schedule.all_occurrences.size).to eq(2 * 96 + 1)
    end
  end

  describe "bounded exception rules" do
    let(:start) { Time.utc(2026, 1, 1) }

    it "continues after an inclusive until boundary and applies later exceptions" do
      schedule = IceCube::Schedule.new(start)
      schedule.rrule IceCube::Rule.daily.count(6)
      schedule.exrule IceCube::Rule.daily.until(start + ONE_DAY)
      schedule.exrule IceCube::Rule.daily(3)
      expect(schedule.all_occurrences).to eq([2, 4, 5].map { |d| start + d * ONE_DAY })
    end

    it "resumes lazy enumeration after the last day of a date-only exception" do
      noon = start + 12 * ONE_HOUR
      schedule = IceCube::Schedule.new(noon)
      schedule.rrule IceCube::Rule.daily
      schedule.exrule IceCube::Rule.daily.until(Date.new(2026, 1, 2))

      occurrences = schedule.occurrences_between_enumerator(noon, noon + 3 * ONE_DAY)
      expect(occurrences.to_a).to eq([noon + 2 * ONE_DAY, noon + 3 * ONE_DAY])
    end

    it "counts exception occurrences independently of sparse inclusions and explicit exclusions" do
      schedule = IceCube::Schedule.new(start)
      schedule.rrule IceCube::Rule.daily(2).count(4)
      schedule.extime start
      schedule.exrule IceCube::Rule.daily.count(3)
      expected = [4, 6].map { |d| start + d * ONE_DAY }
      expect(schedule.all_occurrences).to eq(expected)
      expect(schedule.occurrences_between(start + 2 * ONE_DAY, expected.last)).to eq(expected)
      expect(schedule.all_occurrences).to eq(expected)
    end

    it "keeps overlapping counted exception rules independent of their evaluation order" do
      schedule = IceCube::Schedule.new(start)
      schedule.rrule IceCube::Rule.daily.count(6)
      schedule.exrule IceCube::Rule.daily.count(2)
      schedule.exrule IceCube::Rule.daily(2).count(2)
      expect(schedule.all_occurrences).to eq([3, 4, 5].map { |d| start + d * ONE_DAY })
    end

    it "isolates a shared exception rule across schedules enumerated in turn" do
      exception = IceCube::Rule.daily.count(2)
      left, right = [start, start + ONE_DAY].map do |origin|
        schedule = IceCube::Schedule.new(origin)
        schedule.rrule IceCube::Rule.daily.count(5)
        schedule.exrule exception
        schedule.all_occurrences_enumerator
      end
      expect(left.next).to eq(start + 2 * ONE_DAY)
      expect(right.next).to eq(start + 3 * ONE_DAY)
      expect(left.next).to eq(start + 3 * ONE_DAY)
      expect(right.next).to eq(start + 4 * ONE_DAY)
    end

    it "matches counted exceptions by whole second for fractional recurrence times" do
      schedule = IceCube::Schedule.new(start)
      [1.75, 2.25, 4.25].each { |offset| schedule.rtime start + offset }
      schedule.exrule IceCube::Rule.secondly(2).count(2)
      expect(schedule.all_occurrences).to eq([start + 1.75, start + 4.25])
    end

    it "checks a duration at a time after the counted exceptions end" do
      schedule = IceCube::Schedule.new(start, duration: ONE_HOUR)
      schedule.rrule IceCube::Rule.daily
      schedule.exrule IceCube::Rule.daily.count(1)
      expect(schedule.occurring_at?(start)).to be(false)
      expect(schedule.occurring_at?(start + ONE_DAY)).to be(true)
    end

    it "fast-forwards the inclusion rule for queries long after the exceptions" do
      schedule = IceCube::Schedule.new(start)
      schedule.rrule IceCube::Rule.secondly
      schedule.exrule IceCube::Rule.secondly.count(2)
      expect(schedule.next_occurrence(start + 365 * ONE_DAY)).to eq(start + 365 * ONE_DAY + 1)
    end
  end

  describe :remove_exception_rule do
    it "should restore occurrences excluded by a removed exception rule" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1))
      schedule.rrule IceCube::Rule.hourly.count(4)
      schedule.extime t0 + ONE_HOUR
      schedule.exrule IceCube::Rule.hourly(2)
      schedule.remove_exception_rule IceCube::Rule.hourly(2)
      expect(schedule.all_occurrences).to eq([t0, t0 + 2 * ONE_HOUR, t0 + 3 * ONE_HOUR])
    end

    it "should keep the other exceptions when the rule to remove is not set" do
      schedule = IceCube::Schedule.new(t0 = Time.utc(2010, 1, 1))
      schedule.rrule IceCube::Rule.hourly.count(4)
      schedule.extime t0 + ONE_HOUR
      schedule.exrule IceCube::Rule.hourly(2)
      expect(schedule.remove_exception_rule(IceCube::Rule.daily)).to eq([])
      expect(schedule.all_occurrences).to eq([t0 + 3 * ONE_HOUR])
    end
  end

  describe :occurs_on? do
    subject(:schedule) { IceCube::Schedule.new(start_time) }

    shared_examples "occurring on a given day" do
      WORLD_TIME_ZONES.each do |zone|
        context "in #{zone}", system_time_zone: zone do
          specify "should determine if it occurs on a given Date" do
            expect(schedule.occurs_on?(Date.new(2010, 7, 1))).to be_falsey
            expect(schedule.occurs_on?(Date.new(2010, 7, 2))).to be_truthy
            expect(schedule.occurs_on?(Date.new(2010, 7, 3))).to be_falsey
          end

          specify "should determine if it occurs on the day of a given UTC Time" do
            expect(schedule.occurs_on?(Time.utc(2010, 7, 1, 23, 59, 59))).to be_falsey
            expect(schedule.occurs_on?(Time.utc(2010, 7, 2, 0, 0, 1))).to be_truthy
            expect(schedule.occurs_on?(Time.utc(2010, 7, 2, 23, 59, 59))).to be_truthy
            expect(schedule.occurs_on?(Time.utc(2010, 7, 3, 0, 0, 1))).to be_falsey
          end

          specify "should determine if it occurs on the day of a given local Time" do
            expect(schedule.occurs_on?(Time.local(2010, 7, 1, 23, 59, 59))).to be_falsey
            expect(schedule.occurs_on?(Time.local(2010, 7, 2, 0, 0, 1))).to be_truthy
            expect(schedule.occurs_on?(Time.local(2010, 7, 2, 23, 59, 59))).to be_truthy
            expect(schedule.occurs_on?(Time.local(2010, 7, 3, 0, 0, 1))).to be_falsey
          end

          specify "should determine if it occurs on the day of a given non-local Time" do
            expect(schedule.occurs_on?(Time.new(2010, 7, 1, 23, 59, 59, "+11:15"))).to be_falsey
            expect(schedule.occurs_on?(Time.new(2010, 7, 2, 0, 0, 1, "+11:15"))).to be_truthy
            expect(schedule.occurs_on?(Time.new(2010, 7, 2, 23, 59, 59, "+11:15"))).to be_truthy
            expect(schedule.occurs_on?(Time.new(2010, 7, 3, 0, 0, 1, "+11:15"))).to be_falsey
          end

          specify "should determine if it occurs on the day of a given ActiveSupport::Time", requires_active_support: true do
            Time.zone = "Pacific/Honolulu"
            expect(schedule.occurs_on?(Time.zone.parse("2010-07-01 23:59:59"))).to be_falsey
            expect(schedule.occurs_on?(Time.zone.parse("2010-07-02 00:00:01"))).to be_truthy
            expect(schedule.occurs_on?(Time.zone.parse("2010-07-02 23:59:59"))).to be_truthy
            expect(schedule.occurs_on?(Time.zone.parse("2010-07-03 00:00:01"))).to be_falsey
          end
        end
      end
    end

    shared_examples :occurs_on? do
      context "starting from a UTC Time" do
        let(:start_time) { Time.utc(2010, 7, 2, 10, 0, 0) }
        include_examples "occurring on a given day"
      end

      context "starting from a local Time" do
        let(:start_time) { Time.local(2010, 7, 2, 10, 0, 0) }
        include_examples "occurring on a given day"
      end

      context "starting from a non-local Time" do
        let(:start_time) { Time.local(2010, 7, 2, 10, 0, 0, false, "-2:30") }
        include_examples "occurring on a given day"
      end

      context "starting from an ActiveSupport::Time", requires_active_support: true do
        let(:start_time) { Time.new(2010, 7, 2, 10, 0, 0, "-07:00").in_time_zone("America/Vancouver") }
        include_examples "occurring on a given day"
      end
    end

    context "with a recurrence rule limited by count" do
      before { schedule.add_recurrence_rule IceCube::Rule.daily.count(1) }
      include_examples :occurs_on?
    end

    context "with a recurrence rule limited by until" do
      before { schedule.add_recurrence_rule IceCube::Rule.daily.until(start_time) }
      include_examples :occurs_on?
    end

    context "with a single recurrence time" do
      before { schedule.add_recurrence_time(start_time) }
      include_examples :occurs_on?
    end

    context "across DST" do
      let(:start_time) { Time.local(2010, 3, 2, 0, 0, 0) }
      before { schedule.add_recurrence_rule(IceCube::Rule.monthly) }
      it "determines local midnight with time change" do
        expect(schedule.occurs_on?(Date.new(2010, 7, 2))).to be_truthy
      end
    end

    it "should be true for multiple rtimes" do
      schedule = IceCube::Schedule.new(Time.local(2010, 7, 10, 16))
      schedule.add_recurrence_time(Time.local(2010, 7, 11, 16))
      schedule.add_recurrence_time(Time.local(2010, 7, 12, 16))
      schedule.add_recurrence_time(Time.local(2010, 7, 13, 16))

      expect(schedule.occurs_on?(Date.new(2010, 7, 11))).to be_truthy
      expect(schedule.occurs_on?(Date.new(2010, 7, 12))).to be_truthy
      expect(schedule.occurs_on?(Date.new(2010, 7, 13))).to be_truthy
    end
  end

  def compare_time_zone_info(start_time)
    schedule = IceCube::Schedule.new(start_time)
    schedule.rrule IceCube::Rule.yearly(1)
    occurrence = schedule.next_occurrence

    expect(occurrence.dst?).to eq(start_time.dst?) if start_time.respond_to? :dst?
    expect(occurrence.utc?).to eq(start_time.utc?) if start_time.respond_to? :utc?
    expect(occurrence.zone).to eq(start_time.zone)
    expect(occurrence.utc_offset).to eq(start_time.utc_offset)
  end

  def trap_infinite_loop_beyond(iterations)
    expect_any_instance_of(IceCube::ValidatedRule).to receive(:finds_acceptable_time?)
      .at_most(iterations).times.and_call_original
  end
end
