# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

ice_cube is a Ruby library for handling recurring date/time events (schedules). It implements the iCalendar recurrence specification (RFC 5545) with a Ruby-friendly API. The library enables defining complex recurrence patterns (daily, weekly, monthly, yearly) with various constraints and querying when events occur.

## Git Restrictions

**IMPORTANT**: Do NOT execute any git commands that modify the repository or remotes. This includes:

- `git commit` (no commits)
- `git push` (no pushing to remotes)
- `git add` (no staging changes)
- `git rm` / `git mv` (no removing/moving tracked files)
- `git tag` (no creating/deleting tags)
- `git branch -d/-D` (no deleting branches)
- `git checkout -b` / `git switch -c` (no creating branches)
- `git merge` (no merging)
- `git rebase` (no rebasing)
- `git reset` (no resetting)
- `git revert` (no reverting)
- `git cherry-pick` (no cherry-picking)
- `git stash` (no stashing)
- `git config` (no config changes)
- Any other commands that alter repository state or remotes

**Allowed**: Read-only git commands only (`git status`, `git log`, `git diff`, `git show`, `git branch` for listing, etc.)

## Key Commands

### Testing
```bash
# Run all tests
bundle exec rake

# Run specific test file
bundle exec rspec spec/examples/schedule_spec.rb

# Run specific test
bundle exec rspec spec/examples/schedule_spec.rb:42
```

### Linting
```bash
# Run standardrb linter
bundle exec standardrb

# Auto-fix linting issues
bundle exec standardrb --fix
```

### Building
```bash
# Build gem (runs tests first)
bundle exec rake build
```

## Architecture

### Core Components

**Schedule** (`lib/ice_cube/schedule.rb`)
- Main entry point for users
- Holds `start_time`, optional `end_time`/`duration`
- Manages collections of recurrence rules, exception rules, recurrence times, and exception times
- Provides query methods: `occurs_at?`, `occurs_on?`, `occurs_between?`, `occurrences`, `next_occurrence`, etc.
- Handles serialization to/from YAML, Hash, and iCal formats

**Rule** (`lib/ice_cube/rule.rb`)
- Base class for recurrence rules
- Factory methods: `Rule.daily`, `Rule.weekly`, `Rule.monthly`, `Rule.yearly`, `Rule.hourly`, `Rule.minutely`, `Rule.secondly`
- Concrete rule classes in `lib/ice_cube/rules/` (e.g., `DailyRule`, `WeeklyRule`)

**ValidatedRule** (`lib/ice_cube/validated_rule.rb`)
- Base class for all frequency-based rules (extends `Rule`)
- Manages ordered validations that filter/expand occurrence candidates
- Validations execute in a specific order defined by `VALIDATION_ORDER` for efficiency and correctness
- Key method: `next_time(time, start_time, closing_time)` - finds next occurrence after given time

**Validations** (`lib/ice_cube/validations/`)
- Modular validation system using mixins
- Two categories:
    1. **Interval validations**: Control base frequency (e.g., `DailyInterval`, `WeeklyInterval`)
    2. **Constraint validations**: Filter or expand occurrences (e.g., `DayOfWeek`, `HourOfDay`, `MonthOfYear`)
- Special validations:
    - `Count` / `Until`: Terminate recurrence
    - `BySetPos`: Select nth occurrence from expanded set (must run last per RFC 5545)
    - `Lock`: Locks time units to schedule start_time when not explicitly set
- Each validation implements `validate(time, start_time)` and `build_*` methods for occurrence generation

**Builders** (`lib/ice_cube/builders/`)
- Convert rules/schedules to external formats
- `IcalBuilder`: iCalendar format (RFC 5545)
- `HashBuilder`: Ruby hash (for serialization)
- `StringBuilder`: Human-readable strings (supports i18n)

**Parsers** (`lib/ice_cube/parsers/`)
- Parse external formats into schedules/rules
- `IcalParser`: Parse iCalendar strings
- `HashParser`: Parse Ruby hashes
- `YamlParser`: Parse YAML (wraps HashParser)

### Time Handling

- Works with `Time.local`, `Time.utc`, or `ActiveSupport::TimeWithZone`
- Returns occurrences in the same time zone/class as `start_time`
- Without ActiveSupport: only supports single time zone (`ENV['TZ']`) or UTC
- With ActiveSupport: proper DST and multi-timezone support
- `TimeUtil` module handles time zone conversions and time arithmetic

### Validation Order and Execution

Validations execute in a specific order (`VALIDATION_ORDER` in `ValidatedRule`):
1. Coarse-grained time components (year, month, day, wday, hour, min, sec)
2. Terminating validations (count, until)
3. Base locks (lock to start_time components)
4. Fine-grained expansions/filters (day_of_year, second_of_minute, etc.)
5. Interval validation
6. **BYSETPOS last** (selects nth from expanded set)

This ordering is critical for performance and correctness.

### Exception Handling

- Exception rules (`exrule`) and exception times (`extime`) remove occurrences from the schedule
- Checked after recurrence rules generate candidates
- Can use any rule type as an exception rule

## Test Structure

- `spec/examples/`: Main functionality tests (schedule, rules, serialization, DST handling)
- `spec/rules/`: Tests for each rule type
- `spec/i18n/`: Internationalization tests for string output
- Test helper constants in `spec/spec_helper.rb`: `DAY`, `WEDNESDAY`, `WORLD_TIME_ZONES`
- Compatibility mode set to `IceCube.compatibility = 12` in tests

## ActiveSupport Dependency

- ActiveSupport is **optional** but recommended for time zone support
- Tests run with and without ActiveSupport (see `spec/examples/_no_active_support_spec.rb`)
- When modifying time-related code, consider both scenarios

## Compatibility

- Supports Ruby 2.6 - 4.0
- Supports Rails 6.1 - 8.1 (with version-specific Ruby requirements)
- Maintains backwards compatibility via `IceCube.compatibility` version flag
- Deprecated methods aliased with `deprecated_alias` for gradual migration

## iCalendar Compliance

The library implements RFC 5545 recurrence rules with these key features:
- FREQ (frequency): SECONDLY, MINUTELY, HOURLY, DAILY, WEEKLY, MONTHLY, YEARLY
- INTERVAL: Every nth occurrence
- COUNT: Limit total occurrences
- UNTIL: Limit by end date/time
- BYDAY, BYMONTH, BYMONTHDAY, BYHOUR, BYMINUTE, BYSECOND: Expand or filter occurrences
- BYSETPOS: Select nth occurrence from expanded set (must be used with another BY rule per RFC, though IceCube allows standalone use)

## Common Gotchas

1. **Monthly rules with day > 28**: Rules like `monthly.day_of_month(31)` skip months with fewer days (e.g., February). Use negative indices (`day_of_month(-1)`) for "last day of month" behavior.

2. **BYSETPOS position**: Always runs last in validation order. Selects from the set produced by all other validations.

3. **DST transitions**: Hour validation has special handling for DST changes. See `validate_hour_lock` in `lib/ice_cube/validations/lock.rb`.

4. **Terminating vs non-terminating**: Methods like `all_occurrences` and `last` require terminating rules (with `count` or `until`).

5. **Duration vs end_time**: Setting `end_time` automatically calculates duration. Duration affects methods like `occurring_at?` which checks if an event is "in progress" at a given time.

6. **Time zone consistency**: All times in queries should match or be convertible to the schedule's `start_time` time zone.