require "ice_cube/input_alignment"

module IceCube
  class ValidatedRule < Rule
    include Validations::ScheduleLock

    include Validations::Count
    include Validations::Until

    # Validations ordered for efficiency in sequence of:
    # * descending intervals
    # * boundary limits
    # * base values by cardinality (n = 60, 60, 31, 24, 12, 7)
    # * locks by cardinality (n = 365, 60, 60, 31, 24, 12, 7)
    # * interval multiplier
    VALIDATION_ORDER = [
      :year, :month, :day, :wday, :hour, :min, :sec, :count, :until,
      :base_sec, :base_min, :base_day, :base_hour, :base_month, :base_wday,
      :day_of_year, :second_of_minute, :minute_of_hour, :day_of_month,
      :hour_of_day, :month_of_year, :day_of_week,
      :interval,
      # BYSETPOS selects the nth occurrence within the set after all other
      # BYxxx filters/expansions are applied (RFC 5545), so it must run last.
      :by_set_pos
    ]

    attr_reader :validations

    def initialize(interval = 1)
      @validations = {}
    end

    # Reset the uses on the rule to 0
    def reset
      @time = nil
      @start_time = nil
      @uses = 0
    end

    def base_interval_validation
      @validations[:interval].first
    end

    def other_interval_validations
      Array(@validations[base_interval_validation.type])
    end

    # Compute the next time after (or including) the specified time in respect
    # to the given start time
    # When increment is false, callers are probing for the next candidate and
    # must not consume COUNT.
    def next_time(time, start_time, closing_time, increment: true)
      @time = time
      @schedule_start_time = start_time
      @start_time ||= realign(time, start_time)
      @time = @start_time if @time < @start_time

      return nil unless find_acceptable_time_before(closing_time)

      @uses += 1 if @time && increment
      @time
    end

    def increment_uses
      # Count is consumed only when the rule's occurrence is emitted.
      @uses += 1
    end

    def realign(opening_time, start_time)
      start_time
    end

    def full_required?
      !occurrence_count.nil?
    end

    def to_s
      builder = StringBuilder.new
      @validations.each_value do |validations|
        validations.each do |validation|
          validation.build_s(builder)
        end
      end
      builder.to_s
    end

    def to_hash
      builder = HashBuilder.new(self)
      @validations.each_value do |validations|
        validations.each do |validation|
          validation.build_hash(builder)
        end
      end
      builder.to_hash
    end

    def to_ical
      builder = IcalBuilder.new
      @validations.each_value do |validations|
        validations.each do |validation|
          validation.build_ical(builder)
        end
      end
      builder.to_s
    end

    # Get the collection that contains validations of a certain type
    def validations_for(key)
      @validations[key] ||= []
    end

    # Fully replace validations
    def replace_validations_for(key, arr)
      if arr.nil?
        @validations.delete(key)
      else
        @validations[key] = arr
      end
    end

    # Remove the specified base validations
    def clobber_base_validations(*types)
      types.each do |type|
        @validations.delete(:"base_#{type}")
      end
    end

    private

    def normalized_interval(interval)
      int = interval.to_i
      raise ArgumentError, "'#{interval}' is not a valid input for interval. Please pass a postive integer." unless int > 0
      int
    end

    def finds_acceptable_time?(names)
      names.all? do |type|
        validations = (type == :day_of_week) ? weekday_validations : @validations[type]
        validation_accepts_or_updates_time?(validations)
      end
    end

    # The days of the week and the nth days of the week are alternatives, as
    # in BYDAY=MO,-1FR (every Monday and the last Friday, RFC 5545 section
    # 3.3.10), so a time needs to match only one of them. A day of the week
    # that also has an nth day of the week is narrowed to it, as in to_ical.
    def weekday_validations
      nth_days = @validations[:day_of_week]
      return nth_days unless @validations.key?(:day)

      days = @validations[:day].reject do |day|
        nth_days.any? { |nth_day| nth_day.day == day.day }
      end
      nth_days + days
    end

    def find_acceptable_time_before(boundary)
      names = validation_names
      until finds_acceptable_time?(names)
        return false if past_closing_time?(boundary)
      end
      true
    end

    # Returns true if all validations for the current rule match
    # otherwise false and shifts by the smallest unmatched offset
    #
    def validation_accepts_or_updates_time?(validations_for_type)
      interval = nil
      validations_for_type.each do |validation|
        r = validation.validate(@time, validation_start_time(validation))
        return true if r.nil? || r == 0
        interval = r if interval.nil? || r < interval
      end
      shift_time_by_validation(interval, validations_for_type.first)
      false
    end

    # The units a schedule lock keeps come from the schedule's start time. The
    # realigned start time has the same units, except when realigning moved it
    # into a DST gap, where its wall-clock time rolled forward (#581).
    def validation_start_time(validation)
      validation.is_a?(Validations::ScheduleLock::Validation) ? @schedule_start_time : @start_time
    end

    def shift_time_by_validation(interval, validation)
      return unless interval
      wrapper = TimeUtil::TimeWrapper.new(@time, validation.dst_adjust?)
      wrapper.add(validation.type, interval)
      wrapper.clear_below(validation.type)

      # Move over DST if blocked, no adjustments
      if wrapper.to_time <= @time
        wrapper = TimeUtil::TimeWrapper.new(wrapper.to_time, false)
        until wrapper.to_time > @time
          wrapper.add(:min, 10) # smallest interval
        end
      end

      # And then get the correct time out
      @time = wrapper.to_time
    end

    def past_closing_time?(closing_time)
      closing_time && @time > closing_time
    end

    def validation_names
      names = VALIDATION_ORDER & @validations.keys
      # Checked together with the nth days of the week (weekday_validations)
      names.delete(:day) if @validations.key?(:day_of_week)
      names
    end

    def verify_alignment(value, freq, rule_part)
      InputAlignment.new(self, value, rule_part).verify(freq) do |error|
        yield error
      end
    end
  end
end
