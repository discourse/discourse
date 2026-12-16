# frozen_string_literal: true

RSpec.describe "DSelect showcases" do
  fab!(:admin)

  let(:showcases) { PageObjects::Components::SelectExamples.new }

  before do
    SiteSetting.styleguide_enabled = true
    sign_in(admin)
    visit "/styleguide/molecules/select?group=showcases"
  end

  it "lets the user exercise rich, asynchronous, and action-oriented selects" do
    expect(showcases).to have_resolved_equipment(count: 7)
    expect(showcases.equipment_chips_wrapped?).to eq(true)

    showcases.open_equipment
    expect(showcases).to have_disabled_equipment("Mass spectrometer")

    # Dismiss before moving on. Leaving this panel open and clicking straight into the next
    # picker is something a reader cannot do either — the first click would only dismiss the
    # open panel — and it silently depends on the two cards sitting far enough apart that the
    # open panel never covers the next trigger.
    showcases.close_open_panel
    expect(showcases).to have_no_open_panel

    showcases.add_gear("bell")
    expect(showcases).to have_packed_gear("bell")
    expect(showcases.ride_bag_expanded?).to eq(true)

    showcases.close_ride_bag
    expect(showcases).to have_ride_pace_selection("Endurance")
    showcases.open_ride_pace
    expect(showcases).to have_ride_pace_icons
    showcases.close_open_panel
    showcases.open_pace_guide
    expect(showcases).to have_ride_pace_selection("Endurance")
    expect(showcases).to have_pace_guide_count(1)
  end
end
