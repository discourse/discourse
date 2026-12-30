# frozen_string_literal: true

RSpec.describe AdminPageVisit do
  fab!(:admin)

  def record(url) =
    described_class.record!(admin, url:, i18n_key: "admin.new_navigation.home.title")

  it "counts only consecutive visits to the same URL as one visit" do
    record("/admin/users")
    record("/admin/users")
    record("/admin/users?filter=active")
    record("/admin/users")

    expect(described_class.order(:id).pluck(:url)).to eq(
      %w[/admin/users /admin/users?filter=active /admin/users],
    )
  end

  it "prunes visits older than the retention window" do
    old = record("/admin/users")
    old.update_columns(created_at: (described_class::KEEP_DAYS + 1).days.ago)

    record("/admin/badges")

    expect(described_class.pluck(:url)).to eq(%w[/admin/badges])
  end

  it "keeps at most MAX_PER_USER visits per admin" do
    stub_const(described_class, "MAX_PER_USER", 2) { %w[a b c].each { record("/admin/#{_1}") } }

    expect(described_class.order(:id).pluck(:url)).to eq(%w[/admin/b /admin/c])
  end
end
