require File.dirname(__FILE__) + "/../spec_helper"
require "active_support/time"

module IceCube
  describe Rule, "from_ical" do
    it "should return a IceCube DailyRule class for a basic daily rule" do
      rule = IceCube::Rule.from_ical "FREQ=DAILY"
      expect(rule.class).to eq(IceCube::DailyRule)
    end

    it "should return a IceCube WeeklyRule class for a basic monthly rule" do
      rule = IceCube::Rule.from_ical "FREQ=WEEKLY"
      expect(rule.class).to eq(IceCube::WeeklyRule)
    end

    it "should return a IceCube MonthlyRule class for a basic monthly rule" do
      rule = IceCube::Rule.from_ical "FREQ=MONTHLY"
      expect(rule.class).to eq(IceCube::MonthlyRule)
    end

    it "should return a IceCube YearlyRule class for a basic yearly rule" do
      rule = IceCube::Rule.from_ical "FREQ=YEARLY"
      expect(rule.class).to eq(IceCube::YearlyRule)
    end

    it "should be able to parse a .day rule" do
      rule = IceCube::Rule.from_ical("FREQ=DAILY;BYDAY=MO,TU")
      expect(rule).to eq(IceCube::Rule.daily.day(:monday, :tuesday))
    end

    it "should be able to parse a .day_of_week rule" do
      rule = IceCube::Rule.from_ical("FREQ=DAILY;BYDAY=-1TU,-2TU")
      expect(rule).to eq(IceCube::Rule.daily.day_of_week(tuesday: [-1, -2]))
    end

    it "should be able to parse both .day and .day_of_week rules" do
      rule = IceCube::Rule.from_ical("FREQ=DAILY;BYDAY=MO,-1TU,-2TU")
      expect(rule).to eq(IceCube::Rule.daily.day_of_week(tuesday: [-1, -2]).day(:monday))
    end

    it "should be able to parse a .day_of_month rule" do
      rule = IceCube::Rule.from_ical("FREQ=DAILY;BYMONTHDAY=23")
      expect(rule).to eq(IceCube::Rule.daily.day_of_month(23))
    end

    it "should be able to parse a .day_of_year rule" do
      rule = IceCube::Rule.from_ical("FREQ=YEARLY;BYYEARDAY=100,200")
      expect(rule).to eq(IceCube::Rule.yearly.day_of_year(100, 200))
    end

    it "should be able to serialize a .month_of_year rule" do
      rule = IceCube::Rule.from_ical("FREQ=DAILY;BYMONTH=1,4")
      expect(rule).to eq(IceCube::Rule.daily.month_of_year(:january, :april))
    end

    it "should be able to split to a combination of day_of_week and day (day_of_week has priority)" do
      rule = IceCube::Rule.from_ical("FREQ=DAILY;BYDAY=TU,MO,1MO,-1MO")
      expect(rule).to eq(IceCube::Rule.daily.day(:tuesday).day_of_week(monday: [1, -1]))
    end

    it "should be able to parse of .day_of_week rule with multiple days" do
      rule = IceCube::Rule.from_ical("FREQ=DAILY;BYDAY=WE,1MO,-1MO,2TU")
      expect(rule).to eq(IceCube::Rule.daily.day_of_week(monday: [1, -1], tuesday: [2]).day(:wednesday))
    end

    it "should be able to parse a rule with an until date" do
      t = Time.now.utc
      rule = IceCube::Rule.from_ical("FREQ=WEEKLY;UNTIL=#{t.strftime("%Y%m%dT%H%M%SZ")}")
      expect(rule.to_s).to eq(IceCube::Rule.weekly.until(t).to_s)
    end

    %w[America/New_York UTC Asia/Tokyo].each do |zone|
      it "includes the whole UNTIL date in #{zone}", system_time_zone: zone do
        rule = IceCube::Rule.from_ical("FREQ=DAILY;UNTIL=20160622")
        schedule = IceCube::Schedule.new(Time.local(2016, 6, 20, 9))
        schedule.add_recurrence_rule(rule)

        expect(rule.until_time).to eql(Date.new(2016, 6, 22))
        expect(schedule.all_occurrences.last).to eq(Time.local(2016, 6, 22, 9))
        expect(rule.to_ical).to eq("FREQ=DAILY;UNTIL=20160622")
      end
    end

    it "should be able to parse a rule with a count date" do
      rule = IceCube::Rule.from_ical("FREQ=WEEKLY;COUNT=5")
      expect(rule).to eq(IceCube::Rule.weekly(1, :monday).count(5))
    end

    it "should be able to parse a rule with an interval" do
      rule = IceCube::Rule.from_ical("FREQ=DAILY;INTERVAL=2")
      expect(rule).to eq(IceCube::Rule.daily.interval(2))
    end

    it "should be able to parse week start (WKST)" do
      rule = IceCube::Rule.from_ical("FREQ=WEEKLY;INTERVAL=2;WKST=MO")
      expect(rule).to eq(IceCube::Rule.weekly(2, :monday))
    end

    it "should start the week on Monday when WKST is not given (RFC 5545)" do
      expect(IceCube::Rule.from_ical("FREQ=WEEKLY;INTERVAL=2").week_start).to eq(:monday)
      expect(IceCube::Rule.from_ical("FREQ=WEEKLY;INTERVAL=2;WKST=SU").week_start).to eq(:sunday)
    end

    it "should keep a Saturday and the next Sunday in one week of a biweekly rule without WKST" do
      schedule = IceCube::Schedule.from_ical <<~ICAL
        DTSTART:20260103T100000Z
        RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=SA,SU
      ICAL
      expect(schedule.first(6)).to eq([
        Time.utc(2026, 1, 3, 10), Time.utc(2026, 1, 4, 10),
        Time.utc(2026, 1, 17, 10), Time.utc(2026, 1, 18, 10),
        Time.utc(2026, 1, 31, 10), Time.utc(2026, 2, 1, 10)
      ])
    end

    it "should pick BYSETPOS from Monday-to-Sunday weeks when WKST is not given" do
      schedule = IceCube::Schedule.from_ical <<~ICAL
        DTSTART:20260105T100000Z
        RRULE:FREQ=WEEKLY;BYDAY=MO,SU;BYSETPOS=-1;COUNT=3
      ICAL
      expect(schedule.all_occurrences).to eq([
        Time.utc(2026, 1, 11, 10), Time.utc(2026, 1, 18, 10), Time.utc(2026, 1, 25, 10)
      ])
    end

    it "should be able to parse by_set_pos start (BYSETPOS)" do
      rule = IceCube::Rule.from_ical("FREQ=MONTHLY;BYDAY=MO,WE;BYSETPOS=-1,1")
      expect(rule).to eq(IceCube::Rule.monthly.day(:monday, :wednesday).by_set_pos([-1, 1]))
    end

    it "should preserve by_set_pos in a to_hash/from_hash round trip" do
      rule = IceCube::Rule.monthly.day(:monday, :wednesday).by_set_pos([-1, 1])
      expect(IceCube::Rule.from_hash(rule.to_hash)).to eq(rule)
    end

    it "should raise when by_set_pos is out of range (BYSETPOS)" do
      expect {
        IceCube::Rule.from_ical("FREQ=MONTHLY;BYDAY=MO,WE;BYSETPOS=-367")
      }.to raise_error(/Expecting number in \[-366, -1\] or \[1, 366\]/)

      expect {
        IceCube::Rule.from_ical("FREQ=MONTHLY;BYDAY=MO,WE;BYSETPOS=367")
      }.to raise_error(/Expecting number in \[-366, -1\] or \[1, 366\]/)

      expect {
        IceCube::Rule.from_ical("FREQ=MONTHLY;BYDAY=MO,WE;BYSETPOS=0")
      }.to raise_error(/Expecting number in \[-366, -1\] or \[1, 366\]/)
    end

    it "should return no occurrences after daily interval with count is over" do
      schedule = IceCube::Schedule.new(Time.now)
      schedule.add_recurrence_rule(IceCube::Rule.from_ical("FREQ=DAILY;COUNT=5"))
      expect(schedule.occurrences_between(Time.now + (IceCube::ONE_DAY * 7), Time.now + (IceCube::ONE_DAY * 14)).count).to eq(0)
    end
  end

  describe Schedule, "from_ical" do
    ical_string = <<-ICAL.gsub(/^\s*/, "")
  DTSTART:20130314T201500Z
  DTEND:20130314T201545Z
  RRULE:FREQ=WEEKLY;BYDAY=TH;UNTIL=20130531T100000Z
    ICAL

    ical_string_with_multiple_exdates_and_rdates = <<-ICAL.gsub(/^\s*/, "")
  DTSTART;TZID=America/Denver:20130731T143000
  DTEND;TZID=America/Denver:20130731T153000
  RRULE:FREQ=WEEKLY;UNTIL=20140730T203000Z;BYDAY=MO,WE,FR
  EXDATE;TZID=America/Denver:20130823T143000
  EXDATE;TZID=America/Denver:20130812T143000
  EXDATE;TZID=America/Denver:20130807T143000
  RDATE;TZID=America/Denver:20150812T143000
  RDATE;TZID=America/Denver:20150807T143000
    ICAL

    ical_string_with_multiple_rules = <<-ICAL.gsub(/^\s*/, "")
  DTSTART;TZID=America/Chicago:20151005T195541
  RRULE:FREQ=WEEKLY;BYDAY=MO,TU
  RRULE:FREQ=WEEKLY;INTERVAL=2;WKST=SU;BYDAY=FR
    ICAL

    ical_string_with_events = <<-ICAL.gsub(/^\s*/, "")
  BEGIN:VEVENT
  DTSTART;VALUE=DATE:20120406
  DTEND;VALUE=DATE:20120407
  END:VEVENT
  BEGIN:VEVENT
  DTSTART;VALUE=DATE:20120409
  DTEND;VALUE=DATE:20120410
  END:VEVENT
    ICAL

    def sorted_ical(ical)
      ical.split("\n").sort.map { |field|
        k, v = field.split(":")
        v = v.split(";").sort.join(";") if k == "RRULE"

        "#{k}:#{v}"
      }.join("\n")
    end

    describe "instantiation" do
      it "loads an ICAL string" do
        expect(IceCube::Schedule.from_ical(ical_string)).to be_a(IceCube::Schedule)
      end
    end

    describe "daily frequency" do
      it "matches simple daily" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.daily)

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles counts" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.daily.count(4))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles intervals" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.daily(4))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles intervals and counts" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.daily(4).count(10))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles until dates" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.daily.until(start_time + (IceCube::ONE_DAY * 15)))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end
    end

    describe "weekly frequency" do
      it "matches simple weekly" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.weekly)

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles weekdays" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.weekly.day(:monday, :thursday))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles intervals" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.weekly(2))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles intervals and counts" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.weekly(2).count(4))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles intervals and counts on given weekdays" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.weekly(2).day(:monday, :wednesday).count(4))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end
    end

    describe "monthly frequency" do
      it "matches simple monthly" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.monthly)

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles intervals" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.monthly(2))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles intervals and counts" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.monthly(2).count(5))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles intervals and counts on specific days" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.monthly(2).day_of_month(1, 15).count(5))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end
    end

    describe "yearly frequency" do
      it "matches simple yearly" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.yearly)

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles intervals" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.yearly(2))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles a specific day" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.yearly.day_of_year(15))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles specific days" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.yearly.day_of_year(1, 15, -1))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles counts" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.yearly.count(5))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles specific months" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.yearly.month_of_year(:january, :december))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles specific months and counts" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.yearly.month_of_year(:january, :december).count(15))

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end
    end

    describe "exceptions" do
      it "handles single EXDATE lines, single RDATE lines" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_rule(IceCube::Rule.daily)
        schedule.add_exception_time(Time.now + (IceCube::ONE_DAY * 2))
        schedule.add_recurrence_time(Time.now + IceCube::ONE_DAY * 4)

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "handles multiple EXDATE / RDATE lines" do
        schedule = IceCube::Schedule.from_ical ical_string_with_multiple_exdates_and_rdates
        expect(schedule.exception_times.count).to eq(3)
        expect(schedule.recurrence_times.count).to eq(2)
      end

      it "should raise ArgumentError when parsing an invalid rule type" do
        str = "FREQ=FAKE"
        expect { Rule.from_ical(str) }.to raise_error(ArgumentError, "Invalid rule frequency type: Fake")
      end

      it "should raise ArgumentError when parsing an invalid validation type" do
        str = "FREQ=DAILY;FAKE=23"
        expect { Rule.from_ical(str) }.to raise_error(ArgumentError, "Invalid rule validation type: FAKE")
      end
    end

    describe "one-off dates" do
      it "handles a specific day as a recurrence time" do
        start_time = Time.now

        schedule = IceCube::Schedule.new(start_time)
        schedule.add_recurrence_time(start_time)

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(ical).to_ical)).to eq(sorted_ical(ical))
      end

      it "converts events to recurrence times" do
        start_time = Time.utc(2019, 1, 16)

        schedule = IceCube::Schedule.new(start_time, duration: ONE_DAY)
        schedule.add_recurrence_time(start_time)

        event_ical = "DTSTART:20190116T000000Z\nBEGIN:VEVENT\nDTSTART:20190116T000000Z\nDTEND:20190117T000000Z\nEND:VEVENT"

        ical = schedule.to_ical
        expect(sorted_ical(IceCube::Schedule.from_ical(event_ical).to_ical)).to eq(sorted_ical(ical))
      end
    end

    describe "multiple rules" do
      it "handles multiple recurrence rules" do
        schedule = IceCube::Schedule.from_ical ical_string_with_multiple_rules
        expect(schedule.recurrence_rules.count).to eq(2)
      end
    end

    describe "events" do
      it "converts each event into it's own recurrence time" do
        schedule = IceCube::Schedule.from_ical ical_string_with_events
        expect(schedule.recurrence_times.count).to eq(2)
      end

      it "starts the schedule at the earliest VEVENT when there is no top-level DTSTART" do
        schedule = IceCube::Schedule.from_ical ical_string_with_events
        expect(schedule.start_time).to eq(Time.local(2012, 4, 6))
        expect(schedule.all_occurrences).to eq([Time.local(2012, 4, 6), Time.local(2012, 4, 9)])
      end

      it "keeps a top-level DTSTART as the start time" do
        schedule = IceCube::Schedule.from_ical "DTSTART:20120401T000000Z\n" + ical_string_with_events
        expect(schedule.start_time).to eq(Time.utc(2012, 4, 1))
      end

      it "reads the recurrence of an event" do
        schedule = IceCube::Schedule.from_ical <<~ICAL
          BEGIN:VEVENT
          DTSTART:20190116T000000Z
          DTEND:20190116T010000Z
          RRULE:FREQ=WEEKLY;COUNT=4
          RDATE:20190118T000000Z
          EXDATE:20190123T000000Z
          END:VEVENT
        ICAL
        expect(schedule.start_time).to eq(Time.utc(2019, 1, 16))
        expect(schedule.duration).to eq(3600)
        expect(schedule.recurrence_rules).to eq([IceCube::Rule.weekly(1, :monday).count(4)])
        expect(schedule.exception_times).to eq([Time.utc(2019, 1, 23)])
        expect(schedule.all_occurrences).to eq([
          Time.utc(2019, 1, 16), Time.utc(2019, 1, 18), Time.utc(2019, 1, 30), Time.utc(2019, 2, 6)
        ])
      end

      it "ignores the properties of components that are not events" do
        schedule = IceCube::Schedule.from_ical <<~ICAL
          BEGIN:VCALENDAR
          BEGIN:VTIMEZONE
          TZID:Europe/London
          BEGIN:STANDARD
          DTSTART:16011028T020000
          RRULE:FREQ=YEARLY;BYDAY=-1SU;BYMONTH=10
          END:STANDARD
          BEGIN:DAYLIGHT
          DTSTART:16010325T010000
          RRULE:FREQ=YEARLY;BYDAY=-1SU;BYMONTH=3
          END:DAYLIGHT
          END:VTIMEZONE
          BEGIN:VTODO
          DTSTART:20190101T000000Z
          END:VTODO
          BEGIN:VEVENT
          DTSTART:20190116T000000Z
          RRULE:FREQ=WEEKLY;COUNT=2
          BEGIN:VALARM
          TRIGGER:-PT15M
          RDATE:20190117T000000Z
          END:VALARM
          END:VEVENT
          END:VCALENDAR
        ICAL
        expect(schedule.start_time).to eq(Time.utc(2019, 1, 16))
        expect(schedule.recurrence_rules).to eq([IceCube::Rule.weekly(1, :monday).count(2)])
        expect(schedule.all_occurrences).to eq([Time.utc(2019, 1, 16), Time.utc(2019, 1, 23)])
      end

      it "reads schedule properties placed directly inside a VCALENDAR" do
        schedule = IceCube::Schedule.from_ical "BEGIN:VCALENDAR\nDTSTART:20190116T000000Z\nRRULE:FREQ=DAILY;COUNT=2\nEND:VCALENDAR"
        expect(schedule.all_occurrences).to eq([Time.utc(2019, 1, 16), Time.utc(2019, 1, 17)])
      end

      it "recognises an event whatever the case or trailing whitespace of its BEGIN and END lines" do
        schedule = IceCube::Schedule.from_ical "begin:vevent \nDTSTART:20190116T000000Z\nend:vevent \nRRULE:FREQ=DAILY;COUNT=2\n"
        expect(schedule.recurrence_times).to eq([Time.utc(2019, 1, 16)])
        expect(schedule.recurrence_rules).to eq([IceCube::Rule.daily.count(2)])
      end

      context "with an event that overrides one occurrence (RECURRENCE-ID)" do
        let(:series) do
          <<~ICAL
            BEGIN:VEVENT
            DTSTART:20190116T000000Z
            DTEND:20190116T010000Z
            RRULE:FREQ=WEEKLY;COUNT=3
            END:VEVENT
          ICAL
        end

        it "replaces the original occurrence with the moved one" do
          schedule = IceCube::Schedule.from_ical series + <<~ICAL
            BEGIN:VEVENT
            RECURRENCE-ID:20190123T000000Z
            DTSTART:20190124T000000Z
            DTEND:20190124T030000Z
            END:VEVENT
          ICAL
          expect(schedule.all_occurrences).to eq([
            Time.utc(2019, 1, 16), Time.utc(2019, 1, 24), Time.utc(2019, 1, 30)
          ])
        end

        it "takes the start time and duration from the series, wherever the override appears" do
          schedule = IceCube::Schedule.from_ical <<~ICAL + series
            BEGIN:VEVENT
            DTSTART:20190124T000000Z
            DTEND:20190124T030000Z
            RECURRENCE-ID:20190123T000000Z
            END:VEVENT
          ICAL
          expect(schedule.start_time).to eq(Time.utc(2019, 1, 16))
          expect(schedule.duration).to eq(3600)
        end

        it "keeps an occurrence whose override does not move it" do
          schedule = IceCube::Schedule.from_ical series + <<~ICAL
            BEGIN:VEVENT
            RECURRENCE-ID:20190123T000000Z
            DTSTART:20190123T000000Z
            END:VEVENT
          ICAL
          expect(schedule.exception_times).to be_empty
          expect(schedule.all_occurrences).to eq([
            Time.utc(2019, 1, 16), Time.utc(2019, 1, 23), Time.utc(2019, 1, 30)
          ])
        end

        it "keeps an occurrence whose override has no DTSTART" do
          schedule = IceCube::Schedule.from_ical series + <<~ICAL
            BEGIN:VEVENT
            RECURRENCE-ID:20190123T000000Z
            SUMMARY:renamed
            END:VEVENT
          ICAL
          expect(schedule.all_occurrences).to eq([
            Time.utc(2019, 1, 16), Time.utc(2019, 1, 23), Time.utc(2019, 1, 30)
          ])
        end

        it "keeps an occurrence moved onto the original time of another moved occurrence" do
          schedule = IceCube::Schedule.from_ical series + <<~ICAL
            BEGIN:VEVENT
            RECURRENCE-ID:20190123T000000Z
            DTSTART:20190124T000000Z
            END:VEVENT
            BEGIN:VEVENT
            RECURRENCE-ID:20190130T000000Z
            DTSTART:20190123T000000Z
            END:VEVENT
          ICAL
          expect(schedule.all_occurrences).to eq([
            Time.utc(2019, 1, 16), Time.utc(2019, 1, 23), Time.utc(2019, 1, 24)
          ])
        end

        it "removes a cancelled occurrence" do
          schedule = IceCube::Schedule.from_ical series + <<~ICAL
            BEGIN:VEVENT
            RECURRENCE-ID:20190123T000000Z
            DTSTART:20190123T000000Z
            STATUS:CANCELLED
            END:VEVENT
          ICAL
          expect(schedule.all_occurrences).to eq([Time.utc(2019, 1, 16), Time.utc(2019, 1, 30)])
        end

        it "raises when an occurrence is moved to before the start of the series" do
          expect {
            IceCube::Schedule.from_ical series + <<~ICAL
              BEGIN:VEVENT
              RECURRENCE-ID:20190123T000000Z
              DTSTART:20190110T000000Z
              END:VEVENT
            ICAL
          }.to raise_error(ArgumentError, /before the start of its recurring VEVENT/)
        end

        it "raises for a RECURRENCE-ID with a RANGE parameter" do
          expect {
            IceCube::Schedule.from_ical series + <<~ICAL
              BEGIN:VEVENT
              RECURRENCE-ID;RANGE=THISANDFUTURE:20190123T000000Z
              DTSTART:20190123T050000Z
              END:VEVENT
            ICAL
          }.to raise_error(ArgumentError, /RANGE parameter is not supported/)
        end

        it "applies an override to the event with the same UID" do
          schedule = IceCube::Schedule.from_ical series.sub("DTSTART", "UID:a\nDTSTART") + <<~ICAL
            BEGIN:VEVENT
            UID:a
            RECURRENCE-ID:20190123T000000Z
            DTSTART:20190124T000000Z
            END:VEVENT
          ICAL
          expect(schedule.all_occurrences).to eq([
            Time.utc(2019, 1, 16), Time.utc(2019, 1, 24), Time.utc(2019, 1, 30)
          ])
        end

        it "keeps an occurrence moved onto a time the series excludes" do
          schedule = IceCube::Schedule.from_ical series.sub("END:VEVENT", "EXDATE:20190123T000000Z\nEND:VEVENT") + <<~ICAL
            BEGIN:VEVENT
            RECURRENCE-ID:20190130T000000Z
            DTSTART:20190123T000000Z
            END:VEVENT
          ICAL
          expect(schedule.all_occurrences).to eq([Time.utc(2019, 1, 16), Time.utc(2019, 1, 23)])
        end

        it "leaves out an override of a one-off event at a time that is not one of its own" do
          schedule = IceCube::Schedule.from_ical series.sub("DTSTART", "UID:a\nDTSTART") + <<~ICAL
            BEGIN:VEVENT
            UID:b
            DTSTART:20190117T000000Z
            END:VEVENT
            BEGIN:VEVENT
            UID:b
            RECURRENCE-ID:20190123T000000Z
            STATUS:CANCELLED
            END:VEVENT
          ICAL
          expect(schedule.exception_times).to be_empty
          expect(schedule.all_occurrences).to eq([
            Time.utc(2019, 1, 16), Time.utc(2019, 1, 17), Time.utc(2019, 1, 23), Time.utc(2019, 1, 30)
          ])
        end

        it "applies an override of a one-off event at its own time" do
          schedule = IceCube::Schedule.from_ical <<~ICAL
            BEGIN:VEVENT
            UID:b
            DTSTART:20190117T000000Z
            END:VEVENT
            BEGIN:VEVENT
            UID:b
            RECURRENCE-ID:20190117T000000Z
            DTSTART:20190118T000000Z
            END:VEVENT
          ICAL
          expect(schedule.all_occurrences).to eq([Time.utc(2019, 1, 18)])
        end

        it "leaves out an override whose UID matches no event" do
          schedule = IceCube::Schedule.from_ical series.sub("DTSTART", "UID:a\nDTSTART") + <<~ICAL
            BEGIN:VEVENT
            UID:b
            RECURRENCE-ID:20190123T000000Z
            DTSTART:20190124T000000Z
            END:VEVENT
          ICAL
          expect(schedule.all_occurrences).to eq([
            Time.utc(2019, 1, 16), Time.utc(2019, 1, 23), Time.utc(2019, 1, 30)
          ])
        end

        it "ignores a RECURRENCE-ID line with no value outside an event" do
          schedule = IceCube::Schedule.from_ical "DTSTART:20190116T000000Z\nRECURRENCE-ID\nRRULE:FREQ=DAILY;COUNT=2"
          expect(schedule.all_occurrences).to eq([Time.utc(2019, 1, 16), Time.utc(2019, 1, 17)])
        end

        it "raises for a RECURRENCE-ID line with no value" do
          expect {
            IceCube::Schedule.from_ical series + "BEGIN:VEVENT\nDTSTART:20190124T000000Z\nRECURRENCE-ID\nEND:VEVENT"
          }.to raise_error(ArgumentError, /RECURRENCE-ID has no value/)
        end
      end

      it "reads an event that is never closed" do
        schedule = IceCube::Schedule.from_ical "BEGIN:VEVENT\nDTSTART:20190116T000000Z\nDTEND:20190116T010000Z\n"
        expect(schedule.start_time).to eq(Time.utc(2019, 1, 16))
        expect(schedule.duration).to eq(3600)
      end

      it "reads the events that follow one with no END line" do
        schedule = IceCube::Schedule.from_ical <<~ICAL
          BEGIN:VEVENT
          DTSTART:20190116T000000Z
          BEGIN:VEVENT
          DTSTART:20190110T000000Z
          END:VEVENT
          BEGIN:VEVENT
          DTSTART:20190120T000000Z
          END:VEVENT
        ICAL
        expect(schedule.all_occurrences).to eq([
          Time.utc(2019, 1, 10), Time.utc(2019, 1, 16), Time.utc(2019, 1, 20)
        ])
      end

      it "keeps an event with no END line apart from the event that follows it" do
        schedule = IceCube::Schedule.from_ical <<~ICAL
          BEGIN:VEVENT
          DTSTART:20190116T000000Z
          RRULE:FREQ=WEEKLY;COUNT=2
          BEGIN:VEVENT
          DTSTART:20190120T000000Z
          END:VEVENT
        ICAL
        expect(schedule.all_occurrences).to eq([
          Time.utc(2019, 1, 16), Time.utc(2019, 1, 20), Time.utc(2019, 1, 23)
        ])
      end

      it "starts the schedule at an RDATE that is earlier than every event" do
        schedule = IceCube::Schedule.from_ical "BEGIN:VEVENT\nDTSTART:20190116T000000Z\nRDATE:20190110T000000Z\nEND:VEVENT"
        expect(schedule.start_time).to eq(Time.utc(2019, 1, 10))
        expect(schedule.all_occurrences).to eq([Time.utc(2019, 1, 10), Time.utc(2019, 1, 16)])
      end

      context "with a top-level DTSTART" do
        it "raises when an event starts before it" do
          expect {
            IceCube::Schedule.from_ical "DTSTART:20190201T000000Z\nBEGIN:VEVENT\nDTSTART:20190116T000000Z\nEND:VEVENT"
          }.to raise_error(ArgumentError, /before the top-level DTSTART/)
        end

        it "raises when a recurring event starts at a different time" do
          expect {
            IceCube::Schedule.from_ical "DTSTART:20190101T090000Z\nBEGIN:VEVENT\nDTSTART:20190116T000000Z\nRRULE:FREQ=WEEKLY;COUNT=2\nEND:VEVENT"
          }.to raise_error(ArgumentError, /does not start at the top-level DTSTART/)
        end

        it "reads a recurring event that starts at the same time" do
          schedule = IceCube::Schedule.from_ical "DTSTART:20190116T000000Z\nBEGIN:VEVENT\nDTSTART:20190116T000000Z\nRRULE:FREQ=WEEKLY;COUNT=2\nEND:VEVENT"
          expect(schedule.all_occurrences).to eq([Time.utc(2019, 1, 16), Time.utc(2019, 1, 23)])
        end

        it "still reads a top-level RDATE before it, which does not occur" do
          schedule = IceCube::Schedule.from_ical "DTSTART:20190116T000000Z\nRDATE:20190110T000000Z"
          expect(schedule.all_occurrences).to eq([Time.utc(2019, 1, 16)])
        end
      end

      it "reads the events that follow another component with no END line" do
        schedule = IceCube::Schedule.from_ical <<~ICAL
          BEGIN:VCALENDAR
          BEGIN:VTIMEZONE
          TZID:X
          BEGIN:VEVENT
          DTSTART:20190116T000000Z
          END:VEVENT
          END:VCALENDAR
        ICAL
        expect(schedule.all_occurrences).to eq([Time.utc(2019, 1, 16)])
      end

      it "reads an event left open when its VCALENDAR is closed" do
        schedule = IceCube::Schedule.from_ical <<~ICAL
          BEGIN:VCALENDAR
          BEGIN:VEVENT
          DTSTART:20190101T000000Z
          DTEND:20190101T010000Z
          END:VCALENDAR
          BEGIN:VEVENT
          DTSTART:20190201T000000Z
          END:VEVENT
        ICAL
        expect(schedule.start_time).to eq(Time.utc(2019, 1, 1))
        expect(schedule.duration).to eq(3600)
        expect(schedule.all_occurrences).to eq([Time.utc(2019, 1, 1), Time.utc(2019, 2, 1)])
      end

      it "leaves out a cancelled event" do
        schedule = IceCube::Schedule.from_ical <<~ICAL
          BEGIN:VEVENT
          DTSTART:20190116T000000Z
          END:VEVENT
          BEGIN:VEVENT
          DTSTART:20190117T000000Z
          STATUS:CANCELLED
          END:VEVENT
        ICAL
        expect(schedule.all_occurrences).to eq([Time.utc(2019, 1, 16)])
      end

      context "with a recurring event" do
        it "does not add its DTSTART as a recurrence time" do
          schedule = IceCube::Schedule.from_ical "BEGIN:VEVENT\nDTSTART:20190116T000000Z\nRRULE:FREQ=WEEKLY;COUNT=3\nEND:VEVENT"
          expect(schedule.recurrence_times).to be_empty
          expect(schedule.to_ical).to eq("DTSTART:20190116T000000Z\nRRULE:FREQ=WEEKLY;COUNT=3")
        end

        it "does not add an occurrence for a DTSTART that its rule does not match" do
          schedule = IceCube::Schedule.from_ical "BEGIN:VEVENT\nDTSTART:20190116T000000Z\nRRULE:FREQ=WEEKLY;COUNT=3;BYDAY=FR\nEND:VEVENT"
          expect(schedule.all_occurrences).to eq([
            Time.utc(2019, 1, 18), Time.utc(2019, 1, 25), Time.utc(2019, 2, 1)
          ])
        end

        it "starts the schedule at the recurring event, with later events as recurrence times" do
          schedule = IceCube::Schedule.from_ical <<~ICAL
            BEGIN:VEVENT
            DTSTART:20190118T120000Z
            DTEND:20190118T150000Z
            END:VEVENT
            BEGIN:VEVENT
            DTSTART:20190116T000000Z
            DTEND:20190116T010000Z
            RRULE:FREQ=WEEKLY;COUNT=2
            END:VEVENT
          ICAL
          expect(schedule.start_time).to eq(Time.utc(2019, 1, 16))
          expect(schedule.duration).to eq(3600)
          expect(schedule.all_occurrences).to eq([
            Time.utc(2019, 1, 16), Time.utc(2019, 1, 18, 12), Time.utc(2019, 1, 23)
          ])
        end

        it "does not take its duration from another event" do
          schedule = IceCube::Schedule.from_ical <<~ICAL
            BEGIN:VEVENT
            DTSTART:20190116T000000Z
            RRULE:FREQ=WEEKLY;COUNT=2
            END:VEVENT
            BEGIN:VEVENT
            DTSTART:20190118T000000Z
            DTEND:20190118T030000Z
            END:VEVENT
          ICAL
          expect(schedule.duration).to eq(0)
        end

        it "raises when it has no DTSTART and there is no top-level DTSTART" do
          expect {
            IceCube::Schedule.from_ical "BEGIN:VEVENT\nRRULE:FREQ=WEEKLY;COUNT=2\nEND:VEVENT\nBEGIN:VEVENT\nDTSTART:20190116T000000Z\nEND:VEVENT"
          }.to raise_error(ArgumentError, /recurring VEVENT that has no DTSTART/)
        end

        it "raises when another event starts before it" do
          expect {
            IceCube::Schedule.from_ical <<~ICAL
              BEGIN:VEVENT
              DTSTART:20190110T000000Z
              END:VEVENT
              BEGIN:VEVENT
              DTSTART:20190116T000000Z
              RRULE:FREQ=WEEKLY
              END:VEVENT
            ICAL
          }.to raise_error(ArgumentError, /before the start of its recurring VEVENT/)
        end

        it "raises when there is a second recurring event" do
          expect {
            IceCube::Schedule.from_ical <<~ICAL
              BEGIN:VEVENT
              DTSTART:20190114T090000Z
              RRULE:FREQ=WEEKLY;COUNT=3
              END:VEVENT
              BEGIN:VEVENT
              DTSTART:20190117T150000Z
              RRULE:FREQ=WEEKLY;COUNT=3
              END:VEVENT
            ICAL
          }.to raise_error(ArgumentError, /more than one recurring VEVENT/)
        end
      end

      it "ignores a top-level DTEND when the start time comes from an event" do
        schedule = IceCube::Schedule.from_ical <<~ICAL
          DTEND:20190101T000000Z
          BEGIN:VEVENT
          DTSTART:20190116T000000Z
          DTEND:20190116T010000Z
          END:VEVENT
        ICAL
        expect(schedule.duration).to eq(3600)
      end

      it "ignores an event DTEND that is not after its DTSTART" do
        schedule = IceCube::Schedule.from_ical "BEGIN:VEVENT\nDTSTART:20190116T000000Z\nDTEND:20190115T000000Z\nEND:VEVENT"
        expect(schedule.duration).to eq(0)
      end

      it "takes the duration from the first event with a DTEND" do
        schedule = IceCube::Schedule.from_ical ical_string_with_events
        expect(schedule.duration).to eq(ONE_DAY)
      end

      it "prefers a top-level DTEND over an event DTEND" do
        schedule = IceCube::Schedule.from_ical <<~ICAL
          DTSTART:20190116T000000Z
          DTEND:20190116T020000Z
          BEGIN:VEVENT
          DTSTART:20190117T000000Z
          DTEND:20190117T010000Z
          END:VEVENT
        ICAL
        expect(schedule.duration).to eq(7200)
      end
    end

    describe "invalid ical data" do
      shared_examples_for("an invalid ical string") do
        it do
          expect {
            IceCube::Schedule.from_ical(ical_str)
          }.to raise_error(ArgumentError) # TODO replace with real ad
        end
      end

      describe "empty rules" do
        let(:ical_str) { "RRULE::" }
        it_behaves_like "an invalid ical string"
      end

      describe "invalid rules" do
        let(:ical_str) { "RRULE::A" }
        it_behaves_like "an invalid ical string"
      end

      describe "incomplete rule" do
        let(:ical_str) { "RRULE:FREQ" }
        it_behaves_like "an invalid ical string"
      end

      describe "invalid rule with invalid sensitive key" do
        let(:ical_str) { "RRULE:FREQ=WEKLY;WKST=SU" }
        it_behaves_like "an invalid ical string"
      end

      describe "invalid rule with invalid value" do
        let(:ical_str) { "RRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR;WKST=SE" }
        it_behaves_like "an invalid ical string"
      end

      describe "invalid rule with invalid key" do
        let(:ical_str) { "RRULE:FREQ=WEEKLY;BDAY=MO,WE,FR;WKST=SU" }
        it_behaves_like "an invalid ical string"
      end

      describe "invalid rule with attempt to execute code" do
        let(:ical_str) { "RRULE:FREQ=to_yaml" }
        it_behaves_like "an invalid ical string"
      end
    end

    describe "ical data with wrapping" do
      it "matches simple daily" do
        ical_string = "DTSTART:20130314T201500Z\nDTEND:20130314T201545Z\nRRULE:FREQ=WEEKLY;BYDAY=TH;UNT\n  IL=20130531T100000Z\nDESCRIPTION:This is a test event\nSUMMARY:Test Event\n"
        schedule = IceCube::Schedule.from_ical(ical_string)
        expect(schedule.to_ical.split("\n").find { |x| x =~ /RRULE/ }).to eq("RRULE:FREQ=WEEKLY;UNTIL=20130531T100000Z;BYDAY=TH")
      end
    end

    describe "TZID parameter handling" do
      before { IceCube::TimeUtil.instance_variable_set(:@unresolved_zones_warned, nil) }

      it "should read TZID when it is not the first parameter" do
        schedule = IceCube::Schedule.from_ical "DTSTART;VALUE=DATE-TIME;TZID=America/New_York:20130101T090000"
        expect(schedule.start_time.utc_offset).to eq(-5 * 3600)
        expect(schedule.start_time).to eq(Time.utc(2013, 1, 1, 14, 0, 0))
      end

      it "should read a TZID whose parameter name is lower case" do
        schedule = IceCube::Schedule.from_ical "DTSTART;tzid=America/New_York:20130101T090000"
        expect(schedule.start_time).to eq(Time.utc(2013, 1, 1, 14, 0, 0))
      end

      it "should read a double-quoted TZID" do
        schedule = IceCube::Schedule.from_ical %(DTSTART;TZID="America/New_York":20130101T090000)
        expect(schedule.start_time).to eq(Time.utc(2013, 1, 1, 14, 0, 0))
      end

      it "should not split the value on a colon inside a quoted parameter" do
        schedule = IceCube::Schedule.from_ical %(DTSTART;X-NOTE="a:b";TZID=America/New_York:20130101T090000)
        expect(schedule.start_time).to eq(Time.utc(2013, 1, 1, 14, 0, 0))
      end

      it "should not split the parameters on a semicolon inside a quoted parameter" do
        schedule = IceCube::Schedule.from_ical %(DTSTART;X-NOTE="a;TZID=Europe/London";TZID=America/New_York:20130101T090000)
        expect(schedule.start_time).to eq(Time.utc(2013, 1, 1, 14, 0, 0))
      end

      it "should ignore a line with no value when it is not a property that is read" do
        schedule = IceCube::Schedule.from_ical "BEGIN:VEVENT\nDTSTART;TZID=America/New_York:20130101T090000\nEND"
        expect(schedule.start_time).to eq(Time.utc(2013, 1, 1, 14, 0, 0))
      end

      %w[DTSTART DTEND RDATE EXDATE RRULE].each do |property|
        it "should raise for a #{property} line with no value" do
          expect {
            IceCube::Schedule.from_ical "DTSTART:20130101T090000Z\n#{property}"
          }.to raise_error(ArgumentError, /#{property} has no value/)
        end
      end

      it "should raise for an RRULE with an empty value" do
        expect {
          IceCube::Schedule.from_ical "DTSTART:20130101T090000Z\nRRULE:"
        }.to raise_error(ArgumentError, "empty ical rule")
      end

      it "should raise rather than drop a line whose quoted parameter is never closed" do
        expect {
          IceCube::Schedule.from_ical %(DTSTART;TZID="America/New_York:20130101T090000\nRRULE:FREQ=DAILY)
        }.to raise_error(ArgumentError, /DTSTART has no value/)
      end

      it "should fall back to zone-less parsing and warn for an unknown TZID", expect_warnings: true do
        schedule = nil
        warnings = capture_warnings do
          schedule = IceCube::Schedule.from_ical "DTSTART;TZID=Not/AZone:20130101T090000"
        end
        expect(warnings).to match(/unknown TZID "Not\/AZone"/)
        expect(schedule.start_time).to eq(Time.parse("20130101T090000"))
      end

      it "should warn once for each unknown TZID, not once for each time", expect_warnings: true do
        ical = <<-ICAL.gsub(/^\s*/, "")
          DTSTART;TZID=Eastern Standard Time:20130101T090000
          DTEND;TZID=Eastern Standard Time:20130101T100000
          RRULE:FREQ=DAILY
          EXDATE;TZID=Eastern Standard Time:20130102T090000,20130103T090000
          EXDATE;TZID=Eastern Standard Time:20130104T090000
          RDATE;TZID=Not/AZone:20130201T120000
        ICAL
        warnings = capture_warnings do
          2.times { IceCube::Schedule.from_ical(ical) }
        end
        expect(warnings.scan('unknown TZID "Eastern Standard Time"').size).to eq(1)
        expect(warnings.scan('unknown TZID "Not/AZone"').size).to eq(1)
      end

      it "should stop warning about new unknown TZIDs after a fixed number", expect_warnings: true do
        limit = IceCube::TimeUtil::UNRESOLVED_ZONE_WARNING_LIMIT
        warnings = capture_warnings do
          (limit + 5).times { |i| IceCube::Schedule.from_ical "DTSTART;TZID=Not/AZone#{i}:20130101T090000" }
        end
        expect(warnings.scan("unknown TZID").size).to eq(limit)
      end

      it "should not fall back to the system zone when the zone fails to place the time" do
        zone = double("zone")
        allow(zone).to receive(:parse).and_raise(RuntimeError, "zone failure")
        allow(TimeUtil).to receive(:find_zone).and_return(zone)

        expect {
          IceCube::Schedule.from_ical "DTSTART;TZID=America/New_York:20130101T090000"
        }.to raise_error(RuntimeError, "zone failure")
      end

      it "should not raise when a time zone database is unavailable" do
        # ice_cube has no runtime dependency on ActiveSupport or TZInfo, so a
        # TZID must degrade rather than blow up when neither is loaded.
        allow(TimeUtil).to receive(:find_zone).and_return(nil)
        allow(TimeUtil).to receive(:zone_database_available?).and_return(false)

        schedule = nil
        warnings = capture_warnings do
          schedule = IceCube::Schedule.from_ical "DTSTART;TZID=America/New_York:20130101T090000\nEXDATE;TZID=Europe/London:20130102T090000"
        end
        expect(warnings.scan("without a time zone database").size).to eq(1)
        expect(schedule.start_time).to eq(Time.parse("20130101T090000"))
      end
    end

    describe "TZID resolved by TZInfo, without ActiveSupport" do
      before do
        IceCube::TimeUtil.instance_variable_set(:@tzinfo_dst_warned, false)
        allow(TimeUtil).to receive(:find_zone) { |tzid| TZInfo::Timezone.get(tzid) }
      end

      let(:ical) do
        <<-ICAL.gsub(/^\s*/, "")
          DTSTART;TZID=America/Denver:20130731T143000
          RRULE:FREQ=WEEKLY
          EXDATE;TZID=America/Denver:20131218T143000
        ICAL
      end

      context "when the TZID is the system zone", system_time_zone: "America/Denver" do
        it "should parse a system-local time that follows DST, without warning" do
          schedule = nil
          warnings = capture_warnings { schedule = IceCube::Schedule.from_ical(ical) }
          expect(warnings).to be_empty
          expect(schedule.start_time).to eq(Time.local(2013, 7, 31, 14, 30, 0))
          expect(schedule.start_time.zone).to eq("MDT")
          december = schedule.occurrences_between(Time.local(2013, 12, 1), Time.local(2013, 12, 31))
          expect(december).to eq([4, 11, 25].map { |day| Time.local(2013, 12, day, 14, 30, 0) })
        end

        it "should convert a UTC value into the system zone" do
          schedule = IceCube::Schedule.from_ical "DTSTART;TZID=America/Denver:20130731T203000Z"
          expect(schedule.start_time).to eq(Time.local(2013, 7, 31, 14, 30, 0))
          expect(schedule.start_time.zone).to eq("MDT")
        end
      end

      context "around a DST transition in the named zone", system_time_zone: "UTC", expect_warnings: true do
        it "should read a wall clock time that occurs twice as its first occurrence" do
          schedule = IceCube::Schedule.from_ical "DTSTART;TZID=America/New_York:20131103T013000"
          expect(schedule.start_time).to eq(Time.utc(2013, 11, 3, 5, 30, 0))
          expect(schedule.start_time.utc_offset).to eq(-4 * 3600)
        end

        it "should read a wall clock time that does not exist with the offset before the gap" do
          schedule = IceCube::Schedule.from_ical "DTSTART;TZID=America/New_York:20130310T023000"
          expect(schedule.start_time).to eq(Time.utc(2013, 3, 10, 7, 30, 0))
          expect(schedule.start_time.utc_offset).to eq(-4 * 3600)
        end

        it "should handle a gap that is not an hour long" do
          # Lord Howe Island moves its clocks by half an hour: 02:00 -> 02:30.
          schedule = IceCube::Schedule.from_ical "DTSTART;TZID=Australia/Lord_Howe:20131006T021500"
          expect(schedule.start_time).to eq(Time.utc(2013, 10, 5, 15, 45, 0))
        end
      end

      it "should not shift a time that falls in the system zone's DST gap", system_time_zone: "America/New_York", expect_warnings: true do
        # 02:30 on 10 March 2013 does not exist in New York, but does in London.
        schedule = IceCube::Schedule.from_ical "DTSTART;TZID=Europe/London:20130310T023000"
        expect(schedule.start_time).to eq(Time.utc(2013, 3, 10, 2, 30, 0))
      end

      it "should read a date-only value as midnight in the named zone", system_time_zone: "America/New_York", expect_warnings: true do
        schedule = IceCube::Schedule.from_ical "DTSTART;TZID=Europe/London:20130701"
        expect(schedule.start_time).to eq(Time.utc(2013, 6, 30, 23, 0, 0))
      end

      it "should keep a fixed offset when the system zone only shares the offset", system_time_zone: "America/Denver", expect_warnings: true do
        # Phoenix and Denver are both on -07:00 in January, but Phoenix has no DST.
        schedule = IceCube::Schedule.from_ical "DTSTART;TZID=America/Phoenix:20130131T143000\nRRULE:FREQ=WEEKLY"
        expect(schedule.start_time.zone).to be_nil
        july = schedule.next_occurrence(Time.utc(2013, 7, 1))
        expect(july).to eq(Time.utc(2013, 7, 4, 21, 30, 0))
      end

      it "should keep a fixed offset and warn when the TZID is not the system zone", system_time_zone: "America/Denver", expect_warnings: true do
        schedule = nil
        warnings = capture_warnings do
          schedule = IceCube::Schedule.from_ical "DTSTART;TZID=Europe/London:20130731T143000"
        end
        expect(warnings).to match(/resolving TZID with TZInfo/)
        expect(schedule.start_time).to eq(Time.utc(2013, 7, 31, 13, 30, 0))
        expect(schedule.start_time.utc_offset).to eq(3600)
      end
    end

    describe "legacy zone abbreviations" do
      # Earlier versions serialized the zone abbreviation as the TZID and
      # ignored it on parse, so those strings are system-local times.
      before { IceCube::TimeUtil.instance_variable_set(:@legacy_zone_abbreviation_warned, false) }

      %w[EST EDT].each do |abbreviation|
        it "should read TZID=#{abbreviation} as a system-local time that follows DST", system_time_zone: "America/New_York", expect_warnings: true do
          schedule = IceCube::Schedule.from_ical "DTSTART;TZID=#{abbreviation}:20130101T090000\nRRULE:FREQ=DAILY"
          expect(schedule.start_time).to eq(Time.local(2013, 1, 1, 9, 0, 0))
          expect(schedule.next_occurrence(Time.local(2013, 7, 1))).to eq(Time.local(2013, 7, 1, 9, 0, 0))
        end
      end

      it "should not resolve an abbreviation that is also an IANA zone name", system_time_zone: "Africa/Algiers", expect_warnings: true do
        # Algiers is on CET all year; the IANA "CET" zone observes EU DST.
        schedule = IceCube::Schedule.from_ical "DTSTART;TZID=CET:20130101T090000\nRRULE:FREQ=DAILY"
        expect(schedule.start_time).to eq(Time.local(2013, 1, 1, 9, 0, 0))
        expect(schedule.next_occurrence(Time.local(2013, 7, 1))).to eq(Time.local(2013, 7, 1, 9, 0, 0))
      end

      it "should read a numeric abbreviation as a system-local time", system_time_zone: "America/Sao_Paulo", expect_warnings: true do
        schedule = IceCube::Schedule.from_ical "DTSTART;TZID=-03:20130101T090000"
        expect(schedule.start_time).to eq(Time.local(2013, 1, 1, 9, 0, 0))
      end

      it "should warn once per process that an abbreviation was ignored", expect_warnings: true do
        warnings = capture_warnings do
          IceCube::Schedule.from_ical "DTSTART;TZID=EST:20130101T090000\nEXDATE;TZID=EST:20130102T090000\nEXDATE;TZID=EDT:20130703T090000"
          IceCube::Schedule.from_ical "DTSTART;TZID=CEST:20130701T090000"
        end
        expect(warnings.scan("is a zone abbreviation").size).to eq(1)
        expect(warnings).to match(/TZID "EST" is a zone abbreviation/)
      end

      it "should not warn for TZID=UTC or an IANA identifier" do
        warnings = capture_warnings do
          IceCube::Schedule.from_ical "DTSTART;TZID=UTC:20130101T090000"
          IceCube::Schedule.from_ical "DTSTART;TZID=America/New_York:20130101T090000"
        end
        expect(warnings).to be_empty
      end

      it "should still resolve TZID=UTC", system_time_zone: "America/New_York" do
        schedule = IceCube::Schedule.from_ical "DTSTART;TZID=UTC:20130101T090000"
        expect(schedule.start_time).to eq(Time.utc(2013, 1, 1, 9, 0, 0))
      end

      it "should treat only abbreviation-shaped TZIDs as legacy" do
        # Checked directly rather than by parsing, as slash-less IANA names such
        # as EST5EDT are missing from some systems' zone databases.
        legacy = %w[EST EDT CEST GMT NZDT -03 +0530]
        expect(legacy.select { |tzid| TimeUtil.legacy_zone_abbreviation?(tzid) }).to eq(legacy)

        current = ["UTC", "EST5EDT", "Japan", "America/New_York", "Etc/GMT+5", "Eastern Time (US & Canada)"]
        expect(current.reject { |tzid| TimeUtil.legacy_zone_abbreviation?(tzid) }).to eq(current)
      end
    end

    describe "ActiveSupport time zone labels" do
      # Serialization emits IANA identifiers, but ActiveSupport names its zones
      # with its own labels, and earlier versions wrote those into the TZID.
      # Those strings are still out there, so they have to keep parsing.
      it "should parse a TZID given as an ActiveSupport zone label" do
        schedule = IceCube::Schedule.from_ical "DTSTART;TZID=Eastern Time (US & Canada):20100510T090000"
        expect(schedule.start_time).to eq(Time.utc(2010, 5, 10, 13, 0, 0))
        expect(schedule.start_time.utc_offset).to eq(-4 * 3600)
      end

      it "should follow DST for a TZID given as an ActiveSupport zone label" do
        schedule = IceCube::Schedule.from_ical <<~ICAL
          DTSTART;TZID=Eastern Time (US & Canada):20130308T090000
          RRULE:FREQ=DAILY
        ICAL
        expect(schedule.first(4).map(&:utc_offset)).to eq([-5, -5, -4, -4].map { |h| h * 3600 })
      end

      it "should read a zone label and an IANA identifier as the same zone" do
        labelled = IceCube::Schedule.from_ical <<~ICAL
          DTSTART;TZID=Eastern Time (US & Canada):20130308T090000
          RRULE:FREQ=DAILY
        ICAL
        iana = IceCube::Schedule.from_ical <<~ICAL
          DTSTART;TZID=America/New_York:20130308T090000
          RRULE:FREQ=DAILY
        ICAL
        expect(labelled.first(4)).to eq(iana.first(4))
      end

      it "should re-serialize a zone label as its IANA identifier" do
        schedule = IceCube::Schedule.from_ical "DTSTART;TZID=Eastern Time (US & Canada):20100510T090000"
        expect(schedule.to_ical).to eq("DTSTART;TZID=America/New_York:20100510T090000")
      end
    end
    describe "DURATION" do
      it "reads a top-level DURATION" do
        schedule = IceCube::Schedule.from_ical "DTSTART:20190116T000000Z\nDURATION:PT1H"
        expect(schedule.duration).to eq(3600)
      end

      it "reads a duration in weeks" do
        schedule = IceCube::Schedule.from_ical "DTSTART:20190116T000000Z\nDURATION:P1W"
        expect(schedule.duration).to eq(7 * 86_400)
      end

      it "reads days and times together" do
        schedule = IceCube::Schedule.from_ical "DTSTART:20190116T000000Z\nDURATION:P2DT3H4M5S"
        expect(schedule.duration).to eq(2 * 86_400 + 3 * 3_600 + 4 * 60 + 5)
      end

      it "reads DURATION inside a recurring VEVENT" do
        schedule = IceCube::Schedule.from_ical <<~ICAL
          BEGIN:VCALENDAR
          BEGIN:VEVENT
          DTSTART:20190116T000000Z
          DURATION:PT1H30M
          RRULE:FREQ=DAILY
          END:VEVENT
          END:VCALENDAR
        ICAL
        expect(schedule.duration).to eq(5400)
      end

      it "reads DURATION inside a VEVENT without rules" do
        schedule = IceCube::Schedule.from_ical "BEGIN:VEVENT\nDTSTART:20190116T000000Z\nDURATION:P2D\nEND:VEVENT"
        expect(schedule.duration).to eq(2 * 86_400)
      end

      it "keeps a DTEND when both DTEND and DURATION are given" do
        schedule = IceCube::Schedule.from_ical "DTSTART:20190116T000000Z\nDTEND:20190116T020000Z\nDURATION:PT1H"
        expect(schedule.duration).to eq(7200)
      end

      it "counts a nominal day across a DST change the way DTEND does" do
        by_duration = IceCube::Schedule.from_ical "DTSTART;TZID=America/New_York:20260307T120000\nDURATION:P1D"
        by_dtend = IceCube::Schedule.from_ical "DTSTART;TZID=America/New_York:20260307T120000\nDTEND;TZID=America/New_York:20260308T120000"
        expect(by_duration.duration).to eq(by_dtend.duration)
      end

      ["P", "PT", "-PT1H", "P1H", "P1WT1H", "1H"].each do |value|
        it "raises for the invalid DURATION #{value.inspect}" do
          expect {
            IceCube::Schedule.from_ical "DTSTART:20190116T000000Z\nDURATION:#{value}"
          }.to raise_error(ArgumentError, /DURATION/)
        end
      end
    end
  end
end
