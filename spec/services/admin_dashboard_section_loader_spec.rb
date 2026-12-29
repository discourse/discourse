# frozen_string_literal: true

describe AdminDashboardSectionLoader do
  fab!(:admin)

  describe ".build" do
    it "builds a section with the current user and dates" do
      AdminDashboardSiteTraffic
        .expects(:build)
        .with do |kwargs|
          kwargs[:start_date] == "2026-05-01" && kwargs[:end_date] == "2026-05-07" &&
            kwargs[:guardian].is_a?(Guardian) && kwargs[:guardian].user.id == admin.id
        end
        .returns({ value: "traffic" })
      expect(
        described_class.build(
          section_id: "traffic",
          current_user: admin,
          start_date: "2026-05-01",
          end_date: "2026-05-07",
        ),
      ).to eq({ id: "traffic", data: { value: "traffic" } })
    end

    it "returns an error result when a section fails to build" do
      error = StandardError.new("boom")
      AdminDashboardSearch.stubs(:build).raises(error)
      Discourse.expects(:warn_exception).with(
        error,
        message: "Failed to build admin dashboard section",
        env: {
          section_id: "search",
        },
      )

      expect(
        described_class.build(
          section_id: "search",
          current_user: admin,
          start_date: "2026-05-01",
          end_date: "2026-05-07",
        ),
      ).to eq({ id: "search", error: true })
    end
  end

  describe "plugin sections" do
    it "routes a registered plugin section id to its loader block" do
      loader = ->(start_date:, end_date:, current_user:) do
        { value: "support", user: current_user.id }
      end
      DiscoursePluginRegistry.stubs(:admin_dashboard_sections).returns(
        [{ id: "support", enabled: -> { true }, loader: loader }],
      )

      expect(
        described_class.build(
          section_id: "support",
          current_user: admin,
          start_date: "2026-05-01",
          end_date: "2026-05-07",
        ),
      ).to eq({ id: "support", data: { value: "support", user: admin.id } })
    end

    it "returns nil data for an unknown section id" do
      DiscoursePluginRegistry.stubs(:admin_dashboard_sections).returns([])

      expect(
        described_class.build(
          section_id: "frobnitz",
          current_user: admin,
          start_date: "2026-05-01",
          end_date: "2026-05-07",
        ),
      ).to eq({ id: "frobnitz", data: nil })
    end
  end
end
