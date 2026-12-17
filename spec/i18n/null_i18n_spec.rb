require "spec_helper"

describe IceCube::NullI18n do
  it "loads the English translations" do
    expect(described_class.t("ice_cube.each_week", count: 2)).to eq("Every 2 weeks")
  end

  it "describes a schedule when it replaces I18n" do
    stub_const("IceCube::I18n", described_class)
    schedule = IceCube::Schedule.new(Time.utc(2010, 3, 1))
    schedule.add_recurrence_rule IceCube::Rule.weekly.day(:monday)
    expect(schedule.to_s).to eq("Weekly on Mondays")
  end
end
