require "yaml"

module IceCube
  class Rule
    INTERVAL_TYPES = [
      :secondly, :minutely, :hourly,
      :daily, :weekly, :monthly, :yearly
    ]

    attr_reader :uses

    def reset
    end

    # Is this a terminating schedule?
    def terminating?
      until_time || occurrence_count
    end

    def ==(other)
      return false unless other.is_a? Rule
      hash == other.hash
    end

    def hash
      to_hash.hash
    end

    def to_ical
      raise NotImplemented, "Expected to be overridden by subclasses"
    end

    # Convert from ical string and create a rule
    def self.from_ical(ical)
      IceCube::IcalParser.rule_from_ical(ical)
    end

    def to_yaml
      YAML.dump(to_hash)
    end

    # Convert from yaml and create a rule
    def self.from_yaml(yaml)
      from_hash(YAML.safe_load(yaml, permitted_classes: [Symbol, Time, Date]))
    end

    # Create a rule from a hash
    # The format of the hash is as follows:
    # {
    #   rule_type: "IceCube::DailyRule",
    #   interval: 1,
    #   week_start: 0,
    #   until: Time,
    #   count: 5,
    #   validations: {
    #     day: [1, 2, 3],
    #     day_of_week: {1 => [1, 2, 3]},
    #     day_of_month: [1, 2, 3],
    #     day_of_year: [1, 2, 3],
    #     hour_of_day: [1, 2, 3],
    #     minute_of_hour: [1, 2, 3],
    #     second_of_minute: [1, 2, 3],
    #     month_of_year: [1, 2, 3]
    #   }
    # }
    def self.from_hash(original_hash)
      hash = IceCube::FlexibleHash.new original_hash

      # SingleOccurrenceRule has no interval; hashes written before it
      # carried a rule_type contain only its time.
      if hash[:rule_type] == "IceCube::SingleOccurrenceRule" ||
          (hash[:rule_type].nil? && hash[:time])
        unless hash[:time]
          raise ArgumentError, "Invalid rule type"
        end

        return SingleOccurrenceRule.new(TimeUtil.deserialize_time(hash[:time]))
      end

      unless hash[:rule_type] && (match = hash[:rule_type].match(/::(.+?)Rule/))
        raise ArgumentError, "Invalid rule type"
      end

      interval_type = match[1].downcase.to_sym
      unless INTERVAL_TYPES.include?(interval_type)
        raise ArgumentError, "Invalid rule frequency type: #{match[1]}"
      end

      rule = IceCube::Rule.send(interval_type, hash[:interval] || 1)
      if hash[:week_start]
        rule.week_start(hash[:week_start])
      end
      if hash[:until]
        rule.until(TimeUtil.deserialize_time(hash[:until]))
      end
      if hash[:count]
        rule.count(hash[:count])
      end
      if hash[:validations]
        hash[:validations].each do |key, value|
          rule.send(key, value)
        end
      end
      rule
    end
  end
end
