require File.dirname(__FILE__) + "/../spec_helper"

describe IceCube, "out of range rule values" do
  {
    hour_of_day: [[24, 25, -25], [0, 23, -1, -24]],
    minute_of_hour: [[60, 61, -61], [0, 59, -1, -60]],
    second_of_minute: [[60, 61, -61], [0, 59, -1, -60]],
    day_of_month: [[0, 32, -32], [1, 31, -1, -31]],
    day_of_year: [[0, 367, -367], [1, 366, -1, -366]]
  }.each do |part, (invalid, valid)|
    describe "##{part}" do
      invalid.each do |value|
        it "raises ArgumentError for #{value} instead of building a rule that never matches" do
          expect { IceCube::Rule.yearly.send(part, value) }.to raise_error(ArgumentError, /#{part.to_s.sub(/_.*/, "")}/i)
        end
      end

      valid.each do |value|
        it "accepts #{value}" do
          expect { IceCube::Rule.yearly.send(part, value) }.not_to raise_error
        end
      end
    end
  end

  it "rejects an out of range BYHOUR in an iCal string rather than looping forever" do
    expect {
      IceCube::Schedule.from_ical("DTSTART:20240101T000000Z\nRRULE:FREQ=DAILY;BYHOUR=25")
    }.to raise_error(ArgumentError, /hour/)
  end
end
