# frozen_string_literal: true

# One URL per link in today's admin sidebar (ADMIN_NAV_MAP), grouped by who the server
# serves the app shell to. What a page then shows depends on its own JSON endpoints.
RSpec.describe "Admin sidebar pages access" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  let(:staff_pages) { AdminSidebarPages::STAFF }
  let(:admin_only_pages) { AdminSidebarPages::ADMIN_ONLY }

  def statuses(viewer, paths)
    viewer ? sign_in(viewer) : sign_out
    paths.index_with do |path|
      get path
      response.status
    end
  end

  # parity: access.pages.moderator
  it "serves moderators the staff pages and 404s the admin-only ones" do
    expect(statuses(moderator, staff_pages)).to eq(staff_pages.index_with(200))
    expect(statuses(moderator, admin_only_pages)).to eq(admin_only_pages.index_with(404))
  end

  # parity: access.pages.admin
  it "serves admins every page" do
    pages = staff_pages + admin_only_pages
    expect(statuses(admin, pages)).to eq(pages.index_with(200))
  end

  # parity: access.pages.non-staff
  it "hides every page from users and anonymous visitors" do
    pages = staff_pages + admin_only_pages
    # The dashboard's route has no staff constraint, so its controller refuses instead.
    expected = pages.index_with(404).merge("/admin" => 403)

    expect(statuses(user, pages)).to eq(expected)
    expect(statuses(nil, pages)).to eq(expected)
  end
end
