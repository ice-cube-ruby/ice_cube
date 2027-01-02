module IceCube
  class IcalParser
    # The properties schedule_from_ical reads a value from.
    VALUE_PROPERTIES = %w[DTSTART DTEND DURATION RDATE EXDATE RRULE].freeze
    # Those it reads a value from only inside a VEVENT.
    EVENT_VALUE_PROPERTIES = %w[RECURRENCE-ID].freeze

    def self.schedule_from_ical(ical_string, options = {})
      data = {}
      # The components (BEGIN:name ... END:name) enclosing the current line.
      components = []
      # The VEVENTs read so far, and the one being read.
      events = []
      event = nil

      # First join lines that are wrapped
      lines = []
      ical_string.each_line do |line|
        if lines[-1] && line =~ /\A[ \t].+/
          lines[-1] = lines[-1].strip + line.sub(/\A[ \t]+/, "")
        else
          lines << line
        end
      end

      lines.each do |line|
        (name_and_params, value) = split_content_line(line)
        (property, *params) = split_unquoted(name_and_params, ";")
        property = property.strip.upcase
        context = component_context(components)

        # A line with no value is skipped when it is not one we read (a stray
        # END, say), but not when it should have set part of the schedule: a
        # dropped DTSTART would silently leave the schedule starting now.
        if value.nil?
          read = VALUE_PROPERTIES.include?(property) || (context == :event && EVENT_VALUE_PROPERTIES.include?(property))
          next unless context && read
          raise ArgumentError, "iCal property #{property} has no value: #{line.strip.inspect}"
        end

        case property
        when "BEGIN"
          name = value.strip.upcase
          # An event sits directly inside a VCALENDAR or at the top level, so
          # anything else still open when one begins is missing its END line:
          # close it rather than lose the new event.
          if name == "VEVENT"
            components.select! { |component| component == "VCALENDAR" }
            events << event if event
            event = nil
          end
          components << name
        when "END"
          end_component(components, value.strip.upcase)
        else
          tzid = tzid_from_params(params)
          case context
          when :calendar then parse_calendar(data, property, value, tzid)
          when :event then parse_event(event, property, value, tzid, params)
          end
        end

        # Start an event on entering one, and keep it on leaving.
        if component_context(components) == :event
          event ||= {starts: []}
        elsif event && !components.include?("VEVENT")
          events << event
          event = nil
        end
      end
      events << event if event

      apply_events(data, events)
      resolve_durations(data)
      Schedule.from_hash data
    end

    # What the properties at the current nesting describe: the schedule itself
    # (:calendar, at the top level or directly inside a VCALENDAR), an event
    # (:event, directly inside a VEVENT), or nil for anything else. Properties
    # of other components are not part of the schedule: a VTIMEZONE's
    # STANDARD and DAYLIGHT blocks, for one, carry a DTSTART and RRULE of
    # their own.
    def self.component_context(components)
      case components - ["VCALENDAR"]
      when [] then :calendar
      when ["VEVENT"] then :event
      end
    end

    # Close the innermost open component called +name+, along with any left
    # unclosed inside it. An END that matches no open component is ignored.
    def self.end_component(components, name)
      index = components.rindex(name)
      components.slice!(index..) if index
    end

    def self.parse_calendar(data, property, value, tzid)
      case property
      when "DTSTART"
        data[:start_time] = TimeUtil.deserialize_time_with_zone(value, tzid)
      when "DTEND"
        data[:end_time] = TimeUtil.deserialize_time_with_zone(value, tzid)
      when "DURATION"
        data[:ical_duration] = parse_duration(value)
      else
        parse_recurrence(data, property, value, tzid)
      end
    end

    def self.parse_event(event, property, value, tzid, params)
      case property
      when "DTSTART"
        event[:starts] += value.split(",").map { |v| TimeUtil.deserialize_time_with_zone(v, tzid) }
      when "DTEND"
        event[:end] = TimeUtil.deserialize_time_with_zone(value, tzid)
      when "DURATION"
        event[:ical_duration] = parse_duration(value)
      when "RECURRENCE-ID"
        # RANGE=THISANDFUTURE changes every later occurrence too, which a single
        # recurrence time and exception time cannot express.
        if params.any? { |param| param =~ /\ARANGE=/i }
          raise ArgumentError, "iCal RECURRENCE-ID with a RANGE parameter is not supported"
        end
        event[:recurrence_id] = TimeUtil.deserialize_time_with_zone(value, tzid)
      when "UID"
        event[:uid] = value.strip
      when "STATUS"
        event[:cancelled] = value.strip.casecmp?("CANCELLED")
      else
        parse_recurrence(event, property, value, tzid)
      end
    end

    # Read a property that adds to +target+ (the schedule's data or an event)
    # a recurrence rule, recurrence times or exception times.
    def self.parse_recurrence(target, property, value, tzid)
      case property
      when "RDATE"
        target[:rtimes] ||= []
        target[:rtimes] += value.split(",").map { |v| TimeUtil.deserialize_time_with_zone(v, tzid) }
      when "EXDATE"
        target[:extimes] ||= []
        target[:extimes] += value.split(",").map { |v| TimeUtil.deserialize_time_with_zone(v, tzid) }
      when "RRULE"
        target[:rrules] ||= []
        target[:rrules] += [rule_from_ical(value)]
      end
    end

    # Add the events of a calendar to the schedule's data. A schedule has one
    # start time, which anchors every rule and before which nothing occurs,
    # and one duration, so:
    #
    # * An event without an RRULE becomes a recurrence time.
    # * An event with an RRULE gives the schedule its rules and its start time
    #   (see apply_event_start_time). Only one event may have an RRULE, as the
    #   rules of a second would be anchored to the wrong start.
    # * An event with a RECURRENCE-ID replaces one occurrence of the event
    #   with the same UID (see override_times) and says nothing about the
    #   series as a whole. One that matches no event here (see overridden?)
    #   belongs to a series that is not in this calendar, and is left out.
    # * A cancelled event is left out.
    def self.apply_events(data, events)
      events = events.reject { |event| event[:cancelled] && !event[:recurrence_id] }
      overrides, series = events.partition { |event| event[:recurrence_id] }
      overrides = overrides.select { |override| series.any? { |event| overridden?(event, override) } }

      recurring = series.select { |event| event[:rrules] }
      if recurring.size > 1
        raise ArgumentError, "iCal with more than one recurring VEVENT cannot be read as a single schedule"
      end
      recurring = recurring.first

      # The times at which the events say something occurs, other than those
      # the recurring event's rules produce.
      event_times = []
      series.each do |event|
        event_times += event[:starts] unless event[:rrules]
        event_times += event[:rtimes] || []
        add_times(data, :extimes, event[:extimes])
        data[:rrules] = (data[:rrules] || []) + event[:rrules] if event[:rrules]
      end
      moved, removed = override_times(overrides)
      event_times += moved
      add_times(data, :rtimes, event_times)
      add_times(data, :extimes, removed)
      # An occurrence moved onto a time must survive an exception time for it,
      # whether that came from an EXDATE or from another moved occurrence.
      data[:extimes] = data[:extimes].reject { |time| moved.any? { |other| other == time } } if data[:extimes]

      apply_event_start_time(data, recurring, event_times)

      # A top-level DTEND sets the duration. Otherwise the recurring event
      # does, and with no recurring event, the first event with a DTEND after
      # its DTSTART.
      unless data[:end_time]
        durations = (recurring ? [recurring] : series).map { |event| event_duration(event) }
        data[:duration] ||= durations.compact.first
      end
    end

    # Whether +override+ replaces an occurrence of +event+: they share a UID
    # and, for an event without rules, the RECURRENCE-ID is one of its times.
    # A recurring event is taken at its word, as its occurrences are not known
    # until the schedule is built.
    def self.overridden?(event, override)
      return false unless event[:uid] == override[:uid]
      return true if event[:rrules]

      times = event[:starts] + (event[:rtimes] || [])
      times.any? { |time| time == override[:recurrence_id] }
    end

    # Settle the schedule's start time now that the events are known, raising
    # when the events cannot all be kept with a single start time.
    #
    # A top-level DTSTART is the start: a recurring event must then start at
    # that time too, and no event time may come before it. Otherwise the
    # schedule starts at its recurring event, which no event time may precede,
    # or failing that at the earliest of its times, rather than at the time of
    # parsing. A top-level DTEND is then dropped, as it has no start of its own
    # to be measured from.
    def self.apply_event_start_time(data, recurring, event_times)
      recurring_start = recurring && recurring[:starts].first

      if data[:start_time]
        if recurring_start && recurring_start != data[:start_time]
          raise ArgumentError, "iCal with a recurring VEVENT that does not start at the top-level DTSTART cannot be read as a single schedule"
        end
        if event_times.any? { |time| time < data[:start_time] }
          raise ArgumentError, "iCal with a VEVENT time before the top-level DTSTART cannot be read as a single schedule"
        end
        return
      end

      if recurring && !recurring_start
        raise ArgumentError, "iCal with a recurring VEVENT that has no DTSTART cannot be read without a top-level DTSTART"
      end
      return if !recurring && event_times.empty?

      start_time = recurring_start || data[:rtimes].min
      if event_times.any? { |time| time < start_time }
        raise ArgumentError, "iCal with a VEVENT time before the start of its recurring VEVENT cannot be read as a single schedule"
      end

      data[:start_time] = start_time
      data.delete(:end_time)
    end

    def self.event_duration(event)
      start_time = event[:starts].first
      return unless start_time
      if event[:end]
        return event[:end] - start_time if event[:end] > start_time
        return
      end
      duration_in_seconds(event[:ical_duration], start_time) if event[:ical_duration]
    end

    # RFC 5545 duration value (section 3.3.6), e.g. "P1W", "P1DT2H", "PT1H30M".
    # Returned as [weeks, days, hours, minutes, seconds]; a leading "+" is
    # allowed. A negative duration, a bare "P" or "PT", or any other shape
    # raises ArgumentError.
    DURATION_PATTERN = /\A\+?P(?:(\d+)W|(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?)\z/

    def self.parse_duration(value)
      match = DURATION_PATTERN.match(value.strip.upcase)
      parts = match&.captures&.compact
      if parts.nil? || parts.empty?
        raise ArgumentError, "Invalid iCal DURATION: #{value.strip.inspect}"
      end
      match.captures.map(&:to_i)
    end

    # Turn parsed duration parts into seconds, measured from +start_time+.
    # Weeks and days are nominal (RFC 5545 section 3.3.6): in a zone that
    # observes DST, P1D keeps the wall-clock time of day, so it can be 23 or
    # 25 hours. ActiveSupport time zones do that with #advance; a plain Time
    # keeps its fixed offset, as ice_cube's daily rules do without
    # ActiveSupport. Hours, minutes and seconds are exact.
    def self.duration_in_seconds(parts, start_time)
      weeks, days, hours, minutes, seconds = parts
      nominal_days = weeks * 7 + days
      time = start_time
      if nominal_days > 0
        time = if time.respond_to?(:advance)
          time.advance(days: nominal_days)
        else
          time + nominal_days * 86_400
        end
      end
      (time - start_time) + hours * 3_600 + minutes * 60 + seconds
    end

    # Apply a top-level DURATION once the start time is known, unless a
    # DTEND already gave the schedule its end. An event's DURATION is
    # handled by event_duration.
    def self.resolve_durations(data)
      return unless data[:ical_duration]
      parts = data.delete(:ical_duration)
      return if data[:end_time]
      return unless data[:start_time]
      data[:duration] = duration_in_seconds(parts, data[:start_time])
    end

    # The times that events with a RECURRENCE-ID move occurrences to, and the
    # original times of the occurrences they move or remove.
    #
    # Such an event stands in for the occurrence at its RECURRENCE-ID. A
    # cancelled one removes the occurrence. One with a different DTSTART moves
    # it. One with the same DTSTART, or with none, leaves it where it is.
    def self.override_times(overrides)
      moved, removed = [], []
      overrides.each do |event|
        original = event[:recurrence_id]
        if event[:cancelled]
          removed << original
        elsif event[:starts].any? && event[:starts] != [original]
          moved += event[:starts]
          removed << original
        end
      end
      [moved, removed]
    end

    def self.add_times(data, key, times)
      return if times.nil? || times.empty?
      data[key] = (data[key] || []) + times
    end

    # Split a content line into its property part (name and parameters) and its
    # value, at the first colon that is not inside a quoted parameter value.
    # Parameter values are quoted precisely so they may contain a colon
    # (RFC 5545 section 3.1), as in DTSTART;TZID="GMT+05:00":20130101T090000.
    # Returns a nil value for a line with no colon at all.
    def self.split_content_line(line)
      in_quotes = false
      line.each_char.with_index do |char, index|
        case char
        when '"' then in_quotes = !in_quotes
        when ":" then return [line[0, index], line[(index + 1)..]] unless in_quotes
        end
      end
      [line, nil]
    end

    # Split on +delimiter+, ignoring delimiters inside a quoted value.
    def self.split_unquoted(string, delimiter)
      parts = [+""]
      in_quotes = false
      string.each_char do |char|
        in_quotes = !in_quotes if char == '"'
        if char == delimiter && !in_quotes
          parts << +""
        else
          parts.last << char
        end
      end
      parts
    end

    # Find the TZID parameter among a property's parameters. TZID is not
    # necessarily the first parameter (DTSTART;VALUE=DATE-TIME;TZID=... is
    # equally valid), parameter names are case-insensitive, and the value may be
    # double-quoted (RFC 5545 sections 3.1 and 3.2.19).
    def self.tzid_from_params(params)
      param = params.find { |p| p =~ /\ATZID=/i }
      return nil unless param

      tzid = param.split("=", 2).last.to_s.strip
      tzid = tzid[1..-2] if tzid.length >= 2 && tzid.start_with?('"') && tzid.end_with?('"')
      tzid.empty? ? nil : tzid
    end

    def self.rule_from_ical(ical)
      raise ArgumentError, "empty ical rule" if ical.nil? || ical.strip.empty?

      validations = {}
      # WKST defaults to MO in iCalendar (RFC 5545 section 3.3.10)
      params = {validations: validations, interval: 1, week_start: :monday}

      ical.split(";").each do |rule|
        (name, value) = rule.split("=")
        raise ArgumentError, "Invalid iCal rule component" if value.nil?
        value.strip!
        case name
        when "FREQ"
          params[:rule_type] = "IceCube::#{value[0]}#{value.downcase[1..]}Rule"
        when "INTERVAL"
          params[:interval] = value.to_i
        when "COUNT"
          params[:count] = value.to_i
        when "UNTIL"
          params[:until] = if /\A\d{8}\z/.match?(value)
            Date.strptime(value, "%Y%m%d")
          else
            TimeUtil.deserialize_time(value).utc
          end
        when "WKST"
          params[:week_start] = TimeUtil.ical_day_to_symbol(value)
        when "BYSECOND"
          validations[:second_of_minute] = value.split(",").map(&:to_i)
        when "BYMINUTE"
          validations[:minute_of_hour] = value.split(",").map(&:to_i)
        when "BYHOUR"
          validations[:hour_of_day] = value.split(",").map(&:to_i)
        when "BYDAY"
          dows = {}
          days = []
          value.split(",").each do |expr|
            day = TimeUtil.ical_day_to_symbol(expr.strip[-2..])
            if expr.strip.length > 2 # day with occurence
              occ = expr[0..-3].to_i
              dows[day].nil? ? dows[day] = [occ] : dows[day].push(occ)
              days.delete(TimeUtil.sym_to_wday(day))
            elsif dows[day].nil?
              days.push TimeUtil.sym_to_wday(day)
            end
          end
          validations[:day_of_week] = dows unless dows.empty?
          validations[:day] = days unless days.empty?
        when "BYMONTHDAY"
          validations[:day_of_month] = value.split(",").map(&:to_i)
        when "BYMONTH"
          validations[:month_of_year] = value.split(",").map(&:to_i)
        when "BYYEARDAY"
          validations[:day_of_year] = value.split(",").map(&:to_i)
        when "BYSETPOS"
          validations[:by_set_pos] = value.split(",").map(&:to_i)
        else
          validations[name] = nil # invalid type
        end
      end

      Rule.from_hash(params)
    end
  end
end
