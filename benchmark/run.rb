# Measures every scenario in benchmark/scenarios.rb against one copy of
# ice_cube and prints the results.
#
#   bundle exec ruby benchmark/run.rb                 # this checkout, as a table
#   bundle exec ruby benchmark/run.rb --lib ../other/lib --json
#
# Options:
#   --lib DIR       directory holding the ice_cube.rb to measure (default: ./lib)
#   --json          print one line of JSON instead of a table; CI appends these
#                   lines to benchmarks/results.jsonl on the gh-pages branch
#   --time SECONDS  measuring time per scenario (default: 0.5)
#   --only PATTERN  run only scenarios whose name includes PATTERN
#
# For each scenario it reports:
#   seconds      best observed wall time for one call (the minimum is the
#                estimate least affected by noise from other processes)
#   allocations  objects allocated by one call, which barely varies between runs

require "json"
require "optparse"
require "time"

options = {lib: File.expand_path("../lib", __dir__), json: false, time: 0.5, only: nil}
OptionParser.new do |opts|
  opts.on("--lib DIR") { |v| options[:lib] = File.expand_path(v) }
  opts.on("--json") { options[:json] = true }
  opts.on("--time SECONDS", Float) { |v| options[:time] = v }
  opts.on("--only PATTERN") { |v| options[:only] = v }
end.parse!

# Local times depend on the system zone, so pin one that observes DST.
ENV["TZ"] = "America/New_York"

begin
  require "active_support"
  require "active_support/time"
rescue LoadError
  # ActiveSupport is optional; its scenarios are skipped without it.
end

$LOAD_PATH.unshift(options[:lib])
require "ice_cube"

loaded = $LOADED_FEATURES.grep(/\/ice_cube\.rb\z/).first
expected = File.join(options[:lib], "ice_cube.rb")
unless loaded && File.realpath(loaded) == File.realpath(expected)
  abort "Expected to load #{expected} but loaded #{loaded.inspect}"
end

require_relative "scenarios"

module IceCubeBenchmark
  WARMUP_SECONDS = 0.1
  BATCH_SECONDS = 0.02

  def self.clock
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def self.time_batch(callable, iterations)
    started = clock
    iterations.times { callable.call }
    clock - started
  end

  def self.allocations(callable)
    Array.new(3) {
      before = GC.stat(:total_allocated_objects)
      callable.call
      GC.stat(:total_allocated_objects) - before
    }.min
  end

  def self.measure(callable, seconds)
    # Warm up, and find how many calls fill one batch.
    iterations = 1
    deadline = clock + WARMUP_SECONDS
    loop do
      elapsed = time_batch(callable, iterations)
      break if clock >= deadline && elapsed >= BATCH_SECONDS / 2
      iterations *= 2 if elapsed < BATCH_SECONDS / 2
    end

    best = Float::INFINITY
    deadline = clock + seconds
    loop do
      per_call = time_batch(callable, iterations) / iterations
      best = per_call if per_call < best
      break if clock >= deadline
    end

    {"seconds" => best, "allocations" => allocations(callable)}
  end

  def self.run(seconds:, only: nil)
    SCENARIOS.each_with_object({}) do |(name, setup), results|
      next if only && !name.include?(only)
      results[name] =
        begin
          measure(setup.call, seconds)
        rescue => e
          {"error" => "#{e.class}: #{e.message}"}
        end
    end
  end

  # Timings from different machines are not comparable, so results record the
  # processor they were measured on.
  def self.cpu_model
    line = File.foreach("/proc/cpuinfo").find { |l| l.start_with?("model name") }
    line && line.split(":", 2).last.strip
  rescue SystemCallError
    nil
  end

  def self.format_seconds(seconds)
    if seconds >= 1e-3
      format("%.2f ms", seconds * 1e3)
    else
      format("%.2f µs", seconds * 1e6)
    end
  end
end

results = IceCubeBenchmark.run(seconds: options[:time], only: options[:only])

if options[:json]
  puts JSON.generate(
    "recorded_at" => Time.now.utc.iso8601,
    "commit" => ENV["GITHUB_SHA"],
    "cpu" => IceCubeBenchmark.cpu_model,
    "ruby" => RUBY_DESCRIPTION,
    "ice_cube" => IceCube::VERSION,
    "active_support" => (defined?(ActiveSupport::VERSION) ? ActiveSupport::VERSION::STRING : nil),
    "results" => results
  )
else
  width = results.keys.map(&:length).max.to_i
  puts format("%-#{width}s  %12s  %12s", "scenario", "time/call", "allocations")
  results.each do |name, result|
    if result["error"]
      puts format("%-#{width}s  %s", name, result["error"])
    else
      puts format(
        "%-#{width}s  %12s  %12d",
        name, IceCubeBenchmark.format_seconds(result["seconds"]), result["allocations"]
      )
    end
  end
end
