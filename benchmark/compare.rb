# Compares the performance of two checkouts of ice_cube.
#
#   bundle exec ruby benchmark/compare.rb --base ../ice_cube-master
#
# Options:
#   --base DIR              checkout to compare against (required)
#   --head DIR              checkout being tested (default: this one)
#   --rounds N              times each checkout is measured (default: 5)
#   --time SECONDS          measuring time per scenario per round (default: 0.5)
#   --time-threshold PCT    slowdown that counts as a regression (default: 25)
#   --alloc-threshold PCT   allocation growth that counts as a regression (default: 5)
#   --alloc-floor N         ignore allocation changes of N objects or fewer (default: 10)
#   --only PATTERN          run only scenarios whose name includes PATTERN
#   --fail-on-regression    exit 1 when a regression is found
#   --base-label NAME       what to call the base in the report (default: base)
#   --json FILE             also write the results to FILE as one line of JSON
#
# The scenarios and the runner always come from this checkout, so both sides
# run identical benchmark code and only lib/ differs. The two checkouts are
# measured in alternating rounds in separate processes, and each scenario
# keeps its best round, so a noisy spell on the machine affects both sides
# rather than one.
#
# A Markdown report goes to stdout, and to $GITHUB_STEP_SUMMARY when set.
#
# Absolute times depend on the machine, so they cannot be compared between
# runs. The ratio of the two times can, because both were measured on the
# same machine. CI uses --json on master to record each commit against the
# latest release in benchmarks/results.jsonl on the gh-pages branch.

require "json"
require "open3"
require "optparse"
require "rbconfig"

options = {
  base: nil,
  head: File.expand_path("..", __dir__),
  rounds: 5,
  time: 0.5,
  time_threshold: 25.0,
  alloc_threshold: 5.0,
  alloc_floor: 10,
  only: nil,
  fail_on_regression: false,
  base_label: "base",
  json: nil
}
OptionParser.new do |opts|
  opts.on("--base DIR") { |v| options[:base] = File.expand_path(v) }
  opts.on("--head DIR") { |v| options[:head] = File.expand_path(v) }
  opts.on("--rounds N", Integer) { |v| options[:rounds] = v }
  opts.on("--time SECONDS", Float) { |v| options[:time] = v }
  opts.on("--time-threshold PCT", Float) { |v| options[:time_threshold] = v }
  opts.on("--alloc-threshold PCT", Float) { |v| options[:alloc_threshold] = v }
  opts.on("--alloc-floor N", Integer) { |v| options[:alloc_floor] = v }
  opts.on("--only PATTERN") { |v| options[:only] = v }
  opts.on("--fail-on-regression") { options[:fail_on_regression] = true }
  opts.on("--base-label NAME") { |v| options[:base_label] = v }
  opts.on("--json FILE") { |v| options[:json] = v }
end.parse!
abort "--base DIR is required" unless options[:base]

RUNNER = File.expand_path("run.rb", __dir__)

def measure(checkout, options)
  command = [RbConfig.ruby, RUNNER, "--json", "--lib", File.join(checkout, "lib"), "--time", options[:time].to_s]
  command += ["--only", options[:only]] if options[:only]
  stdout, status = Open3.capture2(*command)
  abort "Benchmark run failed for #{checkout}" unless status.success?
  JSON.parse(stdout)
end

# Keeps the best time and the lowest allocation count seen for each scenario.
def merge(best, run)
  run["results"].each do |name, result|
    current = best[name]
    best[name] =
      if current.nil? || current["error"]
        result
      elsif result["error"]
        current
      else
        {
          "seconds" => [current["seconds"], result["seconds"]].min,
          "allocations" => [current["allocations"], result["allocations"]].min
        }
      end
  end
end

def format_seconds(seconds)
  (seconds >= 1e-3) ? format("%.2f ms", seconds * 1e3) : format("%.2f µs", seconds * 1e6)
end

def percent_change(base, head)
  return 0.0 if base == head
  return Float::INFINITY if base.zero?
  (head - base) * 100.0 / base
end

def format_change(change)
  format("%+.1f%%", change)
end

base = {}
head = {}
base_run = nil
head_run = nil
options[:rounds].times do |round|
  warn "Round #{round + 1}/#{options[:rounds]}"
  # Alternate which side goes first so neither always runs on a warmer machine.
  sides = [[options[:base], base], [options[:head], head]]
  sides.reverse! if round.odd?
  sides.each do |checkout, best|
    run = measure(checkout, options)
    if best.equal?(base)
      base_run ||= run
    else
      head_run ||= run
    end
    merge(best, run)
  end
end

rows = []
regressions = []
head.each do |name, head_result|
  base_result = base[name]
  if head_result["error"]
    regressions << "#{name}: fails on this branch (#{head_result["error"]})"
    rows << [name, "", "error", "", "", "", "", "❌ error"]
    next
  end
  head_cells = [format_seconds(head_result["seconds"]), head_result["allocations"].to_s]
  if base_result.nil? || base_result["error"]
    rows << [name, "", head_cells[0], "", "", head_cells[1], "", "new"]
    next
  end

  time_change = percent_change(base_result["seconds"], head_result["seconds"])
  alloc_change = percent_change(base_result["allocations"], head_result["allocations"])
  # A couple of objects is a large percentage of a small scenario, so an
  # allocation change must also exceed an absolute number of objects.
  alloc_difference = head_result["allocations"] - base_result["allocations"]
  alloc_significant = alloc_difference.abs > options[:alloc_floor]
  notes = []
  if time_change > options[:time_threshold]
    notes << "❌ slower"
    regressions << "#{name}: #{format_change(time_change)} time"
  elsif time_change < -options[:time_threshold]
    notes << "🚀 faster"
  end
  if alloc_significant && alloc_change > options[:alloc_threshold]
    notes << "❌ more allocations"
    regressions << "#{name}: #{format_change(alloc_change)} allocations"
  elsif alloc_significant && alloc_change < -options[:alloc_threshold]
    notes << "🚀 fewer allocations"
  end

  rows << [
    name,
    format_seconds(base_result["seconds"]), head_cells[0], format_change(time_change),
    base_result["allocations"].to_s, head_cells[1], format_change(alloc_change),
    notes.join(", ")
  ]
end
(base.keys - head.keys).each do |name|
  rows << [name, "", "", "", "", "", "", "removed"]
end

report = []
report << "## Benchmark: #{options[:base_label]} vs. this branch"
report << ""
report <<
  if regressions.empty?
    "✅ No regressions beyond the thresholds."
  else
    "❌ #{regressions.size} regression(s) beyond the thresholds."
  end
report << ""
report << "| Scenario | Base time | Branch time | Δ time | Base allocs | Branch allocs | Δ allocs | |"
report << "|---|--:|--:|--:|--:|--:|--:|---|"
rows.each { |row| report << "| #{row.join(" | ")} |" }
report << ""
report << "Thresholds: time +#{options[:time_threshold]}%, allocations +#{options[:alloc_threshold]}% and more than #{options[:alloc_floor]} objects. " \
  "Times are the best of #{options[:rounds]} alternating rounds; allocations are objects per call."
report << ""
report << "#{head_run["ruby"]}, ActiveSupport #{head_run["active_support"] || "not loaded"}"
report = report.join("\n")

puts report
if ENV["GITHUB_STEP_SUMMARY"]
  File.open(ENV["GITHUB_STEP_SUMMARY"], "a") { |f| f.puts(report) }
end
if ENV["GITHUB_ACTIONS"]
  regressions.each { |regression| puts "::warning title=Benchmark regression::#{regression}" }
end

if options[:json]
  # The same shape as run.rb --json, plus the base measurements and the ratio
  # of the two times for each scenario the base could run.
  results = head.each_with_object({}) do |(name, head_result), merged|
    base_result = base[name]
    merged[name] =
      if head_result["error"] || base_result.nil? || base_result["error"]
        head_result
      else
        head_result.merge(
          "reference_seconds" => base_result["seconds"],
          "reference_allocations" => base_result["allocations"],
          "time_ratio" => (head_result["seconds"] / base_result["seconds"]).round(4)
        )
      end
  end
  line = head_run.merge(
    "reference" => {"name" => options[:base_label], "ice_cube" => base_run["ice_cube"]},
    "results" => results
  )
  File.write(options[:json], JSON.generate(line) + "\n")
end

exit 1 if options[:fail_on_regression] && regressions.any?
