# frozen_string_literal: true

RSpec.describe DiscourseSolved::AcceptedAnswerCache, type: :multisite do
  after do
    %w[default second].each do |site|
      RailsMultisite::ConnectionManagement.with_connection(site) do
        described_class.clear_local_cache!
      end
    end
  end

  def setting_queries(&block)
    track_sql_queries(&block).select do |query|
      query.include?("discourse_solved_category_settings")
    end
  end

  it "isolates cached category settings and invalidation between sites" do
    default_category = Fabricate(:category)
    default_category.enable_accepted_answers = true
    default_category.notify_on_staff_accept_solved = true
    default_category.empty_box_on_unsolved = true
    default_category.shared_issues_enabled = false
    default_category.solved_auto_close_hours = 36
    default_category.save!

    expect(described_class.settings_for(default_category.id)).to have_attributes(
      enable_accepted_answers: true,
      notify_on_staff_accept_solved: true,
      empty_box_on_unsolved: true,
      shared_issues_enabled: false,
      auto_close_hours: 36,
    )

    second_enabled_id = nil

    test_multisite_connection("second") do
      # Shares its id with default's configured category, so a leak would show up.
      second_plain = Fabricate(:category, id: default_category.id, user: Discourse.system_user)
      second_enabled =
        Fabricate(:category, id: default_category.id + 1, user: Discourse.system_user)
      second_enabled.enable_accepted_answers = true
      second_enabled.empty_box_on_unsolved = true
      second_enabled.solved_auto_close_hours = 72
      second_enabled.save!
      second_enabled_id = second_enabled.id

      expect(described_class.settings_for(second_enabled.id)).to have_attributes(
        enable_accepted_answers: true,
        notify_on_staff_accept_solved: false,
        empty_box_on_unsolved: true,
        shared_issues_enabled: true,
        auto_close_hours: 72,
      )
      expect(described_class.allowed?(second_plain.id)).to eq(false)
      expect(described_class.empty_box_on_unsolved?(second_plain.id)).to eq(false)
      expect(described_class.shared_issues_enabled?(second_plain.id)).to eq(true)

      # Updating on the second site refreshes second's cache without clearing default's.
      second_enabled.empty_box_on_unsolved = false
      second_enabled.save!
      expect(described_class.empty_box_on_unsolved?(second_enabled.id)).to eq(false)
    end

    # Default site cache stays warm and unaffected by writes on the second site.
    default_queries =
      setting_queries do
        expect(described_class.settings_for(default_category.id)).to have_attributes(
          enable_accepted_answers: true,
          notify_on_staff_accept_solved: true,
          empty_box_on_unsolved: true,
          shared_issues_enabled: false,
          auto_close_hours: 36,
        )
        expect(described_class.allowed?(second_enabled_id)).to eq(false)
      end
    expect(default_queries).to be_empty
  end
end
