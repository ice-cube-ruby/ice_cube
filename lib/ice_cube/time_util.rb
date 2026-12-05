require "date"
require "time"

module IceCube
  module TimeUtil
    extend Deprecated

    DAYS = {
      sunday: 0, monday: 1, tuesday: 2, wednesday: 3,
      thursday: 4, friday: 5, saturday: 6
    }

    ICAL_DAYS = {
      "SU" => :sunday, "MO" => :monday, "TU" => :tuesday, "WE" => :wednesday,
      "TH" => :thursday, "FR" => :friday, "SA" => :saturday
    }

    MONTHS = {
      january: 1, february: 2, march: 3, april: 4, may: 5,
      june: 6, july: 7, august: 8, september: 9, october: 10,
      november: 11, december: 12
    }

    CLOCK_VALUES = [:year, :month, :day, :hour, :min, :sec]

    # Provides a Time.now without the usec, in the reference zone or utc offset
    def self.now(reference = Time.now)
      match_zone(Time.at(Time.now.to_i), reference)
    end

    def self.build_in_zone(args, reference)
      if reference.respond_to?(:time_zone)
        reference.time_zone.local(*args)
      elsif reference.utc?
        Time.utc(*args)
      elsif reference.zone
        Time.local(*args)
      else
        Time.new(*args << reference.utc_offset)
      end
    end

    def self.match_zone(input_time, reference)
      return unless (time = ensure_time(input_time, reference))
      time = if reference.respond_to? :time_zone
        time.in_time_zone(reference.time_zone)
      elsif reference.utc?
        time.getgm
      elsif reference.zone
        time.getlocal
      else
        time.getlocal(reference.utc_offset)
      end
      (Date === input_time) ? beginning_of_date(time, reference) : time
    end

    # Ensure that this is either nil, or a time
    def self.ensure_time(time, reference = nil, date_eod = false)
      case time
      when DateTime
        warn "IceCube: DateTime support is deprecated (please use Time) at: #{caller(3..3).first}"
        Time.local(time.year, time.month, time.day, time.hour, time.min, time.sec)
      when Date
        if date_eod
          end_of_date(time, reference)
        elsif reference
          build_in_zone([time.year, time.month, time.day], reference)
        else
          time.to_time
        end
      else
        time
      end
    end

    # Ensure that this is either nil, or a date
    def self.ensure_date(date)
      case date
      when Date then date
      else
        Date.new(date.year, date.month, date.day)
      end
    end

    # Serialize a time appropriate for storing
    def self.serialize_time(time)
      case time
      when Time, Date
        if time.respond_to?(:time_zone)
          # avoid .utc as it changes the object timezone
          {time: time.getutc, zone: time.time_zone.name}
        else
          time
        end
      when DateTime
        Time.local(time.year, time.month, time.day, time.hour, time.min, time.sec)
      else
        raise ArgumentError, "cannot serialize #{time.inspect}, expected a Time"
      end
    end

    # Deserialize a time serialized with serialize_time or in ISO8601 string format
    def self.deserialize_time(time_or_hash)
      case time_or_hash
      when Time, Date
        time_or_hash
      when DateTime
        Time.local(time.year, time.month, time.day, time.hour, time.min, time.sec)
      when Hash
        hash = FlexibleHash.new(time_or_hash)
        hash[:time].in_time_zone(hash[:zone])
      when String
        Time.parse(time_or_hash)
      end
    end

    # Deserialize a time in the named time zone (an iCalendar TZID).
    #
    # TZID values are not registered by RFC 5545, which points implementers at
    # the IANA (Olson) database instead, so +tzid+ is resolved against whichever
    # zone database is available: ActiveSupport first, then TZInfo. ice_cube has
    # no runtime dependency on either, and a TZID may also simply be unknown
    # (Outlook, for example, emits Windows zone names such as "Eastern Standard
    # Time"). When the zone cannot be resolved this warns and falls back to
    # zone-less parsing rather than raising, so an unrecognised TZID degrades to
    # the pre-TZID behaviour instead of breaking the parse.
    def self.deserialize_time_with_zone(time_value, tzid)
      return deserialize_time(time_value) if tzid.nil? || tzid.empty?

      if legacy_zone_abbreviation?(tzid)
        warn_legacy_zone_abbreviation(tzid)
        return deserialize_time(time_value)
      end

      unless (zone = find_zone(tzid))
        warn_unresolved_zone(tzid, caller(1..1).first)
        return deserialize_time(time_value)
      end

      time_in_zone(time_value, zone) || deserialize_time(time_value)
    end

    UNRESOLVED_ZONE_WARNING_LIMIT = 100

    # A schedule repeats its TZID on DTSTART, DTEND and every RDATE and EXDATE,
    # and is typically parsed again on each load, so warn once per process for
    # each TZID rather than once per value. Without a zone database no TZID can
    # be resolved, which is worth saying only once. The identifiers come from
    # the input, so stop keeping track of them after a fixed number.
    def self.warn_unresolved_zone(tzid, location)
      key = zone_database_available? ? tzid : :no_zone_database
      warned = (@unresolved_zones_warned ||= {})
      return if warned[key] || warned.size >= UNRESOLVED_ZONE_WARNING_LIMIT

      warned[key] = true
      reason = if zone_database_available?
        "unknown TZID #{tzid.inspect} (an IANA identifier such as \"America/New_York\" is expected)"
      else
        "cannot resolve TZID #{tzid.inspect} without a time zone database (require \"active_support/time\" or \"tzinfo\")"
      end
      warn "IceCube: #{reason}; parsing its times without a time zone at: #{location}"
    end

    # Earlier versions of ice_cube wrote the zone abbreviation into the TZID
    # (eg. TZID=EST or TZID=CEST) and ignored it when parsing, reading the value
    # as a system-local time. An abbreviation does not identify a zone: EST is
    # shared by dozens of them, most of which observe DST. A few abbreviations
    # are nonetheless IANA names in their own right (EST, MST, HST and GMT are
    # fixed offsets; CET, EET, WET and MET follow EU rules), so resolving them
    # would move a stored schedule onto different DST rules, and only if it
    # happened to be saved in winter. Keep reading all of them as before.
    LEGACY_ZONE_ABBREVIATION = /\A(?:[A-Z]{2,5}|[+-]\d{2,4})\z/

    def self.legacy_zone_abbreviation?(tzid)
      tzid != "UTC" && LEGACY_ZONE_ABBREVIATION.match?(tzid)
    end

    # Once per process: a stored schedule repeats its TZID on every DTSTART,
    # RDATE and EXDATE, and reading it as system-local is only correct when the
    # system zone is the zone the schedule was written in.
    def self.warn_legacy_zone_abbreviation(tzid)
      return if @legacy_zone_abbreviation_warned

      @legacy_zone_abbreviation_warned = true
      warn "IceCube: TZID #{tzid.inspect} is a zone abbreviation, which does not " \
           "identify a time zone; parsing it as a system-local time. to_ical no " \
           "longer writes abbreviations, so serialize the schedule again to replace it."
    end

    # Whether any time zone database ice_cube knows how to use is loaded.
    def self.zone_database_available?
      (Time.respond_to?(:find_zone) || defined?(TZInfo::Timezone)) ? true : false
    end

    # Look up an IANA time zone identifier, preferring ActiveSupport (which also
    # accepts Rails' own zone labels) and falling back to TZInfo. Returns nil
    # when neither is loaded or the identifier is not recognised.
    def self.find_zone(tzid)
      if Time.respond_to?(:find_zone)
        Time.find_zone(tzid)
      elsif defined?(TZInfo::Timezone)
        begin
          TZInfo::Timezone.get(tzid)
        rescue
          nil
        end
      end
    end

    # Interpret an iCalendar date-time string as a wall clock reading in +zone+.
    # A trailing "Z" marks the value as UTC, in which case it is converted into
    # the zone rather than read as local time. Returns nil if the value holds
    # no date, leaving the caller to fall back. Errors are not rescued here: a
    # value that cannot be placed in its zone must not quietly be read in the
    # system zone instead.
    def self.time_in_zone(time_value, zone)
      time_value = time_value.to_s.strip
      if zone.respond_to?(:parse) # ActiveSupport::TimeZone
        zone.parse(time_value)
      else # TZInfo::Timezone
        time_in_tzinfo_zone(time_value, zone)
      end
    end

    # Without ActiveSupport a plain Time can only follow the DST rules of the
    # system zone. When the TZID names the system zone, parse the value as a
    # system-local time, which is what happened before TZIDs were read and
    # keeps the schedule on its wall clock time all year.
    #
    # For any other zone TZInfo gives the correct offset for the instant, but
    # only ActiveSupport zones survive as a zone on the Time object, so
    # occurrences after a DST transition keep the start time's offset rather
    # than following the zone. Note that TZInfo returns a TimeWithOffset whose
    # #zone is an abbreviation (eg. "EST"); match_zone treats that as a
    # system-local time and would relocate every occurrence into the system
    # zone, so flatten it to a plain Time carrying just the offset.
    def self.time_in_tzinfo_zone(time_value, zone)
      # Read the wall clock fields without going through Time.parse, which
      # would interpret them in the system zone first and shift a reading that
      # falls in one of the system zone's own DST gaps.
      parts = Date._parse(time_value)
      return unless parts[:year] && parts[:mon] && parts[:mday]

      wall_clock = Time.utc(*parts.values_at(:year, :mon, :mday, :hour, :min, :sec).map(&:to_i))
      time = wall_clock - (parts[:offset] || tzinfo_offset_for_local(zone, wall_clock))
      return time.getlocal if system_zone_matches?(zone, time)

      warn_tzinfo_dst_limitation
      time.getlocal(zone.period_for_utc(time).utc_total_offset)
    end

    # The UTC offset in force in +zone+ for a wall clock reading, given as a
    # UTC Time carrying that reading. A reading can occur twice or not at all
    # around a DST transition, and RFC 5545 (section 3.3.5) settles both: one
    # that occurs twice is its first occurrence, and one that does not exist is
    # read with the offset in force before the gap. ActiveSupport does the same.
    def self.tzinfo_offset_for_local(zone, wall_clock)
      zone.period_for_local(wall_clock, true) { |periods| periods.first }.utc_total_offset
    rescue TZInfo::PeriodNotFound
      # Read as UTC the reading is within a day of the transition, so the
      # offset there is the one before or after the gap; stepping back by it
      # lands on the other side. The clocks went forward, so the offset before
      # the gap is the smaller of the two.
      nearby = zone.period_for_utc(wall_clock).utc_total_offset
      [nearby, zone.period_for_utc(wall_clock - nearby).utc_total_offset].min
    end

    SYSTEM_ZONE_PROBE_MONTHS = (-12..24)
    SYSTEM_ZONE_PROBE_STEP = 30 * ONE_DAY

    # Whether the system zone keeps the same time as +zone+ around +time+. The
    # system zone has no reliable name to compare (TZ is often unset), so
    # compare UTC offsets instead: at monthly intervals from a year before to
    # two years after, which catches a zone that observes DST when the other
    # does not, and on either side of each of the zone's own transitions in
    # that period, which catches rules that change on different dates.
    def self.system_zone_matches?(zone, time)
      at = time.to_i
      from = at + SYSTEM_ZONE_PROBE_MONTHS.first * SYSTEM_ZONE_PROBE_STEP
      to = at + SYSTEM_ZONE_PROBE_MONTHS.last * SYSTEM_ZONE_PROBE_STEP
      probes = SYSTEM_ZONE_PROBE_MONTHS.map { |month| at + month * SYSTEM_ZONE_PROBE_STEP }
      zone.transitions_up_to(Time.at(to).utc, Time.at(from).utc).each do |transition|
        probes << transition.at.to_i - 1 << transition.at.to_i
      end
      probes.all? do |probe|
        zone.period_for_utc(Time.at(probe).utc).utc_total_offset == Time.at(probe).utc_offset
      end
    end

    # Once per process: this caveat applies to every TZID parsed this way.
    def self.warn_tzinfo_dst_limitation
      return if @tzinfo_dst_warned

      @tzinfo_dst_warned = true
      warn "IceCube: resolving TZID with TZInfo. Occurrences will keep the start " \
           "time's UTC offset across DST transitions; require \"active_support/time\" " \
           "for full DST support."
    end

    # Get a more precise equality for time objects
    # Ruby provides a Time#hash method, but it fails to account for UTC
    # offset (so the current date may be different) or DST rules (so the
    # hour may be wrong for different schedule occurrences)
    def self.time_hash(time)
      [time, time.utc_offset, time.zone].hash
    end

    # Deprecated: use time_hash. With no arguments this is the module's own
    # hash, so that TimeUtil behaves like any other object (e.g. as a Hash key)
    def self.hash(*args)
      return super() if args.empty?
      warn "IceCube: TimeUtil.hash(time) is deprecated (use TimeUtil.time_hash)", caller(1..1).first
      time_hash(*args)
    end

    # Check the deserialized time offset string against actual local time
    # offset to try and preserve the original offset for plain Ruby Time. If
    # the offset is the same as local we can assume the same original zone and
    # keep it.  If it was serialized with a different offset than local TZ it
    # will lose the zone and not support DST.
    def self.restore_deserialized_offset(time, orig_offset_str)
      return time if time.respond_to?(:time_zone) ||
        time.getlocal(orig_offset_str).utc_offset == time.utc_offset
      warn "IceCube: parsed Time from nonlocal TZ. Use ActiveSupport to fix DST at: #{caller(1..1).first}"
      time.localtime(orig_offset_str)
    end

    # Get the beginning of a date
    def self.beginning_of_date(date, reference = Time.now)
      build_in_zone([date.year, date.month, date.day, 0, 0, 0], reference)
    end

    # Get the end of a date
    def self.end_of_date(date, reference = Time.now)
      build_in_zone([date.year, date.month, date.day, 23, 59, 59], reference)
    end

    # Convert a symbol to a numeric month
    def self.sym_to_month(sym)
      MONTHS.fetch(sym) do |k|
        MONTHS.values.detect { |i| i.to_s == k.to_s } or
          raise ArgumentError, "Expecting Integer or Symbol value for month. " \
                               "No such month: #{k.inspect}"
      end
    end
    deprecated_alias :symbol_to_month, :sym_to_month

    # Convert a symbol to a wday number
    def self.sym_to_wday(sym)
      DAYS.fetch(sym) do |k|
        DAYS.values.detect { |i| i.to_s == k.to_s } or
          raise ArgumentError, "Expecting Integer or Symbol value for weekday. " \
                               "No such weekday: #{k.inspect}"
      end
    end
    deprecated_alias :symbol_to_day, :sym_to_wday

    # Convert wday number to day symbol
    def self.wday_to_sym(wday)
      return wday if DAYS.key? wday
      DAYS.invert.fetch(wday) do |i|
        raise ArgumentError, "Expecting Integer value for weekday. " \
                             "No such wday number: #{i.inspect}"
      end
    end

    # Convert weekday from base sunday to the schedule's week start.
    def self.normalize_wday(wday, week_start)
      (wday - sym_to_wday(week_start)) % 7
    end
    deprecated_alias :normalize_weekday, :normalize_wday

    def self.ical_day_to_symbol(str)
      day = ICAL_DAYS[str]
      raise ArgumentError, "Invalid day: #{str}" if day.nil?
      day
    end

    # Return the count of the number of times wday appears in the month,
    # and which of those time falls on
    def self.which_occurrence_in_month(time, wday)
      first_occurrence = ((7 - Time.utc(time.year, time.month, 1).wday) + time.wday) % 7 + 1
      this_weekday_in_month_count = ((days_in_month(time) - first_occurrence + 1) / 7.0).ceil
      nth_occurrence_of_weekday = (time.mday - first_occurrence) / 7 + 1
      [nth_occurrence_of_weekday, this_weekday_in_month_count]
    end

    # Get the days in the month for +time
    def self.days_in_month(time)
      date = Date.new(time.year, time.month, 1)
      ((date >> 1) - date).to_i
    end

    # Get the days in the following month for +time
    def self.days_in_next_month(time)
      date = Date.new(time.year, time.month, 1) >> 1
      ((date >> 1) - date).to_i
    end

    # Count the number of days to the same day of the next month without
    # overflowing shorter months
    def self.days_to_next_month(time)
      date = Date.new(time.year, time.month, time.day)
      ((date >> 1) - date).to_i
    end

    # Get a day of the month in the month of a given time without overflowing
    # into the next month. Accepts days from positive (start of month forward) or
    # negative (from end of month)
    def self.day_of_month(value, date)
      if value.to_i > 0
        [value, days_in_month(date)].min
      else
        [1 + days_in_month(date) + value, 1].max
      end
    end

    # Number of days in a year
    def self.days_in_year(time)
      date = Date.new(time.year, 1, 1)
      ((date >> 12) - date).to_i
    end

    # Number of days to n years
    def self.days_in_n_years(time, year_distance)
      date = Date.new(time.year, time.month, time.day)
      ((date >> year_distance * 12) - date).to_i
    end

    # The number of days in n months
    def self.days_in_n_months(time, month_distance)
      date = Date.new(time.year, time.month, time.day)
      ((date >> month_distance) - date).to_i
    end

    def self.dst_change(time)
      one_hour_ago = time - ONE_HOUR
      if time.dst? ^ one_hour_ago.dst?
        (time.utc_offset - one_hour_ago.utc_offset) / ONE_HOUR
      end
    end

    # Handle discrepancies between various time types
    # - Time has subsec
    # - DateTime does not
    # - ActiveSupport::TimeWithZone can wrap either type, depending on version
    #   or if `parse` or `now`/`local` was used to build it.
    def self.subsec(time)
      if time.respond_to?(:subsec)
        time.subsec
      elsif time.respond_to?(:sec_fraction)
        time.sec_fraction
      else
        0.0
      end
    end

    # Returns the timezone delta (seconds) between 2 times.
    # - For times in the same timezone this will return 0.
    # - For times than span offsets (think Daylight Savings time to Standard Time)
    #   this number will be positive or negative, depening if you "spring foward" or "fall back".
    # - The order of arguments is important, in 99% of use cases t0 is a date *before* t1 (aka time only moves foward).
    # - For "fall back" this will be positive, aka we gained time (usually an hour, 3600)
    # - For "spring foward" this will be negative, aka we lost time (usually an hour, -3600)
    def self.zone_offset_delta(t0, t1)
      t0.utc_offset - t1.utc_offset
    end

    # A utility class for safely moving time around
    class TimeWrapper
      def initialize(time, dst_adjust = true)
        @dst_adjust = dst_adjust
        @base = time
        @time = if dst_adjust
          Time.utc(time.year, time.month, time.day, time.hour, time.min, time.sec + TimeUtil.subsec(time))
        else
          time
        end
      end

      # Get the wrapped time back in its original zone & format
      def to_time
        return @time unless @dst_adjust
        parts = @time.year, @time.month, @time.day, @time.hour, @time.min, @time.sec + @time.subsec
        TimeUtil.build_in_zone(parts, @base)
      end

      # DST-safely add an interval of time to the wrapped time
      def add(type, val)
        type = :day if type == :wday
        @time += case type
        when :year then TimeUtil.days_in_n_years(@time, val) * ONE_DAY
        when :month then TimeUtil.days_in_n_months(@time, val) * ONE_DAY
        when :day then val * ONE_DAY
        when :hour then val * ONE_HOUR
        when :min then val * ONE_MINUTE
        when :sec then val
        end
      end

      # Clear everything below a certain type
      CLEAR_ORDER = [:sec, :min, :hour, :day, :month, :year]
      def clear_below(type)
        type = :day if type == :wday
        CLEAR_ORDER.each do |ptype|
          break if ptype == type
          send :"clear_#{ptype}"
        end
      end

      def hour=(value)
        @time += (value * ONE_HOUR) - (@time.hour * ONE_HOUR)
      end

      def min=(value)
        @time += (value * ONE_MINUTE) - (@time.min * ONE_MINUTE)
      end

      def sec=(value)
        @time += value - @time.sec
      end

      def clear_sec
        (@time.sec > 0) ? @time -= @time.sec : @time
      end

      def clear_min
        (@time.min > 0) ? @time -= (@time.min * ONE_MINUTE) : @time
      end

      def clear_hour
        (@time.hour > 0) ? @time -= (@time.hour * ONE_HOUR) : @time
      end

      # Move to the first of the month, 0 hours
      def clear_day
        (@time.day > 1) ? @time -= (@time.day - 1) * ONE_DAY : @time
      end

      # Clear to january 1st
      def clear_month
        @time -= ONE_DAY
        until @time.month == 12
          @time -= TimeUtil.days_in_month(@time) * ONE_DAY
        end
        @time += ONE_DAY
      end
    end
  end
end
