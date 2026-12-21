require File.dirname(__FILE__) + "/../spec_helper"

describe IceCube, "out of range rule values" do
  {
    hour_of_day: [[24, 25, -1, -24], [0, 23]],
    minute_of_hour: [[60, 61, -1, -60], [0, 59]],
    second_of_minute: [[61, -1, -60], [0, 59, 60]],
    day_of_month: [[0, 32, -32], [1, 31, -1, -31]],
    day_of_year: [[0, 367, -367], [1, 366, -1, -366]]
  }.each do |part, (invalid, valid)|
    describe "##{part}" do
      invalid.each do |value|
        it "raises ArgumentError for #{value}" do
          expect { IceCube::Rule.yearly.send(part, value) }.to raise_error(ArgumentError, /#{part.to_s.sub(/_.*/, "")}/i)
        end
      end

      valid.each do |value|
        it "accepts #{value}" do
          expect { IceCube::Rule.yearly.send(part, value) }.not_to raise_error
        end
      end

      it "leaves the rule unchanged when one of several values is out of range" do
        rule = IceCube::Rule.yearly
        expect { rule.send(part, valid.first, invalid.first) }.to raise_error(ArgumentError)
        expect(rule.validations[part]).to be_nil
      end
    end
  end

  it "treats a leap second (BYSECOND=60) as second 59" do
    rule = IceCube::Rule.from_ical("FREQ=MINUTELY;BYSECOND=60")
    expect(rule.to_ical).to eq("FREQ=MINUTELY;BYSECOND=59")
    schedule = IceCube::Schedule.new(Time.utc(2024, 1, 1))
    schedule.add_recurrence_rule IceCube::Rule.minutely.second_of_minute(60)
    expect(schedule.first(2)).to eq([Time.utc(2024, 1, 1, 0, 0, 59), Time.utc(2024, 1, 1, 0, 1, 59)])
  end

  it "rejects out of range months and weekdays" do
    expect { IceCube::Rule.yearly.month_of_year(13) }.to raise_error(ArgumentError, /month/)
    expect { IceCube::Rule.from_ical("FREQ=YEARLY;BYMONTH=13") }.to raise_error(ArgumentError, /month/)
    expect { IceCube::Rule.weekly.day(7) }.to raise_error(ArgumentError, /weekday/)
  end

  describe "loading stored schedules" do
    let(:start_time) { Time.utc(2024, 1, 10, 9) }

    it "keeps day_of_month(0) from a stored hash working as before" do
      schedule = IceCube::Schedule.new(start_time)
      schedule.add_recurrence_rule IceCube::Rule.monthly.day_of_month(1)
      hash = schedule.to_hash
      hash[:rrules].first[:validations][:day_of_month] = [0]

      loaded = IceCube::Schedule.from_hash(hash)
      expect(loaded.first(2)).to eq([start_time, Time.utc(2024, 2, 10, 9)])
    end

    it "loads stored YAML with values that are now rejected" do
      yaml = IceCube::Schedule.new(start_time) { |s| s.add_recurrence_rule IceCube::Rule.daily.hour_of_day(9) }.to_yaml
      yaml = yaml.sub(/(:hour_of_day:\n\s*- )9/, '\1-1')

      expect(IceCube::Schedule.from_yaml(yaml).recurrence_rules.first.validations[:hour_of_day].map(&:value)).to eq([-1])
    end

    it "loads iCal with a blank BYMONTHDAY entry" do
      rule = IceCube::Rule.from_ical("FREQ=MONTHLY;BYMONTHDAY=1,,15")
      expect(rule.validations[:day_of_month].map(&:value)).to eq([1, 0, 15])
    end

    it "checks values added after loading" do
      rule = IceCube::Rule.from_ical("FREQ=DAILY;BYHOUR=25")
      expect { rule.hour_of_day(26) }.to raise_error(ArgumentError, /hour/)
    end
  end
end
