# frozen_string_literal: true

RSpec.describe AdminExploreImpression do
  fab!(:admin)

  def rotated_out = described_class.where(user: admin).rotated_out.pluck(:suggestion)

  def seen(times) = times.times { described_class.seen!(admin, ["boards"]) }

  before { freeze_time }

  it "rotates out what was seen 5 times, 24 hours after the first" do
    seen(4)
    freeze_time(25.hours.from_now)
    expect(rotated_out).to be_empty

    seen(1)
    expect(rotated_out).to eq(["boards"])
  end

  it "keeps what was seen often in less than 24 hours" do
    seen(9)
    freeze_time(23.hours.from_now)
    expect(rotated_out).to be_empty
  end

  it "keeps what was clicked for 48 hours" do
    seen(5)
    described_class.clicked!(admin, "boards")

    freeze_time(47.hours.from_now)
    expect(rotated_out).to be_empty

    freeze_time(2.hours.from_now)
    expect(rotated_out).to eq(["boards"])
  end

  it "counts per admin" do
    5.times { described_class.seen!(Fabricate(:admin), ["boards"]) }
    freeze_time(25.hours.from_now)
    expect(rotated_out).to be_empty
  end
end
