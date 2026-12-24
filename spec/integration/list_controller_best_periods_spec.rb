# frozen_string_literal: true

RSpec.describe "ListController.best_periods_for" do
  it "returns the applicable best periods" do
    expect(ListController.best_periods_for(nil)).to eq([:all])
    expect(ListController.best_periods_for(5.years.ago)).to eq([:all])
    expect(ListController.best_periods_for(2.years.ago)).to eq(%i[yearly all])
    expect(ListController.best_periods_for(6.months.ago)).to eq(%i[quarterly yearly all])
    expect(ListController.best_periods_for(2.months.ago)).to eq(%i[monthly quarterly yearly all])
    expect(ListController.best_periods_for(2.weeks.ago)).to eq(
      %i[weekly monthly quarterly yearly all],
    )
    expect(ListController.best_periods_for(2.days.ago)).to eq(
      %i[daily weekly monthly quarterly yearly all],
    )
  end

  it "supports default period" do
    expect(ListController.best_periods_for(nil, :yearly)).to eq(%i[yearly all])
    expect(ListController.best_periods_for(nil, :quarterly)).to eq(%i[quarterly all])
    expect(ListController.best_periods_for(nil, :monthly)).to eq(%i[monthly all])
    expect(ListController.best_periods_for(nil, :weekly)).to eq(%i[weekly all])
    expect(ListController.best_periods_for(nil, :daily)).to eq(%i[daily all])
  end
end
