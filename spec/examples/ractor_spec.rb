require "spec_helper"

# A block is shareable only when its self is, which a spec example is not.
module SharedBlock
  def self.size
    proc { |segments| segments.size }
  end
end

describe "IceCube in a non-main Ractor" do
  around do |example|
    experimental = Warning[:experimental]
    Warning[:experimental] = false
    example.run
  ensure
    Warning[:experimental] = experimental
  end

  before do
    skip "needs Ruby 4.0 (Ractor::Port)" unless defined?(Ractor::Port)
  end

  def in_ractor(*args, &block)
    Ractor.new(*args, &block).value
  end

  def with_null_i18n
    IceCube::NullI18n.config
    stub_const("IceCube::I18n", IceCube::NullI18n)
    yield
  end

  it "enumerates daily, weekly, monthly and yearly rules" do
    rules = [
      [:daily, nil, [1, 2, 3]],
      [:weekly, [:day, :monday], [5, 12, 19]],
      [:monthly, [:day_of_month, 5], [5, 5, 5]],
      [:yearly, [:month_of_year, :march], [3, 3, 3]]
    ]
    rules.each do |frequency, filter, days|
      result = in_ractor(frequency, filter) do |freq, args|
        schedule = IceCube::Schedule.new(Time.utc(2026, 1, 1, 10))
        rule = IceCube::Rule.public_send(freq)
        rule = rule.public_send(*args) if args
        schedule.add_recurrence_rule(rule)
        schedule.first(3).map { |t| (freq == :yearly) ? t.month : t.day }
      end
      expect(result).to eq(days)
    end
  end

  it "returns occurrences and the next occurrence" do
    all, upcoming = in_ractor do
      schedule = IceCube::Schedule.new(Time.utc(2026, 1, 1, 10))
      schedule.add_recurrence_rule IceCube::Rule.daily.count(3)
      [schedule.all_occurrences, schedule.next_occurrence(Time.utc(2026, 1, 1, 10))]
    end
    expect(all).to eq([Time.utc(2026, 1, 1, 10), Time.utc(2026, 1, 2, 10), Time.utc(2026, 1, 3, 10)])
    expect(upcoming).to eq(Time.utc(2026, 1, 2, 10))
  end

  it "describes a schedule with to_s using the NullI18n translations" do
    with_null_i18n do
      text = in_ractor do
        schedule = IceCube::Schedule.new(Time.utc(2026, 1, 1))
        schedule.add_recurrence_rule IceCube::Rule.weekly.day(:monday).count(2)
        schedule.to_s
      end
      expect(text).to eq("Weekly on Mondays 2 times")
    end
  end

  it "round trips through to_hash and YAML" do
    hash, yaml, copy = in_ractor do
      schedule = IceCube::Schedule.new(Time.utc(2026, 1, 1, 10))
      schedule.add_recurrence_rule IceCube::Rule.daily.count(2)
      dumped = schedule.to_yaml
      [schedule.to_hash, dumped, IceCube::Schedule.from_yaml(dumped).all_occurrences]
    end
    expect(hash[:rrules].first[:rule_type]).to eq("IceCube::DailyRule")
    expect(yaml).to include("DailyRule")
    expect(copy).to eq([Time.utc(2026, 1, 1, 10), Time.utc(2026, 1, 2, 10)])
  end

  it "writes iCal for a UTC schedule" do
    with_null_i18n do
      ical = in_ractor do
        schedule = IceCube::Schedule.new(Time.utc(2026, 1, 1, 10))
        schedule.add_recurrence_rule IceCube::Rule.daily
        schedule.to_ical
      end
      expect(ical).to eq("DTSTART:20260101T100000Z\nRRULE:FREQ=DAILY")
    end
  end

  it "reads the compatibility version set in the main Ractor" do
    original = IceCube.compatibility
    IceCube.compatibility = 15
    expect(in_ractor { IceCube.compatibility }).to eq(15)
  ensure
    IceCube.compatibility = original
  end

  it "restores the default compatibility when set to nil, in main after a Ractor read" do
    original = IceCube.compatibility
    IceCube.compatibility = 15
    in_ractor { IceCube.compatibility }
    IceCube.compatibility = nil
    expect(IceCube.compatibility).to eq(IceCube::DEFAULT_COMPATIBILITY)
    expect(in_ractor { IceCube.compatibility }).to eq(IceCube::DEFAULT_COMPATIBILITY)
  ensure
    IceCube.compatibility = original
  end

  describe "string formatters" do
    around do |example|
      formatters = IceCube::StringBuilder.instance_variable_get(:@formatters)
      example.run
      IceCube::StringBuilder.instance_variable_set(:@formatters, formatters)
    end

    it "keeps a formatter whose block can be shared readable from a Ractor" do
      IceCube::StringBuilder.register_formatter(:ractor_probe, &SharedBlock.size)
      expect(in_ractor { IceCube::StringBuilder.formatter(:ractor_probe).call([1, 2]) }).to eq(2)
    end

    it "still registers a formatter whose block cannot be shared, usable in the main Ractor" do
      captured = []
      expect {
        IceCube::StringBuilder.register_formatter(:ractor_probe) { |segments| captured << segments.size }
      }.not_to raise_error
      expect(IceCube::StringBuilder.formatter(:ractor_probe).call([1, 2])).to eq([2])
    end
  end
end
