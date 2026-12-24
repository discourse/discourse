# frozen_string_literal: true

RSpec.describe "Filter parameter logging" do
  def parameter_filter
    ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
  end

  it "redacts the value of every secret site setting" do
    expect(SiteSetting.secret_settings).to be_present

    SiteSetting.secret_settings.each do |name|
      expect(parameter_filter.filter_param(name, "sensitive-value")).to eq("[FILTERED]")
    end
  end

  it "keeps the value of non-secret site settings" do
    expect(parameter_filter.filter_param(:title, "my forum")).to eq("my forum")
  end
end
