module IceCube
  class IcalParser
    # The properties schedule_from_ical reads a value from.
    VALUE_PROPERTIES = %w[DTSTART DTEND RDATE EXDATE RRULE RECURRENCE-ID].freeze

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
          next unless context && VALUE_PROPERTIES.include?(property)
          raise ArgumentError, "iCal property #{property} has no value: #{line.strip.inspect}"
        end

        case property
        when "BEGIN"
          name = value.strip.upcase
          # Events do not nest, so a new one means the END of the one still
          # open went missing: close that one rather than lose the new one.
          end_component(components, "VEVENT") if name == "VEVENT" && components.include?("VEVENT")
          components << name
        when "END"
          end_component(components, value.strip.upcase)
        else
          tzid = tzid_from_params(params)
          case context
          when :calendar then parse_calendar(data, property, value, tzid)
          when :event then parse_event(event, property, value, tzid)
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
        data[:duration] # FIXME
      else
        parse_recurrence(data, property, value, tzid)
      end
    end

    def self.parse_event(event, property, value, tzid)
      case property
      when "DTSTART"
        event[:starts] += value.split(",").map { |v| TimeUtil.deserialize_time_with_zone(v, tzid) }
      when "DTEND"
        event[:end] = TimeUtil.deserialize_time_with_zone(value, tzid)
      when "RECURRENCE-ID"
        event[:recurrence_id] = TimeUtil.deserialize_time_with_zone(value, tzid)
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
    # start time, which anchors every rule, and one duration, so:
    #
    # * An event without an RRULE becomes a recurrence time.
    # * An event with an RRULE gives the schedule its rules and, unless there
    #   is a top-level DTSTART, its start time. Only one event may have an
    #   RRULE, and no other event may start before it, because the rules of a
    #   second would be anchored to the wrong start and times before the start
    #   never occur.
    # * An event with a RECURRENCE-ID replaces one occurrence (see
    #   apply_overrides) and says nothing about the series as a whole.
    # * A cancelled event is left out.
    def self.apply_events(data, events)
      events = events.reject { |event| event[:cancelled] && !event[:recurrence_id] }
      overrides, series = events.partition { |event| event[:recurrence_id] }

      recurring = series.select { |event| event[:rrules] }
      if recurring.size > 1
        raise ArgumentError, "iCal with more than one recurring VEVENT cannot be read as a single schedule"
      end
      recurring = recurring.first

      series.each do |event|
        add_times(data, :rtimes, event[:starts]) unless event[:rrules]
        add_times(data, :rtimes, event[:rtimes])
        add_times(data, :extimes, event[:extimes])
        data[:rrules] = (data[:rrules] || []) + event[:rrules] if event[:rrules]
      end
      apply_overrides(data, overrides)

      apply_event_start_time(data, series, recurring) unless data[:start_time]

      # A top-level DTEND sets the duration, otherwise the recurring event
      # does, otherwise the first event with a DTEND after its DTSTART.
      unless data[:end_time]
        durations = [recurring, *series].compact.map { |event| event_duration(event) }
        data[:duration] ||= durations.compact.first
      end
    end

    # With no top-level DTSTART, the schedule starts at its recurring event or,
    # failing that, at its earliest event, rather than at the time of parsing.
    # A top-level DTEND is then dropped, as it has no start of its own to be
    # measured from.
    def self.apply_event_start_time(data, series, recurring)
      earliest = series.flat_map { |event| event[:starts] }.min
      start_time = recurring ? recurring[:starts].first : earliest
      return unless start_time

      if earliest < start_time
        raise ArgumentError, "iCal with a VEVENT before the start of its recurring VEVENT cannot be read as a single schedule"
      end

      data[:start_time] = start_time
      data.delete(:end_time)
    end

    def self.event_duration(event)
      start_time = event[:starts].first
      return unless start_time && event[:end] && event[:end] > start_time
      event[:end] - start_time
    end

    # An event with a RECURRENCE-ID stands in for the occurrence at that time.
    # A cancelled one removes the occurrence. One with a different DTSTART
    # moves it: the new time is a recurrence time and the original time an
    # exception time, unless another occurrence was moved onto the original
    # time, which the exception time would remove as well. One with the same
    # DTSTART, or with none, leaves the occurrence where it is.
    def self.apply_overrides(data, overrides)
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

      add_times(data, :rtimes, moved)
      add_times(data, :extimes, removed - moved)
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
      params = {validations: validations, interval: 1}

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
          params[:until] = TimeUtil.deserialize_time(value).utc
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
