module IceCube
  class IcalBuilder
    ICAL_DAYS = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"].each(&:freeze).freeze

    def initialize
      @hash = {}
    end

    def self.fixnum_to_ical_day(num)
      ICAL_DAYS[num]
    end

    def [](key)
      @hash[key] ||= []
    end

    # Build for a single rule entry
    def to_s
      arr = []
      if (freq = @hash.delete("FREQ"))
        arr << "FREQ=#{freq.join(",")}"
      end
      arr.concat(@hash.map do |key, value|
        if value.is_a?(Array)
          "#{key}=#{value.join(",")}"
        end
      end.compact)
      arr.join(";")
    end

    def self.ical_utc_format(time)
      time = time.dup.utc
      IceCube::I18n.l(time, format: "%Y%m%dT%H%M%SZ") # utc time
    end

    def self.ical_format(time, force_utc)
      time = time.dup.utc if force_utc

      # UTC is written in the "Z" form whether it is a plain Time or a
      # TimeWithZone in the UTC zone (the Rails default), as every consumer
      # understands it without needing a zone definition.
      if time.utc?
        ":#{IceCube::I18n.l(time, format: "%Y%m%dT%H%M%SZ")}" # utc time
      elsif time.respond_to?(:time_zone)
        # Keep the time zone. strftime would serialize the abbreviated zone name
        # (eg. EEST), which is not reversible, as the same abbreviation is shared
        # by several zones. This would result in issues in parsing.
        ";TZID=#{tzid_for(time.time_zone)}:#{IceCube::I18n.l(time, format: "%Y%m%dT%H%M%S")}" # local time specified
      elsif system_local?(time)
        # A time in the system zone has no zone identifier to serialize, only
        # an abbreviation. Write it as a floating time (RFC 5545 3.3.5, form
        # 1), which parses back as system-local and so keeps its wall clock
        # reading across DST transitions. Converting to UTC would pin it to
        # the start time's offset.
        ":#{IceCube::I18n.l(time, format: "%Y%m%dT%H%M%S")}" # floating local time
      else
        # A fixed offset never follows DST, so nothing is lost by converting
        # to UTC. TZID=+xxxx format is not recognized by JS libraries.
        warn_missing_time_zone
        utc_time = time.dup.utc
        ":#{IceCube::I18n.l(utc_time, format: "%Y%m%dT%H%M%SZ")}" # converted to utc time
      end
    end

    # Whether a plain Time is in the system time zone, as opposed to carrying
    # a fixed offset (eg. Time.new(2013, 3, 8, 9, 0, 0, "+02:00")). A fixed
    # offset equal to the system zone's offset at that instant is taken to be
    # system-local, as TimeUtil.restore_deserialized_offset does.
    def self.system_local?(time)
      time.utc_offset == time.getlocal.utc_offset
    end

    # RFC 5545 leaves the TZID registry unspecified but points implementers at
    # the IANA (Olson) database, which is what other iCalendar implementations
    # expect. ActiveSupport zones may carry a Rails-specific label instead (eg.
    # "Eastern Time (US & Canada)"), so prefer the underlying IANA identifier;
    # ActiveSupport still resolves those, and everyone else can too.
    def self.tzid_for(zone)
      if zone.respond_to?(:tzinfo) && zone.tzinfo.respond_to?(:name)
        zone.tzinfo.name
      else
        zone.name
      end
    end

    # A schedule built from plain Time objects hits this on every serialization,
    # so warn once per process rather than once per occurrence.
    def self.warn_missing_time_zone
      return if @missing_time_zone_warned

      @missing_time_zone_warned = true
      warn "IceCube: Time object does not have timezone info. Coercing into UTC: #{caller(2..2).first}"
    end

    def self.ical_duration(duration)
      hours = duration / 3600
      duration %= 3600
      minutes = duration / 60
      duration %= 60
      repr = ""
      repr << "#{hours}H" if hours > 0
      repr << "#{minutes}M" if minutes > 0
      repr << "#{duration}S" if duration > 0
      "PT#{repr}"
    end
  end
end
