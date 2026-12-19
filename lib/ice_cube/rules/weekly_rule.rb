module IceCube
  class WeeklyRule < ValidatedRule
    include Validations::HourOfDay
    include Validations::MinuteOfHour
    include Validations::SecondOfMinute
    # include Validations::DayOfMonth   # n/a
    include Validations::DayOfWeek
    include Validations::Day
    include Validations::MonthOfYear
    # include Validations::DayOfYear    # n/a

    include Validations::WeeklyInterval
    include Validations::WeeklyBySetPos

    attr_reader :week_start

    def initialize(interval = 1, week_start = :sunday)
      super(interval)
      interval(interval, week_start)
      schedule_lock(:wday, :hour, :min, :sec)
      reset
    end

    # Move the effective start time to correct for when the schedule has
    # validations earlier in the week than the selected start time, e.g.
    #
    #     Schedule.new(wednesday).weekly(2).day(:monday)
    #
    # The effective start time gets realigned to the second next Monday, jumping
    # over the gap week for the interval (2). Without realignment, the correct
    # Monday occurrence would be missed when the schedule performs a 7-day jump
    # into the next interval week, arriving on the Wednesday. This corrects any
    # selections from dates that are misaligned to the schedule interval.
    #
    def realign(step_time, start_time)
      time = TimeUtil::TimeWrapper.new(start_time)
      offset = wday_offset(step_time, start_time)
      time.add(:day, offset)
      super(step_time, time.to_time)
    end

    # Calculate how many days to the first wday validation in the correct
    # interval week. This may move backwards within the week if starting in an
    # interval week with earlier validations.
    #
    def wday_offset(step_time, start_time)
      return 0 if step_time == start_time

      wday_validations = other_interval_validations.select { |v| v.type == :wday }
      return 0 if wday_validations.none?

      days = step_time.to_date - start_time.to_date
      step_wday = TimeUtil.normalize_wday(step_time.wday, week_start)
      # Days to the start of the next interval week, or back to the start of
      # the current week when it is already an interval week
      interval = base_interval_validation.validate(step_time, start_time) || -step_wday
      min_wday = wday_validations.map { |v| TimeUtil.normalize_wday(v.day, week_start) }.min

      days + interval + min_wday
    end

    private

    # BYSETPOS rebuilds the week's candidates from the start time's units, so
    # it needs the same start time as the schedule locks that produce the
    # candidates it is given (#581).
    def validation_start_time(validation)
      validation.is_a?(Validations::WeeklyBySetPos::Validation) ? @schedule_start_time : super
    end
  end
end
