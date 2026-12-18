require "rspec/core/rake_task"
require "bundler/gem_tasks"
require "standard/rake"

RSpec::Core::RakeTask.new(:spec)
task build: :spec
task default: :spec

desc "Measure the benchmark scenarios against this checkout"
task :benchmark do
  ruby "benchmark/run.rb"
end
