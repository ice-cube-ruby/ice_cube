module IceCube
  class IcalParser
    # The properties schedule_from_ical reads a value from.
    VALUE_PROPERTIES = %w[DTSTART DTEND RDATE EXDATE RRULE].freeze

    def self.schedule_from_ical(ical_string, options = {})
      data = {}
      # The components (BEGIN:name ... END:name) enclosing the current line.
      components = []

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
          components << value.strip.upcase
          data[:event] = {starts: []} if component_context(components) == :event
        when "END"
          end_component(data, components, value.strip.upcase)
        else
          tzid = tzid_from_params(params)
          case context
          when :calendar then parse_calendar(data, property, value, tzid)
          when :event then parse_event(data, property, value, tzid)
          end
        end
      end

      # An event left open at the end of the input is still read.
      finish_event(data)

      # With no top-level DTSTART, the schedule starts at its earliest VEVENT
      # rather than at the time of parsing.
      event_starts = data.delete(:event_starts)
      data[:start_time] ||= event_starts.min if event_starts && !event_starts.empty?

      # A schedule has a single duration: a top-level DTEND sets it, otherwise
      # the first VEVENT with both a DTSTART and a DTEND does.
      event_duration = data.delete(:event_duration)
      data[:duration] ||= event_duration unless data[:end_time]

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
    def self.end_component(data, components, name)
      index = components.rindex(name)
      return unless index

      was_event = component_context(components[0..index]) == :event
      components.slice!(index..)
      finish_event(data) if was_event
    end

    # Apply what is only known once the whole of an event has been read.
    #
    # An event with a RECURRENCE-ID replaces the occurrence at that time with
    # itself, so the original occurrence becomes an exception time, unless the
    # event did not move it. Such an event describes one occurrence rather than
    # the series, so it sets neither the start time nor the duration.
    def self.finish_event(data)
      event = data.delete(:event)
      return unless event

      if event[:recurrence_id]
        unless event[:recurrence_id] == event[:start]
          data[:extimes] ||= []
          data[:extimes] << event[:recurrence_id]
        end
        return
      end

      data[:event_starts] ||= []
      data[:event_starts] += event[:starts]
      data[:event_duration] ||= event[:end] - event[:start] if event[:start] && event[:end]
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

    # A VEVENT's DTSTART becomes a recurrence time. Its RRULE, RDATE and EXDATE
    # are added to the schedule as they would be at the top level, so a rule is
    # anchored to the schedule's start time, not to its own event's DTSTART.
    def self.parse_event(data, property, value, tzid)
      case property
      when "DTSTART"
        times = value.split(",").map { |v| TimeUtil.deserialize_time_with_zone(v, tzid) }
        data[:rtimes] ||= []
        data[:rtimes] += times
        data[:event][:starts] += times
        data[:event][:start] = times.first
      when "DTEND"
        data[:event][:end] = TimeUtil.deserialize_time_with_zone(value, tzid)
      when "RECURRENCE-ID"
        data[:event][:recurrence_id] = TimeUtil.deserialize_time_with_zone(value, tzid)
      else
        parse_recurrence(data, property, value, tzid)
      end
    end

    def self.parse_recurrence(data, property, value, tzid)
      case property
      when "RDATE"
        data[:rtimes] ||= []
        data[:rtimes] += value.split(",").map { |v| TimeUtil.deserialize_time_with_zone(v, tzid) }
      when "EXDATE"
        data[:extimes] ||= []
        data[:extimes] += value.split(",").map { |v| TimeUtil.deserialize_time_with_zone(v, tzid) }
      when "RRULE"
        data[:rrules] ||= []
        data[:rrules] += [rule_from_ical(value)]
      end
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
