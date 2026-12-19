# frozen_string_literal: true

RSpec.describe AdminPageVisit do
  fab!(:admin)

  def record(url) = described_class.record!(admin, url:, title: url)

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

  it "is deleted with its user, like their favorites" do
    record("/admin/users")
    AdminFavoritePage.create!(user: admin, url: "/admin/users", title: "Users")

    admin.destroy!

    expect(described_class.count).to eq(0)
    expect(AdminFavoritePage.count).to eq(0)
  end
end
