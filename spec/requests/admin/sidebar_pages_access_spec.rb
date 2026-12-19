# frozen_string_literal: true

# One URL per link in today's admin sidebar (ADMIN_NAV_MAP), grouped by who the server
# serves the app shell to. What a page then shows depends on its own JSON endpoints.
# Page loads of retired URLs by staff get a permanent redirect to the page's
# new home (AdminRedirects); that page's own access rules then apply.
RSpec.describe "Admin sidebar pages access" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  let(:staff_pages) { AdminSidebarPages::STAFF }
  let(:admin_only_pages) { AdminSidebarPages::ADMIN_ONLY }

  # The app sends moderators back from the admin-only features.
  let(:feature_pages) do
    %w[
      /admin/features
      /admin/features/people
      /admin/features/members/users
      /admin/features/members/users/all-users
      /admin/features/appearance/branding/logo
      /admin/history
      /admin/all-settings
      /admin/recent-changes
      /admin/dashboard
    ]
  end

  def statuses(viewer, paths, follow: true)
    viewer ? sign_in(viewer) : sign_out
    paths.index_with do |path|
      get path
      get response.location if follow && response.status == 301
      response.status
    end
  end

  # parity: access.pages.moderator
  it "serves moderators the staff pages and not the admin-only ones" do
    expect(statuses(moderator, staff_pages)).to eq(staff_pages.index_with(200))
    expect(statuses(moderator, admin_only_pages, follow: false).values.uniq - [301, 404]).to eq([])
  end

  # parity: access.pages.admin
  it "serves admins every page" do
    pages = staff_pages + admin_only_pages
    expect(statuses(admin, pages)).to eq(pages.index_with(200))
  end

  # parity: access.pages.non-staff
  it "hides every page from users and anonymous visitors" do
    pages = staff_pages + admin_only_pages
    expect(statuses(user, pages)).to eq(pages.index_with(404))
    expect(statuses(nil, pages)).to eq(pages.index_with(404))
  end

  it "serves the new navigation's pages to staff only" do
    expect(statuses(admin, feature_pages)).to eq(feature_pages.index_with(200))
    expect(statuses(moderator, feature_pages)).to eq(feature_pages.index_with(200))
    expect(statuses(user, feature_pages)).to eq(feature_pages.index_with(404))
    expect(statuses(nil, feature_pages)).to eq(feature_pages.index_with(404))
  end
end
