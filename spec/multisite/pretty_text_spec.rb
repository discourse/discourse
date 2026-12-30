# frozen_string_literal: true

RSpec.describe "Multisite PrettyText", type: :multisite do
  def create_site_data(site)
    Fabricate(:category, name: "Support #{site}", slug: "support")
    Fabricate(:user, username: "jan", primary_group: Fabricate(:group, name: "group_#{site}"))
  end

  it "cooks with the data of the current site" do
    test_multisite_connection("default") do
      create_site_data("default")

      test_multisite_connection("second") do
        create_site_data("second")

        %w[default second default second].each do |site|
          RailsMultisite::ConnectionManagement.with_connection(site) do
            cooked = PrettyText.markdown("#support\n\n[quote=jan]\nhello\n[/quote]")
            expect(cooked).to include("Support #{site}", "quote group-group_#{site}")
          end
        end
      end
    end
  end
end
