module IceCube
  class SingleOccurrenceRule < Rule
    attr_reader :time

    def initialize(time)
      @time = TimeUtil.ensure_time time
    end

    # Always terminating
    def terminating?
      true
    end

    def next_time(t, _, closing_time, increment: true)
      unless closing_time && closing_time < t
        time if time.to_i >= t.to_i
      end
    end

    def to_hash
      {rule_type: self.class.name, time: TimeUtil.serialize_time(time)}
    end

    def full_required?
      false
    end
  end
end
